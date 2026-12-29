import Foundation

// MARK: - 观潮 v12.1 国家队宽基 ETF 份额实时与历史追踪引擎（12 大核心宽基 ETF + 季报十大流通股东辅栏）

enum NationalTeamGroup: String, CaseIterable, Identifiable {
    case huijin = "中央汇金"
    case zhengjin = "证金公司"
    case guoxinChengtong = "国新/诚通"
    case wutongshu = "梧桐树"

    var id: String { rawValue }
}

struct NationalTeamHoldingItem: Identifiable, Hashable {
    var id: String { "\(code)_\(holderName)" }
    let code: String
    let symbol: String
    let name: String
    let group: NationalTeamGroup
    let holderName: String
    let reportDate: String
    let holdSharesYi: Double      // 持股数（亿股）
    let freeRatioPct: Double      // 占流通股比 %
    let changeTag: String         // 新进 / 增持 / 不变 / 减持
    let changeRatioPct: Double
    let estMvYi: Double           // 估算持仓市值（亿元）
}

struct NationalTeamETFCore: Identifiable, Hashable {
    var id: String { code }
    let code: String
    let symbol: String
    let name: String
    let indexLabel: String
    let exchange: String          // "SH" 或 "SZ"
    let frequencyHint: String     // "日频历史" 或 "季报+实时"
}

struct LiveETFShareSnapshot: Hashable {
    let code: String
    let price: Double
    let pct: Double
    let sharesYi: Double          // 最新官方总份额（亿份）
    let aumYi: Double             // 最新总规模（亿元）
    let updatedDate: String       // YYYY-MM-DD
}

struct NationalTeamETFComputedRow: Identifiable {
    var id: String { core.code }
    let core: NationalTeamETFCore
    let series: [TimePoint]
    let latestSharesYi: Double
    let latestDate: String
    let price: Double
    let pct: Double
    let estAumYi: Double
    let chg1d: Double?
    let chg5d: Double?
    let chg20d: Double?
    let chg60d: Double?
    let chg1y: Double?
    let estFlow20dYi: Double?
    let percentile: Double?
    let isLive: Bool
}

struct NationalTeamCategorySummary: Identifiable {
    var id: String { category }
    let category: String
    let etfCount: Int
    let totalSharesYi: Double
    let totalAumYi: Double
    let shareRatioPct: Double
    let chg20dYi: Double?
}

struct NationalTeamAggregateStats {
    let totalSharesSeries: [TimePoint]
    let deltaSeries: [TimePoint]
    let totalSharesYi: Double
    let totalAumYi: Double
    let chg1dYi: Double?
    let chg5dYi: Double?
    let chg20dYi: Double?
    let chg60dYi: Double?
    let chg1yYi: Double?
    let estFlow20dYi: Double?
    let percentile: Double?
    let latestDate: String
    let liveCount: Int
    let etfCount: Int
}

enum NationalTeamEngine {
    /// 中央汇金与国家队重点持仓/护盘的 12 只核心宽基 ETF（覆盖 6 大宽基指数）
    static let coreBroadETFs: [NationalTeamETFCore] = [
        NationalTeamETFCore(code: "510300", symbol: "sh510300", name: "沪深300ETF华泰柏瑞", indexLabel: "沪深300", exchange: "SH", frequencyHint: "日频历史"),
        NationalTeamETFCore(code: "510310", symbol: "sh510310", name: "沪深300ETF易方达", indexLabel: "沪深300", exchange: "SH", frequencyHint: "日频历史"),
        NationalTeamETFCore(code: "510330", symbol: "sh510330", name: "沪深300ETF华夏", indexLabel: "沪深300", exchange: "SH", frequencyHint: "日频历史"),
        NationalTeamETFCore(code: "159919", symbol: "sz159919", name: "沪深300ETF嘉实", indexLabel: "沪深300", exchange: "SZ", frequencyHint: "季报+实时"),
        NationalTeamETFCore(code: "510050", symbol: "sh510050", name: "上证50ETF华夏", indexLabel: "上证50", exchange: "SH", frequencyHint: "日频历史"),
        NationalTeamETFCore(code: "510500", symbol: "sh510500", name: "中证500ETF南方", indexLabel: "中证500", exchange: "SH", frequencyHint: "日频历史"),
        NationalTeamETFCore(code: "159922", symbol: "sz159922", name: "中证500ETF嘉实", indexLabel: "中证500", exchange: "SZ", frequencyHint: "季报+实时"),
        NationalTeamETFCore(code: "512100", symbol: "sh512100", name: "中证1000ETF南方", indexLabel: "中证1000", exchange: "SH", frequencyHint: "日频历史"),
        NationalTeamETFCore(code: "159845", symbol: "sz159845", name: "中证1000ETF华夏", indexLabel: "中证1000", exchange: "SZ", frequencyHint: "季报+实时"),
        NationalTeamETFCore(code: "560010", symbol: "sh560010", name: "中证1000ETF广发", indexLabel: "中证1000", exchange: "SH", frequencyHint: "日频历史"),
        NationalTeamETFCore(code: "588000", symbol: "sh588000", name: "科创50ETF华夏", indexLabel: "科创50", exchange: "SH", frequencyHint: "日频历史"),
        NationalTeamETFCore(code: "159915", symbol: "sz159915", name: "创业板ETF易方达", indexLabel: "创业板", exchange: "SZ", frequencyHint: "季报+实时")
    ]

    static let categories: [String] = ["全部12只", "沪深300", "上证50", "中证500", "中证1000", "科创50", "创业板"]

    private static let entities: [(holder: String, group: NationalTeamGroup, pageSize: Int)] = [
        ("中央汇金资产管理有限责任公司", .huijin, 60),
        ("中央汇金投资有限责任公司", .huijin, 40),
        ("中国证券金融股份有限公司", .zhengjin, 60),
        ("国新投资有限公司", .guoxinChengtong, 40),
        ("中国诚通控股集团有限公司", .guoxinChengtong, 30),
        ("梧桐树投资平台有限责任公司", .wutongshu, 30)
    ]

    private static let session: URLSession = {
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 10
        cfg.timeoutIntervalForResource = 18
        return URLSession(configuration: cfg)
    }()

    private static func cnSymbol(_ code: String) -> String {
        if code.hasPrefix("6") || code.hasPrefix("5") { return "sh\(code)" }
        if code.hasPrefix("4") || code.hasPrefix("8") || code.hasPrefix("92") { return "bj\(code)" }
        return "sz\(code)"
    }

    private static func num(_ v: Any?) -> Double {
        if let d = v as? Double { return d }
        if let n = v as? NSNumber { return n.doubleValue }
        if let s = v as? String { return Double(s) ?? 0 }
        return 0
    }

    private static func latestTradingDateStr() -> String {
        var cal = Calendar(identifier: .gregorian)
        if let tz = TimeZone(identifier: "Asia/Shanghai") {
            cal.timeZone = tz
        }
        var d = Date()
        let wd = cal.component(.weekday, from: d) // 1=Sun, 7=Sat
        let hr = cal.component(.hour, from: d)
        if wd == 7 {
            d = cal.date(byAdding: .day, value: -1, to: d) ?? d
        } else if wd == 1 {
            d = cal.date(byAdding: .day, value: -2, to: d) ?? d
        } else if hr < 9 {
            d = cal.date(byAdding: .day, value: wd == 2 ? -3 : -1, to: d) ?? d
        }
        let fmt = DateFormatter()
        fmt.calendar = cal
        fmt.timeZone = cal.timeZone
        fmt.dateFormat = "yyyy-MM-dd"
        return fmt.string(from: d)
    }

    // MARK: - 1. 单次批量 + 三通道容错拉取 12 只国家队核心 ETF 实时官方份额

    static func fetchLiveETFShares() async -> [String: LiveETFShareSnapshot] {
        let tradeDate = latestTradingDateStr()
        let secids = coreBroadETFs.map { "\($0.exchange == "SH" ? "1" : "0").\($0.code)" }.joined(separator: ",")
        var result: [String: LiveETFShareSnapshot] = [:]

        // 通道 1 & 2：东方财富批量 ulist.np（单次请求拿齐 12 只，避开并发单查被连接重置）
        for host in ["push2.eastmoney.com", "push2delay.eastmoney.com"] {
            if result.count >= coreBroadETFs.count { break }
            let batch = await fetchEastmoneyBatchShares(host: host, secids: secids, tradeDate: tradeDate)
            for (code, snap) in batch where result[code] == nil {
                result[code] = snap
            }
        }

        // 通道 3：腾讯行情 qt.gtimg.cn 兜底（国内移动网络高可用，按总市值÷现价补齐缺失标的）
        if result.count < coreBroadETFs.count {
            let missing = coreBroadETFs.filter { result[$0.code] == nil }
            let fallback = await fetchTencentFallbackShares(etfs: missing, tradeDate: tradeDate)
            for (code, snap) in fallback where result[code] == nil {
                result[code] = snap
            }
        }
        return result
    }

    private static func fetchEastmoneyBatchShares(host: String, secids: String, tradeDate: String) async -> [String: LiveETFShareSnapshot] {
        let urlStr = "https://\(host)/api/qt/ulist.np/get?fltt=2&secids=\(secids)&fields=f2,f3,f12,f14,f20,f38,f39"
        guard let url = URL(string: urlStr) else { return [:] }
        var req = URLRequest(url: url)
        req.setValue("Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/132.0.0.0 Safari/537.36", forHTTPHeaderField: "User-Agent")
        req.setValue("https://quote.eastmoney.com/", forHTTPHeaderField: "Referer")
        req.setValue("*/*", forHTTPHeaderField: "Accept")
        guard let (data, _) = try? await session.data(for: req),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let d = root["data"] as? [String: Any],
              let diff = d["diff"] as? [[String: Any]] else { return [:] }

        var out: [String: LiveETFShareSnapshot] = [:]
        for row in diff {
            guard let code = row["f12"] as? String, !code.isEmpty else { continue }
            let sharesRaw = num(row["f38"]) > 0 ? num(row["f38"]) : num(row["f39"])
            guard sharesRaw > 0 else { continue }
            let sharesYi = (sharesRaw / 1e8 * 100.0).rounded() / 100.0
            let price = num(row["f2"])
            let pct = num(row["f3"])
            let aumRaw = num(row["f20"])
            let aumYi = aumRaw > 0 ? (aumRaw / 1e8) : (sharesYi * price)
            out[code] = LiveETFShareSnapshot(
                code: code,
                price: price,
                pct: pct,
                sharesYi: sharesYi,
                aumYi: aumYi,
                updatedDate: tradeDate
            )
        }
        return out
    }

    private static func fetchTencentFallbackShares(etfs: [NationalTeamETFCore], tradeDate: String) async -> [String: LiveETFShareSnapshot] {
        guard !etfs.isEmpty else { return [:] }
        let syms = etfs.map(\.symbol).joined(separator: ",")
        guard let url = URL(string: "https://qt.gtimg.cn/q=\(syms)") else { return [:] }
        var req = URLRequest(url: url)
        req.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 Mobile/15E148", forHTTPHeaderField: "User-Agent")
        req.setValue("https://gu.qq.com/", forHTTPHeaderField: "Referer")
        guard let (data, _) = try? await session.data(for: req) else { return [:] }
        let cfEnc = CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue))
        let text = String(data: data, encoding: String.Encoding(rawValue: cfEnc))
            ?? String(data: data, encoding: .utf8)
            ?? String(decoding: data, as: UTF8.self)

        var out: [String: LiveETFShareSnapshot] = [:]
        for line in text.split(separator: ";") {
            guard let qStart = line.firstIndex(of: "\""), let qEnd = line.lastIndex(of: "\""), qStart < qEnd else { continue }
            let body = line[line.index(after: qStart)..<qEnd]
            let parts = body.split(separator: "~", omittingEmptySubsequences: false).map(String.init)
            guard parts.count > 45 else { continue }
            let code = parts[2]
            let price = Double(parts[3]) ?? 0
            let pct = Double(parts[32]) ?? 0
            let aumYi = (Double(parts[45]) ?? 0) > 0 ? (Double(parts[45]) ?? 0) : (Double(parts[44]) ?? 0)
            guard !code.isEmpty, price > 0, aumYi > 0 else { continue }
            let sharesYi = (aumYi / price * 100.0).rounded() / 100.0
            out[code] = LiveETFShareSnapshot(
                code: code,
                price: price,
                pct: pct,
                sharesYi: sharesYi,
                aumYi: aumYi,
                updatedDate: tradeDate
            )
        }
        return out
    }

    // MARK: - 2. 纯内存历史对齐、单只指标与聚合总份额计算

    static func mergedSeries(
        for code: String,
        baseFunds: [EtfFund],
        live: LiveETFShareSnapshot?
    ) -> [TimePoint] {
        var byDate: [String: Double] = [:]
        if let fund = baseFunds.first(where: { $0.code == code }) {
            for pt in fund.series where pt.value > 0 {
                byDate[pt.dateStr] = pt.value
            }
        }
        if let lv = live, lv.sharesYi > 0 {
            byDate[lv.updatedDate] = lv.sharesYi
        }
        let sortedKeys = byDate.keys.sorted()
        var out: [TimePoint] = []
        out.reserveCapacity(sortedKeys.count)
        for k in sortedKeys {
            if let v = byDate[k] {
                out.append(TimePoint(dateStr: k, value: v))
            }
        }
        return out
    }

    /// 按自然日回溯计算区间份额变动（自动兼容日频沪市与季报+实时深市）
    static func changeOverDays(series: [TimePoint], calendarDays: Int, maxToleranceDays: Int? = nil) -> Double? {
        guard series.count >= 2, let latest = series.last else { return nil }
        if calendarDays <= 1 {
            let prev = series[series.count - 2]
            let gap = latest.date.timeIntervalSince(prev.date) / 86400.0
            if gap > 14 { return nil } // 季报点跨度过大时不误标为“近1日”
            return latest.value - prev.value
        }
        let targetDate = latest.date.addingTimeInterval(-Double(calendarDays) * 86400.0)
        let tolerance = Double(maxToleranceDays ?? max(calendarDays / 2, 12)) * 86400.0
        var best: TimePoint?
        var bestDiff = Double.greatestFiniteMagnitude
        for idx in 0..<(series.count - 1) {
            let pt = series[idx]
            let diff = abs(pt.date.timeIntervalSince(targetDate))
            if diff < bestDiff {
                bestDiff = diff
                best = pt
            }
        }
        guard let matched = best, bestDiff <= tolerance else { return nil }
        return latest.value - matched.value
    }

    static func buildDeltaSeries(from series: [TimePoint]) -> [TimePoint] {
        guard series.count >= 2 else { return [] }
        var out: [TimePoint] = []
        out.reserveCapacity(series.count - 1)
        for i in 1..<series.count {
            let delta = ((series[i].value - series[i - 1].value) * 100.0).rounded() / 100.0
            out.append(TimePoint(dateStr: series[i].dateStr, value: delta))
        }
        return out
    }

    static func computeRows(
        baseFunds: [EtfFund],
        liveShares: [String: LiveETFShareSnapshot],
        liveQuotes: [String: LiveQuotePatch],
        dbSnapshots: [String: CNFundItem]
    ) -> [NationalTeamETFComputedRow] {
        var rows: [NationalTeamETFComputedRow] = []
        rows.reserveCapacity(coreBroadETFs.count)
        for etf in coreBroadETFs {
            let lv = liveShares[etf.code]
            let q = liveQuotes[etf.symbol]
            let db = dbSnapshots[etf.code]
            let series = mergedSeries(for: etf.code, baseFunds: baseFunds, live: lv)
            let latestShares = lv?.sharesYi ?? series.last?.value ?? 0
            let latestDate = lv?.updatedDate ?? series.last?.dateStr ?? "—"
            let price = (lv?.price ?? 0) > 0 ? (lv?.price ?? 0) : (q?.price ?? db?.price ?? 0)
            let pct = (lv?.price ?? 0) > 0 ? (lv?.pct ?? 0) : (q?.pct ?? db?.pct ?? 0)
            let estAum = (lv?.aumYi ?? 0) > 0 ? (lv?.aumYi ?? 0) : (latestShares * price)

            let c1 = changeOverDays(series: series, calendarDays: 1)
            let c5 = changeOverDays(series: series, calendarDays: 7, maxToleranceDays: 10)
            let c20 = changeOverDays(series: series, calendarDays: 28, maxToleranceDays: 18)
            let c60 = changeOverDays(series: series, calendarDays: 88, maxToleranceDays: 35)
            let c1y = changeOverDays(series: series, calendarDays: 365, maxToleranceDays: 60)
            let flow20 = (c20 != nil && price > 0) ? ((c20 ?? 0) * price) : nil

            rows.append(NationalTeamETFComputedRow(
                core: etf,
                series: series,
                latestSharesYi: latestShares,
                latestDate: latestDate,
                price: price,
                pct: pct,
                estAumYi: estAum,
                chg1d: c1,
                chg5d: c5,
                chg20d: c20,
                chg60d: c60,
                chg1y: c1y,
                estFlow20dYi: flow20,
                percentile: series.latestPercentile(),
                isLive: lv != nil
            ))
        }
        return rows
    }

    static func computeAggregate(
        rows: [NationalTeamETFComputedRow],
        categoryFilter: String
    ) -> NationalTeamAggregateStats {
        let selected = rows.filter { categoryFilter == "全部12只" || $0.core.indexLabel == categoryFilter }

        // 收集所有有效日期并集，每只 ETF 在其首个有效日期之后前向填充对齐，避免跨频断崖
        var allDateSet = Set<String>()
        var maps: [[String: Double]] = []
        var firstDates: [String] = []
        for r in selected {
            guard !r.series.isEmpty else { continue }
            var m: [String: Double] = [:]
            for pt in r.series {
                allDateSet.insert(pt.dateStr)
                m[pt.dateStr] = pt.value
            }
            maps.append(m)
            firstDates.append(r.series.first?.dateStr ?? "")
        }

        let sortedDates = allDateSet.sorted()
        var lastVals = Array(repeating: 0.0, count: maps.count)
        var totalSeries: [TimePoint] = []
        totalSeries.reserveCapacity(sortedDates.count)

        for dt in sortedDates {
            var sum = 0.0
            var active = 0
            for idx in 0..<maps.count {
                if let exact = maps[idx][dt] {
                    lastVals[idx] = exact
                }
                if dt >= firstDates[idx] && lastVals[idx] > 0 {
                    sum += lastVals[idx]
                    active += 1
                }
            }
            if active > 0 {
                totalSeries.append(TimePoint(dateStr: dt, value: (sum * 100.0).rounded() / 100.0))
            }
        }

        let deltaSeries = buildDeltaSeries(from: totalSeries)
        let totalShares = selected.map(\.latestSharesYi).reduce(0, +)
        let totalAum = selected.map(\.estAumYi).reduce(0, +)
        let chg1d = changeOverDays(series: totalSeries, calendarDays: 1)
        let chg5d = changeOverDays(series: totalSeries, calendarDays: 7, maxToleranceDays: 10)
        let chg20d = changeOverDays(series: totalSeries, calendarDays: 28, maxToleranceDays: 18)
        let chg60d = changeOverDays(series: totalSeries, calendarDays: 88, maxToleranceDays: 35)
        let chg1y = changeOverDays(series: totalSeries, calendarDays: 365, maxToleranceDays: 60)

        let flow20Parts = selected.compactMap(\.estFlow20dYi)
        let estFlow20d: Double? = flow20Parts.isEmpty ? nil : flow20Parts.reduce(0, +)
        let latestDate = selected.map(\.latestDate).filter { $0 != "—" }.max() ?? (totalSeries.last?.dateStr ?? "—")
        let liveCnt = selected.filter(\.isLive).count

        return NationalTeamAggregateStats(
            totalSharesSeries: totalSeries,
            deltaSeries: deltaSeries,
            totalSharesYi: totalShares,
            totalAumYi: totalAum,
            chg1dYi: chg1d,
            chg5dYi: chg5d,
            chg20dYi: chg20d,
            chg60dYi: chg60d,
            chg1yYi: chg1y,
            estFlow20dYi: estFlow20d,
            percentile: totalSeries.latestPercentile(),
            latestDate: latestDate,
            liveCount: liveCnt,
            etfCount: selected.count
        )
    }

    static func computeCategorySummaries(rows: [NationalTeamETFComputedRow]) -> [NationalTeamCategorySummary] {
        let grandTotal = max(rows.map(\.latestSharesYi).reduce(0, +), 0.01)
        let cats = ["沪深300", "中证1000", "科创50", "上证50", "创业板", "中证500"]
        var out: [NationalTeamCategorySummary] = []
        for cat in cats {
            let group = rows.filter { $0.core.indexLabel == cat }
            guard !group.isEmpty else { continue }
            let sumShares = group.map(\.latestSharesYi).reduce(0, +)
            let sumAum = group.map(\.estAumYi).reduce(0, +)
            let agg = computeAggregate(rows: rows, categoryFilter: cat)
            out.append(NationalTeamCategorySummary(
                category: cat,
                etfCount: group.count,
                totalSharesYi: sumShares,
                totalAumYi: sumAum,
                shareRatioPct: sumShares / grandTotal * 100.0,
                chg20dYi: agg.chg20dYi
            ))
        }
        return out.sorted { $0.totalSharesYi > $1.totalSharesYi }
    }

    // MARK: - 3. 季报十大流通股东披露持仓（辅助参考 Tab）

    static func fetchLiveNationalTeamHoldings() async -> [NationalTeamHoldingItem] {
        let fetched: [[NationalTeamHoldingItem]] = await withTaskGroup(of: [NationalTeamHoldingItem].self) { group in
            for ent in entities {
                group.addTask {
                    await fetchEntity(holder: ent.holder, group: ent.group, pageSize: ent.pageSize)
                }
            }
            var out: [[NationalTeamHoldingItem]] = []
            for await arr in group {
                if !arr.isEmpty { out.append(arr) }
            }
            return out
        }

        var combined: [NationalTeamHoldingItem] = []
        var seen = Set<String>()
        for arr in fetched {
            for item in arr {
                if seen.insert(item.id).inserted {
                    combined.append(item)
                }
            }
        }
        return combined.sorted { $0.estMvYi > $1.estMvYi }
    }

    private static func fetchEntity(holder: String, group: NationalTeamGroup, pageSize: Int) async -> [NationalTeamHoldingItem] {
        var comps = URLComponents(string: "https://datacenter-web.eastmoney.com/api/data/v1/get")
        comps?.queryItems = [
            URLQueryItem(name: "reportName", value: "RPT_F10_EH_FREEHOLDERS"),
            URLQueryItem(name: "columns", value: "SECURITY_CODE,SECURITY_NAME_ABBR,END_DATE,HOLDER_NAME,HOLD_NUM,FREE_HOLDNUM_RATIO,HOLD_NUM_CHANGE,CHANGE_RATIO"),
            URLQueryItem(name: "filter", value: "(HOLDER_NAME=\"\(holder)\")"),
            URLQueryItem(name: "pageNumber", value: "1"),
            URLQueryItem(name: "pageSize", value: "\(pageSize)"),
            URLQueryItem(name: "sortColumns", value: "END_DATE,FREE_HOLDNUM_RATIO"),
            URLQueryItem(name: "sortTypes", value: "-1,-1")
        ]
        guard let url = comps?.url else { return [] }
        var req = URLRequest(url: url)
        req.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X)", forHTTPHeaderField: "User-Agent")
        req.setValue("https://data.eastmoney.com/", forHTTPHeaderField: "Referer")
        guard let (data, _) = try? await session.data(for: req),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let rows = (root["result"] as? [String: Any])?["data"] as? [[String: Any]] else { return [] }

        guard let latest = rows.compactMap({ $0["END_DATE"] as? String }).max() else { return [] }
        var latestByCode: [String: NationalTeamHoldingItem] = [:]
        for r in rows where (r["END_DATE"] as? String) == latest {
            guard let code = r["SECURITY_CODE"] as? String,
                  let name = r["SECURITY_NAME_ABBR"] as? String else { continue }
            let dt = String(((r["END_DATE"] as? String) ?? "").prefix(10))
            if let existing = latestByCode[code], existing.reportDate > dt { continue }

            let sharesYi = num(r["HOLD_NUM"]) / 1e8
            let freeRatio = num(r["FREE_HOLDNUM_RATIO"])
            let chgRaw = (r["HOLD_NUM_CHANGE"] as? String) ?? "不变"
            let chgRatio = num(r["CHANGE_RATIO"])
            let chgTag: String = {
                if chgRaw.contains("新进") { return "新进" }
                if chgRaw.contains("不变") { return "不变" }
                if let d = Double(chgRaw) { return d > 0 ? "增持" : (d < 0 ? "减持" : "不变") }
                if chgRatio > 0.01 { return "增持" }
                if chgRatio < -0.01 { return "减持" }
                return "不变"
            }()

            let sym = cnSymbol(code)
            let px = UniverseDB.shared.fetchCNStockPriceSnapshot(symbolOrCode: code)?.price ?? 0
            let estMv = sharesYi * px

            latestByCode[code] = NationalTeamHoldingItem(
                code: code, symbol: sym, name: name, group: group,
                holderName: holder, reportDate: dt,
                holdSharesYi: sharesYi, freeRatioPct: freeRatio,
                changeTag: chgTag, changeRatioPct: chgRatio, estMvYi: estMv
            )
        }
        return Array(latestByCode.values)
    }
}
