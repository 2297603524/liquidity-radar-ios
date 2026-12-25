import Foundation

struct TimePoint: Identifiable, Hashable, Codable {
    let dateStr: String
    let value: Double
    let date: Date

    var id: String { dateStr }

    init(dateStr: String, value: Double) {
        self.dateStr = dateStr
        self.value = value
        self.date = DateParse.parse(dateStr)
    }

    init(from decoder: Decoder) throws {
        var c = try decoder.unkeyedContainer()
        let ds = try c.decode(String.self)
        let val = try c.decode(Double.self)
        self.init(dateStr: ds, value: val)
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.unkeyedContainer()
        try c.encode(dateStr)
        try c.encode(value)
    }
}

struct BollingerPoint: Identifiable {
    let dateStr: String
    let date: Date
    let upper: Double
    let mid: Double
    let lower: Double
    var id: String { dateStr }
}

enum DateParse {
    private static let lock = NSLock()
    private static var cache: [String: Date] = [:]
    private static let ymd: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(secondsFromGMT: 0)
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()
    private static let ym: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(secondsFromGMT: 0)
        f.dateFormat = "yyyy-MM"
        return f
    }()

    static func parse(_ s: String) -> Date {
        lock.lock()
        if let hit = cache[s] { lock.unlock(); return hit }
        lock.unlock()
        let d: Date
        if s.count >= 10, let parsed = ymd.date(from: String(s.prefix(10))) {
            d = parsed
        } else if s.count >= 7, let parsed = ym.date(from: String(s.prefix(7))) {
            d = parsed
        } else {
            d = Date()
        }
        lock.lock()
        if cache.count > 20000 { cache.removeAll(keepingCapacity: true) }
        cache[s] = d
        lock.unlock()
        return d
    }
}

enum TimeRange: String, CaseIterable, Identifiable {
    case m1 = "1M"
    case m3 = "3M"
    case y1 = "1Y"
    case y3 = "3Y"
    case y5 = "5Y"
    case all = "全部"

    var id: String { rawValue }
    var title: String {
        switch self {
        case .m1:  return "1月"
        case .m3:  return "3月"
        case .y1:  return "1年"
        case .y3:  return "3年"
        case .y5:  return "5年"
        case .all: return "全部"
        }
    }

    var days: Int? {
        switch self {
        case .m1:  return 31
        case .m3:  return 92
        case .y1:  return 366
        case .y3:  return 366 * 3
        case .y5:  return 366 * 5
        case .all: return nil
        }
    }
}

enum SyncPolicy: String, CaseIterable, Identifiable {
    case smart15m
    case smart1h
    case manual

    var id: String { rawValue }
    var title: String {
        switch self {
        case .smart15m: return "智能 15 分钟静默同步"
        case .smart1h:  return "每小时静默同步"
        case .manual:   return "仅手动下拉刷新"
        }
    }
    var subtitle: String {
        switch self {
        case .smart15m: return "打开秒开不转圈，超过 15 分钟后后台自动更新"
        case .smart1h:  return "更省流量，超过 1 小时才后台静默更新"
        case .manual:   return "启动零网络请求，完全由你下拉手动触发"
        }
    }
    var intervalSeconds: Double? {
        switch self {
        case .smart15m: return 900
        case .smart1h:  return 3600
        case .manual:   return nil
        }
    }
}

extension Array where Element == TimePoint {
    var latest: TimePoint? { last }
    var previous: TimePoint? { count >= 2 ? self[count - 2] : nil }
    var dayDelta: Double? { guard let a = latest?.value, let b = previous?.value else { return nil }; return a - b }
    var dayPct: Double? { guard let a = latest?.value, let b = previous?.value, abs(b) > 1e-9 else { return nil }; return (a / b - 1.0) * 100.0 }

    func sliced(_ range: TimeRange) -> [TimePoint] {
        guard let d = range.days, let lastDate = last?.date else { return self }
        let cut = lastDate.addingTimeInterval(-Double(d) * 86400.0)
        let sub = filter { $0.date >= cut }
        return sub.count >= 2 ? sub : self
    }

    func renderSampled(maxPoints: Int = 220) -> [TimePoint] {
        guard count > maxPoints, maxPoints >= 10 else { return self }
        let strideVal = Double(count - 1) / Double(maxPoints - 1)
        var out: [TimePoint] = []
        out.reserveCapacity(maxPoints)
        for i in 0..<maxPoints {
            let idx = Swift.min(count - 1, Int((Double(i) * strideVal).rounded()))
            if out.last?.dateStr != self[idx].dateStr { out.append(self[idx]) }
        }
        if let lastPt = last, out.last?.dateStr != lastPt.dateStr { out.append(lastPt) }
        return out
    }

    func quantile(_ q: Double) -> Double? {
        guard !isEmpty else { return nil }
        let s = map(\.value).sorted()
        let pos = Double(s.count - 1) * q
        let lo = Int(floor(pos)), hi = Int(ceil(pos))
        return s[lo] + (s[hi] - s[lo]) * (pos - Double(lo))
    }

    func latestPercentile() -> Double? {
        guard count >= 2, let cur = last?.value else { return nil }
        return Double(filter { $0.value <= cur }.count) / Double(count) * 100.0
    }

    func movingAverage(window: Int) -> [TimePoint] {
        guard window >= 2, count >= window else { return [] }
        var out: [TimePoint] = []
        var sum = 0.0
        for i in 0..<count {
            sum += self[i].value
            if i >= window { sum -= self[i - window].value }
            if i >= window - 1 { out.append(TimePoint(dateStr: self[i].dateStr, value: sum / Double(window))) }
        }
        return out
    }

    func bollingerBands(window: Int = 20, k: Double = 2.0) -> [BollingerPoint] {
        guard window >= 3, count >= window else { return [] }
        var out: [BollingerPoint] = []
        for i in (window - 1)..<count {
            var sum = 0.0
            for j in (i - window + 1)...i { sum += self[j].value }
            let mean = sum / Double(window)
            var sq = 0.0
            for j in (i - window + 1)...i { let d = self[j].value - mean; sq += d * d }
            let sd = sqrt(sq / Double(window))
            let pt = self[i]
            out.append(BollingerPoint(dateStr: pt.dateStr, date: pt.date, upper: mean + k * sd, mid: mean, lower: mean - k * sd))
        }
        return out
    }

    func maxDrawdown() -> Double? {
        guard count >= 2, allSatisfy({ $0.value > 0 }) else { return nil }
        var peak = self[0].value, maxDd = 0.0
        for pt in self {
            if pt.value > peak { peak = pt.value }
            let dd = (pt.value / peak - 1.0) * 100.0
            if dd < maxDd { maxDd = dd }
        }
        return maxDd
    }

    func annualizedVolatility() -> Double? {
        guard count >= 6, allSatisfy({ $0.value > 0 }) else { return nil }
        var rets: [Double] = []
        for i in 1..<count {
            let p = self[i - 1].value, c = self[i].value
            if p > 0 && c > 0 { rets.append(log(c / p)) }
        }
        guard rets.count >= 5 else { return nil }
        let mean = rets.reduce(0, +) / Double(rets.count)
        let variance = rets.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / Double(rets.count - 1)
        let spanDays = Swift.max(1.0, (last!.date.timeIntervalSince(first!.date)) / 86400.0)
        let ppy = Swift.min(365.0, Swift.max(12.0, Double(rets.count) / (spanDays / 365.0)))
        return sqrt(variance) * sqrt(ppy) * 100.0
    }

    static func normalizedCompare(_ lhs: [TimePoint], _ rhs: [TimePoint], range: TimeRange) -> (lhs: [TimePoint], rhs: [TimePoint], correlation: Double?) {
        let aSliced = lhs.sliced(range), bSliced = rhs.sliced(range)
        guard aSliced.count >= 3, bSliced.count >= 3 else { return ([], [], nil) }
        var bMap: [String: Double] = [:]
        for p in bSliced { bMap[p.dateStr] = p.value }
        var pairs: [(String, Double, Double)] = []
        for pa in aSliced {
            if let bv = bMap[pa.dateStr] { pairs.append((pa.dateStr, pa.value, bv)) }
        }
        if pairs.count < 8 {
            pairs.removeAll()
            let sortedB = bSliced.sorted { $0.date < $1.date }
            for pa in aSliced {
                if let near = nearestByDate(pa.date, in: sortedB), abs(near.date.timeIntervalSince(pa.date)) <= 35 * 86400 {
                    pairs.append((pa.dateStr, pa.value, near.value))
                }
            }
        }
        guard pairs.count >= 3 else { return ([], [], nil) }
        let n = Double(pairs.count)
        let xs = pairs.map { $0.1 }, ys = pairs.map { $0.2 }
        let mx = xs.reduce(0, +) / n, my = ys.reduce(0, +) / n
        var num = 0.0, dx2 = 0.0, dy2 = 0.0
        for i in 0..<pairs.count {
            let dx = xs[i] - mx, dy = ys[i] - my
            num += dx * dy; dx2 += dx * dx; dy2 += dy * dy
        }
        let corr: Double? = (dx2 > 1e-12 && dy2 > 1e-12) ? (num / sqrt(dx2 * dy2)) : nil
        func norm(_ arr: [Double]) -> [TimePoint] {
            if abs(arr[0]) > 1e-6 && arr.allSatisfy({ $0 > 0 }) {
                let b = arr[0]
                return pairs.enumerated().map { TimePoint(dateStr: $1.0, value: (arr[$0] / b) * 100.0) }
            }
            let lo = arr.min() ?? 0, hi = arr.max() ?? 1, span = Swift.max(hi - lo, 1e-6)
            return pairs.enumerated().map { TimePoint(dateStr: $1.0, value: 80.0 + ((arr[$0] - lo) / span) * 40.0) }
        }
        return (norm(xs), norm(ys), corr)
    }

    private static func nearestByDate(_ target: Date, in sorted: [TimePoint]) -> TimePoint? {
        guard !sorted.isEmpty else { return nil }
        var lo = 0, hi = sorted.count - 1
        while lo < hi {
            let mid = (lo + hi) / 2
            if sorted[mid].date < target { lo = mid + 1 } else { hi = mid }
        }
        if lo > 0 && abs(sorted[lo - 1].date.timeIntervalSince(target)) < abs(sorted[lo].date.timeIntervalSince(target)) { return sorted[lo - 1] }
        return sorted[lo]
    }
}

struct MarketSessionStatus: Identifiable {
    let id: String
    let name: String
    let isOpen: Bool
    let statusText: String

    static func currentSessions(now: Date = Date()) -> [MarketSessionStatus] {
        var result: [MarketSessionStatus] = []
        if let tz = TimeZone(identifier: "Asia/Shanghai") {
            var cal = Calendar(identifier: .gregorian); cal.timeZone = tz
            let c = cal.dateComponents([.weekday, .hour, .minute], from: now)
            let isWd = (2...6).contains(c.weekday ?? 1)
            let mins = (c.hour ?? 0) * 60 + (c.minute ?? 0)
            let cnOpen = isWd && ((mins >= 570 && mins <= 690) || (mins >= 780 && mins <= 900))
            let hkOpen = isWd && ((mins >= 570 && mins <= 720) || (mins >= 780 && mins <= 960))
            result.append(MarketSessionStatus(id: "cn", name: "A股", isOpen: cnOpen, statusText: cnOpen ? "盘中" : "休市"))
            result.append(MarketSessionStatus(id: "hk", name: "港股", isOpen: hkOpen, statusText: hkOpen ? "盘中" : "休市"))
        }
        if let tz = TimeZone(identifier: "America/New_York") {
            var cal = Calendar(identifier: .gregorian); cal.timeZone = tz
            let c = cal.dateComponents([.weekday, .hour, .minute], from: now)
            let isWd = (2...6).contains(c.weekday ?? 1)
            let mins = (c.hour ?? 0) * 60 + (c.minute ?? 0)
            let usOpen = isWd && (mins >= 570 && mins <= 960)
            let usPre = isWd && (mins >= 240 && mins < 570)
            result.append(MarketSessionStatus(id: "us", name: "美股", isOpen: usOpen, statusText: usOpen ? "盘中" : (usPre ? "盘前" : "休市")))
        }
        result.append(MarketSessionStatus(id: "btc", name: "BTC", isOpen: true, statusText: "24H"))
        return result
    }
}

enum AlertCondition: String, CaseIterable, Codable, Identifiable {
    case above, below
    var id: String { rawValue }
    var symbol: String { self == .above ? "≥" : "≤" }
    var label: String { self == .above ? "上穿 / 高于" : "下破 / 低于" }
}

struct PriceAlert: Identifiable, Hashable, Codable {
    var id: String = UUID().uuidString
    var assetId: String
    var assetTitle: String
    var unit: String
    var condition: AlertCondition
    var threshold: Double
    var enabled: Bool = true
    var note: String = ""

    func isTriggered(currentValue: Double?) -> Bool {
        guard enabled, let v = currentValue, v.isFinite else { return false }
        return condition == .above ? (v >= threshold) : (v <= threshold)
    }
}

// MARK: - v5.0 全量数据模型（与 Web v5.0 v5_snapshot.json 1:1 完全一致）

struct V5Snapshot: Codable {
    var version: String
    var generatedAt: String
    var liquidityV2: LiquidityV2Pack
    var fearGreed: FearGreedPack
    var netLiquidity: NetLiquidityPack
    var usMacro: USMacroPack
    var cnMacro: CNMacroPack
    var fed: FedPack
    var markets: MarketsPack
    var capital: CapitalPack
    var correlation: CorrelationPack
    var eva: EvaPack
}

struct LiquidityV2Pack: Codable {
    var method: String
    var gli: CompositeIndexPack
    var cli: CompositeIndexPack
}

struct CompositeIndexPack: Codable {
    var method: String
    var score: Double
    var prev: Double
    var delta: Double
    var date: String
    var regime: String
    var coverage: Double
    var factorCount: Int
    var totalFactors: Int
    var series: [TimePoint]
    var factors: [LiquidityFactorItem]
    var pillars: [LiquidityPillarItem]?
}

struct LiquidityPillarItem: Identifiable, Codable {
    var id: String { pillar }
    var pillar: String
    var weight: Double
    var contribution: Double
    var avgEase: Double
}

struct LiquidityFactorItem: Identifiable, Codable {
    var id: String { key }
    var key: String
    var name: String
    var pillar: String
    var weight: Double
    var direction: Int
    var unit: String
    var value: Double?
    var ease: Double?
    var contribution: Double
    var why: String
}

struct FearGreedPack: Codable {
    var score: Double
    var label: String
    var components: [FGComponent]
}

struct FGComponent: Identifiable, Codable {
    var id: String { name }
    var name: String
    var weight: Double
    var score: Double
}

struct NetLiquidityPack: Codable {
    var updated: String
    var latest: Double?
    var latestFed: Double?
    var latestTga: Double?
    var latestRrp: Double?
    var net: [TimePoint]
    var fed: [TimePoint]
    var tga: [TimePoint]
    var rrp: [TimePoint]
}

struct USMacroPack: Codable {
    var us10: SeriesPack
    var us2: SeriesPack
    var usSpread: SeriesPack
    var breakeven: SeriesPack
    var realYield: SeriesPack
    var tipsCurve: [TipsTermNode]
    var debt: SeriesPack
    var interest: SeriesPack
}

struct TipsTermNode: Identifiable, Codable {
    var id: String { term }
    var term: String
    var yield: Double
}

struct CNMacroPack: Codable {
    var m1yoy: [TimePoint]
    var m2yoy: [TimePoint]
    var rrr: [TimePoint]
    var bondCn2: SeriesPack
    var bondCn10: SeriesPack
    var bondCn30: SeriesPack
    var bondSpread: SeriesPack
    var usCnSpread: SeriesPack?
    var hs300Erp: SeriesPack?
}

struct MarketsPack: Codable {
    var quotes: [GlobalIdxRow]
    var gold: SeriesPack
    var silver: SeriesPack
    var oil: SeriesPack
    var copper: SeriesPack
    var copperLme: SeriesPack
    var copperShfe: SeriesPack
    var goldSilverRatio: SeriesPack
    var copperGoldRatio: SeriesPack
    var dxy: SeriesPack
    var usdcnh: SeriesPack
    var jpy: SeriesPack
    var hyg: SeriesPack
    var tlt: SeriesPack
    var vix: SeriesPack
    var nasdaq: SeriesPack
    var btc: SeriesPack
    var hs300: SeriesPack
    var goldReserve: GoldReservePack
}

struct CapitalPack: Codable {
    var breadth: BreadthPack
    var sectorFlow: SectorFlowPack
    var southbound: SouthboundPack
    var margin: MarginPack
    var etf: EtfPack
    var fundInd: FundIndPack
    var chips: ChipsPack
}

struct BreadthPack: Codable {
    var turnoverYi: Double
    var up: Int
    var down: Int
    var flat: Int
    var upRatio: Double
    var indices: [BreadthIndexRow]
    var updated: String
}

struct BreadthIndexRow: Identifiable, Codable {
    var id: String { code }
    var code: String
    var name: String
    var price: Double?
    var pct: Double?
}

struct SectorFlowPack: Codable {
    var inflow: [SectorFlowRow]
    var outflow: [SectorFlowRow]
    var updated: String
}

struct SectorFlowRow: Identifiable, Codable {
    var id: String { code + name }
    var code: String
    var name: String
    var pct: Double
    var netYi: Double
    var netPct: Double
}

struct SouthboundPack: Codable {
    var date: String
    var netYi: Double
    var sum20Yi: Double
    var series: [TimePoint]
}

struct ChipsPack: Codable {
    var updated: String
    var total: Int
    var valid: Int
    var concentrated: Int
    var ratio: Double
    var median: Double
    var trend: [TimePoint]
    var top: [ChipStockRow]
    var weak: [ChipStockRow]?
}

struct ChipStockRow: Identifiable, Codable {
    var id: String { code }
    var code: String
    var name: String
    var chg: Double
    var holders: Int
    var price: Double?
}

struct CorrelationPack: Codable {
    var ids: [String]
    var labels: [String]
    var matrix: [[Double?]]
    var lookback: Int
}

struct MarginPack: Codable {
    var updated: String
    var financing: [TimePoint]
    var net: [TimePoint]
    var ratio: [TimePoint]
}

struct GoldReservePack: Codable {
    var updated: String
    var ounces: Double
    var ouncesPrev: Double
    var streak: Int
    var goldUsd: [TimePoint]
}

struct SeriesPack: Codable {
    var updated: String
    var series: [TimePoint]
}

struct FedPack: Codable {
    var updated: String
    var lastMeeting: String
    var nextMeeting: String
    var series: [TimePoint]
    var turns: [FedTurn]
}

struct FedTurn: Identifiable, Codable {
    var id: String { date + level }
    var date: String
    var change: Double
    var level: String
    var reason: String
}

struct GlobalIdxRow: Identifiable, Codable {
    var id: String { code }
    var code: String
    var name: String
    var region: String
    var price: Double
    var pct: Double
}

struct EtfPack: Codable {
    var updated: String
    var funds: [EtfFund]
    var sectorFlows: [EtfSectorFlowRow]
}

struct EtfSectorFlowRow: Identifiable, Codable {
    var id: String { name }
    var name: String
    var net20Yi: Double
    var lastYi: Double
}

struct EtfFund: Identifiable, Hashable, Codable {
    var id: String { code }
    var code: String
    var name: String
    var cat: String
    var series: [TimePoint]
}

struct FundIndPack: Codable {
    var date: String
    var prevDate: String
    var totalMv: Double
    var rows: [FundIndRow]
}

struct FundIndRow: Identifiable, Codable {
    var id: String { name }
    var name: String
    var mv: Double
    var ratio: Double
    var cnt: Int
    var top: String
    var yoy: Double?
    var pe: Double?
    var pePct: Double?
}

struct EvaPack: Codable {
    var date: String
    var items: [EvaItem]
    var peHist: [String: [TimePoint]]
    var pbHist: [String: [TimePoint]]
}

struct EvaItem: Identifiable, Hashable, Codable {
    var id: String { code }
    var code: String
    var name: String
    var pe: Double
    var pePct: Double
    var pb: Double
    var pbPct: Double
    var roe: Double
    var div: Double
    var zone: String
}

struct ChannelStatus: Identifiable {
    let id: String
    let name: String
    var ok: Bool
    var updated: String
    var latencyMs: Int
    var note: String
}

struct AssetDestination: Identifiable, Hashable {
    let id: String
    let title: String
    let subtitle: String
    let unit: String
    let digits: Int
    let accentHex: String
    let summary: String
    let refLine: Double?
    let refLabel: String?
}

struct DailyBriefModel {
    let generatedDate: String
    let regimeTag: String
    let headline: String
    let executiveSummary: String
    let bullets: [String]
    let shareText: String
}
