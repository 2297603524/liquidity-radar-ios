import SwiftUI
import Charts
import UIKit

enum QuantStrategyType: String, CaseIterable, Identifiable {
    case ema10_30 = "EMA 10/30"
    case ma20_60 = "均线 20/60"
    case ma20_120 = "牛熊 20/120"
    case macdZero = "MACD 零轴金叉"
    case rsiMeanRev = "Wilder RSI 回归"
    case bollMeanRev = "布林带均值回归"
    case turtle20 = "海龟 20/10 突破"
    case adxTrend = "ADX 趋势过滤均线"

    var id: String { rawValue }
    var ruleDesc: String {
        switch self {
        case .ema10_30:    return "EMA10 上穿 EMA30 全仓买入，下穿空仓避险（响应快于简单均线）"
        case .ma20_60:     return "MA20 上穿 MA60 确认中期多头趋势做多，跌破则清仓防守"
        case .ma20_120:    return "MA20 上穿半年线 MA120 捕捉大级别牛熊主升浪，过滤短期杂波"
        case .macdZero:    return "MACD DIF 上穿 DEA 且动能柱转正时做多，死叉离场"
        case .rsiMeanRev:  return "Wilder RSI(14) ≤ 30 左侧抄底买入，升破 70 分批止盈卖出"
        case .bollMeanRev: return "收盘跌破 20 日布林下轨(2σ)逢低吸筹，反弹突破上轨止盈"
        case .turtle20:    return "突破近 20 日唐奇安通道新高做多，跌破近 10 日新低止损平仓"
        case .adxTrend:    return "仅当 ADX(14) ≥ 22 确认单边趋势且 MA20 > MA60 时做多，震荡市自动空仓防磨损"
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
    let cagr: Double
    let sharpe: Double
    let sortino: Double
    let calmar: Double
    let maxDd: Double
    let winRate: Double
    let profitFactor: Double?
    let trades: [BacktestTradeRecord]
}

struct StrategyBacktestView: View {
    @EnvironmentObject private var store: MarketStore
    @Environment(\.radarTheme) private var theme

    var initialSymbol: String = "NVDA"
    var initialName: String = "英伟达 NVDA"
    var preloadedBars: [OHLCVBar] = []
    var hidesDock: Bool = true

    @State private var selectedSymbol: String = "NVDA"
    @State private var selectedName: String = "英伟达 NVDA"
    @State private var strategy: QuantStrategyType = .adxTrend
    @State private var horizon: BacktestHorizon = .all
    @State private var feeBps: Double = 3.0        // 万3 = 3 bps
    @State private var useATRStop: Bool = true     // 2×ATR 追踪止损
    @State private var bars: [OHLCVBar] = []
    @State private var isLoadingBars: Bool = false
    @State private var insufficientKey: String?
    @State private var barsRevision: Int = 0
    @State private var result: StrategyBacktestResult? = nil
    @State private var showPicker: Bool = false
    @State private var didInit: Bool = false

    private var computeKey: String {
        "\(selectedSymbol)|\(strategy.rawValue)|\(horizon.rawValue)|\(Int(feeBps))|\(useATRStop)|\(bars.count)|\(barsRevision)"
    }

    private func loadFullHistory(for sym: String) async {
        isLoadingBars = true
        let local = await Task.detached(priority: .userInitiated) {
            UniverseDB.shared.fetchKlineBars(symbol: sym, limit: 25000)
        }.value
        guard !Task.isCancelled else { return }
        let fetched = await FullHistoryKlineLoader.shared.loadDaily(symbol: sym, existingBars: local)
        await MainActor.run {
            if !Task.isCancelled && self.selectedSymbol == sym {
                if !fetched.isEmpty || self.bars.isEmpty { self.bars = fetched }
                self.barsRevision += 1
                self.isLoadingBars = false
            }
        }
    }

    nonisolated private static func runBacktest(
        bars: [OHLCVBar],
        strategy: QuantStrategyType,
        horizon: BacktestHorizon,
        feeRate: Double,
        useATRStop: Bool
    ) -> StrategyBacktestResult? {
        let warmup = 125
        let slice: [OHLCVBar] = {
            if horizon == .all || bars.count <= horizon.rawValue + warmup + 1 {
                return bars
            }
            return Array(bars.suffix(horizon.rawValue + warmup + 1))
        }()
        let required = strategy == .ma20_120 ? 119 : (strategy == .ma20_60 || strategy == .adxTrend ? 59 : 35)
        let startIdx = max(required, min(warmup, slice.count / 5), horizon == .all ? 0 : slice.count - horizon.rawValue - 1)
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

        // 逐日 Wilder ADX(14) 与 ATR(14) 序列
        var atrArr = Array(repeating: 0.0, count: n)
        var adxArr = Array(repeating: 20.0, count: n)
        if n > 28 {
            var trs = Array(repeating: 0.0, count: n)
            var pdm = Array(repeating: 0.0, count: n)
            var mdm = Array(repeating: 0.0, count: n)
            for i in 1..<n {
                let h = slice[i].high, l = slice[i].low, pc = slice[i - 1].close
                trs[i] = max(h - l, max(abs(h - pc), abs(l - pc)))
                let up = h - slice[i - 1].high
                let dn = slice[i - 1].low - l
                pdm[i] = (up > dn && up > 0) ? up : 0.0
                mdm[i] = (dn > up && dn > 0) ? dn : 0.0
            }
            var sTR = trs[1...14].reduce(0, +)
            var sPDM = pdm[1...14].reduce(0, +)
            var sMDM = mdm[1...14].reduce(0, +)
            atrArr[14] = sTR / 14.0
            var dxList: [Double] = [sPDM + sMDM > 1e-9 ? 100.0 * abs(sPDM - sMDM) / (sPDM + sMDM) : 0.0]
            for i in 15..<n {
                sTR = sTR - sTR / 14.0 + trs[i]
                sPDM = sPDM - sPDM / 14.0 + pdm[i]
                sMDM = sMDM - sMDM / 14.0 + mdm[i]
                atrArr[i] = sTR / 14.0
                let pdi = sTR > 1e-9 ? (100.0 * sPDM / sTR) : 0
                let mdi = sTR > 1e-9 ? (100.0 * sMDM / sTR) : 0
                let diSum = pdi + mdi
                let dx = diSum > 1e-9 ? (100.0 * abs(pdi - mdi) / diSum) : 0
                dxList.append(dx)
                if dxList.count == 14 {
                    adxArr[i] = dxList.reduce(0, +) / 14.0
                } else if dxList.count > 14 {
                    adxArr[i] = (adxArr[i - 1] * 13.0 + dx) / 14.0
                }
            }
        }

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

        let initCash = 100000.0
        var cash = initCash
        var shares = 0.0
        var inPos = false
        var entryDate = "", entryPrice = 0.0, entryIdx = 0
        var highestSinceEntry = 0.0

        let startPx = max(0.0001, closes[startIdx])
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
            let prevSigPx = closes[sigIdx - 1]
            let execPx = b.open > 0 ? b.open : b.close
            let px = b.close

            var wantBuy = false
            var wantSell = false
            var exitReason = "策略信号"

            switch strategy {
            case .ema10_30:
                wantBuy = ema10[sigIdx] > ema30[sigIdx]
                wantSell = ema10[sigIdx] < ema30[sigIdx]
            case .ma20_60:
                wantBuy = ma20[sigIdx] > ma60[sigIdx]
                wantSell = ma20[sigIdx] < ma60[sigIdx]
            case .ma20_120:
                wantBuy = ma20[sigIdx] > ma120[sigIdx]
                wantSell = ma20[sigIdx] < ma120[sigIdx]
            case .macdZero:
                if let m = macdMap[sigBar.dateStr] {
                    wantBuy = m.dif > m.dea && m.hist > 0
                    wantSell = m.dif < m.dea
                }
            case .rsiMeanRev:
                let r = rsiMap[sigBar.dateStr] ?? 50
                wantBuy = r <= 30
                wantSell = r >= 70
            case .bollMeanRev:
                wantBuy = sigPx <= bollLo[sigIdx] && bollLo[sigIdx] > 0
                wantSell = sigPx >= bollHi[sigIdx] && bollHi[sigIdx] > 0
            case .turtle20:
                let hi20 = closes[max(0, sigIdx - 20)..<sigIdx].max() ?? sigPx
                let lo10 = closes[max(0, sigIdx - 10)..<sigIdx].min() ?? sigPx
                wantBuy = sigPx > hi20 && prevSigPx <= hi20
                wantSell = sigPx < lo10
            case .adxTrend:
                let adx = adxArr[sigIdx]
                wantBuy = ma20[sigIdx] > ma60[sigIdx] && adx >= 22.0
                wantSell = ma20[sigIdx] < ma60[sigIdx]
            }

            // 2×ATR 移动追踪止损检查
            if inPos {
                highestSinceEntry = max(highestSinceEntry, sigBar.high)
                if useATRStop && atrArr[sigIdx] > 0 {
                    let stopLine = highestSinceEntry - 2.2 * atrArr[sigIdx]
                    if sigPx < stopLine {
                        wantSell = true
                        exitReason = "2.2×ATR止损"
                    }
                }
            }

            if !inPos && wantBuy && execPx > 0 {
                shares = (cash * (1.0 - feeRate)) / execPx
                cash = 0
                inPos = true
                entryDate = b.dateStr
                entryPrice = execPx
                entryIdx = i
                highestSinceEntry = max(execPx, b.high)
            } else if inPos && wantSell && execPx > 0 {
                cash = shares * execPx * (1.0 - feeRate)
                let ret = (execPx / entryPrice * (1.0 - feeRate) * (1.0 - feeRate) - 1.0) * 100.0
                trades.append(BacktestTradeRecord(
                    buyDate: entryDate, buyPrice: entryPrice,
                    sellDate: b.dateStr, sellPrice: execPx,
                    holdingDays: max(1, i - entryIdx), returnPct: ret, exitReason: exitReason
                ))
                shares = 0
                inPos = false
                highestSinceEntry = 0
            }

            let curVal = inPos ? shares * px : cash
            let nav = (curVal / initCash) * 100.0
            let bh = (px / startPx) * 100.0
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
            let ret = (lastB.close / entryPrice * (1.0 - feeRate) - 1.0) * 100.0
            trades.append(BacktestTradeRecord(
                buyDate: entryDate, buyPrice: entryPrice,
                sellDate: "持仓中", sellPrice: lastB.close,
                holdingDays: max(1, n - 1 - entryIdx), returnPct: ret, exitReason: "当前持仓"
            ))
        }

        let finalNav = prevNav
        let finalBh = closes[n - 1] / startPx * 100.0
        let activeBars = max(1, n - startIdx - 1)
        let yrs = max(1.0 / 365.25, slice[n - 1].date.timeIntervalSince(slice[startIdx].date) / (86400.0 * 365.25))
        let cagr = (pow(max(finalNav / 100.0, 0.01), 1.0 / yrs) - 1.0) * 100.0

        // Sharpe & Sortino & Calmar (无风险利率 2.0%)
        let rfDaily = 0.02 / 252.0
        let meanR = dailyRets.isEmpty ? 0.0 : dailyRets.reduce(0, +) / Double(dailyRets.count)
        let varAll = dailyRets.isEmpty ? 0.0 : dailyRets.reduce(0.0) { $0 + ($1 - meanR) * ($1 - meanR) } / Double(dailyRets.count)
        let stdAll = sqrt(varAll)
        let sharpe = stdAll > 1e-8 ? ((meanR - rfDaily) / stdAll) * sqrt(252.0) : 0.0

        let downRets = dailyRets.filter { $0 < rfDaily }
        let varDown = downRets.isEmpty ? 0.0 : downRets.reduce(0.0) { $0 + ($1 - rfDaily) * ($1 - rfDaily) } / Double(max(1, dailyRets.count))
        let stdDown = sqrt(varDown)
        let sortino = stdDown > 1e-8 ? ((meanR - rfDaily) / stdDown) * sqrt(252.0) : 0.0
        let calmar = abs(maxDd) > 0.5 ? (cagr / abs(maxDd)) : 0.0

        let closed = trades.filter { $0.sellDate != "持仓中" }
        let wins = closed.filter { $0.returnPct > 0 }
        let losses = closed.filter { $0.returnPct <= 0 }
        let winRate = closed.isEmpty ? 0 : (Double(wins.count) / Double(closed.count) * 100.0)
        let sumWin = wins.map(\.returnPct).reduce(0, +)
        let sumLoss = abs(losses.map(\.returnPct).reduce(0, +))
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
            trades: trades.reversed()
        )
    }

    var body: some View {
        ScrollView(.vertical, showsIndicators: true) {
            LazyVStack(alignment: .leading, spacing: 14) {
                // 1. 标的与策略配置卡片
                VStack(alignment: .leading, spacing: 11) {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("回测标的（全市场拼音检索 · 历史行情）").font(.system(size: 11.5)).foregroundStyle(theme.inkMuted)
                            HStack(spacing: 6) {
                                Text(selectedName).font(.system(size: 16.5, weight: .bold)).foregroundStyle(theme.ink)
                                Text(selectedSymbol.uppercased())
                                    .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                                    .foregroundStyle(theme.inkMuted)
                                    .padding(.horizontal, 6).padding(.vertical, 2)
                                    .background(Capsule().fill(theme.cardSecondary))
                            }
                        }
                        Spacer()
                        Button {
                            RadarHaptics.light()
                            showPicker = true
                        } label: {
                            Label("拼音换标的", systemImage: "magnifyingglass")
                                .font(.system(size: 12, weight: .bold))
                                .foregroundStyle(theme.onAccent)
                                .padding(.horizontal, 11).padding(.vertical, 7)
                                .background(Capsule().fill(theme.accent))
                        }.buttonStyle(.plain)
                    }

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 7) {
                            ForEach(QuantStrategyType.allCases) { st in
                                let active = strategy == st
                                Button {
                                    RadarHaptics.selection()
                                    strategy = st
                                } label: {
                                    Text(st.rawValue).font(.system(size: 11.5, weight: .bold))
                                        .foregroundStyle(active ? theme.onAccent : theme.inkSecondary)
                                        .padding(.horizontal, 11).padding(.vertical, 6.5)
                                        .background(Capsule().fill(active ? theme.accent : theme.cardSecondary))
                                }.buttonStyle(.plain)
                            }
                        }
                    }

                    Text(strategy.ruleDesc).font(.system(size: 11.5)).foregroundStyle(theme.inkSecondary).lineSpacing(2)

                    HStack(spacing: 6) {
                        Text("回测区间").font(.system(size: 11.5, weight: .semibold)).foregroundStyle(theme.inkSecondary)
                        Spacer()
                        ForEach(BacktestHorizon.allCases) { h in
                            let active = horizon == h
                            Button {
                                RadarHaptics.selection()
                                horizon = h
                            } label: {
                                Text(h.title)
                                    .font(.system(size: 11, weight: active ? .bold : .medium))
                                    .foregroundStyle(active ? theme.onAccent : theme.inkSecondary)
                                    .padding(.horizontal, 8.5).padding(.vertical, 5)
                                    .background(Capsule().fill(active ? theme.blue : theme.cardSecondary))
                            }.buttonStyle(.plain)
                        }
                    }

                    HStack(spacing: 12) {
                        Toggle(isOn: $useATRStop) {
                            Text("2.2×ATR 追踪止损").font(.system(size: 12, weight: .semibold)).foregroundStyle(theme.ink)
                        }
                        .tint(theme.accent)

                        Picker("费率", selection: $feeBps) {
                            Text("免佣").tag(0.0)
                            Text("万1").tag(1.0)
                            Text("万3").tag(3.0)
                            Text("千1").tag(10.0)
                        }
                        .pickerStyle(.menu)
                        .font(.system(size: 12, weight: .bold))
                    }
                }.radarCard()

                if isLoadingBars && bars.isEmpty {
                    HStack(spacing: 10) {
                        ProgressView().tint(theme.accent)
                        Text("正在加载 \(selectedName) 历史 K 线…")
                            .font(.system(size: 12.5)).foregroundStyle(theme.inkSecondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .radarCard()
                }

                if !isLoadingBars && bars.isEmpty && didInit {
                    Text("暂未获取到该标的历史行情，请检查网络或切换标的。")
                        .font(.footnote).foregroundStyle(theme.inkSecondary).radarCard()
                }
                if !isLoadingBars && !bars.isEmpty && insufficientKey == computeKey {
                    Text("有效交易日不足，无法完成指标预热和回测。请更换标的或策略。")
                        .font(.footnote).foregroundStyle(theme.inkSecondary).radarCard()
                }
                if let res = result {
                    let alpha = res.totalRet - res.benchRet
                    VStack(alignment: .leading, spacing: 11) {
                        HStack(alignment: .top) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("策略净值 vs 买入持有 (Base 100)").font(.system(size: 15, weight: .bold)).foregroundStyle(theme.ink)
                                Text("\(res.dateRangeText) · \(res.totalBars) 交易日 · 次日开盘无前视撮合")
                                    .font(.system(size: 10.5, design: .monospaced)).foregroundStyle(theme.inkMuted)
                            }
                            Spacer()
                            DeltaPill(text: "超额 \(Fmt.signed(alpha, digits: 1, suffix: "%"))", direction: alpha >= 0 ? 1 : -1)
                        }

                        Chart {
                            RuleMark(y: .value("100", 100)).lineStyle(StrokeStyle(lineWidth: 0.7, dash: [3, 3])).foregroundStyle(theme.inkMuted.opacity(0.5))
                            ForEach(res.equityCurve) { pt in
                                LineMark(x: .value("D", pt.date), y: .value("策略", pt.value), series: .value("S", "STRAT"))
                                    .lineStyle(StrokeStyle(lineWidth: 2.3)).foregroundStyle(theme.accent)
                            }
                            ForEach(res.benchCurve) { pt in
                                LineMark(x: .value("D", pt.date), y: .value("持有", pt.value), series: .value("S", "BENCH"))
                                    .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [4, 3])).foregroundStyle(theme.blue.opacity(0.85))
                            }
                        }
                        .chartXAxis { AxisMarks(values: .automatic(desiredCount: 4)) { _ in AxisValueLabel().font(.system(size: 9.5, design: .monospaced)).foregroundStyle(theme.inkMuted) } }
                        .chartYAxis { AxisMarks(position: .trailing, values: .automatic(desiredCount: 4)) { _ in AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5)).foregroundStyle(theme.hairline); AxisValueLabel().font(.system(size: 9.5, design: .monospaced)).foregroundStyle(theme.inkMuted) } }
                        .frame(height: 215)

                        HStack(spacing: 14) {
                            HStack(spacing: 5) { Circle().fill(theme.accent).frame(width: 7, height: 7); Text("\(strategy.rawValue) (\(Fmt.signed(res.totalRet, digits: 1, suffix: "%")))").font(.system(size: 11, weight: .semibold)).foregroundStyle(theme.inkSecondary) }
                            HStack(spacing: 5) { Circle().fill(theme.blue).frame(width: 7, height: 7); Text("买入持有 (\(Fmt.signed(res.benchRet, digits: 1, suffix: "%")))").font(.system(size: 11, weight: .semibold)).foregroundStyle(theme.inkSecondary) }
                        }
                    }.radarCard(highlight: true)

                    // 水下动态回撤曲线
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("策略动态回撤水下曲线 (Underwater Drawdown)").font(.system(size: 13.5, weight: .bold)).foregroundStyle(theme.ink)
                            Spacer()
                            Text("最大回撤 \(Fmt.num(res.maxDd, digits: 1))%").font(.system(size: 11, weight: .bold, design: .monospaced)).foregroundStyle(theme.downGreen)
                        }
                        Chart {
                            RuleMark(y: .value("0", 0)).foregroundStyle(theme.hairline)
                            ForEach(res.drawdownCurve) { pt in
                                AreaMark(x: .value("D", pt.date), yStart: .value("Top", 0), yEnd: .value("DD", pt.value))
                                    .foregroundStyle(theme.downGreen.opacity(0.24))
                                LineMark(x: .value("D", pt.date), y: .value("DD", pt.value))
                                    .lineStyle(StrokeStyle(lineWidth: 1.4)).foregroundStyle(theme.downGreen)
                            }
                        }
                        .chartXAxis { AxisMarks(values: .automatic(desiredCount: 4)) { _ in AxisValueLabel().font(.system(size: 9, design: .monospaced)).foregroundStyle(theme.inkMuted) } }
                        .chartYAxis { AxisMarks(position: .trailing, values: .automatic(desiredCount: 3)) { _ in AxisValueLabel().font(.system(size: 9, design: .monospaced)).foregroundStyle(theme.inkMuted) } }
                        .frame(height: 110)
                    }.radarCard(padding: 13)

                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 9), GridItem(.flexible(), spacing: 9), GridItem(.flexible(), spacing: 9)], spacing: 9) {
                        StatTile(title: "策略总收益", value: Fmt.signed(res.totalRet, digits: 1), suffix: "%")
                        StatTile(title: "年化 CAGR", value: Fmt.signed(res.cagr, digits: 1), suffix: "%")
                        StatTile(title: "最大回撤", value: Fmt.num(res.maxDd, digits: 1), suffix: "%")
                        StatTile(title: "夏普 Sharpe", value: Fmt.num(res.sharpe, digits: 2), suffix: "")
                        StatTile(title: "索提诺 Sortino", value: Fmt.num(res.sortino, digits: 2), suffix: "")
                        StatTile(title: "卡玛 Calmar", value: Fmt.num(res.calmar, digits: 2), suffix: "")
                        StatTile(title: "平仓胜率", value: res.trades.contains(where: { $0.sellDate != "持仓中" }) ? Fmt.num(res.winRate, digits: 0) + "%" : "—", suffix: "")
                        StatTile(title: "盈亏比", value: Fmt.num(res.profitFactor, digits: 2), suffix: "")
                        StatTile(title: "交易笔数", value: "\(res.trades.count)", suffix: "笔")
                    }

                    // 逐笔真实交割记录表
                    VStack(alignment: .leading, spacing: 8) {
                        Text("逐笔历史交割明细（最近 \(min(res.trades.count, 40)) 笔）").font(.system(size: 15, weight: .bold)).foregroundStyle(theme.ink)
                        ForEach(Array(res.trades.prefix(40))) { tr in
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    HStack(spacing: 6) {
                                        Text("\(tr.buyDate) → \(tr.sellDate)").font(.system(size: 12, weight: .bold, design: .monospaced)).foregroundStyle(theme.ink)
                                        Text(tr.exitReason)
                                            .font(.system(size: 9.5, weight: .semibold))
                                            .foregroundStyle(tr.exitReason.contains("ATR") ? theme.orange : theme.inkMuted)
                                            .padding(.horizontal, 5).padding(.vertical, 1.5)
                                            .background(Capsule().fill(theme.cardSecondary))
                                    }
                                    Text("买 \(Fmt.num(tr.buyPrice, digits: 2)) · 卖 \(Fmt.num(tr.sellPrice, digits: 2)) · 持有 \(tr.holdingDays)日")
                                        .font(.system(size: 10.5, design: .monospaced)).foregroundStyle(theme.inkMuted)
                                }
                                Spacer()
                                DeltaPill(text: Fmt.signed(tr.returnPct, digits: 1, suffix: "%"), direction: tr.returnPct >= 0 ? 1 : -1)
                            }.padding(.vertical, 4)
                            Divider().overlay(theme.hairline)
                        }
                    }.radarCard()
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 10)
            .padding(.bottom, hidesDock ? 36 : 98)
        }
        .background(AmbientCanvasBackground())
        .navigationTitle("量化策略回测工坊")
        .navigationBarTitleDisplayMode(.large)
        .hidesFloatingDock(hidesDock)
        .task(id: selectedSymbol) {
            if !didInit {
                didInit = true
                selectedSymbol = initialSymbol
                selectedName = initialName
                if preloadedBars.count >= 600 {
                    bars = preloadedBars
                }
            }
            await loadFullHistory(for: selectedSymbol)
        }
        .task(id: computeKey) {
            insufficientKey = nil
            let requestedKey = computeKey
            let curBars = bars
            let curStrat = strategy
            let curHor = horizon
            let curFee = feeBps / 10000.0
            let curStop = useATRStop
            guard !curBars.isEmpty else { result = nil; return }
            result = nil
            let computed = await Task.detached(priority: .userInitiated) {
                StrategyBacktestView.runBacktest(
                    bars: curBars,
                    strategy: curStrat,
                    horizon: curHor,
                    feeRate: curFee,
                    useATRStop: curStop
                )
            }.value
            await MainActor.run {
                guard !Task.isCancelled, computeKey == requestedKey else { return }
                if computed == nil { insufficientKey = requestedKey }
                self.result = computed
            }
        }
        .sheet(isPresented: $showPicker) {
            BacktestAssetPickerSheet(onSelect: { sym, name in
                if selectedSymbol != sym {
                    bars = []
                    result = nil
                    selectedSymbol = sym
                }
                selectedName = name
                showPicker = false
            })
            .environmentObject(store)
            .environment(\.radarTheme, theme)
            .preferredColorScheme(theme.colorScheme)
            .presentationDetents([.large])
            .presentationDragIndicator(.visible)
            .liquidGlassSheetBackdrop()
        }
    }
}

private struct BacktestAssetPickerSheet: View {
    @EnvironmentObject private var store: MarketStore
    @Environment(\.radarTheme) private var theme
    @Environment(\.dismiss) private var dismiss
    let onSelect: (_ symbol: String, _ name: String) -> Void

    @State private var query: String = ""
    @FocusState private var focused: Bool

    @State private var hits: [OmniSearchEntry] = []
    @State private var lookingUp = false
    @State private var defaults: [UniverseAssetItem] = []

    @ViewBuilder
    private var defaultAssetList: some View {
        Text("全市场高流动热门标的（支持上方拼音搜全部 8000+ 标的）")
            .font(.system(size: 11.5, weight: .bold)).foregroundStyle(theme.inkMuted)
            .frame(maxWidth: .infinity, alignment: .leading)
        ForEach(defaults) { it in
            Button {
                onSelect(it.symbol, it.name)
            } label: {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(it.name).font(.system(size: 14, weight: .bold)).foregroundStyle(theme.ink)
                        Text("\(it.symbol) · \(it.market)").font(.system(size: 11, design: .monospaced)).foregroundStyle(theme.inkMuted)
                    }
                    Spacer()
                    Image(systemName: "chevron.right").font(.system(size: 11)).foregroundStyle(theme.inkMuted)
                }
                .padding(11)
                .background(RoundedRectangle(cornerRadius: 12).fill(theme.cardSecondary.opacity(0.65)))
            }.buttonStyle(.plain)
        }
    }

    @ViewBuilder
    private var searchResultList: some View {
        if lookingUp {
            ProgressView().padding()
        } else if hits.isEmpty {
            Text("未找到匹配标的，试试拼音首字母如 zjky / hs300 / nvda")
                .font(.system(size: 13)).foregroundStyle(theme.inkMuted).padding(.top, 30)
        } else {
            ForEach(hits) { h in
                Button {
                    onSelect(h.symbol, h.name)
                } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 6) {
                                Text(h.name).font(.system(size: 14, weight: .bold)).foregroundStyle(theme.ink)
                                Text(h.kind.badgeText).font(.system(size: 9.5, weight: .bold)).foregroundStyle(theme.accent)
                                    .padding(.horizontal, 5).padding(.vertical, 1.5)
                                    .background(Capsule().fill(theme.accent.opacity(0.14)))
                            }
                            Text("\(h.code) · \(h.subtitle)").font(.system(size: 11, design: .monospaced)).foregroundStyle(theme.inkMuted).lineLimit(1)
                        }
                        Spacer()
                        Image(systemName: "chevron.right").font(.system(size: 11)).foregroundStyle(theme.inkMuted)
                    }
                    .padding(11)
                    .background(RoundedRectangle(cornerRadius: 12).fill(theme.cardSecondary.opacity(0.65)))
                }.buttonStyle(.plain)
            }
        }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass").foregroundStyle(theme.accent)
                    TextField("搜A股/港美股/ETF/指数或拼音 (如 zjky, gzmt, cyb, nvda)", text: $query)
                        .focused($focused)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    if !query.isEmpty {
                        Button { query = "" } label: {
                            Image(systemName: "xmark.circle.fill").foregroundStyle(theme.inkMuted)
                        }
                    }
                }
                .padding(.horizontal, 12).padding(.vertical, 10)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(theme.cardSecondary))
                .padding(.horizontal, 16).padding(.vertical, 10)

                ScrollView(.vertical, showsIndicators: true) {
                    LazyVStack(spacing: 8) {
                        if query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            defaultAssetList
                        } else {
                            searchResultList
                        }
                    }
                    .padding(.horizontal, 16).padding(.bottom, 24)
                }
            }
            .background(AmbientCanvasBackground())
            .navigationTitle("选择回测标的")
            .task(id: query) {
                let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
                lookingUp = !q.isEmpty
                hits = []
                let found = await PinyinSearchEngine.shared.lookup(q, historical: true)
                guard !Task.isCancelled else { return }
                hits = found
                lookingUp = false
            }
            .task {
                defaults = await Task.detached(priority: .utility) {
                    Array(UniverseDB.shared.queryUniverseAssets(market: "ALL", sortBy: "trend").prefix(40))
                }.value
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("关闭") { dismiss() } }
            }
            .onAppear {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { focused = true }
            }
        }
    }
}
