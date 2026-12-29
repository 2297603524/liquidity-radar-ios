import Foundation

/// One pass in chronological order. Every output at i depends only on bars 0...i.
struct WilderPoint {
    var atr = 0.0
    var plus = 0.0
    var minus = 0.0
    var adx: Double?
}

extension Array where Element == OHLCVBar {
    func researchBars() -> [OHLCVBar] {
        var days: [String: OHLCVBar] = [:]
        for b in self {
            guard b.dateStr.count == 10,
                  b.dateStr.utf8.enumerated().allSatisfy({ i, c in
                      i == 4 || i == 7 ? c == 45 : (48...57).contains(c)
                  }),
                  Self.isTradingDate(b.dateStr),
                  b.low >= 1e-30, b.high.isFinite, b.high < 1e50,
                  b.open >= b.low, b.open <= b.high, b.close >= b.low, b.close <= b.high else { continue }
            let vol = b.volume.isFinite && b.volume > 0 && b.volume < 1e50 ? b.volume : 0
            days[b.dateStr] = vol == b.volume ? b : OHLCVBar(dateStr: b.dateStr, open: b.open,
                high: b.high, low: b.low, close: b.close, volume: vol)
        }
        return days.values.sorted { $0.dateStr < $1.dateStr }
    }

    private static func isTradingDate(_ value: String) -> Bool {
        guard let year = Int(value.prefix(4)), let month = Int(value.dropFirst(5).prefix(2)),
              let day = Int(value.suffix(2)), year >= 1, (1...12).contains(month) else { return false }
        let leap = year % 400 == 0 || (year % 4 == 0 && year % 100 != 0)
        let lengths = [31, leap ? 29 : 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31]
        return day > 0 && day <= lengths[month-1]
    }

    func wilder(period: Int = 14) -> [WilderPoint] {
        var out = [WilderPoint](repeating: WilderPoint(), count: count)
        guard period > 0, count > period else { return out }
        let p = Double(period)
        var tr = 0.0, pos = 0.0, neg = 0.0, initialDX = 0.0
        for i in 1..<count {
            let b = self[i], a = self[i - 1]
            let up = b.high - a.high, down = a.low - b.low
            if i > period {
                tr -= tr / p
                pos -= pos / p
                neg -= neg / p
            }
            tr += Swift.max(b.high, a.close) - Swift.min(b.low, a.close)
            if up > down && up > 0 { pos += up }
            if down > up && down > 0 { neg += down }
            guard i >= period else { continue }
            out[i].atr = tr / p
            out[i].plus = tr > 0 ? 100 * pos / tr : 0
            out[i].minus = tr > 0 ? 100 * neg / tr : 0
            let dx = pos + neg > 0 ? 100 * abs(pos - neg) / (pos + neg) : 0
            if let previous = out[i - 1].adx {
                out[i].adx = (previous * (p - 1) + dx) / p
            } else {
                initialDX += dx
                if i == 2 * period - 1 { out[i].adx = initialDX / p }
            }
        }
        return out
    }
}

struct TechnicalReading {
    let score: Int
    let scores: [Int]
    let weights: [Double]
    let ema20, rsi, hist, percentB, bandwidth, r2: Double
    let mfi: Double?
    let obv: Double
    let priorLow, priorHigh: Double
    let divergence, pattern: String?
    let wilder: WilderPoint
    var bucket: Int { score >= 60 ? 1 : (score <= 40 ? -1 : 0) }
}

struct SignalHistory {
    let count: Int
    let positivePct, medianPct, worstPct: Double?
}

struct QuantResearch {
    static let minimum = 60
    let bars: [OHLCVBar]
    let readings: [TechnicalReading?]

    init(clean bars: [OHLCVBar], wilder: [WilderPoint]) {
        self.bars = bars
        var results = [TechnicalReading?](repeating: nil, count: bars.count)
        guard bars.count >= Self.minimum else { readings = results; return }
        let fast = bars.emaSeries(period: 5), mid = bars.emaSeries(period: 20)
        let slow = bars.emaSeries(period: 60), long = bars.emaSeries(period: 120)
        let macd = bars.macdSeries()
        let rsi = bars.rsiSeries(period: 14).map(\.value)
        let tp = bars.map { ($0.high + $0.low + $0.close) / 3 }
        var peaks: [Int] = [], troughs: [Int] = []

        for i in 18..<bars.count {
            let j = i - 2
            // A pivot becomes observable only after two confirming bars.
            let neighbors = [j - 2, j - 1, j + 1, j + 2]
            if neighbors.allSatisfy({ bars[j].high > bars[$0].high }) { peaks.append(j) }
            if neighbors.allSatisfy({ bars[j].low < bars[$0].low }) { troughs.append(j) }
            guard i >= Self.minimum - 1, let adx = wilder[i].adx else { continue }
            let b = bars[i], px = b.close, dm = wilder[i]
            let scale = max(dm.atr, px * 0.001)
            let recent = Array(bars[(i-19)...i])
            let boll = recent.bollingerStats()
            let reg = recent.linearRegressionTrend()
            let prior = bars[(i-20)..<i]
            let hi = prior.map(\.high).max() ?? px
            let lo = prior.map(\.low).min() ?? px
            let r = rsi[i-14], m = macd[i]
            let trend = min(1, max(0, (adx - 18) / 12))
            func bound(_ x: Double) -> Double { min(1, max(-1, x)) }
            func points(_ x: Double) -> Int { Int((50 + 50 * bound(x)).rounded()) }
            let alignment = 0.35 * bound((px - mid[i]) / (2 * scale)) + 0.25 * bound((fast[i] - mid[i]) / scale)
            let slowTrend = bound((mid[i] - slow[i]) / (3 * scale))
            let longTrend = i >= 119 ? bound((slow[i] - long[i]) / (4 * scale)) : slowTrend
            let ema = alignment + 0.25 * slowTrend + 0.15 * longTrend
            let direction = (dm.plus - dm.minus) / max(1, dm.plus + dm.minus)
            let slope = bound(reg.slopePctPerDay * px / (40 * scale))
            let strength = direction * 0.7 + slope * reg.rSquared * 0.3
            let momentum = 0.55 * bound(m.hist / scale * 2) + 0.3 * bound(m.dif / scale)
                + 0.15 * bound((m.hist - macd[i-1].hist) * 5 / scale)
            let oscillator = 0.55 * bound((r - 50) / 25) + 0.45 * bound((boll.percentB - 0.5) * 2)

            var positive = 0.0, negative = 0.0, signed = 0.0, total = 0.0
            var validVolume = true
            for k in (i-19)...i {
                let v = bars[k].volume
                if v <= 0 { validVolume = false }
                total += v
                if bars[k].close > bars[k-1].close { signed += v }
                if bars[k].close < bars[k-1].close { signed -= v }
                if k > i - 14 {
                    if tp[k] > tp[k-1] { positive += v * tp[k] }
                    if tp[k] < tp[k-1] { negative += v * tp[k] }
                }
            }
            let mfi: Double? = validVolume && positive + negative > 0 ? 100 * positive / (positive + negative) : nil
            let obv = total > 0 ? signed / total : 0
            let volume = 0.5 * bound(obv * 2) + 0.5 * bound(((mfi ?? 50) - 50) / 35)

            func diverges(_ pivots: [Int], high: Bool) -> Bool {
                guard let right = pivots.last, i - right <= 6,
                      let left = pivots.dropLast().last(where: { right - $0 >= 5 }),
                      right - left <= 45 else { return false }
                let diff = rsi[right-14] - rsi[left-14]
                return high ? bars[right].high > bars[left].high && diff < -5
                            : bars[right].low < bars[left].low && diff > 5
            }
            let div = (diverges(troughs, high: false) ? 1 : 0) - (diverges(peaks, high: true) ? 1 : 0)
            let breakout = px > hi ? 1 : (px < lo ? -1 : 0)
            let previous = bars[i-1]
            let bull = b.open <= previous.close && px > previous.open && previous.close < previous.open
            let bear = b.open >= previous.close && px < previous.open && previous.close > previous.open
            let engulf = bull ? 1 : (bear ? -1 : 0)
            let body = abs(px - b.open), spread = b.high - b.low
            let lower = min(b.open, px) - b.low, upper = b.high - max(b.open, px)
            let hammer = lower > 2.1 * body && upper < spread * 0.22 && px < mid[i]
            let star = upper > 2.1 * body && lower < spread * 0.22 && px > mid[i]
            let shadow = hammer ? 1 : (star ? -1 : 0)
            let shadowName: String? = hammer ? "长下影锤子线" : (star ? "长上影流星线" : nil)
            let pattern: String? = breakout != 0 ? (breakout > 0 ? "突破前高" : "跌破前低")
                : (engulf == 0 ? shadowName : (engulf > 0 ? "看涨吞没" : "看跌吞没"))
            let structure = 0.55 * Double(div) + (breakout != 0 ? 0.65 * Double(breakout) : 0.35 * Double(engulf != 0 ? engulf : shadow))
            let scores = [points(ema), points(strength), points(momentum),
                          points(oscillator * (2 * trend - 1)), points(volume), points(structure)]
            let rangeWeights = [15.0, 8, 12, 30, 15, 20]
            let trendWeights = [30.0, 22, 19, 8, 13, 8]
            var weights = rangeWeights.indices.map { rangeWeights[$0] + trend * (trendWeights[$0] - rangeWeights[$0]) }
            if mfi == nil { weights[4] = 0 }
            let sum = weights.reduce(0, +)
            weights = weights.map { $0 / sum }
            var composite = 0.0
            for k in scores.indices { composite += Double(scores[k]) * weights[k] }
            results[i] = TechnicalReading(score: Int(composite.rounded()), scores: scores, weights: weights,
                ema20: mid[i], rsi: r, hist: m.hist, percentB: boll.percentB, bandwidth: boll.bandwidthPct,
                r2: reg.rSquared, mfi: mfi, obv: obv, priorLow: lo, priorHigh: hi,
                divergence: div == 0 ? nil : (div > 0 ? "RSI 底背离" : "RSI 顶背离"), pattern: pattern, wilder: dm)
        }
        readings = results
    }

    // Descriptive event study, independent of the trading simulator. Windows cannot overlap.
    func history(bucket: Int) -> SignalHistory {
        var returns: [Double] = []
        var i = Self.minimum - 1
        while i + 20 < bars.count {
            if readings[i]?.bucket == bucket {
                returns.append(100 * (bars[i+20].close / bars[i+1].open - 1))
                i += 20
            } else { i += 1 }
        }
        returns.sort()
        let n = returns.count
        guard n >= 10 else { return SignalHistory(count: n, positivePct: nil, medianPct: nil, worstPct: nil) }
        let median = (returns[(n-1)/2] + returns[n/2]) / 2
        return SignalHistory(count: n, positivePct: 100 * Double(returns.filter { $0 > 0 }.count) / Double(n),
                             medianPct: median, worstPct: returns.first)
    }
}
