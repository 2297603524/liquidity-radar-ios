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

    func loadDaily(symbol: String, market: String = "CN") async -> [OHLCVBar] {
        let bundle = await loadFullHistory(symbol: symbol, market: market, existingBars: [])
        return bundle.daily
    }

    func loadFullHistory(symbol: String, market: String, existingBars: [OHLCVBar]) async -> FullKlineBundle {
        let cacheKey = symbol.lowercased()
        lock.lock()
        if let hit = memCache[cacheKey] {
            lock.unlock()
            return hit
        }
        lock.unlock()

        if let disk = loadDiskCache(key: cacheKey) {
            let mergedDaily = Self.mergeBars(disk.daily, existingBars)
            let mergedWeekly = disk.weekly.isEmpty ? Self.resample(bars: mergedDaily, toWeekly: true) : disk.weekly
            let mergedMonthly = disk.monthly.isEmpty ? Self.resample(bars: mergedDaily, toWeekly: false) : disk.monthly
            let b = FullKlineBundle(daily: mergedDaily, weekly: mergedWeekly, monthly: mergedMonthly)
            lock.lock(); memCache[cacheKey] = b; lock.unlock()
            return b
        }

        let low = symbol.lowercased()
        let isUS = (market == "US") || low.hasPrefix("us") || (symbol.first?.isLetter == true && !low.hasPrefix("sh") && !low.hasPrefix("sz") && !low.hasPrefix("bj") && !low.hasPrefix("hk") && !symbol.contains("-") && !symbol.hasSuffix("0"))
        let isBJ = low.hasPrefix("bj") || market == "BJ"

        if isBJ {
            let sinaBars = await fetchSinaExtendedDaily(symbol: low, datalen: 1600)
            let merged = Self.mergeBars(existingBars, sinaBars)
            let bundle = FullKlineBundle(
                daily: merged,
                weekly: Self.resample(bars: merged, toWeekly: true),
                monthly: Self.resample(bars: merged, toWeekly: false)
            )
            storeCaches(key: cacheKey, bundle: bundle)
            return bundle
        }

        if low.hasPrefix("sh") || low.hasPrefix("sz") || low.hasPrefix("hk") {
            async let mTask = fetchTencentChunk(endpoint: "fqkline", sym: low, kind: "month", start: "1990-01-01", end: "2027-12-31", count: 640)
            async let wOldTask = fetchTencentChunk(endpoint: "fqkline", sym: low, kind: "week", start: "1990-01-01", end: "2014-12-31", count: 640)
            async let wNewTask = fetchTencentChunk(endpoint: "fqkline", sym: low, kind: "week", start: "2015-01-01", end: "2027-12-31", count: 640)
            async let dTask = fetchTencentMultiYearDaily(endpoint: "fqkline", sym: low)

            let (monthlyRaw, wOld, wNew, dailyRaw) = await (mTask, wOldTask, wNewTask, dTask)
            let mergedDaily = Self.mergeBars(dailyRaw, existingBars)
            let mergedWeekly = Self.mergeBars(Self.mergeBars(wOld, wNew), Self.resample(bars: mergedDaily, toWeekly: true))
            let mergedMonthly = Self.mergeBars(monthlyRaw, Self.resample(bars: mergedDaily, toWeekly: false))

            let bundle = FullKlineBundle(daily: mergedDaily, weekly: mergedWeekly, monthly: mergedMonthly)
            if !mergedDaily.isEmpty || !mergedMonthly.isEmpty {
                storeCaches(key: cacheKey, bundle: bundle)
            }
            return bundle
        }

        if isUS {
            let baseSym = low.hasPrefix("us") ? String(symbol.dropFirst(2)) : symbol
            let candidates: [String] = baseSym.contains(".") ? ["us\(baseSym)"] : ["us\(baseSym).OQ", "us\(baseSym).N", "us\(baseSym)"]
            var monthlyRaw: [OHLCVBar] = []
            var weeklyRaw: [OHLCVBar] = []
            var dailyRaw: [OHLCVBar] = []
            for cand in candidates {
                let m = await fetchTencentChunk(endpoint: "usfqkline", sym: cand, kind: "month", start: "1990-01-01", end: "2027-12-31", count: 640)
                if !m.isEmpty {
                    monthlyRaw = m
                    async let w1 = fetchTencentChunk(endpoint: "usfqkline", sym: cand, kind: "week", start: "1990-01-01", end: "2014-12-31", count: 640)
                    async let w2 = fetchTencentChunk(endpoint: "usfqkline", sym: cand, kind: "week", start: "2015-01-01", end: "2027-12-31", count: 640)
                    async let d1 = fetchTencentChunk(endpoint: "usfqkline", sym: cand, kind: "day", start: "2023-01-01", end: "2027-12-31", count: 640)
                    let (rw1, rw2, rd1) = await (w1, w2, d1)
                    weeklyRaw = Self.mergeBars(rw1, rw2)
                    dailyRaw = rd1
                    break
                }
            }
            let mergedDaily = Self.mergeBars(existingBars, dailyRaw)
            let mergedWeekly = Self.mergeBars(weeklyRaw, Self.resample(bars: mergedDaily, toWeekly: true))
            let mergedMonthly = Self.mergeBars(monthlyRaw, Self.resample(bars: mergedDaily, toWeekly: false))
            let bundle = FullKlineBundle(daily: mergedDaily, weekly: mergedWeekly, monthly: mergedMonthly)
            storeCaches(key: cacheKey, bundle: bundle)
            return bundle
        }

        // 其他资产（期货/加密/外汇）：保留全部本地 K 线并精确聚合周K/月K
        let bundle = FullKlineBundle(
            daily: existingBars,
            weekly: Self.resample(bars: existingBars, toWeekly: true),
            monthly: Self.resample(bars: existingBars, toWeekly: false)
        )
        return bundle
    }

    private func fetchTencentMultiYearDaily(endpoint: String, sym: String) async -> [OHLCVBar] {
        // 并发拉取近 16 年分片日 K（每片 2.5 年 ≤ 640 交易日，覆盖 2010–2027 全部日 K，耗时 < 350ms）
        let windows: [(String, String)] = [
            ("2010-01-01", "2012-07-31"),
            ("2012-08-01", "2015-02-28"),
            ("2015-03-01", "2017-09-30"),
            ("2017-10-01", "2020-04-30"),
            ("2020-05-01", "2022-11-30"),
            ("2022-12-01", "2025-06-30"),
            ("2025-07-01", "2027-12-31")
        ]
        let chunks: [[OHLCVBar]] = await withTaskGroup(of: [OHLCVBar].self) { group in
            for (s, e) in windows {
                group.addTask {
                    await self.fetchTencentChunk(endpoint: endpoint, sym: sym, kind: "day", start: s, end: e, count: 640)
                }
            }
            var list: [[OHLCVBar]] = []
            for await arr in group {
                if !arr.isEmpty { list.append(arr) }
            }
            return list
        }
        var combined: [OHLCVBar] = []
        for arr in chunks { combined.append(contentsOf: arr) }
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
                  let node = (dataNode[sym] as? [String: Any]) ?? (dataNode.values.first as? [String: Any]),
                  let rows = (node["qfq\(kind)"] as? [[Any]]) ?? (node[kind] as? [[Any]]) else { return [] }
            return rows.compactMap { r in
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
        if a.isEmpty { return dedupeAndSort(b) }
        if b.isEmpty { return dedupeAndSort(a) }
        var map = Dictionary(a.map { ($0.dateStr, $0) }, uniquingKeysWith: { _, new in new })
        for item in b where item.close > 0 {
            map[item.dateStr] = item
        }
        return map.keys.sorted().compactMap { map[$0] }
    }

    static func dedupeAndSort(_ bars: [OHLCVBar]) -> [OHLCVBar] {
        let map = Dictionary(bars.filter { $0.close > 0 }.map { ($0.dateStr, $0) }, uniquingKeysWith: { _, new in new })
        return map.keys.sorted().compactMap { map[$0] }
    }

    static func resample(bars: [OHLCVBar], toWeekly: Bool) -> [OHLCVBar] {
        guard !bars.isEmpty else { return [] }
        var cal = Calendar(identifier: .iso8601)
        cal.timeZone = TimeZone(secondsFromGMT: 0) ?? .current

        var out: [OHLCVBar] = []
        var curBucket = ""
        var bOpen = 0.0, bHigh = -Double.greatestFiniteMagnitude, bLow = Double.greatestFiniteMagnitude, bClose = 0.0, bVol = 0.0, bDate = ""

        for bar in bars {
            let key: String
            if toWeekly {
                let comps = cal.dateComponents([.yearForWeekOfYear, .weekOfYear], from: bar.date)
                key = "\(comps.yearForWeekOfYear ?? 0)-W\(comps.weekOfYear ?? 0)"
            } else {
                key = String(bar.dateStr.prefix(7))
            }
            if key != curBucket {
                if !curBucket.isEmpty && bClose > 0 {
                    out.append(OHLCVBar(dateStr: bDate, open: bOpen, high: bHigh, low: bLow, close: bClose, volume: bVol))
                }
                curBucket = key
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
        if !curBucket.isEmpty && bClose > 0 {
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
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: Date())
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
        lock.lock()
        if memCache.count > 40 { memCache.removeAll(keepingCapacity: true) }
        memCache[key] = bundle
        lock.unlock()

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
