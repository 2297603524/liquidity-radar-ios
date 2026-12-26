import SwiftUI
import Charts
import UIKit

enum QuantStrategyType: String, CaseIterable, Identifiable {
    case ma10_30 = "双均线 10/30"
    case ma20_60 = "经典均线 20/60"
    case rsiMeanRev = "RSI 超卖均值回归"
    case macdCross = "MACD 金叉死叉"
    case turtle20 = "海龟 20/10 突破"

    var id: String { rawValue }
    var ruleDesc: String {
        switch self {
        case .ma10_30:   return "MA10 上穿 MA30 全仓买入，下穿空仓避险（适合快节奏波段）"
        case .ma20_60:   return "MA20 上穿 MA60 确认中期趋势做多，跌破则清仓防守"
        case .rsiMeanRev:return "RSI(14) 跌破 32 左侧逢低买入，升破 70 分批止盈卖出"
        case .macdCross: return "MACD DIF 上穿 DEA 金叉买入，死叉离场"
        case .turtle20:  return "收盘突破近 20 日新高做多，跌破近 10 日新低止损平仓"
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
}

struct StrategyBacktestResult {
    let equityCurve: [TimePoint]
    let benchCurve: [TimePoint]
    let totalRet: Double
    let benchRet: Double
    let cagr: Double
    let maxDd: Double
    let winRate: Double
    let profitFactor: Double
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
    @State private var strategy: QuantStrategyType = .ma20_60
    @State private var capitalWan: Double = 50 // 万元
    @State private var lookbackBars: Int = 1000 // ~4 years
    @State private var bars: [OHLCVBar] = []
    @State private var didInit: Bool = false

    private var flagshipChoices: [UniverseAssetItem] {
        Array(UniverseDB.shared.queryUniverseAssets(market: "ALL", sortBy: "trend").prefix(80))
    }

    private func computeBacktest() -> StrategyBacktestResult? {
        let slice = Array(bars.suffix(lookbackBars))
        guard slice.count >= 65 else { return nil }
        let closes = slice.map(\.close)
        let n = closes.count

        // Precompute indicators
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
        let ma10 = sma(10), ma20 = sma(20), ma30 = sma(30), ma60 = sma(60)
        let rsiMap = Dictionary(slice.rsiSeries(period: 14).map { ($0.dateStr, $0.value) }, uniquingKeysWith: { _, new in new })
        let macdMap = Dictionary(slice.macdSeries().map { ($0.dateStr, $0) }, uniquingKeysWith: { _, new in new })

        let fee = 0.0003
        var cash = capitalWan * 10000.0
        var shares = 0.0
        var inPos = false
        var entryDate = "", entryPrice = 0.0, entryIdx = 0

        let initCash = cash
        let startPx = closes[60]
        var eqPts: [TimePoint] = []
        var bhPts: [TimePoint] = []
        var trades: [BacktestTradeRecord] = []
        var peak = 100.0, maxDd = 0.0

        // GC-013: 消除同根收盘前视偏差——使用前一日(i-1)收盘指标产生信号，在当日(i)开盘价执行成交，单笔收益率扣除买卖双边手续费
        for i in 61..<n {
            let b = slice[i]
            let sigIdx = i - 1
            let sigBar = slice[sigIdx]
            let sigPx = sigBar.close
            let prevSigPx = closes[sigIdx - 1]
            let execPx = b.open > 0 ? b.open : b.close
            let px = b.close
            var wantBuy = false, wantSell = false

            switch strategy {
            case .ma10_30:
                wantBuy = ma10[sigIdx] > ma30[sigIdx]
                wantSell = ma10[sigIdx] < ma30[sigIdx]
            case .ma20_60:
                wantBuy = ma20[sigIdx] > ma60[sigIdx]
                wantSell = ma20[sigIdx] < ma60[sigIdx]
            case .rsiMeanRev:
                let r = rsiMap[sigBar.dateStr] ?? 50
                wantBuy = r <= 32
                wantSell = r >= 70
            case .macdCross:
                if let m = macdMap[sigBar.dateStr] {
                    wantBuy = m.dif > m.dea
                    wantSell = m.dif < m.dea
                }
            case .turtle20:
                let hi20 = closes[(sigIdx - 20)..<sigIdx].max() ?? sigPx
                let lo10 = closes[(sigIdx - 10)..<sigIdx].min() ?? sigPx
                wantBuy = sigPx > hi20 && prevSigPx <= hi20
                wantSell = sigPx < lo10
            }

            if !inPos && wantBuy && execPx > 0 {
                shares = (cash * (1.0 - fee)) / execPx
                cash = 0
                inPos = true
                entryDate = b.dateStr
                entryPrice = execPx
                entryIdx = i
            } else if inPos && wantSell && execPx > 0 {
                cash = shares * execPx * (1.0 - fee)
                let ret = ((execPx * (1.0 - fee)) / (entryPrice * (1.0 + fee)) - 1.0) * 100.0
                trades.append(BacktestTradeRecord(
                    buyDate: entryDate, buyPrice: entryPrice,
                    sellDate: b.dateStr, sellPrice: execPx,
                    holdingDays: Swift.max(1, i - entryIdx), returnPct: ret
                ))
                shares = 0
                inPos = false
            }

            let curVal = inPos ? shares * px : cash
            let nav = (curVal / initCash) * 100.0
            let bh = (px / startPx) * 100.0
            if nav > peak { peak = nav }
            let dd = (nav / peak - 1.0) * 100.0
            if dd < maxDd { maxDd = dd }
            eqPts.append(TimePoint(dateStr: b.dateStr, value: (nav * 100).rounded() / 100))
            bhPts.append(TimePoint(dateStr: b.dateStr, value: (bh * 100).rounded() / 100))
        }

        if inPos, let lastB = slice.last {
            let ret = (lastB.close / entryPrice - 1.0) * 100.0
            trades.append(BacktestTradeRecord(
                buyDate: entryDate, buyPrice: entryPrice,
                sellDate: "持仓中", sellPrice: lastB.close,
                holdingDays: Swift.max(1, n - 1 - entryIdx), returnPct: ret
            ))
        }

        let finalNav = eqPts.last?.value ?? 100.0
        let finalBh = bhPts.last?.value ?? 100.0
        let yrs = Swift.max(0.25, Double(n - 60) / 252.0)
        let cagr = (pow(Swift.max(finalNav / 100.0, 0.01), 1.0 / yrs) - 1.0) * 100.0
        let wins = trades.filter { $0.returnPct > 0 }
        let losses = trades.filter { $0.returnPct <= 0 }
        let winRate = trades.isEmpty ? 0 : (Double(wins.count) / Double(trades.count) * 100.0)
        let sumWin = wins.map(\.returnPct).reduce(0, +)
        let sumLoss = abs(losses.map(\.returnPct).reduce(0, +))
        let pf = sumLoss > 0.01 ? (sumWin / sumLoss) : (sumWin > 0 ? 9.9 : 0)

        return StrategyBacktestResult(
            equityCurve: eqPts.renderSampled(maxPoints: 180),
            benchCurve: bhPts.renderSampled(maxPoints: 180),
            totalRet: finalNav - 100.0, benchRet: finalBh - 100.0,
            cagr: cagr, maxDd: maxDd, winRate: winRate, profitFactor: pf,
            trades: trades.reversed()
        )
    }

    var body: some View {
        ScrollView(.vertical, showsIndicators: true) {
            LazyVStack(alignment: .leading, spacing: 14) {
                // 1. 标的与策略配置卡片
                VStack(alignment: .leading, spacing: 11) {
                    HStack {
                        Text("回测标的：\(selectedName)").font(.system(size: 15, weight: .bold)).foregroundStyle(theme.ink)
                        Spacer()
                        Menu {
                            ForEach(flagshipChoices) { item in
                                Button("\(item.name) (\(item.market))") {
                                    selectedSymbol = item.symbol
                                    selectedName = item.name
                                    bars = UniverseDB.shared.fetchKlineBars(symbol: item.symbol, limit: 2500)
                                }
                            }
                        } label: {
                            Label("切换标的", systemImage: "arrow.triangle.2.circlepath")
                                .font(.system(size: 11.5, weight: .bold)).foregroundStyle(theme.accent)
                                .padding(.horizontal, 10).padding(.vertical, 5).background(Capsule().fill(theme.accent.opacity(0.15)))
                        }
                    }

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 7) {
                            ForEach(QuantStrategyType.allCases) { st in
                                let active = strategy == st
                                Button {
                                    RadarHaptics.selection()
                                    strategy = st
                                } label: {
                                    Text(st.rawValue).font(.system(size: 12, weight: .bold))
                                        .foregroundStyle(active ? theme.onAccent : theme.inkSecondary)
                                        .padding(.horizontal, 11).padding(.vertical, 6.5)
                                        .background(Capsule().fill(active ? theme.accent : theme.cardSecondary))
                                }
                            }
                        }
                    }

                    Text(strategy.ruleDesc).font(.system(size: 12)).foregroundStyle(theme.inkSecondary)

                    FluidSegmentedBar(options: [(500, "约2年"), (1000, "约4年"), (2000, "约8年"), (3500, "全历史")], selection: $lookbackBars)
                }.radarCard()

                if let res = computeBacktest() {
                    let alpha = res.totalRet - res.benchRet
                    VStack(alignment: .leading, spacing: 11) {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("策略净值 vs 买入持有 (Base 100)").font(.system(size: 15, weight: .bold)).foregroundStyle(theme.ink)
                                Text("含双边万三交易手续费 · 真实逐日收盘撮合").font(.system(size: 11)).foregroundStyle(theme.inkMuted)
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

                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 9), GridItem(.flexible(), spacing: 9), GridItem(.flexible(), spacing: 9)], spacing: 9) {
                        StatTile(title: "策略总收益", value: Fmt.signed(res.totalRet, digits: 1), suffix: "%")
                        StatTile(title: "年化 CAGR", value: Fmt.signed(res.cagr, digits: 1), suffix: "%")
                        StatTile(title: "最大回撤", value: Fmt.num(res.maxDd, digits: 1), suffix: "%")
                        StatTile(title: "交易胜率", value: Fmt.num(res.winRate, digits: 0), suffix: "%")
                        StatTile(title: "盈亏比", value: Fmt.num(res.profitFactor, digits: 2), suffix: "")
                        StatTile(title: "交易笔数", value: "\(res.trades.count)", suffix: "笔")
                    }

                    // 逐笔真实交割记录表
                    VStack(alignment: .leading, spacing: 8) {
                        Text("逐笔历史交割明细（最近 \(Swift.min(res.trades.count, 30)) 笔）").font(.system(size: 15, weight: .bold)).foregroundStyle(theme.ink)
                        ForEach(Array(res.trades.prefix(30))) { tr in
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("\(tr.buyDate) → \(tr.sellDate)").font(.system(size: 12, weight: .bold, design: .monospaced)).foregroundStyle(theme.ink)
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
        .onAppear {
            if !didInit {
                didInit = true
                selectedSymbol = initialSymbol
                selectedName = initialName
                if !preloadedBars.isEmpty {
                    bars = preloadedBars
                } else {
                    bars = UniverseDB.shared.fetchKlineBars(symbol: initialSymbol, limit: 2500)
                }
            }
        }
    }
}
