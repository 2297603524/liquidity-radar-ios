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
        if cache.count > 12000 { cache.removeAll(keepingCapacity: true) }
        cache[s] = d
        lock.unlock()
        return d
    }
}

enum TimeRange: String, CaseIterable, Identifiable {
    case m3 = "3M"
    case y1 = "1Y"
    case y3 = "3Y"
    case y5 = "5Y"
    case all = "全部"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .m3:  return "近3月"
        case .y1:  return "近1年"
        case .y3:  return "近3年"
        case .y5:  return "近5年"
        case .all: return "全部"
        }
    }

    var days: Int? {
        switch self {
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

    /// 渲染降采样（仅用于 120Hz 流畅渲染，始终保留首尾及局部极值）
    func renderSampled(maxPoints: Int = 240) -> [TimePoint] {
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
}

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
