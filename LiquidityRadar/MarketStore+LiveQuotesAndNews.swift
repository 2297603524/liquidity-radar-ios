import Foundation
import SwiftUI
import UserNotifications

extension MarketStore {
    // MARK: - Live Multi-Market Batch Quote Overlay (CN / ETF / HK / US via Tencent <100ms)

    func currentQuote(for symbol: String) -> LiveQuotePatch? {
        guard let q = liveQuoteMap[symbol] else { return nil }
        if let window = archive.windows[symbol], q.shanghaiDay < window.day { return nil }
        return q
    }

    func liveQuote(for symbol: String) -> LiveQuotePatch? {
        currentQuote(for: symbol)
    }

    func refreshLiveUniverseQuotes(force: Bool = false) async {
        let topFlagships = await Task.detached(priority: .utility) {
            UniverseDB.shared.queryUniverseAssets(market: "ALL", sortBy: "trend").prefix(60).map { ($0.symbol, $0.market) }
        }.value
        await refreshLiveBatchQuotes(symbols: Array(topFlagships), force: force)
    }

    func refreshLiveBatchQuotes(symbols: [(String, String)], force: Bool = false, evaluateAlerts: Bool = true) async {
        _ = await requestBatchQuotes(symbols: symbols, force: force, evaluateAlerts: evaluateAlerts)
    }

    func requestBatchQuotes(symbols: [(String, String)], force: Bool, evaluateAlerts: Bool) async -> [String: LiveQuotePatch] {
        let merged = await Self.downloadQuotes(symbols: symbols, force: force, previous: liveQuoteMap, session: fastSession)
        guard !merged.isEmpty, !Task.isCancelled else { return [:] }
        // Reconcile against the latest snapshot after the await, including parallel alert requests.
        var next = liveQuoteMap
        var changed = false
        var accepted: [String: LiveQuotePatch] = [:]
        accepted.reserveCapacity(merged.count)
        for (key, quote) in merged {
            if let current = next[key], current.updatedAt > quote.updatedAt { continue }
            if let window = archive.windows[key], quote.shanghaiDay < window.day { continue }
            accepted[key] = quote
            if next[key] != quote {
                next[key] = quote
                changed = true
            }
        }
        if changed { liveQuoteMap = next }
        if evaluateAlerts && alerts.contains(where: { $0.enabled && (accepted[$0.symbol] != nil || accepted[$0.assetId] != nil) }) {
            await deliverTriggeredAlertNotifications()
        } else if changed {
            recomputeTriggeredAlertCount()
        }
        return accepted
    }

    // Move symbol normalization, batching, network parsing and response aggregation off the main actor.
    private nonisolated static func downloadQuotes(symbols: [(String, String)], force: Bool,
        previous: [String: LiveQuotePatch], session: URLSession) async -> [String: LiveQuotePatch] {
        let now = Date()
        var txToOrig: [String: Set<String>] = [:]
        var allKeys: [String] = []
        for (sym, mkt) in symbols {
            if Task.isCancelled { return [:] }
            if !force, let hit = previous[sym], now.timeIntervalSince(hit.updatedAt) < 30 { continue }
            let tx: String?
            if mkt == "US" && Self.catalogById[sym] == nil {
                let ticker = sym.hasPrefix("us") ? String(sym.dropFirst(2)) : sym
                guard !ticker.isEmpty, ticker.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "." || $0 == "-") }) else { continue }
                tx = MarketPriceGuard.quoteKey("us" + ticker.uppercased())
            } else if mkt == "HK" && sym.allSatisfy(\.isNumber) && (1...5).contains(sym.count) {
                tx = "hk" + String(repeating: "0", count: 5 - sym.count) + sym
            } else if let mapped = FullHistoryKlineLoader.tencentSymbol(forCatalogId: sym) {
                tx = MarketPriceGuard.quoteKey(mapped.sym)
            } else if (mkt == "CN" || mkt == "ETF") && sym.count == 6 && sym.allSatisfy(\.isNumber) {
                let pfx = (sym.hasPrefix("6") || sym.hasPrefix("5")) ? "sh" : ((sym.hasPrefix("4") || sym.hasPrefix("8") || sym.hasPrefix("92")) ? "bj" : "sz")
                tx = pfx + sym
            } else {
                tx = nil
            }
            if let t = tx, t.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "." || $0 == "-") }) {
                if txToOrig[t] == nil { allKeys.append(t) }
                txToOrig[t, default: []].insert(sym)
            }
        }
        guard !txToOrig.isEmpty else { return [:] }
        let batchSize = 50
        var batches: [[String]] = []
        var idx = 0
        while idx < allKeys.count {
            let end = min(idx + batchSize, allKeys.count)
            batches.append(Array(allKeys[idx..<end]))
            idx = end
        }

        let mapCopy = txToOrig.reduce(into: [String: Set<String>]()) { result, entry in
            result[entry.key.lowercased(), default: []].formUnion(entry.value)
        }
        let merged: [String: LiveQuotePatch] = await withTaskGroup(of: [String: LiveQuotePatch].self) { group in
            var out: [String: LiveQuotePatch] = [:]
            let deadline = Date().addingTimeInterval(30)
            var pending = 0
            var emptyBatches = 0
            for chunk in batches {
                if Task.isCancelled || Date() >= deadline { break }
                if pending == 6, let partial = await group.next() {
                    pending -= 1
                    if partial.isEmpty { emptyBatches += 1 }
                    out.merge(partial) { _, new in new }
                    if (emptyBatches >= 6 && out.isEmpty) || Date() >= deadline || Task.isCancelled { break }
                }
                pending += 1
                group.addTask {
                    guard let url = URL(string: "https://qt.gtimg.cn/q=" + chunk.joined(separator: ",")) else { return [:] }
                    var req = URLRequest(url: url)
                    req.setValue("https://gu.qq.com/", forHTTPHeaderField: "Referer")
                    do {
                        let (bytes, response) = try await session.data(for: req)
                        guard (response as? HTTPURLResponse)?.statusCode == 200 else { return [:] }
                        let txt = String(decoding: bytes, as: UTF8.self)
                        var local: [String: LiveQuotePatch] = [:]
                        for line in txt.split(whereSeparator: { $0.isNewline || $0 == ";" }) {
                            let s = String(line)
                            guard let eq = s.range(of: "=\"") else { continue }
                            let key = String(s[..<eq.lowerBound]).replacingOccurrences(of: "v_", with: "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                            let body = String(s[eq.upperBound...]).split(separator: "\"", maxSplits: 1).first.map(String.init) ?? ""
                            let cols = body.split(separator: "~", omittingEmptySubsequences: false)
                            if cols.count > 32, let px = Double(cols[3]), px.isFinite, px > 0 {
                                let prevClose = Double(cols[4]) ?? 0
                                let fallbackPct: Double? = prevClose > 0 ? (px / prevClose - 1.0) * 100.0 : nil
                                let responseCode = String(cols[2]).lowercased()
                                let sameSymbol = MarketPriceGuard.matchesQuote(key, response: responseCode)
                    guard sameSymbol, prevClose.isFinite, prevClose >= 0,
                                      let pctRaw = Double(cols[32]) ?? fallbackPct,
                                      (pctRaw * 100).isFinite,
                                      let stamp = QuoteClock.parse(String(cols[30]), us: key.hasPrefix("us")),
                                      stamp.timeIntervalSinceNow <= 120 else { continue }
                                for orig in mapCopy[key] ?? [] {
                            guard MarketPriceGuard.coherent(price: px, previous: prevClose, change: pctRaw, id: orig) else { continue }
                                    local[orig] = LiveQuotePatch(
                                        price: px,
                                        pct: (pctRaw * 100).rounded() / 100,
                                        prevClose: prevClose,
                                        updatedAt: stamp
                                    )
                                }
                            }
                        }
                        return local
                    } catch {
                        return [:]
                    }
                }
            }
            for await partial in group {
                for (k, v) in partial { out[k] = v }
            }
            return out
        }
        return merged
    }

    // MARK: - 7×24 金十数据风格高信噪比财经电报（金十 Flash 主源 + 华尔街见闻全球快讯融合 + 严苛去噪）

    private nonisolated static let noiseFilterKeywords: [String] = [
        "金十图示", "点击查看", "扫码", "直播间", "免责声明", "广告",
        "互动易", "董秘回复", "投资者关系活动", "证券事务代表",
        "收到政府补助", "日常经营合同", "股票交易异常波动",
        "减持计划时间过半", "质押部分股份", "持股5%以上股东减持",
        "补充质押", "解除质押", "闲置募集资金", "理财产品到期赎回"
    ]

    private nonisolated static func isNoisyNews(_ text: String) -> Bool {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.count < 10 { return true }
        return noiseFilterKeywords.contains(where: { t.contains($0) })
    }

    func refreshNewsWire(force: Bool = false) async {
        if !force, let last = lastNewsFetchAt, Date().timeIntervalSince(last) < 25, !newsItems.isEmpty { return }
        isLoadingNews = true
        newsError = nil
        defer { isLoadingNews = false }

        let session = fastSession
        async let jin10Task = Self.fetchJin10Flashes(session: session)
        async let wscnTask = Self.fetchWSCNFlashes(session: session)
        let (jList, wList) = await (jin10Task, wscnTask)

        var combined = jList + wList
        if combined.isEmpty {
            combined = await Self.fetchSinaFallbackFlashes(session: session)
        }

        // 按时间倒序排列并按标题前缀去重
        combined.sort { $0.time > $1.time }
        var seenPrefix = Set<String>()
        var deduped: [NewsWireItem] = []
        for item in combined {
            let norm = String(item.title.replacingOccurrences(of: " ", with: "").prefix(16))
            if seenPrefix.insert(norm).inserted {
                deduped.append(item)
            }
        }

        if !deduped.isEmpty {
            newsItems = Array(deduped.prefix(80))
            lastNewsFetchAt = Date()
        } else {
            newsError = "当前网络未能连接金十/华尔街见闻快讯通道"
        }
    }

    private nonisolated static func fetchJin10Flashes(session: URLSession) async -> [NewsWireItem] {
        guard let url = URL(string: "https://flash-api.jin10.com/get_flash_list?channel=-8200&vip=1") else { return [] }
        var req = URLRequest(url: url)
        req.setValue("bVBF4FyRTn5NJF5n", forHTTPHeaderField: "x-app-id")
        req.setValue("1.0.0", forHTTPHeaderField: "x-version")
        req.setValue("https://www.jin10.com", forHTTPHeaderField: "Origin")
        req.setValue("https://www.jin10.com/", forHTTPHeaderField: "Referer")
        guard let (bytes, _) = try? await session.data(for: req),
              let root = try? JSONSerialization.jsonObject(with: bytes) as? [String: Any],
              let list = root["data"] as? [[String: Any]] else { return [] }

        var out: [NewsWireItem] = []
        for (i, it) in list.enumerated() {
            if let extras = it["extras"] as? [String: Any], (extras["ad"] as? Bool) == true { continue }
            guard let d = it["data"] as? [String: Any] else { continue }
            if (d["lock"] as? Bool) == true { continue }
            let typeVal = (it["type"] as? Int) ?? 0
            let impFlag = ((it["important"] as? Int) ?? 0) >= 1
            let tm = (it["time"] as? String) ?? ""
            let idStr = "j10_\(it["id"] ?? i)"

            if typeVal == 1 {
                // 金十结构化经济数据发布（今值 / 预期 / 前值）
                let country = (d["country"] as? String) ?? ""
                let name = (d["name"] as? String) ?? ""
                guard !name.isEmpty else { continue }
                let act = d["actual"].map { "\($0)" } ?? "—"
                let cons = d["consensus"].map { "\($0)" } ?? "—"
                let prev = d["previous"].map { "\($0)" } ?? "—"
                let unit = (d["unit"] as? String) ?? ""
                let title = "\(country)\(name)"
                let metricTag = "今值 \(act)\(unit) | 预期 \(cons)\(unit) | 前值 \(prev)\(unit)"
                let (cat, linked, _) = classifyNews(title)
                out.append(NewsWireItem(
                    id: idStr, time: tm, title: title, body: "\(title)公布：\(metricTag)",
                    category: cat == "异动政策" ? "宏观央行" : cat,
                    important: impFlag || true,
                    linkedAsset: linked.isEmpty ? "realYield" : linked,
                    source: "金十数据", dataMetricTag: metricTag
                ))
            } else {
                let rawHtml = (d["content"] as? String) ?? ""
                let clean = rawHtml
                    .replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
                    .replacingOccurrences(of: "&nbsp;", with: " ")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                if clean.isEmpty || isNoisyNews(clean) { continue }
                let (title, body) = splitBracketTitle(clean)
                let (cat, linked, kwImp) = classifyNews(clean)
                out.append(NewsWireItem(
                    id: idStr, time: tm, title: title, body: body,
                    category: cat, important: impFlag || kwImp, linkedAsset: linked,
                    source: "金十数据", dataMetricTag: nil
                ))
            }
        }
        return out
    }

    private nonisolated static func fetchWSCNFlashes(session: URLSession) async -> [NewsWireItem] {
        guard let url = URL(string: "https://api-one-wscn.awtmt.com/apiv1/content/lives?channel=global-channel&client=pc&limit=40&first_page=true") else { return [] }
        var req = URLRequest(url: url)
        req.setValue("https://wallstreetcn.com/", forHTTPHeaderField: "Referer")
        guard let (bytes, _) = try? await session.data(for: req),
              let root = try? JSONSerialization.jsonObject(with: bytes) as? [String: Any],
              let items = (root["data"] as? [String: Any])?["items"] as? [[String: Any]] else { return [] }

        var out: [NewsWireItem] = []
        for (i, it) in items.enumerated() {
            let rawText = ((it["content_text"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let rawTitle = ((it["title"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let fullText = rawTitle.isEmpty ? rawText : (rawText.isEmpty ? rawTitle : "【\(rawTitle)】\(rawText)")
            if fullText.isEmpty || isNoisyNews(fullText) { continue }
            let score = (it["score"] as? Int) ?? 1
            let ts = (it["display_time"] as? Double) ?? 0
            let tm = ts > 0 ? FastDateFmt.ymdHmsShanghai(Date(timeIntervalSince1970: ts)) : ""
            let (title, body) = rawTitle.isEmpty ? splitBracketTitle(rawText) : (rawTitle, rawText.isEmpty ? rawTitle : rawText)
            let (cat, linked, kwImp) = classifyNews(fullText)
            out.append(NewsWireItem(
                id: "wscn_\(it["id"] ?? i)", time: tm, title: title, body: body,
                category: cat, important: score >= 2 || kwImp, linkedAsset: linked,
                source: "华尔街见闻", dataMetricTag: nil
            ))
        }
        return out
    }

    private nonisolated static func fetchSinaFallbackFlashes(session: URLSession) async -> [NewsWireItem] {
        guard let url = URL(string: "https://zhibo.sina.com.cn/api/zhibo/feed?page=1&page_size=40&zhibo_id=152&tag_id=0&type=0") else { return [] }
        var req = URLRequest(url: url)
        req.setValue("https://finance.sina.com.cn/", forHTTPHeaderField: "Referer")
        guard let (bytes, _) = try? await session.data(for: req),
              let root = try? JSONSerialization.jsonObject(with: bytes) as? [String: Any],
              let list = (((root["result"] as? [String: Any])?["data"] as? [String: Any])?["feed"] as? [String: Any])?["list"] as? [[String: Any]] else { return [] }

        var out: [NewsWireItem] = []
        for (i, it) in list.enumerated() {
            let rawHtml = (it["rich_text"] as? String) ?? ""
            let clean = rawHtml.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression).trimmingCharacters(in: .whitespacesAndNewlines)
            if clean.isEmpty || isNoisyNews(clean) { continue }
            let (title, body) = splitBracketTitle(clean)
            let (cat, linked, imp) = classifyNews(clean)
            out.append(NewsWireItem(
                id: "sina_\(it["id"] ?? i)", time: (it["create_time"] as? String) ?? "",
                title: title, body: body, category: cat, important: imp, linkedAsset: linked,
                source: "全球快讯", dataMetricTag: nil
            ))
        }
        return out
    }

    private nonisolated static func splitBracketTitle(_ clean: String) -> (String, String) {
        if clean.hasPrefix("【"), let endIdx = clean.firstIndex(of: "】") {
            let t = String(clean[clean.index(after: clean.startIndex)..<endIdx]).trimmingCharacters(in: .whitespaces)
            let b = String(clean[clean.index(after: endIdx)...]).trimmingCharacters(in: .whitespaces)
            if !t.isEmpty { return (t, b.isEmpty ? t : b) }
        }
        let t = String(clean.prefix(40)) + (clean.count > 40 ? "…" : "")
        return (t, clean)
    }

    private nonisolated static func classifyNews(_ text: String) -> (cat: String, linked: String, important: Bool) {
        let cat: String
        if ["美联储", "央行", "降息", "加息", "LPR", "CPI", "PPI", "PMI", "非农", "国债", "GDP", "通胀", "社融", "欧央行", "日央行", "财政部"].contains(where: text.contains) {
            cat = "宏观央行"
        } else if ["黄金", "白银", "原油", "铜", "天然气", "美元", "人民币", "日元", "比特币", "BTC", "ETH", "OPEC", "金价", "油价"].contains(where: text.contains) {
            cat = "大宗外汇"
        } else if ["美股", "纳斯达克", "标普", "道指", "英伟达", "苹果", "特斯拉", "微软", "日经", "华尔街", "科技股"].contains(where: text.contains) {
            cat = "美股全球"
        } else if ["A股", "沪指", "深成指", "创业板", "科创", "北证", "南向", "港股", "恒指", "两融", "ETF", "汇金", "国家队", "证监会"].contains(where: text.contains) {
            cat = "A股港股"
        } else {
            cat = "异动政策"
        }
        var linked = ""
        let rules: [(String, [String])] = [
            ("gold", ["黄金", "金价", "COMEX"]), ("silver", ["白银"]),
            ("oil", ["原油", "WTI", "布伦特", "OPEC"]), ("copper", ["铜价", "伦铜", "沪铜"]),
            ("btc", ["比特币", "BTC", "加密"]), ("usdcnh", ["人民币", "离岸"]),
            ("dxy", ["美元指数", "DXY"]), ("jpy", ["日元", "日本央行"]),
            ("realYield", ["美联储", "美债", "降息", "加息", "通胀", "非农", "FOMC"]),
            ("hs300", ["A股", "沪深300", "沪指", "上证", "降准", "LPR", "汇金"]),
            ("sz399006", ["创业板"]), ("bj899050", ["北证"]),
            ("hkHSTECH", ["港股", "恒生", "南向", "腾讯", "阿里"]),
            ("nasdaq", ["美股", "纳斯达克", "英伟达", "AI算力", "标普"])
        ]
        for (aid, kws) in rules {
            if kws.contains(where: text.contains) { linked = aid; break }
        }
        let imp = ["美联储", "央行", "重磅", "突发", "降息", "加息", "降准", "暴涨", "暴跌", "新高", "通胀", "非农", "关税", "汇金", "国家队", "政治局", "国务院"].contains(where: text.contains)
        return (cat, linked, imp)
    }

}
