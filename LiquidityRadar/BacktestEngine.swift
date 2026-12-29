import Foundation

enum QuantStrategyType: String, CaseIterable, Identifiable {
    case adaptive = "自适应评分"
    case ema10_30 = "EMA 10/30"
    case ma20_60 = "均线 20/60"
    case ma20_120 = "牛熊 20/120"
    case macdZero = "MACD 金叉"
    case rsiMeanRev = "Wilder RSI 回归"
    case bollMeanRev = "布林带均值回归"
    case turtle20 = "海龟 20/10 突破"
    case adxTrend = "ADX 趋势过滤均线"

    var id: String { rawValue }
    var ruleDesc: String {
        switch self {
        case .adaptive:    return "日线评分由 60 分以下升至 ≥60 时买入，降至 ≤45 时退出。触发追踪止损后等待下一次上穿。"
        case .ema10_30:    return "EMA10 上穿 EMA30 全仓买入，下穿空仓避险（响应快于简单均线）"
        case .ma20_60:     return "MA20 上穿 MA60 确认中期多头趋势做多，跌破则清仓防守"
        case .ma20_120:    return "MA20 上穿半年线 MA120 捕捉大级别牛熊主升浪，过滤短期杂波"
        case .macdZero:    return "MACD DIF 上穿 DEA 且动能柱转正时做多，死叉离场"
        case .rsiMeanRev:  return "Wilder RSI(14) ≤ 30 买入，≥70 卖出一半，随后 ≥78 或 <50 清仓"
        case .bollMeanRev: return "收盘触及 20 日布林下轨买入，触及上轨退出（2σ）"
        case .turtle20:    return "收盘高于此前 20 日最高价买入，低于此前 10 日最低价退出"
        case .adxTrend:    return "ADX(14) ≥ 22 且 MA20 > MA60 首次同时满足时买入，任一条件失效时退出"
        }
    }
}

enum BacktestHorizon: Int, CaseIterable, Identifiable {
    case y1 = 252
    case y3 = 756
    case y5 = 1260
    case y10 = 2520
    case all = 0

    var id: Int { rawValue }
    var title: String {
        switch self {
        case .y1:  return "1年"
        case .y3:  return "3年"
        case .y5:  return "5年"
        case .y10: return "10年"
        case .all: return "可用全部"
        }
    }
}

struct BacktestTradeRecord: Identifiable {
    let id = UUID()
    let buyDate: String
    let buyPrice: Double
    let sellDate: String
    let sellPrice: Double
    let holdingDays: Int
    let returnPct: Double
    let exitReason: String
}

struct StrategyBacktestResult {
    let equityCurve: [TimePoint]
    let benchCurve: [TimePoint]
    let drawdownCurve: [TimePoint]
    let dateRangeText: String
    let totalBars: Int
    let totalRet: Double
    let benchRet: Double
    let cagr: Double?
    let sharpe: Double?
    let sortino: Double?
    let calmar: Double?
    let maxDd: Double
    let winRate: Double
    let profitFactor: Double?
    let trades: [BacktestTradeRecord]
    let closedCount: Int
    let exposurePct: Double
    let stressReturn: Double
    let stressBps: Double
    let recentExcess: Double?
    let recentDays: Int
    let winningBlocks: Int
    let blocks: Int
    let ignored: Int
    let skippedFills: Int
}

private struct SimAccount {
    let fee: Double
    let slip: Double
    var cash = 100.0
    var shares = 0.0

    mutating func buy(_ open: Double) {
        shares = cash / (open * (1 + slip) * (1 + fee))
        cash = 0
    }

    mutating func sell(_ open: Double, fraction: Double) {
        let sold = shares * fraction
        cash += sold * open * (1 - slip) * (1 - fee)
        shares -= sold
    }

    func value(_ price: Double) -> Double { cash + price * shares }
}

enum BacktestEngine {
    static func runBacktest(
        bars raw: [OHLCVBar],
        strategy: QuantStrategyType,
        horizon: BacktestHorizon,
        feeRate: Double,
        useATRStop: Bool,
        slippage: Double = 0
    ) -> StrategyBacktestResult? {
        guard (0...0.1).contains(feeRate), (0...0.1).contains(slippage) else { return nil }
        let slice = raw.researchBars()
        // Keep all prehistory for EMA/Wilder seeds. Both bars in a cross must be ready.
        let required: Int
        switch strategy {
        case .ma20_120: required = 120
        case .ma20_60, .adxTrend, .adaptive: required = 60
        default: required = 35
        }
        let startIdx = max(required, horizon == .all ? 0 : slice.count - horizon.rawValue - 1)
        guard slice.count > startIdx + 20 else { return nil }

        let closes = slice.map(\.close)
        let n = closes.count

        func sma(_ w: Int) -> [Double] {
            var out = Array(repeating: 0.0, count: n)
            var s = 0.0
            for i in 0..<n {
                s += closes[i]
                if i >= w { s -= closes[i - w] }
                out[i] = i >= w - 1 ? s / Double(w) : closes[i]
            }
            return out
        }

        let ema10 = slice.emaSeries(period: 10)
        let ema30 = slice.emaSeries(period: 30)
        let ma20 = sma(20), ma60 = sma(60), ma120 = sma(120)
        let rsiMap = Dictionary(slice.rsiSeries(period: 14).map { ($0.dateStr, $0.value) }, uniquingKeysWith: { _, new in new })
        let macdMap = Dictionary(slice.macdSeries().map { ($0.dateStr, $0) }, uniquingKeysWith: { _, new in new })

        let movement = slice.wilder()
        let adaptive = strategy == .adaptive ? QuantResearch(clean: slice, wilder: movement) : nil

        // 布林带(20, 2σ)
        var bollLo = Array(repeating: 0.0, count: n)
        var bollHi = Array(repeating: 0.0, count: n)
        if n > 20 {
            for i in 19..<n {
                let m = ma20[i]
                var v = 0.0
                for j in (i - 19)...i { let d = closes[j] - m; v += d * d }
                let sd = sqrt(v / 20.0)
                bollLo[i] = m - 2.0 * sd
                bollHi[i] = m + 2.0 * sd
            }
        }

        let stress = max(slippage * 2, slippage + 0.0005)
        var account = SimAccount(fee: feeRate, slip: slippage)
        var stressed = SimAccount(fee: feeRate, slip: stress)
        var inPos = false, partialExited = false
        var entryDate = "", entryPrice = 0.0, entryIdx = 0, entryCapital = 0.0
        var highestSinceEntry = 0.0, trailingLine = 0.0
        var firstSale: Double?
        var timeInMarket = 0, skipped = 0
        var pnl: [Double] = []
        // The passive reference buys at the same opening auction and pays the same buy friction.
        let startPx = slice[startIdx+1].open * (1 + slippage) * (1 + feeRate)
        let activeBars = n - startIdx - 1
        let recentDays = activeBars * 3 / 10
        var boundaryNav = 100.0, boundaryBH = 100.0
        var blockNav = 100.0, blockBH = 100.0, winningBlocks = 0
        var eqPts: [TimePoint] = []
        var bhPts: [TimePoint] = []
        var ddPts: [TimePoint] = []
        var dailyRets: [Double] = []
        var prevNav = 100.0
        var trades: [BacktestTradeRecord] = []
        var peak = 100.0, maxDd = 0.0

        for i in (startIdx + 1)..<n {
            let b = slice[i]
            let sigIdx = i - 1
            let sigBar = slice[sigIdx]
            let sigPx = sigBar.close
            let execPx = b.open
            let px = b.close

            var wantBuy = false
            var wantPartialSell = false
            var wantSell = false
            var exitReason = "策略信号"

            switch strategy {
            case .adaptive:
                if let current = adaptive?.readings[sigIdx], let previous = adaptive?.readings[sigIdx-1] {
                    wantBuy = current.score >= 60 && previous.score < 60
                    wantSell = current.score <= 45
                }
            case .ema10_30:
                // 严格按上穿触发入场，防止止损后无新交叉即重入
                wantBuy = ema10[sigIdx] > ema30[sigIdx] && ema10[sigIdx - 1] <= ema30[sigIdx - 1]
                wantSell = ema10[sigIdx] < ema30[sigIdx]
            case .ma20_60:
                wantBuy = ma20[sigIdx] > ma60[sigIdx] && ma20[sigIdx - 1] <= ma60[sigIdx - 1]
                wantSell = ma20[sigIdx] < ma60[sigIdx]
            case .ma20_120:
                wantBuy = ma20[sigIdx] > ma120[sigIdx] && ma20[sigIdx - 1] <= ma120[sigIdx - 1]
                wantSell = ma20[sigIdx] < ma120[sigIdx]
            case .macdZero:
                if let m = macdMap[sigBar.dateStr] {
                    let prevM = macdMap[slice[sigIdx - 1].dateStr]
                    let prevBull = prevM.map { $0.dif > $0.dea && $0.hist > 0 } ?? false
                    wantBuy = (m.dif > m.dea && m.hist > 0) && !prevBull
                    wantSell = m.dif < m.dea
                }
            case .rsiMeanRev:
                let r = rsiMap[sigBar.dateStr] ?? 50
                wantBuy = r <= 30
                if inPos && !partialExited && r >= 70 {
                    wantPartialSell = true
                    exitReason = "RSI≥70 分批止盈(50%)"
                } else if inPos && partialExited && (r >= 78 || r < 50) {
                    wantSell = true
                    exitReason = r >= 78 ? "RSI≥78 余仓止盈" : "RSI回落50下清仓"
                }
            case .bollMeanRev:
                wantBuy = bollHi[sigIdx] > bollLo[sigIdx] && sigPx <= bollLo[sigIdx] && bollLo[sigIdx] > 0
                wantSell = sigPx >= bollHi[sigIdx] && bollHi[sigIdx] > 0
            case .turtle20:
                let hi20 = slice[(sigIdx-20)..<sigIdx].map(\.high).max() ?? sigPx
                let lo10 = slice[(sigIdx-10)..<sigIdx].map(\.low).min() ?? sigPx
                wantBuy = sigPx > hi20
                wantSell = sigPx < lo10
            case .adxTrend:
                let adx = (movement[sigIdx].adx ?? 0)
                let prevAdx = (movement[sigIdx - 1].adx ?? 0)
                let curCond = ma20[sigIdx] > ma60[sigIdx] && adx >= 22.0
                let prevCond = ma20[sigIdx - 1] > ma60[sigIdx - 1] && prevAdx >= 22.0
                wantBuy = curCond && !prevCond
                wantSell = !curCond
            }

            // 2.2×ATR 移动追踪止损检查
            if inPos {
                highestSinceEntry = max(highestSinceEntry, sigBar.high)
                if useATRStop && movement[sigIdx].atr > 0 {
                    trailingLine = max(trailingLine, highestSinceEntry - 2.2 * movement[sigIdx].atr)
                    if sigPx <= trailingLine {
                        wantSell = true
                        wantPartialSell = false
                        exitReason = "2.2×ATR止损"
                    }
                }
            }

            // Flat, zero-volume days cannot support an execution. Missing volume alone
            // is common for indices, so do not reject a bar solely for that reason.
            let eligible = !(b.volume == 0 && b.high == b.low)
            if !eligible {
                if inPos ? (wantSell || wantPartialSell) : wantBuy { skipped += 1 }
            } else if !inPos && wantBuy {
                entryCapital = account.cash
                account.buy(execPx)
                stressed.buy(execPx)
                inPos = true
                partialExited = false
                entryDate = b.dateStr
                entryPrice = execPx * (1 + slippage)
                entryIdx = i
                highestSinceEntry = b.high
                trailingLine = 0
                firstSale = nil
            } else if inPos && (wantSell || wantPartialSell) {
                let fraction = wantSell ? 1.0 : 0.5
                account.sell(execPx, fraction: fraction)
                stressed.sell(execPx, fraction: fraction)
                let fill = execPx * (1 - slippage)
                if wantSell {
                    pnl.append(account.cash - entryCapital)
                    trades.append(BacktestTradeRecord(
                        buyDate: entryDate, buyPrice: entryPrice, sellDate: b.dateStr,
                        sellPrice: firstSale.map { ($0 + fill) / 2 } ?? fill,
                        holdingDays: i - entryIdx, returnPct: (account.cash / entryCapital - 1) * 100,
                        exitReason: (partialExited ? "分批 · " : "") + exitReason))
                    inPos = false
                } else {
                    firstSale = fill
                    partialExited = true
                }
            }
            if inPos { timeInMarket += 1 }
            let nav = account.value(px)
            guard nav.isFinite, nav > 0 else { return nil }
            let bh = (px / startPx) * 100.0
            if i == n - recentDays - 1 { boundaryNav = nav; boundaryBH = bh }
            if (i - startIdx) % 63 == 0 {
                if nav / blockNav > bh / blockBH { winningBlocks += 1 }
                blockNav = nav
                blockBH = bh
            }
            if nav > peak { peak = nav }
            let dd = (nav / peak - 1.0) * 100.0
            if dd < maxDd { maxDd = dd }

            if prevNav > 0 { dailyRets.append((nav - prevNav) / prevNav) }
            prevNav = nav

            eqPts.append(TimePoint(dateStr: b.dateStr, value: (nav * 100).rounded() / 100))
            bhPts.append(TimePoint(dateStr: b.dateStr, value: (bh * 100).rounded() / 100))
            ddPts.append(TimePoint(dateStr: b.dateStr, value: (dd * 10).rounded() / 10))
        }

        if inPos, let lastB = slice.last {
            let ret = (account.value(lastB.close) / entryCapital - 1) * 100
            trades.append(BacktestTradeRecord(
                buyDate: entryDate, buyPrice: entryPrice,
                sellDate: "持仓中", sellPrice: lastB.close,
                holdingDays: n - 1 - entryIdx, returnPct: ret, exitReason: partialExited ? "余仓 50%" : "当前持仓"
            ))
        }

        let finalNav = prevNav
        let finalBh = closes[n - 1] / startPx * 100.0
        let yrs = slice[n - 1].date.timeIntervalSince(slice[startIdx+1].date) / (86400 * 365.25)
        let cagr: Double? = yrs >= 1 ? (pow(finalNav / 100, 1 / yrs) - 1) * 100 : nil

        // Sharpe & Sortino & Calmar (无风险利率 2.0%)
        let rfDaily = 0.02 / 252.0
        let meanR = dailyRets.isEmpty ? 0.0 : dailyRets.reduce(0, +) / Double(dailyRets.count)
        let varAll = dailyRets.isEmpty ? 0.0 : dailyRets.reduce(0.0) { $0 + ($1 - meanR) * ($1 - meanR) } / Double(dailyRets.count)
        let stdAll = sqrt(varAll)
        let sharpe: Double? = stdAll > 1e-8 ? ((meanR - rfDaily) / stdAll) * sqrt(252.0) : nil

        let downRets = dailyRets.filter { $0 < rfDaily }
        let varDown = downRets.isEmpty ? 0.0 : downRets.reduce(0.0) { $0 + ($1 - rfDaily) * ($1 - rfDaily) } / Double(max(1, dailyRets.count))
        let stdDown = sqrt(varDown)
        let sortino: Double? = stdDown > 1e-8 ? ((meanR - rfDaily) / stdDown) * sqrt(252.0) : nil
        let calmar = cagr.flatMap { abs(maxDd) > 1e-8 ? $0 / abs(maxDd) : nil }
        let winRate = pnl.isEmpty ? 0 : Double(pnl.filter { $0 > 0 }.count) / Double(pnl.count) * 100
        let sumWin = pnl.filter { $0 > 0 }.reduce(0, +)
        let sumLoss = -pnl.filter { $0 < 0 }.reduce(0, +)
        let pf: Double? = sumLoss > 1e-9 ? sumWin / sumLoss : nil

        let rangeStr = "\(slice[startIdx + 1].dateStr) → \(slice[n - 1].dateStr)"
        return StrategyBacktestResult(
            equityCurve: eqPts.renderSampled(maxPoints: 180),
            benchCurve: bhPts.renderSampled(maxPoints: 180),
            drawdownCurve: ddPts.renderSampled(maxPoints: 180),
            dateRangeText: rangeStr,
            totalBars: activeBars,
            totalRet: finalNav - 100.0,
            benchRet: finalBh - 100.0,
            cagr: cagr,
            sharpe: sharpe,
            sortino: sortino,
            calmar: calmar,
            maxDd: maxDd,
            winRate: winRate,
            profitFactor: pf,
            trades: trades.reversed(), closedCount: pnl.count,
            exposurePct: Double(timeInMarket) / Double(activeBars) * 100,
            stressReturn: stressed.value(closes[n-1]) - 100, stressBps: stress * 10000,
            recentExcess: recentDays >= 20 ? (finalNav / boundaryNav - finalBh / boundaryBH) * 100 : nil,
            recentDays: recentDays, winningBlocks: winningBlocks, blocks: activeBars / 63,
            ignored: raw.count - n, skippedFills: skipped
        )
    }

}
