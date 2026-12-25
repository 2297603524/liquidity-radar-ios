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
        if let hit = cache[s] {
            lock.unlock()
            return hit
        }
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
        if cache.count > 16000 { cache.removeAll(keepingCapacity: true) }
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

extension Array where Element == TimePoint {
    var latest: TimePoint? { last }
    var previous: TimePoint? { count >= 2 ? self[count - 2] : nil }

    var dayDelta: Double? {
        guard let a = latest?.value, let b = previous?.value else { return nil }
        return a - b
    }

    var dayPct: Double? {
        guard let a = latest?.value, let b = previous?.value, abs(b) > 1e-9 else { return nil }
        return (a / b - 1.0) * 100.0
    }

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
            if out.last?.dateStr != self[idx].dateStr {
                out.append(self[idx])
            }
        }
        if let lastPt = last, out.last?.dateStr != lastPt.dateStr {
            out.append(lastPt)
        }
        return out
    }

    func quantile(_ q: Double) -> Double? {
        guard !isEmpty else { return nil }
        let s = map(\.value).sorted()
        let pos = Double(s.count - 1) * q
        let lo = Int(floor(pos))
        let hi = Int(ceil(pos))
        return s[lo] + (s[hi] - s[lo]) * (pos - Double(lo))
    }

    func latestPercentile() -> Double? {
        guard count >= 2, let cur = last?.value else { return nil }
        let le = filter { $0.value <= cur }.count
        return Double(le) / Double(count) * 100.0
    }

    /// 专业技术指标：简单移动平均线（MA20 / MA60）
    func movingAverage(window: Int) -> [TimePoint] {
        guard window >= 2, count >= window else { return [] }
        var out: [TimePoint] = []
        out.reserveCapacity(count - window + 1)
        var sum: Double = 0
        for i in 0..<count {
            sum += self[i].value
            if i >= window { sum -= self[i - window].value }
            if i >= window - 1 {
                out.append(TimePoint(dateStr: self[i].dateStr, value: sum / Double(window)))
            }
        }
        return out
    }

    /// 专业技术指标：布林带（20 日中轨 ± 2σ）
    func bollingerBands(window: Int = 20, k: Double = 2.0) -> [BollingerPoint] {
        guard window >= 3, count >= window else { return [] }
        var out: [BollingerPoint] = []
        out.reserveCapacity(count - window + 1)
        for i in (window - 1)..<count {
            var sum = 0.0
            for j in (i - window + 1)...i { sum += self[j].value }
            let mean = sum / Double(window)
            var sq = 0.0
            for j in (i - window + 1)...i {
                let diff = self[j].value - mean
                sq += diff * diff
            }
            let sd = sqrt(sq / Double(window))
            let pt = self[i]
            out.append(BollingerPoint(
                dateStr: pt.dateStr,
                date: pt.date,
                upper: mean + k * sd,
                mid: mean,
                lower: mean - k * sd
            ))
        }
        return out
    }

    /// 区间最大回撤（%），仅对正值价格序列有意义
    func maxDrawdown() -> Double? {
        guard count >= 2, allSatisfy({ $0.value > 0 }) else { return nil }
        var peak = self[0].value
        var maxDd = 0.0
        for pt in self {
            if pt.value > peak { peak = pt.value }
            let dd = (pt.value / peak - 1.0) * 100.0
            if dd < maxDd { maxDd = dd }
        }
        return maxDd
    }

    /// 区间年化波动率（%），按样本间隔自动折算年化因子
    func annualizedVolatility() -> Double? {
        guard count >= 6, allSatisfy({ $0.value > 0 }) else { return nil }
        var rets: [Double] = []
        rets.reserveCapacity(count - 1)
        for i in 1..<count {
            let prev = self[i - 1].value
            let cur = self[i].value
            if prev > 0 && cur > 0 {
                rets.append(log(cur / prev))
            }
        }
        guard rets.count >= 5 else { return nil }
        let mean = rets.reduce(0, +) / Double(rets.count)
        let variance = rets.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / Double(rets.count - 1)
        let spanDays = Swift.max(1.0, (last!.date.timeIntervalSince(first!.date)) / 86400.0)
        let periodsPerYear = Swift.min(365.0, Swift.max(12.0, Double(rets.count) / (spanDays / 365.0)))
        return sqrt(variance) * sqrt(periodsPerYear) * 100.0
    }

    /// 彭博级跨资产归一化叠加（Base 100）+ 实时皮尔逊相关系数 r
    static func normalizedCompare(
        _ lhs: [TimePoint],
        _ rhs: [TimePoint],
        range: TimeRange
    ) -> (lhs: [TimePoint], rhs: [TimePoint], correlation: Double?) {
        let aSliced = lhs.sliced(range)
        let bSliced = rhs.sliced(range)
        guard aSliced.count >= 3, bSliced.count >= 3 else { return ([], [], nil) }

        // 按最近日期对齐（兼容日频/周频/月频序列）
        var bMap: [String: Double] = [:]
        bMap.reserveCapacity(bSliced.count)
        for p in bSliced { bMap[p.dateStr] = p.value }

        var pairs: [(String, Double, Double)] = []
        for pa in aSliced {
            if let bv = bMap[pa.dateStr] {
                pairs.append((pa.dateStr, pa.value, bv))
            }
        }

        // 若精确日期重合太少（如月频 vs 日频），按最近邻日期对齐
        if pairs.count < 8 {
            pairs.removeAll()
            let sortedB = bSliced.sorted { $0.date < $1.date }
            for pa in aSliced {
                if let near = nearestByDate(pa.date, in: sortedB),
                   abs(near.date.timeIntervalSince(pa.date)) <= 35 * 86400 {
                    pairs.append((pa.dateStr, pa.value, near.value))
                }
            }
        }
        guard pairs.count >= 3 else { return ([], [], nil) }

        // 皮尔逊相关系数 r（原始序列水平相关性）
        let n = Double(pairs.count)
        let xs = pairs.map { $0.1 }
        let ys = pairs.map { $0.2 }
        let mx = xs.reduce(0, +) / n
        let my = ys.reduce(0, +) / n
        var num = 0.0, dx2 = 0.0, dy2 = 0.0
        for i in 0..<pairs.count {
            let dx = xs[i] - mx
            let dy = ys[i] - my
            num += dx * dy
            dx2 += dx * dx
            dy2 += dy * dy
        }
        let corr: Double? = (dx2 > 1e-12 && dy2 > 1e-12) ? (num / sqrt(dx2 * dy2)) : nil

        // Base 100 归一化（对可能经过 0 的利率序列使用 0-100 区间标准化，避免除以 0）
        let aCanRebase = abs(xs[0]) > 1e-6 && xs.allSatisfy { $0 > 0 }
        let bCanRebase = abs(ys[0]) > 1e-6 && ys.allSatisfy { $0 > 0 }

        let normA: [TimePoint]
        if aCanRebase {
            let base = xs[0]
            normA = pairs.map { TimePoint(dateStr: $0.0, value: ($0.1 / base) * 100.0) }
        } else {
            let lo = xs.min() ?? 0, hi = xs.max() ?? 1, span = Swift.max(hi - lo, 1e-6)
            normA = pairs.map { TimePoint(dateStr: $0.0, value: 80.0 + (($0.1 - lo) / span) * 40.0) }
        }

        let normB: [TimePoint]
        if bCanRebase {
            let base = ys[0]
            normB = pairs.map { TimePoint(dateStr: $0.0, value: ($0.2 / base) * 100.0) }
        } else {
            let lo = ys.min() ?? 0, hi = ys.max() ?? 1, span = Swift.max(hi - lo, 1e-6)
            normB = pairs.map { TimePoint(dateStr: $0.0, value: 80.0 + (($0.2 - lo) / span) * 40.0) }
        }

        return (normA, normB, corr)
    }

    private static func nearestByDate(_ target: Date, in sorted: [TimePoint]) -> TimePoint? {
        guard !sorted.isEmpty else { return nil }
        var lo = 0, hi = sorted.count - 1
        while lo < hi {
            let mid = (lo + hi) / 2
            if sorted[mid].date < target { lo = mid + 1 } else { hi = mid }
        }
        if lo > 0 && abs(sorted[lo - 1].date.timeIntervalSince(target)) < abs(sorted[lo].date.timeIntervalSince(target)) {
            return sorted[lo - 1]
        }
        return sorted[lo]
    }
}

// MARK: - 全球市场交易时段实时时钟（彭博/富途标配）

struct MarketSessionStatus: Identifiable {
    let id: String
    let name: String
    let isOpen: Bool
    let statusText: String

    static func currentSessions(now: Date = Date()) -> [MarketSessionStatus] {
        var result: [MarketSessionStatus] = []

        // A股（北京时间 09:30-11:30, 13:00-15:00 工作日）
        if let tz = TimeZone(identifier: "Asia/Shanghai") {
            var cal = Calendar(identifier: .gregorian)
            cal.timeZone = tz
            let c = cal.dateComponents([.weekday, .hour, .minute], from: now)
            let wd = c.weekday ?? 1
            let mins = (c.hour ?? 0) * 60 + (c.minute ?? 0)
            let isWorkday = (2...6).contains(wd)
            let cnOpen = isWorkday && ((mins >= 570 && mins <= 690) || (mins >= 780 && mins <= 900))
            let cnNoon = isWorkday && (mins > 690 && mins < 780)
            result.append(MarketSessionStatus(
                id: "cn", name: "A股", isOpen: cnOpen,
                statusText: cnOpen ? "交易中" : (cnNoon ? "午间休市" : "已收盘")
            ))

            // 港股（09:30-12:00, 13:00-16:00）
            let hkOpen = isWorkday && ((mins >= 570 && mins <= 720) || (mins >= 780 && mins <= 960))
            let hkNoon = isWorkday && (mins > 720 && mins < 780)
            result.append(MarketSessionStatus(
                id: "hk", name: "港股", isOpen: hkOpen,
                statusText: hkOpen ? "交易中" : (hkNoon ? "午间休市" : "已收盘")
            ))
        }

        // 美股（纽约时间 09:30-16:00 常规，04:00-09:30 盘前，16:00-20:00 盘后）
        if let tz = TimeZone(identifier: "America/New_York") {
            var cal = Calendar(identifier: .gregorian)
            cal.timeZone = tz
            let c = cal.dateComponents([.weekday, .hour, .minute], from: now)
            let wd = c.weekday ?? 1
            let mins = (c.hour ?? 0) * 60 + (c.minute ?? 0)
            let isWorkday = (2...6).contains(wd)
            let usOpen = isWorkday && (mins >= 570 && mins <= 960)
            let usPre = isWorkday && (mins >= 240 && mins < 570)
            let usAfter = isWorkday && (mins > 960 && mins <= 1200)
            result.append(MarketSessionStatus(
                id: "us", name: "美股", isOpen: usOpen,
                statusText: usOpen ? "盘中" : (usPre ? "盘前" : (usAfter ? "盘后" : "休市"))
            ))
        }

        result.append(MarketSessionStatus(id: "crypto", name: "BTC", isOpen: true, statusText: "24H"))
        return result
    }
}

// MARK: - 智能阈值预警模型

enum AlertCondition: String, CaseIterable, Codable, Identifiable {
    case above
    case below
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

// MARK: - 数据基线全量模型

struct BaselinePayload: Codable {
    var generatedAt: String
    var gli: [TimePoint]
    var cli: [TimePoint]
    var margin: MarginPack
    var goldReserve: GoldReservePack
    var goldPrice: SeriesPack
    var copperPrice: SeriesPack
    var copperLme: SeriesPack
    var copperShfe: SeriesPack
    var vix: SeriesPack
    var nasdaq: SeriesPack
    var btc: SeriesPack
    var hs300: SeriesPack
    var realYield: SeriesPack
    var bondCn10: SeriesPack
    var bondSpread: SeriesPack
    var m1yoy: [TimePoint]
    var m2yoy: [TimePoint]
    var rrr: [TimePoint]
    var fed: FedPack
    var globalIdx: [GlobalIdxRow]
    var etf: EtfPack
    var fundInd: FundIndPack
    var eva: EvaPack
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
