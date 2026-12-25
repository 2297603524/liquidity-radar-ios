import Foundation
import SwiftUI

@MainActor
final class MarketStore: ObservableObject {
    @Published var data: BaselinePayload?
    @Published var isSyncing: Bool = false
    @Published var lastSyncText: String = "内置基线"
    @Published var channels: [ChannelStatus] = []

    private var lastRefreshDate: Date = .distantPast
    private let session: URLSession = {
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 12
        cfg.timeoutIntervalForResource = 18
        cfg.httpAdditionalHeaders = [
            "User-Agent": "Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Mobile/15E148"
        ]
        return URLSession(configuration: cfg)
    }()

    init() {
        loadInitial()
    }

    private var cacheURL: URL? {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent("LiquidityRadar", isDirectory: true)
            .appendingPathComponent("live_baseline.json")
    }

    private func loadInitial() {
        let bundleURL = Bundle.main.url(forResource: "baseline", withExtension: "json")
        let bundled = bundleURL.flatMap { try? Data(contentsOf: $0) }
            .flatMap { try? JSONDecoder().decode(BaselinePayload.self, from: $0) }
        let cached = cacheURL.flatMap { try? Data(contentsOf: $0) }
            .flatMap { try? JSONDecoder().decode(BaselinePayload.self, from: $0) }

        if let c = cached, let b = bundled {
            data = (c.generatedAt >= b.generatedAt) ? c : b
        } else {
            data = cached ?? bundled
        }
        if let g = data?.generatedAt {
            lastSyncText = "基线 " + String(g.suffix(11))
        }
    }

    private func persistCache() {
        guard let payload = data, let url = cacheURL else { return }
        let dir = url.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        if let encoded = try? JSONEncoder().encode(payload) {
            try? encoded.write(to: url, options: .atomic)
        }
    }

    func refreshAllIfNeeded() async {
        if Date().timeIntervalSince(lastRefreshDate) < 90 { return }
        await refreshAll()
    }

    /// 并行直连国内/全球公开数据源刷新最新数据（零 WebView、零中间服务器唤醒延迟）
    func refreshAll() async {
        guard !isSyncing else { return }
        isSyncing = true
        defer { isSyncing = false }

        var statuses: [ChannelStatus] = []
        await withTaskGroup(of: (String, ChannelStatus, ((inout BaselinePayload) -> Void)?).self) { group in
            group.addTask { await self.fetchMargin() }
            group.addTask { await self.fetchEva() }
            group.addTask { await self.fetchGlobalIdx() }
            group.addTask { await self.fetchCommodity(id: "gold", name: "COMEX 黄金", secid: "101.GC00Y") }
            group.addTask { await self.fetchCommodity(id: "copper", name: "COMEX 铜价", secid: "101.HG00Y") }
            group.addTask { await self.fetchVix() }
            group.addTask { await self.fetchBtc() }
            group.addTask { await self.fetchRealYield() }

            for await (_, st, mutator) in group {
                statuses.append(st)
                if let mutator = mutator, var copy = self.data {
                    mutator(&copy)
                    self.data = copy
                }
            }
        }

        statuses.sort { $0.id < $1.id }
        channels = statuses
        let okCount = statuses.filter(\.ok).count
        let df = DateFormatter()
        df.dateFormat = "HH:mm"
        let nowStr = df.string(from: Date())
        if okCount > 0 {
            if var copy = data {
                let f2 = DateFormatter()
                f2.dateFormat = "yyyy-MM-dd HH:mm"
                copy.generatedAt = f2.string(from: Date())
                data = copy
            }
            lastSyncText = "已实时同步 \(nowStr)"
            lastRefreshDate = Date()
            persistCache()
        } else {
            lastSyncText = "离线基线"
        }
    }

    // MARK: - Live Direct Fetchers (nonisolated)

    private nonisolated func merge(_ old: [TimePoint], _ fresh: [TimePoint], maxKeep: Int = 2500) -> [TimePoint] {
        var map: [String: Double] = [:]
        map.reserveCapacity(old.count + fresh.count)
        for p in old { map[p.dateStr] = p.value }
        for p in fresh { map[p.dateStr] = p.value }
        let sorted = map.keys.sorted().map { TimePoint(dateStr: $0, value: map[$0]!) }
        return sorted.count > maxKeep ? Array(sorted.suffix(maxKeep)) : sorted
    }

    private nonisolated func fetchMargin() async -> (String, ChannelStatus, ((inout BaselinePayload) -> Void)?) {
        let t0 = Date()
        let urlStr = "https://datacenter-web.eastmoney.com/api/data/v1/get?reportName=RPTA_WEB_RZRQ_LSHJ&columns=DIM_DATE,RZYE,RZMRE,RZJME,RZYEZB&pageSize=60&sortColumns=DIM_DATE&sortTypes=-1"
        do {
            guard let url = URL(string: urlStr) else { throw URLError(.badURL) }
            let (bytes, _) = try await session.data(from: url)
            guard let root = try JSONSerialization.jsonObject(with: bytes) as? [String: Any],
                  let res = root["result"] as? [String: Any],
                  let rows = res["data"] as? [[String: Any]], !rows.isEmpty else {
                throw URLError(.cannotParseResponse)
            }
            var fin: [TimePoint] = []
            var net: [TimePoint] = []
            var rat: [TimePoint] = []
            for r in rows {
                guard let ds = (r["DIM_DATE"] as? String)?.prefix(10) else { continue }
                let d = String(ds)
                if let v = r["RZYE"] as? Double { fin.append(TimePoint(dateStr: d, value: ((v / 1e8) * 100).rounded() / 100)) }
                if let v = r["RZJME"] as? Double { net.append(TimePoint(dateStr: d, value: ((v / 1e8) * 100).rounded() / 100)) }
                if let v = r["RZYEZB"] as? Double { rat.append(TimePoint(dateStr: d, value: (v * 100).rounded() / 100)) }
            }
            let latestD = fin.map(\.dateStr).max() ?? ""
            let ms = Int(Date().timeIntervalSince(t0) * 1000)
            let st = ChannelStatus(id: "01_margin", name: "A 股两融余额", ok: true, updated: latestD, latencyMs: ms, note: "东方财富直连")
            return ("margin", st, { [self] p in
                p.margin.financing = self.merge(p.margin.financing, fin, maxKeep: 1500)
                p.margin.net = self.merge(p.margin.net, net, maxKeep: 1500)
                p.margin.ratio = self.merge(p.margin.ratio, rat, maxKeep: 1500)
                if !latestD.isEmpty { p.margin.updated = latestD }
            })
        } catch {
            let ms = Int(Date().timeIntervalSince(t0) * 1000)
            return ("margin", ChannelStatus(id: "01_margin", name: "A 股两融余额", ok: false, updated: "基线", latencyMs: ms, note: error.localizedDescription), nil)
        }
    }

    private nonisolated func fetchEva() async -> (String, ChannelStatus, ((inout BaselinePayload) -> Void)?) {
        let t0 = Date()
        do {
            guard let url = URL(string: "https://danjuanfunds.com/djapi/index_eva/dj") else { throw URLError(.badURL) }
            let (bytes, _) = try await session.data(from: url)
            guard let root = try JSONSerialization.jsonObject(with: bytes) as? [String: Any],
                  let dataObj = root["data"] as? [String: Any],
                  let rawItems = dataObj["items"] as? [[String: Any]], !rawItems.isEmpty else {
                throw URLError(.cannotParseResponse)
            }
            var items: [EvaItem] = []
            var maxDate = ""
            for it in rawItems {
                guard let code = it["index_code"] as? String,
                      let name = it["name"] as? String else { continue }
                let pe = (it["pe"] as? Double) ?? 0
                let pb = (it["pb"] as? Double) ?? 0
                let pePct = ((it["pe_percentile"] as? Double) ?? 0) * 100
                let pbPct = ((it["pb_percentile"] as? Double) ?? 0) * 100
                let roe = ((it["roe"] as? Double) ?? 0) * 100
                let div = ((it["yeild"] as? Double) ?? 0) * 100
                let zone = (it["eva_type"] as? String) ?? (pePct < 30 ? "low" : (pePct > 70 ? "high" : "mid"))
                if let dt = it["ts"] as? Double {
                    let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"
                    let d = f.string(from: Date(timeIntervalSince1970: dt / 1000.0))
                    if d > maxDate { maxDate = d }
                }
                items.append(EvaItem(code: code, name: name, pe: pe, pePct: pePct, pb: pb, pbPct: pbPct, roe: roe, div: div, zone: zone))
            }
            let ms = Int(Date().timeIntervalSince(t0) * 1000)
            let st = ChannelStatus(id: "02_eva", name: "62 指数实时估值", ok: !items.isEmpty, updated: maxDate.isEmpty ? "今日" : maxDate, latencyMs: ms, note: "蛋卷基金直连")
            return ("eva", st, { p in
                if !items.isEmpty { p.eva.items = items }
                if !maxDate.isEmpty { p.eva.date = maxDate }
            })
        } catch {
            let ms = Int(Date().timeIntervalSince(t0) * 1000)
            return ("eva", ChannelStatus(id: "02_eva", name: "62 指数实时估值", ok: false, updated: "基线", latencyMs: ms, note: error.localizedDescription), nil)
        }
    }

    private nonisolated func fetchGlobalIdx() async -> (String, ChannelStatus, ((inout BaselinePayload) -> Void)?) {
        let t0 = Date()
        let urlStr = "https://push2.eastmoney.com/api/qt/ulist.np/get?fltt=2&fields=f2,f3,f12,f14&secids=100.NDX,100.SPX,100.DJIA,100.HSI,100.N225,100.KS11,100.GDAXI,100.FTSE"
        let regions = ["NDX": "美国", "SPX": "美国", "DJIA": "美国", "HSI": "中国香港", "N225": "日本", "KS11": "韩国", "GDAXI": "欧洲", "FTSE": "欧洲"]
        let names = ["NDX": "纳斯达克", "SPX": "标普500", "DJIA": "道琼斯", "HSI": "恒生指数", "N225": "日经225", "KS11": "韩国KOSPI", "GDAXI": "德国DAX", "FTSE": "英国富时100"]
        do {
            guard let url = URL(string: urlStr) else { throw URLError(.badURL) }
            let (bytes, _) = try await session.data(from: url)
            guard let root = try JSONSerialization.jsonObject(with: bytes) as? [String: Any],
                  let d = root["data"] as? [String: Any],
                  let diff = d["diff"] as? [[String: Any]], !diff.isEmpty else {
                throw URLError(.cannotParseResponse)
            }
            var rows: [GlobalIdxRow] = []
            for r in diff {
                guard let code = r["f12"] as? String,
                      let px = r["f2"] as? Double,
                      let pct = r["f3"] as? Double else { continue }
                rows.append(GlobalIdxRow(code: code, name: names[code] ?? (r["f14"] as? String ?? code), region: regions[code] ?? "全球", price: px, pct: pct))
            }
            let ms = Int(Date().timeIntervalSince(t0) * 1000)
            let st = ChannelStatus(id: "03_global", name: "全球主要股指", ok: !rows.isEmpty, updated: "实时", latencyMs: ms, note: "东方财富直连")
            return ("global", st, { p in
                if !rows.isEmpty { p.globalIdx = rows }
            })
        } catch {
            let ms = Int(Date().timeIntervalSince(t0) * 1000)
            return ("global", ChannelStatus(id: "03_global", name: "全球主要股指", ok: false, updated: "基线", latencyMs: ms, note: error.localizedDescription), nil)
        }
    }

    private nonisolated func fetchCommodity(id: String, name: String, secid: String) async -> (String, ChannelStatus, ((inout BaselinePayload) -> Void)?) {
        let t0 = Date()
        let urlStr = "https://push2his.eastmoney.com/api/qt/stock/kline/get?secid=\(secid)&fields1=f1,f2&fields2=f51,f53&klt=101&fqt=0&end=20500101&lmt=120"
        do {
            guard let url = URL(string: urlStr) else { throw URLError(.badURL) }
            let (bytes, _) = try await session.data(from: url)
            guard let root = try JSONSerialization.jsonObject(with: bytes) as? [String: Any],
                  let d = root["data"] as? [String: Any],
                  let klines = d["klines"] as? [String], !klines.isEmpty else {
                throw URLError(.cannotParseResponse)
            }
            var pts: [TimePoint] = []
            for line in klines {
                let parts = line.split(separator: ",")
                if parts.count >= 2, let val = Double(parts[1]) {
                    let finalVal = (id == "copper" && val < 20) ? (val * 2204.62).rounded() : val
                    pts.append(TimePoint(dateStr: String(parts[0]), value: finalVal))
                }
            }
            let latestD = pts.last?.dateStr ?? ""
            let ms = Int(Date().timeIntervalSince(t0) * 1000)
            let st = ChannelStatus(id: id == "gold" ? "04_gold" : "05_copper", name: name, ok: !pts.isEmpty, updated: latestD, latencyMs: ms, note: "东方财富期货")
            return (id, st, { [self] p in
                if id == "gold" {
                    p.goldPrice.series = self.merge(p.goldPrice.series, pts, maxKeep: 1500)
                    if !latestD.isEmpty { p.goldPrice.updated = latestD }
                } else {
                    p.copperPrice.series = self.merge(p.copperPrice.series, pts, maxKeep: 1500)
                    if !latestD.isEmpty { p.copperPrice.updated = latestD }
                }
            })
        } catch {
            let ms = Int(Date().timeIntervalSince(t0) * 1000)
            return (id, ChannelStatus(id: id == "gold" ? "04_gold" : "05_copper", name: name, ok: false, updated: "基线", latencyMs: ms, note: error.localizedDescription), nil)
        }
    }

    private nonisolated func fetchVix() async -> (String, ChannelStatus, ((inout BaselinePayload) -> Void)?) {
        let t0 = Date()
        do {
            guard let url = URL(string: "https://cdn.cboe.com/api/global/us_indices/daily_prices/VIX_History.csv") else { throw URLError(.badURL) }
            let (bytes, _) = try await session.data(from: url)
            guard let txt = String(data: bytes, encoding: .utf8) else { throw URLError(.cannotDecodeContentData) }
            var pts: [TimePoint] = []
            for line in txt.split(separator: "\n").suffix(120) {
                let cols = line.split(separator: ",")
                guard cols.count >= 5, let close = Double(cols[4].trimmingCharacters(in: .whitespacesAndNewlines)) else { continue }
                let dParts = cols[0].split(separator: "/")
                if dParts.count == 3, let m = Int(dParts[0]), let dd = Int(dParts[1]), let y = Int(dParts[2]) {
                    let ds = String(format: "%04d-%02d-%02d", y, m, dd)
                    pts.append(TimePoint(dateStr: ds, value: close))
                }
            }
            let latestD = pts.last?.dateStr ?? ""
            let ms = Int(Date().timeIntervalSince(t0) * 1000)
            let st = ChannelStatus(id: "06_vix", name: "VIX 恐慌指数", ok: !pts.isEmpty, updated: latestD, latencyMs: ms, note: "CBOE 官方")
            return ("vix", st, { [self] p in
                p.vix.series = self.merge(p.vix.series, pts, maxKeep: 1500)
                if !latestD.isEmpty { p.vix.updated = latestD }
            })
        } catch {
            let ms = Int(Date().timeIntervalSince(t0) * 1000)
            return ("vix", ChannelStatus(id: "06_vix", name: "VIX 恐慌指数", ok: false, updated: "基线", latencyMs: ms, note: error.localizedDescription), nil)
        }
    }

    private nonisolated func fetchBtc() async -> (String, ChannelStatus, ((inout BaselinePayload) -> Void)?) {
        let t0 = Date()
        let df = DateFormatter(); df.locale = Locale(identifier: "en_US_POSIX"); df.dateFormat = "yyyy-MM-dd"
        // Primary: Bitstamp -> Fallback: Gate.io
        if let url = URL(string: "https://www.bitstamp.net/api/v2/ohlc/btcusd/?step=86400&limit=180"),
           let (bytes, _) = try? await session.data(from: url),
           let root = try? JSONSerialization.jsonObject(with: bytes) as? [String: Any],
           let d = root["data"] as? [String: Any],
           let ohlc = d["ohlc"] as? [[String: Any]], !ohlc.isEmpty {
            var pts: [TimePoint] = []
            for r in ohlc {
                if let tsStr = r["timestamp"] as? String, let ts = Double(tsStr),
                   let cStr = r["close"] as? String, let c = Double(cStr) {
                    pts.append(TimePoint(dateStr: df.string(from: Date(timeIntervalSince1970: ts)), value: c))
                }
            }
            let latestD = pts.last?.dateStr ?? ""
            let ms = Int(Date().timeIntervalSince(t0) * 1000)
            return ("btc", ChannelStatus(id: "07_btc", name: "比特币 BTC", ok: true, updated: latestD, latencyMs: ms, note: "Bitstamp"), { [self] p in
                p.btc.series = self.merge(p.btc.series, pts, maxKeep: 1500)
                if !latestD.isEmpty { p.btc.updated = latestD }
            })
        }
        if let url = URL(string: "https://api.gateio.ws/api/v4/spot/candlesticks?currency_pair=BTC_USDT&interval=1d&limit=180"),
           let (bytes, _) = try? await session.data(from: url),
           let arr = try? JSONSerialization.jsonObject(with: bytes) as? [[String]], !arr.isEmpty {
            var pts: [TimePoint] = []
            for k in arr {
                if k.count >= 3, let ts = Double(k[0]), let c = Double(k[2]) {
                    pts.append(TimePoint(dateStr: df.string(from: Date(timeIntervalSince1970: ts)), value: c))
                }
            }
            let latestD = pts.last?.dateStr ?? ""
            let ms = Int(Date().timeIntervalSince(t0) * 1000)
            return ("btc", ChannelStatus(id: "07_btc", name: "比特币 BTC", ok: true, updated: latestD, latencyMs: ms, note: "Gate.io"), { [self] p in
                p.btc.series = self.merge(p.btc.series, pts, maxKeep: 1500)
                if !latestD.isEmpty { p.btc.updated = latestD }
            })
        }
        let ms = Int(Date().timeIntervalSince(t0) * 1000)
        return ("btc", ChannelStatus(id: "07_btc", name: "比特币 BTC", ok: false, updated: "基线", latencyMs: ms, note: "网络超时"), nil)
    }

    private nonisolated func fetchRealYield() async -> (String, ChannelStatus, ((inout BaselinePayload) -> Void)?) {
        let t0 = Date()
        let year = Calendar.current.component(.year, from: Date())
        let urlStr = "https://home.treasury.gov/resource-center/data-chart-center/interest-rates/daily-treasury-rates.csv/\(year)/all?type=daily_treasury_real_yield_curve&field_tdr_date_value=\(year)&page&_format=csv"
        do {
            guard let url = URL(string: urlStr) else { throw URLError(.badURL) }
            let (bytes, _) = try await session.data(from: url)
            guard let txt = String(data: bytes, encoding: .utf8) else { throw URLError(.cannotDecodeContentData) }
            let lines = txt.split(separator: "\n")
            guard let header = lines.first else { throw URLError(.cannotParseResponse) }
            let cols = header.split(separator: ",").map { $0.trimmingCharacters(in: CharacterSet(charactersIn: "\" \r")) }
            guard let idx10 = cols.firstIndex(where: { $0.contains("10 YR") }) else { throw URLError(.cannotParseResponse) }
            var pts: [TimePoint] = []
            for line in lines.dropFirst() {
                let c = line.split(separator: ",").map { $0.trimmingCharacters(in: CharacterSet(charactersIn: "\" \r")) }
                guard c.count > idx10, let val = Double(c[idx10]) else { continue }
                let dp = c[0].split(separator: "/")
                if dp.count == 3, let m = Int(dp[0]), let dd = Int(dp[1]), let y = Int(dp[2]) {
                    pts.append(TimePoint(dateStr: String(format: "%04d-%02d-%02d", y, m, dd), value: val))
                }
            }
            let latestD = pts.map(\.dateStr).max() ?? ""
            let ms = Int(Date().timeIntervalSince(t0) * 1000)
            let st = ChannelStatus(id: "08_tips", name: "美国 10Y 实际利率", ok: !pts.isEmpty, updated: latestD, latencyMs: ms, note: "美财政部")
            return ("tips", st, { [self] p in
                p.realYield.series = self.merge(p.realYield.series, pts, maxKeep: 2500)
                if !latestD.isEmpty { p.realYield.updated = latestD }
            })
        } catch {
            let ms = Int(Date().timeIntervalSince(t0) * 1000)
            return ("tips", ChannelStatus(id: "08_tips", name: "美国 10Y 实际利率", ok: false, updated: "基线", latencyMs: ms, note: error.localizedDescription), nil)
        }
    }

    // MARK: - Asset Lookup for Detail Navigation

    func series(for assetId: String) -> [TimePoint] {
        guard let d = data else { return [] }
        switch assetId {
        case "margin":      return d.margin.financing
        case "gold":        return d.goldPrice.series
        case "goldReserve": return d.goldReserve.goldUsd
        case "copper":      return d.copperPrice.series
        case "copperLme":   return d.copperLme.series
        case "copperShfe":  return d.copperShfe.series
        case "vix":         return d.vix.series
        case "nasdaq":      return d.nasdaq.series
        case "btc":         return d.btc.series
        case "hs300":       return d.hs300.series
        case "realYield":   return d.realYield.series
        case "bondCn10":    return d.bondCn10.series
        case "bondSpread":  return d.bondSpread.series
        case "gli":         return d.gli
        case "cli":         return d.cli
        case "fed":         return d.fed.series
        case "marginNet":   return d.margin.net
        case "marginRatio": return d.margin.ratio
        case "m1":          return d.m1yoy
        case "m2":          return d.m2yoy
        case "rrr":         return d.rrr
        default:            return []
        }
    }
}
