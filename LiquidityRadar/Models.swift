import Foundation

struct TimePoint: Identifiable, Hashable, Codable {
    let dateStr: String
    let value: Double
    let date: Date

    var id: String { dateStr }

    // Indicator values share the source timestamp. Avoid re-entering DateParse's global lock.
    fileprivate init(dateStr: String, value: Double, date: Date) {
        self.dateStr = dateStr
        self.value = value
        self.date = date
    }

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

enum FastDateFmt {
    private static let lock = NSLock()
    private static func make(_ format: String, tz: TimeZone = .current) -> DateFormatter {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = tz
        f.dateFormat = format
        return f
    }

    private static let hmFmt = make("HH:mm")
    private static let hmsFmt = make("HH:mm:ss")
    private static let ymdFmt = make("yyyy-MM-dd")
    private static let ymdShFmt = make("yyyy-MM-dd", tz: TimeZone(identifier: "Asia/Shanghai") ?? TimeZone(secondsFromGMT: 8 * 3600) ?? .current)
    private static let ymdCompactShFmt = make("yyyyMMdd", tz: TimeZone(identifier: "Asia/Shanghai") ?? TimeZone(secondsFromGMT: 8 * 3600) ?? .current)
    private static let ymdUTCFmt = make("yyyy-MM-dd", tz: TimeZone(secondsFromGMT: 0) ?? .current)
    private static let ymdHmFmt = make("yyyy-MM-dd HH:mm")
    private static let ymdHmsFmt = make("yyyy-MM-dd HH:mm:ss")
    private static let ymdHmsShFmt = make("yyyy-MM-dd HH:mm:ss", tz: TimeZone(identifier: "Asia/Shanghai") ?? TimeZone(secondsFromGMT: 8 * 3600) ?? .current)
    private static let mmddFmt = make("MM/dd", tz: TimeZone(secondsFromGMT: 0) ?? .current)
    private static let yymmFmt = make("yy/MM", tz: TimeZone(secondsFromGMT: 0) ?? .current)

    static func hm(_ date: Date = Date()) -> String { lock.lock(); defer { lock.unlock() }; return hmFmt.string(from: date) }
    static func hms(_ date: Date = Date()) -> String { lock.lock(); defer { lock.unlock() }; return hmsFmt.string(from: date) }
    static func ymd(_ date: Date = Date()) -> String { lock.lock(); defer { lock.unlock() }; return ymdFmt.string(from: date) }
    static func ymdShanghai(_ date: Date = Date()) -> String { lock.lock(); defer { lock.unlock() }; return ymdShFmt.string(from: date) }
    static func ymdCompactShanghai(_ date: Date = Date()) -> String { lock.lock(); defer { lock.unlock() }; return ymdCompactShFmt.string(from: date) }
    static func ymdUTC(_ date: Date = Date()) -> String { lock.lock(); defer { lock.unlock() }; return ymdUTCFmt.string(from: date) }
    static func ymdHm(_ date: Date = Date()) -> String { lock.lock(); defer { lock.unlock() }; return ymdHmFmt.string(from: date) }
    static func ymdHms(_ date: Date = Date()) -> String { lock.lock(); defer { lock.unlock() }; return ymdHmsFmt.string(from: date) }
    static func ymdHmsShanghai(_ date: Date = Date()) -> String { lock.lock(); defer { lock.unlock() }; return ymdHmsShFmt.string(from: date) }
    static func mmdd(_ date: Date) -> String { lock.lock(); defer { lock.unlock() }; return mmddFmt.string(from: date) }
    static func yymm(_ date: Date) -> String { lock.lock(); defer { lock.unlock() }; return yymmFmt.string(from: date) }
}

enum FastCalendar {
    static let shanghaiTZ: TimeZone = TimeZone(identifier: "Asia/Shanghai") ?? TimeZone(secondsFromGMT: 8 * 3600) ?? .current
    static let nyTZ: TimeZone = TimeZone(identifier: "America/New_York") ?? TimeZone(secondsFromGMT: -5 * 3600) ?? .current
    static let utcTZ: TimeZone = TimeZone(secondsFromGMT: 0) ?? .current

    static let utcISO8601: Calendar = {
        var c = Calendar(identifier: .iso8601)
        c.timeZone = utcTZ
        return c
    }()

    static let utcGregorian: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = utcTZ
        return c
    }()

    static let shanghaiGregorian: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = shanghaiTZ
        return c
    }()

    static let nyGregorian: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = nyTZ
        return c
    }()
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
        // GC-001: Keep DateFormatter access strictly inside lock (or fast integer parse) to prevent multi-thread crash
        let d: Date
        if s.count >= 10, let parsed = ymd.date(from: String(s.prefix(10))) {
            d = parsed
        } else if s.count == 7, let parsed = ym.date(from: s) {
            d = parsed
        } else {
            d = .distantPast
        }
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

    /// Chart series are chronological. Ties select the earlier sample.
    func closestChartIndex(to date: Date) -> Int? {
        guard !isEmpty else { return nil }
        var low = 0, high = count - 1
        while low < high {
            let mid = low + (high - low) / 2
            if self[mid].date < date { low = mid + 1 } else { high = mid }
        }
        if low > 0 && abs(self[low - 1].date.timeIntervalSince(date)) <= abs(self[low].date.timeIntervalSince(date)) {
            return low - 1
        }
        return low
    }

    func sliced(_ range: TimeRange) -> [TimePoint] {
        guard let d = range.days, let lastDate = last?.date else { return self }
        let cut = lastDate.addingTimeInterval(-Double(d) * 86400.0)
        let sub = filter { $0.date >= cut }
        return sub.count >= 2 ? sub : self
    }

    // Chart input is chronological. Find the window without materializing thousands of off-screen points.
    func chartSamples(in range: TimeRange, maxPoints: Int) -> [TimePoint] {
        guard let days = range.days, let end = last?.date else { return renderSampled(maxPoints: maxPoints) }
        let cut = end.addingTimeInterval(-Double(days) * 86400)
        var lower = 0, upper = count
        while lower < upper {
            let mid = lower + (upper - lower) / 2
            if self[mid].date < cut { lower = mid + 1 } else { upper = mid }
        }
        return renderSampled(maxPoints: maxPoints, startingAt: count - lower >= 2 ? lower : 0)
    }

    func renderSampled(maxPoints: Int = 220) -> [TimePoint] {
        renderSampled(maxPoints: maxPoints, startingAt: 0)
    }

    private func renderSampled(maxPoints: Int, startingAt start: Int) -> [TimePoint] {
        let length = count - start
        guard length > maxPoints, maxPoints >= 10 else { return start == 0 ? self : Array(self[start...]) }
        let strideVal = Double(length - 1) / Double(maxPoints - 1)
        var out: [TimePoint] = []
        out.reserveCapacity(maxPoints)
        for i in 0..<maxPoints {
            let idx = Swift.min(count - 1, start + Int((Double(i) * strideVal).rounded()))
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
        out.reserveCapacity(count - window + 1)
        var sum = 0.0
        for i in 0..<count {
            sum += self[i].value
            if i >= window { sum -= self[i - window].value }
            if i >= window - 1 { out.append(TimePoint(dateStr: self[i].dateStr, value: sum / Double(window), date: self[i].date)) }
        }
        return out
    }

    func bollingerBands(window: Int = 20, k: Double = 2.0) -> [BollingerPoint] {
        guard window >= 3, count >= window else { return [] }
        var out: [BollingerPoint] = []
        out.reserveCapacity(count - window + 1)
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
        guard let firstPt = first, let lastPt = last else { return nil }
        let spanDays = Swift.max(1.0, (lastPt.date.timeIntervalSince(firstPt.date)) / 86400.0)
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

    private static let cnCalendar: Calendar? = {
        guard let tz = TimeZone(identifier: "Asia/Shanghai") else { return nil }
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = tz
        return cal
    }()

    private static let nyCalendar: Calendar? = {
        guard let tz = TimeZone(identifier: "America/New_York") else { return nil }
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = tz
        return cal
    }()

    static func currentSessions(now: Date = Date()) -> [MarketSessionStatus] {
        var result: [MarketSessionStatus] = []
        if let cal = cnCalendar {
            let c = cal.dateComponents([.weekday, .hour, .minute], from: now)
            let isWd = (2...6).contains(c.weekday ?? 1)
            let mins = (c.hour ?? 0) * 60 + (c.minute ?? 0)
            let cnOpen = isWd && ((mins >= 570 && mins <= 690) || (mins >= 780 && mins <= 900))
            let hkOpen = isWd && ((mins >= 570 && mins <= 720) || (mins >= 780 && mins <= 960))
            result.append(MarketSessionStatus(id: "cn", name: "A股", isOpen: cnOpen, statusText: cnOpen ? "盘中" : "休市"))
            result.append(MarketSessionStatus(id: "hk", name: "港股", isOpen: hkOpen, statusText: hkOpen ? "盘中" : "休市"))
        }
        if let cal = nyCalendar {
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
    case above
    case below
    case pctUp
    case pctDown
    case valTempBelow
    case valTempAbove
    case quantScoreAbove
    case rsiOversold
    case rsiOverbought
    case regimeBreadthBelow

    var id: String { rawValue }
    var symbol: String {
        switch self {
        case .above:              return "≥"
        case .below:              return "≤"
        case .pctUp:              return "日涨≥"
        case .pctDown:            return "日跌≤"
        case .valTempBelow:       return "温度≤"
        case .valTempAbove:       return "温度≥"
        case .quantScoreAbove:    return "量化≥"
        case .rsiOversold:        return "RSI≤"
        case .rsiOverbought:      return "RSI≥"
        case .regimeBreadthBelow: return "宽度≤"
        }
    }
    var label: String {
        switch self {
        case .above:              return "涨超 / ≥"
        case .below:              return "跌破 / ≤"
        case .pctUp:              return "日涨幅 ≥ %"
        case .pctDown:            return "日跌幅 ≤ -%"
        case .valTempBelow:       return "估值温度 ≤ °"
        case .valTempAbove:       return "估值温度 ≥ °"
        case .quantScoreAbove:    return "量化评分 ≥ 分"
        case .rsiOversold:        return "RSI超卖 ≤"
        case .rsiOverbought:      return "RSI超买 ≥"
        case .regimeBreadthBelow: return "全A宽度 ≤ %"
        }
    }
    var isPctCondition: Bool { self == .pctUp || self == .pctDown }
    var isValuationCondition: Bool { self == .valTempBelow || self == .valTempAbove }
    var isQuantCondition: Bool { self == .quantScoreAbove }
    var isRsiCondition: Bool { self == .rsiOversold || self == .rsiOverbought }
    var isRegimeCondition: Bool { self == .regimeBreadthBelow }

    func displayUnit(defaultUnit: String) -> String {
        if isPctCondition || isRegimeCondition { return "%" }
        if isValuationCondition { return "°" }
        if isQuantCondition { return "分" }
        if isRsiCondition { return "" }
        return defaultUnit
    }
}

struct DCAPlanItem: Identifiable, Codable, Hashable {
    var id: String = UUID().uuidString
    var code: String
    var name: String
    var etfSymbol: String = ""
    var baseMonthlyAmount: Double
    var frequencyRaw: String = "每月"
    var riskProfileRaw: String = "均衡标准"
    var paydayDay: Int = 15
    var enabled: Bool = true
    var totalExecutedCount: Int = 0
    var totalExecutedAmount: Double = 0
    var lastExecutedDate: String = ""

    init(
        id: String = UUID().uuidString,
        code: String,
        name: String,
        etfSymbol: String = "",
        baseMonthlyAmount: Double,
        frequencyRaw: String = "每月",
        riskProfileRaw: String = "均衡标准",
        paydayDay: Int = 15,
        enabled: Bool = true,
        totalExecutedCount: Int = 0,
        totalExecutedAmount: Double = 0,
        lastExecutedDate: String = ""
    ) {
        self.id = id
        self.code = code
        self.name = name
        self.etfSymbol = etfSymbol
        self.baseMonthlyAmount = baseMonthlyAmount
        self.frequencyRaw = frequencyRaw
        self.riskProfileRaw = riskProfileRaw
        self.paydayDay = paydayDay
        self.enabled = enabled
        self.totalExecutedCount = totalExecutedCount
        self.totalExecutedAmount = totalExecutedAmount
        self.lastExecutedDate = lastExecutedDate
    }

    private enum CodingKeys: String, CodingKey {
        case id, code, name, etfSymbol, baseMonthlyAmount, frequencyRaw, riskProfileRaw
        case paydayDay, enabled, totalExecutedCount, totalExecutedAmount, lastExecutedDate
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = (try? c.decodeIfPresent(String.self, forKey: .id)) ?? UUID().uuidString
        self.code = try c.decode(String.self, forKey: .code)
        self.name = (try? c.decodeIfPresent(String.self, forKey: .name)) ?? self.code
        self.etfSymbol = (try? c.decodeIfPresent(String.self, forKey: .etfSymbol)) ?? ""
        self.baseMonthlyAmount = try c.decode(Double.self, forKey: .baseMonthlyAmount)
        self.frequencyRaw = (try? c.decodeIfPresent(String.self, forKey: .frequencyRaw)) ?? "每月"
        self.riskProfileRaw = (try? c.decodeIfPresent(String.self, forKey: .riskProfileRaw)) ?? "均衡标准"
        self.paydayDay = (try? c.decodeIfPresent(Int.self, forKey: .paydayDay)) ?? 15
        self.enabled = (try? c.decodeIfPresent(Bool.self, forKey: .enabled)) ?? true
        self.totalExecutedCount = (try? c.decodeIfPresent(Int.self, forKey: .totalExecutedCount)) ?? 0
        self.totalExecutedAmount = (try? c.decodeIfPresent(Double.self, forKey: .totalExecutedAmount)) ?? 0
        self.lastExecutedDate = (try? c.decodeIfPresent(String.self, forKey: .lastExecutedDate)) ?? ""
    }
}

struct DCAExecutionRecord: Identifiable, Codable, Hashable {
    var id: String = UUID().uuidString
    var planId: String
    var code: String
    var name: String
    var date: String
    var amount: Double
    var temperature: Double
    var multiplier: Double
    var note: String = ""

    init(
        id: String = UUID().uuidString,
        planId: String,
        code: String,
        name: String,
        date: String,
        amount: Double,
        temperature: Double,
        multiplier: Double,
        note: String = ""
    ) {
        self.id = id
        self.planId = planId
        self.code = code
        self.name = name
        self.date = date
        self.amount = amount
        self.temperature = temperature
        self.multiplier = multiplier
        self.note = note
    }

    private enum CodingKeys: String, CodingKey {
        case id, planId, code, name, date, amount, temperature, multiplier, note
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = (try? c.decodeIfPresent(String.self, forKey: .id)) ?? UUID().uuidString
        self.planId = (try? c.decodeIfPresent(String.self, forKey: .planId)) ?? ""
        self.code = (try? c.decodeIfPresent(String.self, forKey: .code)) ?? ""
        self.name = (try? c.decodeIfPresent(String.self, forKey: .name)) ?? ""
        self.date = (try? c.decodeIfPresent(String.self, forKey: .date)) ?? ""
        self.amount = (try? c.decodeIfPresent(Double.self, forKey: .amount)) ?? 0
        self.temperature = (try? c.decodeIfPresent(Double.self, forKey: .temperature)) ?? 50
        self.multiplier = (try? c.decodeIfPresent(Double.self, forKey: .multiplier)) ?? 1.0
        self.note = (try? c.decodeIfPresent(String.self, forKey: .note)) ?? ""
    }
}

struct AlertTriggerRecord: Identifiable, Hashable, Codable {
    var id: String = UUID().uuidString
    var alertId: String
    var assetId: String
    var symbol: String
    var assetTitle: String
    var market: String
    var conditionText: String
    var actualText: String
    var note: String
    var timestamp: Double
    var deliveredSystemNotification: Bool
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
    var market: String = "MACRO"
    var symbol: String = ""
    var createdAt: String = ""
    var cooldownMinutes: Int = 240 // 0=仅一次(触发后需手动重置), 60=1h, 240=4h, 1440=每日一次
    var lastTriggeredAt: Double = 0
    var triggerCount: Int = 0

    init(
        id: String = UUID().uuidString,
        assetId: String,
        assetTitle: String,
        unit: String,
        condition: AlertCondition,
        threshold: Double,
        enabled: Bool = true,
        note: String = "",
        market: String = "MACRO",
        symbol: String = "",
        createdAt: String = "",
        cooldownMinutes: Int = 240,
        lastTriggeredAt: Double = 0,
        triggerCount: Int = 0
    ) {
        self.id = id
        self.assetId = assetId
        self.assetTitle = assetTitle
        self.unit = unit
        self.condition = condition
        self.threshold = threshold
        self.enabled = enabled
        self.note = note
        self.market = market
        self.symbol = symbol
        self.createdAt = createdAt
        self.cooldownMinutes = cooldownMinutes
        self.lastTriggeredAt = lastTriggeredAt
        self.triggerCount = triggerCount
    }

    private enum CodingKeys: String, CodingKey {
        case id, assetId, assetTitle, unit, condition, threshold, enabled, note, market, symbol, createdAt
        case cooldownMinutes, lastTriggeredAt, triggerCount
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = (try? c.decodeIfPresent(String.self, forKey: .id)) ?? UUID().uuidString
        self.assetId = (try? c.decodeIfPresent(String.self, forKey: .assetId)) ?? ""
        self.assetTitle = (try? c.decodeIfPresent(String.self, forKey: .assetTitle)) ?? ""
        self.unit = (try? c.decodeIfPresent(String.self, forKey: .unit)) ?? ""
        self.condition = (try? c.decodeIfPresent(AlertCondition.self, forKey: .condition)) ?? .above
        self.threshold = (try? c.decodeIfPresent(Double.self, forKey: .threshold)) ?? 0
        self.enabled = (try? c.decodeIfPresent(Bool.self, forKey: .enabled)) ?? true
        self.note = (try? c.decodeIfPresent(String.self, forKey: .note)) ?? ""
        self.market = (try? c.decodeIfPresent(String.self, forKey: .market)) ?? "MACRO"
        self.symbol = (try? c.decodeIfPresent(String.self, forKey: .symbol)) ?? ""
        self.createdAt = (try? c.decodeIfPresent(String.self, forKey: .createdAt)) ?? ""
        self.cooldownMinutes = (try? c.decodeIfPresent(Int.self, forKey: .cooldownMinutes)) ?? 240
        self.lastTriggeredAt = (try? c.decodeIfPresent(Double.self, forKey: .lastTriggeredAt)) ?? 0
        self.triggerCount = (try? c.decodeIfPresent(Int.self, forKey: .triggerCount)) ?? 0
    }

    func canNotifyNow(now: Double = Date().timeIntervalSince1970) -> Bool {
        if lastTriggeredAt <= 0 { return true }
        if cooldownMinutes == 0 { return false }
        return (now - lastTriggeredAt) >= Double(max(1, cooldownMinutes)) * 60
    }

    func isTriggered(currentValue: Double?) -> Bool {
        isTriggered(currentValue: currentValue, dayPct: nil, valTemp: nil, quantScore: nil)
    }

    func isTriggered(currentValue: Double?, dayPct: Double?) -> Bool {
        isTriggered(currentValue: currentValue, dayPct: dayPct, valTemp: nil, quantScore: nil)
    }

    func isTriggered(currentValue: Double?, dayPct: Double?, valTemp: Double?, quantScore: Double?, rsi14: Double? = nil, marketBreadth: Double? = nil) -> Bool {
        guard enabled else { return false }
        switch condition {
        case .above:
            guard let v = currentValue, v.isFinite else { return false }
            return v >= threshold
        case .below:
            guard let v = currentValue, v.isFinite else { return false }
            return v <= threshold
        case .pctUp:
            guard let p = dayPct, p.isFinite else { return false }
            return p >= abs(threshold)
        case .pctDown:
            guard let p = dayPct, p.isFinite else { return false }
            return p <= -abs(threshold)
        case .valTempBelow:
            guard let t = valTemp, t.isFinite else { return false }
            return t <= threshold
        case .valTempAbove:
            guard let t = valTemp, t.isFinite else { return false }
            return t >= threshold
        case .quantScoreAbove:
            guard let q = quantScore, q.isFinite else { return false }
            return q >= threshold
        case .rsiOversold:
            guard let r = rsi14, r.isFinite else { return false }
            return r <= threshold
        case .rsiOverbought:
            guard let r = rsi14, r.isFinite else { return false }
            return r >= threshold
        case .regimeBreadthBelow:
            guard let b = marketBreadth, b.isFinite else { return false }
            return b <= threshold
        }
    }
}

// MARK: - 全宇宙万能自选模型（支持 45宏观 / 5,504 A股 / 2,041 ETF / 63估值指数 / 527全球 / 128行业概念）

enum WatchAssetKind: String, CaseIterable, Identifiable, Codable {
    case catalog = "宏观跨资产"
    case stock = "A股个股"
    case etf = "场内ETF"
    case valuation = "指数估值"
    case global = "全球旗舰"
    case sector = "行业概念"

    var id: String { rawValue }

    var shortLabel: String {
        switch self {
        case .catalog:   return "宏观"
        case .stock:     return "A股"
        case .etf:       return "ETF"
        case .valuation: return "估值"
        case .global:    return "全球"
        case .sector:    return "板块"
        }
    }

    var icon: String {
        switch self {
        case .catalog:   return "waveform.path.ecg"
        case .stock:     return "chart.line.uptrend.xyaxis"
        case .etf:       return "square.stack.3d.up.fill"
        case .valuation: return "gauge.with.dots.needle.33percent"
        case .global:    return "globe.asia.australia.fill"
        case .sector:    return "chart.bar.xaxis"
        }
    }
}

struct UniversalWatchItem: Identifiable, Hashable, Codable {
    var kind: WatchAssetKind
    var key: String        // catalog id / stock symbol / etf symbol / eva code / global symbol / sector name
    var title: String
    var subtitle: String = ""
    var market: String = "CN"
    var currency: String = "¥"
    var extraCode: String = ""
    var isConcept: Bool = false

    var id: String { "\(kind.rawValue):\(key)" }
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
    var cnEconomy: CNEconomyPack?
    var fed: FedPack
    var markets: MarketsPack
    var ohlcv: [String: [OHLCVBar]]?
    var capital: CapitalPack
    var correlation: CorrelationPack
    var eva: EvaPack
    var quant: QuantPack?
}

struct OHLCVBar: Identifiable, Hashable, Codable {
    let dateStr: String
    let open: Double
    let high: Double
    let low: Double
    let close: Double
    let volume: Double
    let date: Date

    var id: String { dateStr }
    var isUp: Bool { close >= open }

    init(dateStr: String, open: Double, high: Double, low: Double, close: Double, volume: Double) {
        self.dateStr = dateStr
        self.open = open
        self.high = high
        self.low = low
        self.close = close
        self.volume = volume
        self.date = DateParse.parse(dateStr)
    }

    init(from decoder: Decoder) throws {
        var c = try decoder.unkeyedContainer()
        let ds = try c.decode(String.self)
        let o = try c.decode(Double.self)
        let h = try c.decode(Double.self)
        let l = try c.decode(Double.self)
        let cl = try c.decode(Double.self)
        let v = (try? c.decode(Double.self)) ?? 0.0
        self.init(dateStr: ds, open: o, high: h, low: l, close: cl, volume: v)
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.unkeyedContainer()
        try c.encode(dateStr)
        try c.encode(open)
        try c.encode(high)
        try c.encode(low)
        try c.encode(close)
        try c.encode(volume)
    }
}

struct MACDPoint: Identifiable {
    let dateStr: String
    let date: Date
    let dif: Double
    let dea: Double
    let hist: Double
    var id: String { dateStr }
}

struct KDJPoint: Identifiable {
    let dateStr: String
    let date: Date
    let k: Double
    let d: Double
    let j: Double
    var id: String { dateStr }
}

extension Array where Element == OHLCVBar {
    func macdSeries() -> [MACDPoint] {
        guard count >= 26 else { return [] }
        // Stream both EMAs and the signal in the original arithmetic order.
        let fast = 2.0 / 13.0, slow = 2.0 / 27.0, signal = 2.0 / 10.0
        var e12 = self[0].close, e26 = e12, dea = 0.0
        var out: [MACDPoint] = []
        out.reserveCapacity(count)
        for i in indices {
            let bar = self[i]
            if i > 0 {
                e12 = fast * bar.close + (1 - fast) * e12
                e26 = slow * bar.close + (1 - slow) * e26
            }
            let dif = e12 - e26
            dea = signal * dif + (1 - signal) * dea
            out.append(MACDPoint(dateStr: bar.dateStr, date: bar.date, dif: dif, dea: dea, hist: (dif - dea) * 2.0))
        }
        return out
    }

    func rsiSeries(period: Int = 14) -> [TimePoint] {
        guard period > 0, count > period else { return [] }
        var out: [TimePoint] = []
        out.reserveCapacity(count - period)
        var avgG = 0.0, avgL = 0.0
        for i in 1...period {
            let diff = self[i].close - self[i - 1].close
            avgG += Swift.max(diff, 0); avgL += Swift.max(-diff, 0)
        }
        avgG /= Double(period); avgL /= Double(period)
        func calc(_ g: Double, _ l: Double) -> Double { l < 1e-9 ? (g > 0 ? 100 : 50) : (100 - 100 / (1 + g / l)) }
        out.append(TimePoint(dateStr: self[period].dateStr, value: calc(avgG, avgL), date: self[period].date))
        for i in (period + 1)..<count {
            let diff = self[i].close - self[i - 1].close
            avgG = (avgG * Double(period - 1) + Swift.max(diff, 0)) / Double(period)
            avgL = (avgL * Double(period - 1) + Swift.max(-diff, 0)) / Double(period)
            out.append(TimePoint(dateStr: self[i].dateStr, value: calc(avgG, avgL), date: self[i].date))
        }
        return out
    }

    func kdjSeries(period: Int = 9) -> [KDJPoint] {
        guard period > 0, count >= period else { return [] }
        var out: [KDJPoint] = []
        out.reserveCapacity(count - period + 1)
        var k = 50.0, d = 50.0
        for i in (period - 1)..<count {
            let start = i - period + 1
            var lo = self[start].low, hi = self[start].high
            for j in (start + 1)..<(i + 1) {
                lo = Swift.min(lo, self[j].low)
                hi = Swift.max(hi, self[j].high)
            }
            let rsv = hi > lo ? ((self[i].close - lo) / (hi - lo) * 100.0) : 50.0
            k = (2.0 / 3.0) * k + (1.0 / 3.0) * rsv
            d = (2.0 / 3.0) * d + (1.0 / 3.0) * k
            let j = 3.0 * k - 2.0 * d
            out.append(KDJPoint(dateStr: self[i].dateStr, date: self[i].date, k: k, d: d, j: j))
        }
        return out
    }

    func closePoints() -> [TimePoint] {
        map { TimePoint(dateStr: $0.dateStr, value: $0.close, date: $0.date) }
    }

    // MARK: - 机构级量化技术面指标套件（EMA / Wilder ADX / ATR / MFI / OBV / 布林 %B / 线性回归 R² / 背离与形态）

    func emaSeries(period: Int) -> [Double] {
        guard period >= 2, !isEmpty else { return map(\.close) }
        let closes = map(\.close)
        let alpha = 2.0 / Double(period + 1)
        var out: [Double] = []
        out.reserveCapacity(closes.count)
        var prev = closes[0]
        out.append(prev)
        for v in closes.dropFirst() {
            prev = alpha * v + (1.0 - alpha) * prev
            out.append(prev)
        }
        return out
    }

    func bollingerStats(window: Int = 20, k: Double = 2.0) -> (percentB: Double, bandwidthPct: Double) {
        guard window > 0, count >= window else { return (0.5, 0) }
        let tail: [Double] = suffix(window).map { $0.close }
        let denom = Double(window)
        let mean: Double = tail.reduce(0.0, +) / denom
        var sumSq: Double = 0.0
        for x in tail {
            let diff = x - mean
            sumSq += diff * diff
        }
        let sd: Double = sqrt(sumSq / denom)
        let upper: Double = mean + k * sd
        let lower: Double = mean - k * sd
        let cur: Double = tail.last ?? mean
        let bandWidth: Double = upper - lower
        let pctB: Double = bandWidth > 1e-9 ? ((cur - lower) / bandWidth) : 0.5
        let bw: Double = mean > 1e-9 ? (bandWidth / mean * 100.0) : 10.0
        return (pctB, bw)
    }

    func linearRegressionTrend(window: Int = 20) -> (slopePctPerDay: Double, rSquared: Double) {
        let w = Swift.min(window, count)
        guard w >= 5 else { return (0, 0) }
        let ys = Array(suffix(w)).map(\.close)
        let n = Double(w)
        let meanX = (n - 1.0) / 2.0
        let meanY = ys.reduce(0, +) / n
        guard abs(meanY) > 1e-9 else { return (0, 0) }
        var sxy = 0.0, sxx = 0.0, syy = 0.0
        for i in 0..<w {
            let dx = Double(i) - meanX
            let dy = ys[i] - meanY
            sxy += dx * dy; sxx += dx * dx; syy += dy * dy
        }
        guard sxx > 1e-9 else { return (0, 0) }
        let slope = sxy / sxx
        let r2 = syy > 1e-9 ? Swift.min(1.0, Swift.max(0.0, (sxy * sxy) / (sxx * syy))) : 0.0
        return ((slope / meanY) * 100.0, r2)
    }


}

struct CNEconomyPack: Codable {
    var updated: String
    var cpiYoy: [TimePoint]
    var cpiMom: [TimePoint]
    var ppiYoy: [TimePoint]
    var cpiPpiSpread: [TimePoint]
    var pmiMfg: [TimePoint]
    var pmiNonMfg: [TimePoint]
    var lpr1y: [TimePoint]
    var lpr5y: [TimePoint]
    var shiborOn: [TimePoint]?
    var gdpYoy: [TimePoint]?
    var newLoans: [TimePoint]?
    var forexReserve: [TimePoint]?
    var exportYoy: [TimePoint]?
    var importYoy: [TimePoint]?
    var retailYoy: [TimePoint]?
    var faiYoy: [TimePoint]?
}

struct NewsWireItem: Identifiable, Hashable, Codable {
    let id: String
    let time: String
    let title: String
    let body: String
    let category: String
    let important: Bool
    let linkedAsset: String
    var source: String? = nil
    var dataMetricTag: String? = nil
}

struct LiveQuotePatch: Hashable {
    let price: Double
    let pct: Double
    let prevClose: Double
    let updatedAt: Date
    let shanghaiDay: String

    init(price: Double, pct: Double, prevClose: Double = 0, updatedAt: Date) {
        self.price = price
        self.pct = pct
        self.prevClose = prevClose
        self.updatedAt = updatedAt
        self.shanghaiDay = FastDateFmt.ymdShanghai(updatedAt)
    }
}

struct TitanFlowPack: Codable {
    var updated: String
    var industriesAll: [TitanSectorRow]
    var concepts: [TitanSectorRow]
    var stockInflow: [StockFlowRow]
    var stockOutflow: [StockFlowRow]
    var hkTop10: [HKTop10Row]
}

struct TitanSectorRow: Identifiable, Codable {
    var id: String { code + name }
    var code: String
    var name: String
    var pct: Double
    var netYi: Double
    var netPct: Double
    var leadStock: String?
    var leadPct: Double?
}

struct StockFlowRow: Identifiable, Codable {
    var id: String { code }
    var code: String
    var name: String
    var price: Double
    var pct: Double
    var netYi: Double
    var amountYi: Double
    var mainRatio: Double
}

struct HKTop10Row: Identifiable, Codable {
    var id: String { code }
    var date: String
    var code: String
    var name: String
    var price: Double
    var pct: Double
    var netBuyYi: Double
    var buyYi: Double
    var sellYi: Double
    var dealYi: Double
}

struct QuantPack: Codable {
    var updated: String
    var signals: [QuantSignalRow]
    var regimeStats: RegimeStatsPack
    var playbook: [PlaybookChapter]
}

struct QuantSignalRow: Identifiable, Codable {
    var id: String
    var name: String
    var category: String
    var price: Double
    var unit: String
    var digits: Int
    var date: String
    var chg1d: Double
    var chg20d: Double
    var chg60d: Double
    var ytd: Double
    var rsi14: Double
    var macdDif: Double
    var macdDea: Double
    var macdHist: Double
    var ma20Diff: Double
    var ma60Diff: Double
    var dd52w: Double
    var annVol: Double?
    var sharpe: Double?
    var trendScore: Int
    var signalTag: String
}

struct RegimeStatsPack: Codable {
    var currentRegime: String
    var clockX: Double
    var clockY: Double
    var advice: String
    var regimes: [RegimeBucketRow]
}

struct RegimeBucketRow: Identifiable, Codable {
    var id: String { regime }
    var regime: String
    var isCurrent: Bool
    var days: Int
    var assets: [RegimeAssetStat]
}

struct RegimeAssetStat: Identifiable, Codable {
    var id: String
    var name: String
    var avgRet60d: Double
    var winRate: Double
    var samples: Int
}

struct PlaybookChapter: Identifiable, Codable {
    var id: String
    var cat: String
    var title: String
    var summary: String
    var keyRule: String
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
    var extraSeries: [String: SeriesPack]?
}

struct CapitalPack: Codable {
    var breadth: BreadthPack
    var sectorFlow: SectorFlowPack
    var southbound: SouthboundPack
    var margin: MarginPack
    var etf: EtfPack
    var fundInd: FundIndPack
    var chips: ChipsPack
    var titanFlow: TitanFlowPack?
}

struct BreadthPack: Codable {
    var turnoverYi: Double
    var up: Int
    var down: Int
    var flat: Int
    var limitUp: Int?
    var limitDown: Int?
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
    var peAsOf: String? = nil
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

// 只使用交易当日或此前披露的估值。月度数据视为月末观测，次月才能使用。
enum HistoricalSampling {
    static func values(_ points: [TimePoint], on dates: [String]) -> [Double?] {
        let data = points.filter { $0.value > 0 && $0.value.isFinite && $0.dateStr.count >= 7 }
            .sorted { $0.dateStr < $1.dateStr }
        var index = 0
        var last: Double?
        return dates.map { day in
            while index < data.count {
                let point = data[index]
                let key = point.dateStr.count == 7 ? point.dateStr + "-32" : point.dateStr
                if key > day { break }
                last = point.value
                index += 1
            }
            return last
        }
    }

    static func samples(_ bars: [OHLCVBar], weeks: Int) -> [OHLCVBar] {
        let cal = FastCalendar.utcISO8601
        var out: [OHLCVBar] = []
        var lastBucket: Int?
        for b in bars where b.close.isFinite && b.close > 0 {
            let bucket: Int
            if weeks == 0 {
                bucket = cal.component(.year, from: b.date) * 12 + cal.component(.month, from: b.date)
            } else {
                let sinceMonday = b.date.timeIntervalSinceReferenceDate / 86400
                bucket = Int(floor(sinceMonday / Double(7 * weeks)))
            }
            if bucket == lastBucket { out[out.count - 1] = b }
            else { out.append(b); lastBucket = bucket }
        }
        return out
    }
}

/// 将计划日历与交易时钟统一到北京时间。双周以 1970 年首个周一为锚点。
enum PlanCalendar {
    static func period(_ date: String, frequency: String) -> Int? {
        let fields = date.prefix(10).split(separator: "-").compactMap { Int($0) }
        guard fields.count == 3 else { return nil }
        let cal = FastCalendar.utcGregorian
        let dc = DateComponents(year: fields[0], month: fields[1], day: fields[2])
        guard dc.isValidDate(in: cal), let stamp = cal.date(from: dc) else { return nil }
        if frequency == "每月" { return fields[0] * 12 + fields[1] }
        let days = Int(stamp.timeIntervalSince1970 / 86400) - 4
        return days / (frequency == "双周" ? 14 : 7)
    }

    static func completed(_ plan: DCAPlanItem, today: String) -> Bool {
        guard let last = period(plan.lastExecutedDate, frequency: plan.frequencyRaw) else { return false }
        return last == period(today, frequency: plan.frequencyRaw)
    }

    /// 对整个组合同时恢复目标权重，买卖双边按成交额收取费用。
    static func rebalance(_ values: [Double], weights: [Double], fee: Double) -> [Double]? {
        let gross = values.reduce(0,+)
        guard gross > 0, values.count == weights.count, (0..<1).contains(fee),
              abs(weights.reduce(0,+)-1) < 1e-8,
              values.indices.contains(where: { abs(values[$0]/gross - weights[$0]) >= 0.03 }) else { return nil }
        var net = gross
        for _ in 0..<16 {
            var traded = 0.0
            for idx in values.indices { traded += abs(values[idx] - net * weights[idx]) }
            net = gross - traded * fee
        }
        return weights.map { $0 * net }
    }
}


// Only for positive market prices. Never apply to rates, spreads, flows or earnings.
enum MarketPriceGuard {
    static let mainlandIndices: Set<String> = ["sh000300", "sh000001", "sh000510", "bj899050", "sz399006", "sh000688", "sh000698", "sz399303", "sh000016", "sz399001", "sh000905", "sh000852", "sh000922", "sh000993", "sz399417", "sz399967", "sz399997", "sh000932", "sz399989", "sh000991", "sz399975"]
    // The batch endpoint uses usNDX; the historical endpoint uses us.NDX.
    static func quoteKey(_ symbol: String) -> String {
        switch symbol.lowercased() {
        case "us.ndx": return "usNDX"
        case "us.inx": return "usINX"
        case "us.dji": return "usDJI"
        default: return symbol
        }
    }

    static func matchesQuote(_ key: String, response: String) -> Bool {
        let expected = String(key.dropFirst(2)).lowercased()
        guard !expected.isEmpty else { return false }
        let actual = response.lowercased()
        if actual == expected { return true }
        guard key.lowercased().hasPrefix("us") else { return false }
        if ["ndx", "inx", "dji"].contains(expected) { return actual == "." + expected }
        return ["oq", "n", "a"].contains { actual == expected + "." + $0 }
    }

    static func coherent(price: Double, previous: Double, change: Double, id: String) -> Bool {
        guard price.isFinite, price > 0, previous.isFinite, previous >= 0,
              change.isFinite, change > -100 else { return false }
        if isIndex(id) && (previous == 0 || !accepts(price, relativeTo: previous, id: id)) { return false }
        if previous == 0 { return true }
        return abs((price / previous - 1) * 100 - change) <= 0.15
    }

    static let indexQuotes = ["NDX":"nasdaq", "SPX":"usINX", "DJIA":"usDJI", "HSI":"hkHSI", "000300":"hs300"]
    static let core: [String: WritableKeyPath<MarketsPack, SeriesPack>] = [
        "nasdaq": \.nasdaq, "hs300": \.hs300, "gold": \.gold, "silver": \.silver,
        "copper": \.copper, "oil": \.oil, "dxy": \.dxy, "usdcnh": \.usdcnh,
        "jpy": \.jpy, "btc": \.btc, "vix": \.vix, "hyg": \.hyg, "tlt": \.tlt
    ]

    static func isIndex(_ id: String) -> Bool {
        ["nasdaq", "hs300", "usndx", "usinx", "usdji", "hkhsi", "hkhstech"].contains(quoteKey(id).lowercased())
            || mainlandIndices.contains(id)
    }

    static func accepts(_ value: Double, relativeTo prior: Double?, id: String) -> Bool {
        guard value.isFinite, value > 0 else { return false }
        if isIndex(id) && value < 100 { return false }
        guard let prior, prior > 0 else { return true }
        let ratio = value / prior
        if isIndex(id) { return (0.65...1.35).contains(ratio) }
        if ["usdcnh","dxy","jpy","eurusd","audusd","gbpusd"].contains(id) {
            return (0.7...1.3).contains(ratio)
        }
        return (0.33...3.0).contains(ratio)
    }

    static func bars(_ input: [OHLCVBar], id: String, prior: [OHLCVBar], today: String) -> [OHLCVBar] {
        let refs = Dictionary(prior.map { ($0.dateStr, $0.close) }, uniquingKeysWith: { _, last in last })
        var result: [OHLCVBar] = []
        for row in FullHistoryKlineLoader.mergeBars([], input) {
            guard row.dateStr.count == 10, row.dateStr <= today, row.volume.isFinite, row.volume >= 0 else { continue }
            let last = prior.last.flatMap { $0.dateStr < row.dateStr ? $0.close : nil }
            let anchor = refs[row.dateStr] ?? result.last?.close ?? last
            guard accepts(row.close, relativeTo: anchor, id: id),
                  accepts(row.open, relativeTo: row.close, id: id),
                  accepts(row.low, relativeTo: row.close, id: id),
                  accepts(row.high, relativeTo: row.close, id: id) else { continue }
            if isIndex(id), let ref = refs[row.dateStr], row.dateStr < today,
               abs(row.close / ref - 1) > 0.02 { continue }
            result.append(row)
        }
        return result
    }

    static func repair(_ snap: inout V5Snapshot, against base: V5Snapshot?) {
        let today = FastDateFmt.ymdShanghai()
        let ids = Set(core.keys).union(snap.markets.extraSeries?.keys.map { $0 } ?? [])
        for id in ids {
            func pack(_ markets: MarketsPack) -> SeriesPack? {
                if let path = core[id] { return markets[keyPath: path] }
                return markets.extraSeries?[id]
            }
            guard var current = pack(snap.markets) else { continue }
            let reference = base.flatMap { pack($0.markets) }?.series ?? []
            let previous = base?.ohlcv?[id] ?? []
            let raw = snap.ohlcv?[id] ?? []
            let valid = bars(raw, id: id, prior: previous, today: today)
            let combined = FullHistoryKlineLoader.mergeBars(previous, valid)
            if !raw.isEmpty || !previous.isEmpty { snap.ohlcv?[id] = Array(combined.suffix(550)) }
            var values = Dictionary(reference.map { ($0.dateStr, $0.value) }, uniquingKeysWith: { _, v in v })
            for point in current.series where point.dateStr <= today && point.dateStr.count == 10 {
                if id == "nasdaq", let end = reference.last?.dateStr, point.dateStr <= end { continue }
                if isIndex(id), let ref = values[point.dateStr], point.dateStr < today,
                   abs(point.value / ref - 1) > 0.02 { continue }
                if accepts(point.value, relativeTo: values[point.dateStr], id: id) {
                    values[point.dateStr] = point.value
                }
            }
            if isIndex(id) {
                for row in combined { values[row.dateStr] = row.close }
            }
            var clean: [TimePoint] = []
            for day in values.keys.sorted() {
                guard let value = values[day], accepts(value, relativeTo: clean.last?.value, id: id) else { continue }
                clean.append(TimePoint(dateStr: day, value: value))
            }
            current.series = Array(clean.suffix(max(1500, current.series.count)))
            current.updated = clean.last?.dateStr ?? ""
            if let path = core[id] {
                snap.markets[keyPath: path] = current
                snap.markets.extraSeries?.removeValue(forKey: id)
            } else { snap.markets.extraSeries?[id] = current }
        }
        let old = base?.markets.quotes ?? []
        snap.markets.quotes = snap.markets.quotes.compactMap { row in
            let fallback = old.first { $0.code == row.code }
            let id = indexQuotes[row.code] ?? row.code
            let points = core[id].map { snap.markets[keyPath: $0].series } ?? snap.markets.extraSeries?[id]?.series
            let anchor = points?.last?.value ?? fallback?.price
            if !accepts(row.price, relativeTo: anchor, id: id) || !row.pct.isFinite || abs(row.pct) > 65 {
                if let points, let latest = points.last, let pct = points.dayPct {
                    var fixed = row
                    fixed.price = latest.value
                    fixed.pct = pct
                    return fixed
                }
                return fallback
            }
            return row
        }
    }
}
