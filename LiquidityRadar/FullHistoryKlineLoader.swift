import Foundation

// MARK: - 观潮 v12.0 上市以来全历史 K 线加载引擎（支持日K/周K/月K · 创业板2010起/沪深300 2005起/上证1990起/茅台2001起/全A股港美股）

struct FullKlineBundle {
    let daily: [OHLCVBar]
    let weekly: [OHLCVBar]
    let monthly: [OHLCVBar]

    var earliestDate: String {
        monthly.first?.dateStr ?? weekly.first?.dateStr ?? daily.first?.dateStr ?? ""
    }
    var latestDate: String {
        daily.last?.dateStr ?? weekly.last?.dateStr ?? monthly.last?.dateStr ?? ""
    }
}

final class FullHistoryKlineLoader {
    static let shared = FullHistoryKlineLoader()

    private let lock = NSLock()
    private var memCache: [String: FullKlineBundle] = [:]
    private var cacheDay = ""
    private func cached(_ key: String) -> FullKlineBundle? {
        let day = todayStamp()
        lock.lock(); defer { lock.unlock() }
        if day != cacheDay { memCache.removeAll(); cacheDay = day }
        return memCache[key]
    }

    private func remember(_ key: String, _ bundle: FullKlineBundle) {
        lock.lock(); defer { lock.unlock() }
        if memCache.count >= 12 { memCache.removeAll(keepingCapacity: true) }
        memCache[key] = bundle
    }

    private let session: URLSession = {
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 8
        cfg.timeoutIntervalForResource = 20
        cfg.httpAdditionalHeaders = [
            "User-Agent": "Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15",
            "Referer": "https://gu.qq.com/"
        ]
        return URLSession(configuration: cfg)
    }()

    private init() {}

    static let offlineAliases = [
        "gold": "GC", "silver": "SI", "oil": "CL", "brent": "OIL", "natgas": "NG",
        "copper": "HG", "dxy": "DINIW", "usdcnh": "fx_susdcnh", "gbpusd": "fx_sgbpusd",
        "audusd": "fx_saudusd", "eurusd": "fx_seurusd", "jpy": "fx_susdjpy",
        "hyg": "HYG", "tlt": "TLT", "btc": "BTC-USD"
    ]

    static func offlineSymbol(for id: String) -> String? {
        tencentSymbol(forCatalogId: id)?.sym ?? offlineAliases[id]
    }

    /// 将 MarketStore.catalog ID 映射为腾讯/新浪全历史行情代码
    static func tencentSymbol(forCatalogId id: String) -> (sym: String, isUS: Bool, isBJ: Bool)? {
        switch id {
        case "sh000001": return ("sh000001", false, false)
        case "hs300":    return ("sh000300", false, false)
        case "sh000510": return ("sh000510", false, false)
        case "sh000016": return ("sh000016", false, false)
        case "sz399001": return ("sz399001", false, false)
        case "sz399006": return ("sz399006", false, false)
        case "sh000688": return ("sh000688", false, false)
        case "sh000698": return ("sh000698", false, false)
        case "bj899050": return ("bj899050", false, true)
        case "sh000905": return ("sh000905", false, false)
        case "sh000852": return ("sh000852", false, false)
        case "sz399303": return ("sz399303", false, false)
        case "sh000922": return ("sh000922", false, false)
        case "sh000993": return ("sh000993", false, false)
        case "sz399417": return ("sz399417", false, false)
        case "sz399967": return ("sz399967", false, false)
        case "sz399997": return ("sz399997", false, false)
        case "sh000932": return ("sh000932", false, false)
        case "sz399989": return ("sz399989", false, false)
        case "sh000991": return ("sh000991", false, false)
        case "sz399975": return ("sz399975", false, false)
        case "sz399986": return ("sz399986", false, false)
        case "sh000819": return ("sh000819", false, false)
        case "hkHSI":    return ("hkHSI", false, false)
        case "hkHSTECH": return ("hkHSTECH", false, false)
        case "nasdaq":   return ("us.NDX", true, false)
        case "usINX":    return ("us.INX", true, false)
        case "usDJI":    return ("us.DJI", true, false)
        default:
            let low = id.lowercased()
            if low.hasPrefix("sh") || low.hasPrefix("sz") || low.hasPrefix("hk") {
                return (low, false, false)
            }
            if low.hasPrefix("bj") {
                return (low, false, true)
            }
            return nil
        }
    }

    func loadFullHistory(forCatalogId id: String, existingBars: [OHLCVBar]) async -> FullKlineBundle {
        guard let mapped = Self.tencentSymbol(forCatalogId: id) else {
            return FullKlineBundle(
                daily: existingBars,
                weekly: Self.resample(bars: existingBars, toWeekly: true),
                monthly: Self.resample(bars: existingBars, toWeekly: false)
            )
        }
        return await loadFullHistory(
            symbol: mapped.sym,
            market: mapped.isUS ? "US" : (mapped.isBJ ? "BJ" : "CN"),
            existingBars: existingBars
        )
    }

    func loadDaily(symbol: String, market: String = "CN", existingBars: [OHLCVBar] = []) async -> [OHLCVBar] {
        let mapped = Self.tencentSymbol(forCatalogId: symbol)
        let bundle = await loadFullHistory(symbol: mapped?.sym ?? symbol, market: market, existingBars: existingBars)
        return bundle.daily
    }

    // 一个自然周或自然月只保留一条记录。日线可用时按最后交易日重算。
    static func aggregate(_ daily: [OHLCVBar], preserving history: [OHLCVBar], weekly: Bool) -> [OHLCVBar] {
        let sampled = resample(bars: daily, toWeekly: weekly)
        guard let first = sampled.first else { return history }
        let cal = FastCalendar.utcISO8601
        let unit: Calendar.Component = weekly ? .weekOfYear : .month
        let boundary = cal.dateInterval(of: unit, for: first.date)?.start ?? first.date
        return history.filter { $0.date < boundary } + sampled
    }

    static func combined(_ bars: [OHLCVBar], with prior: FullKlineBundle? = nil) -> FullKlineBundle {
        let daily = mergeBars(prior?.daily ?? [], bars)
        return FullKlineBundle(daily: daily,
            weekly: aggregate(daily, preserving: prior?.weekly ?? [], weekly: true),
            monthly: aggregate(daily, preserving: prior?.monthly ?? [], weekly: false))
    }

    func loadFullHistory(symbol: String, market: String, existingBars: [OHLCVBar]) async -> FullKlineBundle {
        let low = symbol.lowercased()
        let indexID = ["us.ndx":"nasdaq", "us.inx":"usINX", "us.dji":"usDJI", "hkhsi":"hkHSI", "hkhstech":"hkHSTECH"][low]
            ?? (MarketPriceGuard.mainlandIndices.contains(low) ? low : nil)
        let cacheKey = (indexID == nil ? "v2-" : "v3-index-") + low
        if let hit = cached(cacheKey) ?? loadDiskCache(key: cacheKey) {
            remember(cacheKey, hit)
            if existingBars.isEmpty { return hit }
            return Self.combined(Self.mergeBars(existingBars, hit.daily), with: hit)
        }
        var daily: [OHLCVBar] = []
        var monthly: [OHLCVBar] = []
        if low.hasPrefix("bj") || market == "BJ" {
            daily = await fetchSinaExtendedDaily(symbol: low, datalen: 6000)
        } else {
            let fromAsia = low.hasPrefix("sh") || low.hasPrefix("sz") || low.hasPrefix("hk")
            let us = market == "US" || low.hasPrefix("us.") ||
                (market == "CN" && symbol.first?.isLetter == true && !symbol.contains("-") && !symbol.hasSuffix("0"))
            let endpoint = fromAsia ? "fqkline" : "usfqkline"
            var candidates: [String] = []
            if fromAsia {
                candidates = [low.hasPrefix("hk") ? "hk" + String(symbol.dropFirst(2)).uppercased() : low]
            } else if us {
                let base = symbol.hasPrefix("us") ? String(symbol.dropFirst(2)) : symbol
                candidates = base.contains(".") ? ["us\(base)"] : ["us\(base).OQ", "us\(base).N", "us\(base)"]
            }
            let year = Calendar(identifier: .gregorian).component(.year, from: Date())
            for candidate in candidates {
                if Task.isCancelled { break }
                monthly = await fetchTencentChunk(endpoint: endpoint, sym: candidate, kind: "month",
                    start: "1990-01-01", end: "\(year)-12-31", count: 640)
                if monthly.isEmpty && !fromAsia { continue }
                let firstYear = monthly.first.flatMap { Int($0.dateStr.prefix(4)) } ?? 2010
                daily = await fetchTencentMultiYearDaily(endpoint: endpoint, sym: candidate,
                    startYear: max(1990, min(firstYear, year)), endYear: year)
                if !daily.isEmpty { break }
            }
        }
        if let id = indexID {
            let today = FastDateFmt.ymdShanghai()
            daily = MarketPriceGuard.bars(daily, id: id, prior: existingBars, today: today)
            monthly = MarketPriceGuard.bars(monthly, id: id, prior: [], today: today)
        }
        let seed = FullKlineBundle(daily: [], weekly: [], monthly: monthly)
        let live = Self.combined(daily, with: seed)
        // 下载失败或被取消时不把空结果或离线兜底写进全天缓存。
        if !daily.isEmpty && !Task.isCancelled { storeCaches(key: cacheKey, bundle: live) }
        if existingBars.isEmpty { return live }
        return Self.combined(Self.mergeBars(existingBars, daily), with: live)
    }

    static func windows(startYear: Int, endYear: Int) -> [(String, String)] {
        guard startYear <= endYear else { return [] }
        return stride(from: endYear, through: startYear, by: -2).map {
            ("\(max($0 - 1, startYear))-01-01", "\($0)-12-31")
        }
    }

    private func fetchTencentMultiYearDaily(endpoint: String, sym: String, startYear: Int, endYear: Int) async -> [OHLCVBar] {
        let windows = Self.windows(startYear: startYear, endYear: endYear)
        var combined: [OHLCVBar] = []
        for i in stride(from: 0, to: windows.count, by: 4) {
            if Task.isCancelled { return [] }
            await withTaskGroup(of: [OHLCVBar].self) { group in
                for (start, end) in windows[i..<min(i + 4, windows.count)] {
                    group.addTask {
                        await self.fetchTencentChunk(endpoint: endpoint, sym: sym, kind: "day", start: start, end: end, count: 640)
                    }
                }
                for await chunk in group { combined.append(contentsOf: chunk) }
            }
        }
        return Self.dedupeAndSort(combined)
    }

    private func fetchTencentChunk(endpoint: String, sym: String, kind: String, start: String, end: String, count: Int) async -> [OHLCVBar] {
        let param = "\(sym),\(kind),\(start),\(end),\(count),qfq"
        guard let encoded = param.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
              let url = URL(string: "https://web.ifzq.gtimg.cn/appstock/app/\(endpoint)/get?param=\(encoded)") else { return [] }
        do {
            let (data, _) = try await session.data(from: url)
            guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let dataNode = root["data"] as? [String: Any],
                  let node = (dataNode[sym] as? [String: Any]) ?? (dataNode.first(where: { $0.key.lowercased() == sym.lowercased() })?.value as? [String: Any]),
                  let rows = (node["qfq\(kind)"] as? [[Any]]) ?? (node[kind] as? [[Any]]) else { return [] }
            return rows.compactMap { r -> OHLCVBar? in
                guard r.count >= 5,
                      let dt = r[0] as? String,
                      let o = Double("\(r[1])"),
                      let c = Double("\(r[2])"),
                      let h = Double("\(r[3])"),
                      let l = Double("\(r[4])"),
                      c > 0 else { return nil }
                let v = r.count > 5 ? (Double("\(r[5])") ?? 0) : 0
                return OHLCVBar(dateStr: String(dt.prefix(10)), open: o, high: h, low: l, close: c, volume: v)
            }
        } catch {
            return []
        }
    }

    private func fetchSinaExtendedDaily(symbol: String, datalen: Int) async -> [OHLCVBar] {
        guard let url = URL(string: "https://money.finance.sina.com.cn/quotes_service/api/json_v2.php/CN_MarketData.getKLineData?symbol=\(symbol)&scale=240&ma=no&datalen=\(datalen)") else { return [] }
        var req = URLRequest(url: url)
        req.setValue("https://finance.sina.com.cn/", forHTTPHeaderField: "Referer")
        do {
            let (data, _) = try await session.data(for: req)
            guard let arr = try JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { return [] }
            return arr.compactMap { r -> OHLCVBar? in
                guard let dt = r["day"] as? String,
                      let o = Double("\(r["open"] ?? "")"),
                      let h = Double("\(r["high"] ?? "")"),
                      let l = Double("\(r["low"] ?? "")"),
                      let c = Double("\(r["close"] ?? "")"), c > 0 else { return nil }
                let v = Double("\(r["volume"] ?? "0")") ?? 0
                return OHLCVBar(dateStr: String(dt.prefix(10)), open: o, high: h, low: l, close: c, volume: v)
            }
        } catch {
            return []
        }
    }

    // MARK: - K 线合并与周K/月K精准重采样

    static func mergeBars(_ a: [OHLCVBar], _ b: [OHLCVBar]) -> [OHLCVBar] {
        var map: [String: OHLCVBar] = [:]
        map.reserveCapacity(max(a.count, b.count))
        func valid(_ b: OHLCVBar) -> Bool {
            b.volume.isFinite && b.volume >= 0 && b.low > 0 && b.high.isFinite && b.open >= b.low && b.open <= b.high
                && b.close >= b.low && b.close <= b.high
        }
        for item in a where valid(item) { map[item.dateStr] = item }
        // Keep the first source's units when overlapping daily bars establish lots vs shares.
        var scale = 1.0
        if !map.isEmpty {
            var ratios: [Double] = []
            for item in b.reversed() where item.volume > 0 && valid(item) {
                guard let ref = map[item.dateStr], ref.volume > 0,
                      abs(ref.close / item.close - 1) < 0.001 else { continue }
                ratios.append(ref.volume / item.volume)
                if ratios.count == 20 { break }
            }
            if ratios.count >= 5 {
                for candidate in [0.01, 100.0] {
                    let aligned = ratios.filter { abs($0 / candidate - 1) < 0.001 }.count
                    if aligned * 10 >= ratios.count * 9 { scale = candidate }
                }
            }
        }
        for item in b where valid(item) {
            map[item.dateStr] = scale == 1 ? item : OHLCVBar(dateStr: item.dateStr, open: item.open,
                high: item.high, low: item.low, close: item.close, volume: item.volume * scale)
        }
        return map.values.sorted { $0.dateStr < $1.dateStr }
    }

    static func dedupeAndSort(_ bars: [OHLCVBar]) -> [OHLCVBar] {
        mergeBars([], bars)
    }

    static func resample(bars: [OHLCVBar], toWeekly: Bool) -> [OHLCVBar] {
        guard !bars.isEmpty else { return [] }
        let cal = FastCalendar.utcISO8601

        var out: [OHLCVBar] = []
        out.reserveCapacity(toWeekly ? max(16, bars.count / 5) : max(12, bars.count / 20))
        var curWeekBucket: Int = Int.min
        var curMonthBucket: Substring = ""
        var hasBucket = false
        var bOpen = 0.0, bHigh = -Double.greatestFiniteMagnitude, bLow = Double.greatestFiniteMagnitude, bClose = 0.0, bVol = 0.0, bDate = ""

        for bar in bars {
            let changed: Bool
            if toWeekly {
                let comps = cal.dateComponents([.yearForWeekOfYear, .weekOfYear], from: bar.date)
                let key = (comps.yearForWeekOfYear ?? 0) * 100 + (comps.weekOfYear ?? 0)
                changed = !hasBucket || key != curWeekBucket
                if changed {
                    if hasBucket && bClose > 0 {
                        out.append(OHLCVBar(dateStr: bDate, open: bOpen, high: bHigh, low: bLow, close: bClose, volume: bVol))
                    }
                    curWeekBucket = key
                    hasBucket = true
                }
            } else {
                let key = bar.dateStr.prefix(7)
                changed = !hasBucket || key != curMonthBucket
                if changed {
                    if hasBucket && bClose > 0 {
                        out.append(OHLCVBar(dateStr: bDate, open: bOpen, high: bHigh, low: bLow, close: bClose, volume: bVol))
                    }
                    curMonthBucket = key
                    hasBucket = true
                }
            }
            if changed {
                bOpen = bar.open
                bHigh = bar.high
                bLow = bar.low
                bClose = bar.close
                bVol = bar.volume
                bDate = bar.dateStr
            } else {
                bHigh = max(bHigh, bar.high)
                bLow = min(bLow, bar.low)
                bClose = bar.close
                bVol += bar.volume
                bDate = bar.dateStr
            }
        }
        if hasBucket && bClose > 0 {
            out.append(OHLCVBar(dateStr: bDate, open: bOpen, high: bHigh, low: bLow, close: bClose, volume: bVol))
        }
        return out
    }

    // MARK: - 磁盘缓存（当日有效，二次进入 0ms 秒开）

    private struct DiskPayload: Codable {
        let dayStamp: String
        let daily: [OHLCVBar]
        let weekly: [OHLCVBar]
        let monthly: [OHLCVBar]
    }

    private func todayStamp() -> String {
        FastDateFmt.ymd()
    }

    private func cacheFileURL(key: String) -> URL? {
        let safe = key.replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: ":", with: "_")
        return FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?
            .appendingPathComponent("FullKlineCache", isDirectory: true)
            .appendingPathComponent("\(safe).json")
    }

    private func loadDiskCache(key: String) -> FullKlineBundle? {
        guard let url = cacheFileURL(key: key),
              let data = try? Data(contentsOf: url),
              let decoded = try? JSONDecoder().decode(DiskPayload.self, from: data),
              decoded.dayStamp == todayStamp() else { return nil }
        return FullKlineBundle(daily: decoded.daily, weekly: decoded.weekly, monthly: decoded.monthly)
    }

    private func storeCaches(key: String, bundle: FullKlineBundle) {
        remember(key, bundle)

        guard let url = cacheFileURL(key: key) else { return }
        let payload = DiskPayload(dayStamp: todayStamp(), daily: bundle.daily, weekly: bundle.weekly, monthly: bundle.monthly)
        Task.detached(priority: .utility) {
            try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            if let data = try? JSONEncoder().encode(payload) {
                try? data.write(to: url, options: .atomic)
            }
        }
    }
}
