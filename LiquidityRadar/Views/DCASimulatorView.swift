import SwiftUI
import Charts
import UIKit

// MARK: - 2. 指数估值智能定投实验室（6大机构策略 × 后台异步演算 × PK榜单 × 滚动胜率矩阵 × 股息/费率模拟）

enum DCAStrategyMode: Int, CaseIterable, Identifiable {
    case valuationTemp = 0
    case takeProfitRebalance = 1
    case grahamEarningsYield = 2
    case maDeviationDual = 3
    case valueAveraging = 4
    case drawdownLadder = 5
    case targetProfitCycle = 6

    var id: Int { rawValue }

    var shortTitle: String {
        switch self {
        case .valuationTemp:       return "估值温度倍投"
        case .takeProfitRebalance: return "倍投+止盈轮动"
        case .grahamEarningsYield: return "盈利收益率法"
        case .maDeviationDual:     return "估值×年线双核"
        case .valueAveraging:      return "价值平均法 VA"
        case .drawdownLadder:      return "回撤阶梯补仓"
        case .targetProfitCycle:   return "目标止盈循环"
        }
    }

    var description: String {
        switch self {
        case .valuationTemp:
            return "温度低于 15° 按设定倍数投入，15–30° 加速，30–70° 等额，70–80° 投入四成，80° 起暂停。"
        case .takeProfitRebalance:
            return "达到设定温度时分批转入现金池，每月卖出 20%、双周 12% 或每周 6%。温度低于 35° 时分批再投入。"
        case .grahamEarningsYield:
            return "按盈利收益率（1/PE）分档，达 10% 按设定倍数投入，低于 6.4% 时暂停并分批卖出。缺少有效 PE 时改用温度。"
        case .maDeviationDual:
            return "温度低于 30° 且价格低于年均线至少 8% 时增加 0.5 倍投入。温度达到 70° 且高于年均线至少 20% 时暂停。"
        case .valueAveraging:
            return "按年化增长 8% 的假设计算目标市值，按上期持仓与目标的差额增减投入，超出时部分卖出。8% 仅为路径参数。"
        case .drawdownLadder:
            return "相对近两年高点回撤达到 8%、18%、28% 时逐档加大投入。接近高点且温度达到 75° 时减至三成。"
        case .targetProfitCycle:
            return "满 6 期、持仓超过基准单笔的 3 倍且达到目标收益时卖出 80%，按成交价重设余下持仓的下一轮收益基准。"
        }
    }
}

enum DCAHorizonOption: Int, CaseIterable, Identifiable {
    case all = 0
    case y10 = 120
    case y5 = 60
    case y3 = 36
    case y1 = 12

    var id: Int { rawValue }
    var title: String {
        switch self {
        case .all: return "可用全部"
        case .y10: return "近10年"
        case .y5:  return "近5年"
        case .y3:  return "近3年"
        case .y1:  return "近1年"
        }
    }
    var tradingDays: Int {
        switch self {
        case .all: return 0
        case .y10: return 2520
        case .y5:  return 1260
        case .y3:  return 756
        case .y1:  return 252
        }
    }
}

enum DCAFrequencyOption: Int, CaseIterable, Identifiable {
    case weekly = 5
    case biweekly = 10
    case monthly = 21

    var id: Int { rawValue }
    var title: String {
        switch self {
        case .weekly:   return "每周"
        case .biweekly: return "双周"
        case .monthly:  return "每月"
        }
    }
    var periodsPerYear: Double {
        switch self {
        case .weekly:   return 52.0
        case .biweekly: return 26.0
        case .monthly:  return 12.0
        }
    }
    var unitLabel: String {
        switch self {
        case .weekly:   return "周"
        case .biweekly: return "双周"
        case .monthly:  return "月"
        }
    }
}

enum DCASheetTarget: Identifiable {
    case picker
    case drill(DrillDownTarget)

    var id: String {
        switch self {
        case .picker: return "picker"
        case .drill(let t): return "drill_\(t.id)"
        }
    }
}

struct DCASimulatorView: View {
    @EnvironmentObject var store: MarketStore
    @EnvironmentObject var router: AppRouter
    @Environment(\.radarTheme) var theme
    var initialCode: String = "SH000300"
    var hidesDock: Bool = true

    @State var dcaLabTab: Int = 0 // 0=单指数精测, 1=四象限组合定投
    @State var chartMode: Int = 0 // 0=收益率曲线, 1=微笑曲线(市价vs成本)
    @State var selectedCode: String = "SH000300"
    @State var selectedName: String = "沪深300"
    @State var selectedKlineSymbol: String = "sh000300"
    @State var strategyMode: DCAStrategyMode = .takeProfitRebalance
    @State var frequency: DCAFrequencyOption = .monthly
    @State var horizon: DCAHorizonOption = .all
    @State var perPeriodAmount: Double = 3000
    @State var lowMultiplier: Double = 2.0
    @State var takeProfitPct: Double = 78.0
    @State var targetProfitPct: Double = 25.0
    @State var loadedBars: [OHLCVBar] = []
    @State var isLoadingBars: Bool = false
    @State var includeDividend: Bool = false
    @State var useRealFee: Bool = true
    @State var cachedSimResult: DCAResult? = nil
    @State var dcaArena: [ValuationDCAEngine.DCAStrategyPKRow] = []
    @State var rollingStats: [ValuationDCAEngine.DCARollingHorizonStat] = []
    @State var isComputingSim: Bool = false
    @State var activeSheet: DCASheetTarget? = nil
    @State var didInit: Bool = false

    // 四象限组合定投回测状态
    @State var portPresetIdx: Int = 0
    @State var portRebalanceAnnual: Bool = true
    @State var portMonthlyBudget: Double = 5000
    @State var portResult: ValuationDCAEngine.PortfolioDCAResult? = nil
    @State var isComputingPort: Bool = false

    private var simComputeKey: String {
        "\(selectedCode)|\(selectedKlineSymbol)|\(strategyMode.rawValue)|\(frequency.rawValue)|\(horizon.rawValue)|\(Int(perPeriodAmount))|\(Int(lowMultiplier * 10))|\(Int(takeProfitPct))|\(Int(targetProfitPct))|\(includeDividend)|\(useRealFee)|\(loadedBars.count)|\(loadedBars.last?.dateStr ?? "")|\(loadedBars.last?.close ?? 0)|\(store.data?.eva.date ?? "")"
    }

    private var portComputeKey: String {
        "\(dcaLabTab)|\(portPresetIdx)|\(portRebalanceAnnual)|\(Int(portMonthlyBudget))|\(includeDividend)|\(useRealFee)"
    }

    private var availableIndices: [EvaItem] {
        store.data?.eva.items ?? []
    }

    private var selectedItem: EvaItem? {
        availableIndices.first(where: { $0.code.uppercased() == selectedCode.uppercased() })
    }

    struct DCAResult {
        let periods: Int
        let dateRangeText: String
        let priceSourceLabel: String
        let isRealPrice: Bool
        let normalInvested: Double
        let normalValue: Double
        let normalRet: Double
        let normalXIRR: Double?
        let normalMaxDD: Double
        let normalWinRate: Double
        let smartInvested: Double
        let smartValue: Double
        let smartCashPool: Double
        let smartRet: Double
        let smartXIRR: Double?
        let smartMaxDD: Double
        let smartWinRate: Double
        let lumpSumRet: Double
        let lumpSumMaxDD: Double
        let costAdvantagePct: Double
        let lowZoneInvested: Double
        let midZoneInvested: Double
        let highZoneInvested: Double
        let takeProfitEvents: Int
        let curveNormal: [TimePoint]
        let curveSmart: [TimePoint]
        let curveLumpSum: [TimePoint]
        let yearlyRows: [DCAYearRow]
        let priceCurve: [TimePoint]
        let normCostCurve: [TimePoint]
        let smartCostCurve: [TimePoint]
        let maxFloatingLossYuan: Double
        let maxUnderwaterPeriods: Int
        let peakPeriodAmount: Double
        let peakYearAmount: Double
        let smartSharpe: Double?
    }

    private func resolveKlineSymbol(for code: String) -> String {
        let up = code.uppercased()
        if ["SH", "SZ", "BJ"].contains(String(up.prefix(2))), up.count == 8 { return up.lowercased() }
        if ["NDX", "SP500", "HKHSI", "HKHSTECH"].contains(up) { return up.lowercased() }
        if let item = store.data?.eva.items.first(where: { $0.code.uppercased() == up }) {
            let prof = ValuationDCAEngine.profile(for: item)
            if let sym = prof.primaryEtfSymbol, !sym.isEmpty { return sym }
        }
        if up.hasPrefix("SH") || up.hasPrefix("SZ") || up.hasPrefix("BJ") {
            return up.lowercased()
        }
        return code.lowercased()
    }

    private func loadFullHistoryForCurrent() async {
        isLoadingBars = true
        let sym = selectedKlineSymbol
        let local = await Task.detached(priority: .userInitiated) {
            let mapped = FullHistoryKlineLoader.tencentSymbol(forCatalogId: sym)?.sym ?? sym
            return UniverseDB.shared.fetchKlineBars(symbol: mapped, limit: 25000)
        }.value
        guard !Task.isCancelled else { return }
        guard selectedKlineSymbol == sym else { return }
        if !local.isEmpty { loadedBars = local }
        if ["ndx","sp500","hkhsi","hkhstech"].contains(sym) {
            isLoadingBars = false
            return
        }
        let fetched = await FullHistoryKlineLoader.shared.loadDaily(symbol: sym, existingBars: local)
        await MainActor.run {
            if !Task.isCancelled && self.selectedKlineSymbol == sym {
                self.loadedBars = fetched.isEmpty ? local : fetched
                self.isLoadingBars = false
            }
        }
    }

    private func recomputeDCASimAsync() async {
        let barsSnap = loadedBars
        let codeSnap = selectedCode
        let kSymSnap = selectedKlineSymbol
        let modeSnap = strategyMode
        let freqSnap = frequency
        let horSnap = horizon
        let amtSnap = perPeriodAmount
        let multSnap = lowMultiplier
        let tpSnap = takeProfitPct
        let tgtSnap = targetProfitPct
        let incDiv = includeDividend
        let feeRate = useRealFee ? 0.0001 : 0.0
        let evaSnap = store.data?.eva
        let pePts = evaSnap?.peHist[codeSnap] ?? []
        let pbPts = evaSnap?.pbHist[codeSnap] ?? []
        let divYield = ValuationDCAEngine.estimateAnnualDivYield(forCode: codeSnap, eva: evaSnap)

        guard barsSnap.count >= 8 else {
            isComputingSim = false
            cachedSimResult = nil
            dcaArena = []
            rollingStats = []
            return
        }
        try? await Task.sleep(nanoseconds: 120_000_000)
        guard !Task.isCancelled else { return }
        isComputingSim = true

        let output = await Task.detached(priority: .userInitiated) { () -> (DCAResult?, [ValuationDCAEngine.DCAStrategyPKRow], [ValuationDCAEngine.DCARollingHorizonStat]) in
            let weeks = freqSnap == .monthly ? 0 : (freqSnap == .weekly ? 1 : 2)
            let fullPoints = HistoricalSampling.samples(barsSnap, weeks: weeks).map {
                (dateStr: $0.dateStr, date: $0.date, price: $0.close)
            }
            guard fullPoints.count >= 8, let endDate = fullPoints.last?.date else {
                return (nil, [], [])
            }
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .current
            let cutoff = calendar.date(byAdding: .month, value: -horSnap.rawValue, to: endDate) ?? .distantPast
            let startIndex = horSnap == .all ? 0 : (fullPoints.firstIndex { $0.date > cutoff } ?? fullPoints.count)
            let activeCount = fullPoints.count - startIndex
            guard activeCount >= 6, let lastPt = fullPoints.last else { return (nil, [], []) }

            let dates = fullPoints.map(\.dateStr)
            let allPE = ValuationDCAEngine.valuationHistory(pePts, on: dates)
            let allPB = ValuationDCAEngine.valuationHistory(pbPts, on: dates)

            let mainRun = ValuationDCAEngine.computeDCARun(
                fullPoints: fullPoints, allPEHistory: allPE, allPBHistory: allPB,
                startIndex: startIndex, modeId: modeSnap.rawValue,
                periodsPerYear: freqSnap.periodsPerYear, perPeriodAmount: amtSnap,
                lowMultiplier: multSnap, takeProfitPct: tpSnap, targetProfitPct: tgtSnap,
                includeDividend: incDiv, annualDivYieldPct: divYield, feeRate: feeRate,
                isMonthlyFreq: freqSnap == .monthly, isBiweeklyFreq: freqSnap == .biweekly
            )
            var dcaRes: DCAResult? = nil
            if let r = mainRun {
                let rangeText = "\(fullPoints[startIndex].dateStr) → \(lastPt.dateStr)"
                let sigTag = "温度信号：估值 \(r.valuationPeriods) 期，价格 \(r.priceFallbackPeriods) 期，中性预热 \(r.warmupPeriods) 期"
                let extra = (incDiv ? " · 含股息\(String(format: "%.1f", divYield))%" : "") + (feeRate > 0 ? " · 万1费率" : "")
                dcaRes = DCAResult(
                    periods: activeCount,
                    dateRangeText: rangeText,
                    priceSourceLabel: "\(kSymSnap.uppercased() == codeSnap.uppercased() ? "" : "跟踪标的 ")\(kSymSnap.uppercased()) · \(sigTag)\(extra)",
                    isRealPrice: kSymSnap.uppercased() == codeSnap.uppercased(),
                    normalInvested: r.normalInvested, normalValue: r.normalValue,
                    normalRet: r.normalRet, normalXIRR: r.normalXIRR,
                    normalMaxDD: r.normalMaxDD, normalWinRate: r.normalWinRate,
                    smartInvested: r.smartInvested, smartValue: r.smartValue, smartCashPool: r.smartCashPool,
                    smartRet: r.smartRet, smartXIRR: r.smartXIRR,
                    smartMaxDD: r.smartMaxDD, smartWinRate: r.smartWinRate,
                    lumpSumRet: r.lumpSumRet, lumpSumMaxDD: r.lumpSumMaxDD,
                    costAdvantagePct: r.costAdvPct,
                    lowZoneInvested: r.lowInv, midZoneInvested: r.midInv, highZoneInvested: r.highInv,
                    takeProfitEvents: r.tpEvents,
                    curveNormal: r.cNorm, curveSmart: r.cSmart, curveLumpSum: r.cLump,
                    yearlyRows: r.yearlyRows,
                    priceCurve: r.priceCurve, normCostCurve: r.normCostCurve, smartCostCurve: r.smartCostCurve,
                    maxFloatingLossYuan: r.maxFloatingLossYuan, maxUnderwaterPeriods: r.maxUnderwaterPeriods,
                    peakPeriodAmount: r.peakPeriodAmount, peakYearAmount: r.peakYearAmount, smartSharpe: r.smartSharpe
                )
            }

            // 全 7 大策略同台 PK 榜
            var pkRows: [ValuationDCAEngine.DCAStrategyPKRow] = []
            for m in DCAStrategyMode.allCases {
                let run = m == modeSnap ? mainRun : ValuationDCAEngine.computeDCARun(
                    fullPoints: fullPoints, allPEHistory: allPE, allPBHistory: allPB,
                    startIndex: startIndex, modeId: m.rawValue,
                    periodsPerYear: freqSnap.periodsPerYear, perPeriodAmount: amtSnap,
                    lowMultiplier: multSnap, takeProfitPct: tpSnap, targetProfitPct: tgtSnap,
                    includeDividend: incDiv, annualDivYieldPct: divYield, feeRate: feeRate,
                    isMonthlyFreq: freqSnap == .monthly, isBiweeklyFreq: freqSnap == .biweekly
                )
                if let r = run {
                    pkRows.append(ValuationDCAEngine.DCAStrategyPKRow(
                        modeId: m.rawValue, title: m.shortTitle,
                        totalRet: r.smartRet, xirr: r.smartXIRR, maxDD: r.smartMaxDD,
                        finalValue: r.smartValue, invested: r.smartInvested,
                        cashPool: r.smartCashPool, costAdvPct: r.costAdvPct
                    ))
                }
            }
            pkRows.sort { a, b in
                switch (a.xirr, b.xirr) {
                case let (lhs?, rhs?): return lhs > rhs
                case (_?, nil): return true
                case (nil, _?): return false
                case (nil, nil): return a.totalRet > b.totalRet
                }
            }

            // 滚动起投胜率矩阵（始终按月度样本计算 1Y/2Y/3Y/5Y）
            let monthlySamples = HistoricalSampling.samples(barsSnap, weeks: 0).map {
                (dateStr: $0.dateStr, date: $0.date, price: $0.close)
            }
            let rolling = ValuationDCAEngine.computeRollingWinRates(points: monthlySamples)
            return (dcaRes, pkRows, rolling)
        }.value

        guard !Task.isCancelled else { return }
        cachedSimResult = output.0
        dcaArena = output.1
        rollingStats = output.2
        isComputingSim = false
    }

    var portfolioPresets: [(title: String, desc: String, legs: [(code: String, sym: String, name: String, weight: Double, div: Double)])] {
        [
            ("经典四象限", "沪深300(35%) + 中证红利(25%) + 创业板(20%) + 纳指100(20%)", [
                ("SH000300", "sh000300", "沪深300", 35, 2.8),
                ("SH000922", "sh000922", "中证红利", 25, 5.1),
                ("SZ399006", "sz399006", "创业板指", 20, 1.0),
                ("NDX", "ndx", "纳指100", 20, 0.7)
            ]),
            ("中美红利黄金全天候", "沪深300(30%) + 中证红利(30%) + 标普500(25%) + 黄金ETF(15%)", [
                ("SH000300", "sh000300", "沪深300", 30, 2.8),
                ("SH000922", "sh000922", "中证红利", 30, 5.1),
                ("SP500", "sp500", "标普500", 25, 1.3),
                ("GOLD", "sh518880", "黄金ETF", 15, 0.0)
            ]),
            ("中国核心哑铃", "沪深300(35%) + 中证红利(35%) + 恒生科技(30%)", [
                ("SH000300", "sh000300", "沪深300", 35, 2.8),
                ("SH000922", "sh000922", "中证红利", 35, 5.1),
                ("HKHSTECH", "hkhstech", "恒生科技", 30, 1.2)
            ])
        ]
    }

    private func recomputePortfolioDCAAsync() async {
        guard dcaLabTab == 1 else { return }
        let preset = portfolioPresets[min(portPresetIdx, portfolioPresets.count - 1)]
        let budget = portMonthlyBudget
        let rebal = portRebalanceAnnual
        let incDiv = includeDividend
        let feeRate = useRealFee ? 0.0001 : 0.0
        isComputingPort = true

        try? await Task.sleep(nanoseconds: 120_000_000)
        guard !Task.isCancelled else { return }
        let res = await Task.detached(priority: .userInitiated) { () -> ValuationDCAEngine.PortfolioDCAResult? in
            var loadedLegs: [(code: String, name: String, weight: Double, divYieldPct: Double, points: [(dateStr: String, date: Date, price: Double)])] = []
            for leg in preset.legs {
                var bars = UniverseDB.shared.fetchKlineBars(symbol: leg.sym, limit: 25000)
                if bars.isEmpty {
                    bars = UniverseDB.shared.fetchKlineBars(symbol: leg.code.lowercased(), limit: 25000)
                }
                let monthly = HistoricalSampling.samples(bars, weeks: 0).map { (dateStr: $0.dateStr, date: $0.date, price: $0.close) }
                if monthly.count >= 12 {
                    loadedLegs.append((leg.code, leg.name, leg.weight, leg.div, monthly))
                }
            }
            guard loadedLegs.count == preset.legs.count else { return nil }
            return ValuationDCAEngine.computePortfolioDCARun(
                legs: loadedLegs,
                perPeriodAmount: budget,
                rebalanceAnnual: rebal,
                includeDividend: incDiv,
                feeRate: feeRate
            )
        }.value

        guard !Task.isCancelled else { return }
        portResult = res
        isComputingPort = false
    }

    var body: some View {
        ScrollView(.vertical, showsIndicators: true) {
            VStack(alignment: .leading, spacing: 14) {
                FluidSegmentedBar(
                    options: [(0, "单指数精测 (7策略)"), (1, "四象限组合定投")],
                    selection: $dcaLabTab
                )

                if dcaLabTab == 1 {
                    portfolioDCASection
                } else {
                    configPanel
                    if (isLoadingBars || isComputingSim) && cachedSimResult == nil {
                        HStack(spacing: 10) {
                            ProgressView().tint(theme.accent)
                            Text("正在后台无未来函数回测 \(selectedName)（7 大策略 PK + 微笑曲线 + 滚动胜率）…")
                                .font(.system(size: 12.5)).foregroundStyle(theme.inkSecondary)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .radarCard()
                    }
                    if let res = cachedSimResult {
                        resultChartCard(res)
                        resultMetricsGrid(res)
                        bearStressCard(res)
                        if !dcaArena.isEmpty { dcaPKArenaCard }
                        if !rollingStats.isEmpty { rollingWinRateCard }
                        zoneAllocationCard(res)
                    } else if !isLoadingBars && !isComputingSim && didInit {
                        Text("当前标的没有足够的历史成交价或有效投入期。请稍后重试，或调整周期、策略与标的。")
                            .font(.footnote).foregroundStyle(theme.inkSecondary).radarCard()
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 10)
            .padding(.bottom, hidesDock ? 36 : 98)
        }
        .background(AmbientCanvasBackground())
        .navigationTitle("智能定投实验室")
        .navigationBarTitleDisplayMode(.large)
        .hidesFloatingDock(hidesDock)
        .marketTask(id: selectedKlineSymbol) {
            if !didInit {
                didInit = true
                if initialCode.uppercased() == "PORTFOLIO" {
                    dcaLabTab = 1
                    selectedCode = "SH000300"
                    selectedName = "沪深300"
                    selectedKlineSymbol = resolveKlineSymbol(for: "SH000300")
                } else {
                    selectedCode = initialCode
                    if let it = store.data?.eva.items.first(where: { $0.code.uppercased() == initialCode.uppercased() }) {
                        selectedName = it.name
                    } else {
                        selectedName = initialCode
                    }
                    selectedKlineSymbol = resolveKlineSymbol(for: initialCode)
                }
            }
            await loadFullHistoryForCurrent()
        }
        .marketTask(id: simComputeKey) {
            await recomputeDCASimAsync()
        }
        .marketTask(id: portComputeKey) {
            await recomputePortfolioDCAAsync()
        }
        .sheet(item: $activeSheet) { sheet in
            switch sheet {
            case .picker:
                DCATargetPickerSheet(
                    selectedName: selectedName,
                    onSelect: { code, name, klineSym in
                        selectedCode = code
                        selectedName = name
                        let resolved = availableIndices.contains { $0.code.uppercased() == code.uppercased() } ? resolveKlineSymbol(for: code) : klineSym
                        if resolved != selectedKlineSymbol {
                            loadedBars = []
                            cachedSimResult = nil
                            selectedKlineSymbol = resolved
                        }
                        activeSheet = nil
                    }
                )
                .environmentObject(store)
                .environment(\.radarTheme, theme)
                .preferredColorScheme(theme.colorScheme)
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
                .liquidGlassSheetBackdrop()
            case .drill(let target):
                DrillDownSheetView(target: target)
                    .environmentObject(store)
                    .environmentObject(router)
                    .environment(\.radarTheme, theme)
                    .preferredColorScheme(theme.colorScheme)
                    .presentationDetents([.medium, .large])
                    .presentationDragIndicator(.visible)
                    .liquidGlassSheetBackdrop()
            }
        }
    }

    private var configPanel: some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("定投标的（支持全市场指数/ETF/个股）").font(.system(size: 12, weight: .semibold)).foregroundStyle(theme.inkMuted)
                    HStack(spacing: 6) {
                        Text(selectedName).font(.system(size: 16.5, weight: .bold)).foregroundStyle(theme.ink)
                        Text(selectedCode.uppercased())
                            .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                            .foregroundStyle(theme.inkMuted)
                            .padding(.horizontal, 6).padding(.vertical, 2)
                            .background(Capsule().fill(theme.cardSecondary))
                    }
                }
                Spacer()
                Button {
                    RadarHaptics.light()
                    activeSheet = .picker
                } label: {
                    Label("拼音搜标的", systemImage: "magnifyingglass")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(theme.onAccent)
                        .padding(.horizontal, 11).padding(.vertical, 7)
                        .background(Capsule().fill(theme.accent))
                }
                .buttonStyle(.plain)
            }

            if let it = selectedItem {
                let rep = ValuationDCAEngine.analyze(item: it, snapshot: store.data)
                HStack(spacing: 8) {
                    Text("当下 \(Fmt.num(rep.temperature, digits: 1))° · \(rep.stage.title) · 建议 \(Fmt.num(rep.baseMultiplier, digits: 1))×")
                        .font(.system(size: 11, weight: .bold, design: .monospaced))
                        .foregroundStyle(rep.stage.tone >= 1 ? theme.rawGreen : (rep.stage.tone == 0 ? theme.accent : theme.rawRed))
                    Spacer()
                    Button {
                        RadarHaptics.medium()
                        DCAPlanStore.shared.addOrUpdatePlan(
                            code: it.code,
                            name: it.name,
                            etfSymbol: ValuationDCAEngine.profile(for: it).primaryEtfSymbol ?? "",
                            baseMonthlyAmount: perPeriodAmount * frequency.periodsPerYear / 12.0,
                            frequencyRaw: frequency.title
                        )
                        store.showToast("已加入我的定投计划：\(it.name)")
                    } label: {
                        Label("加计划", systemImage: "plus.circle.fill")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(theme.rawGreen)
                    }
                    .buttonStyle(.plain)
                    Button {
                        router.presentSheet(.createAlert(assetId: it.code))
                    } label: {
                        Label("设预警", systemImage: "bell.badge.plus")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(theme.rawRed)
                    }
                    .buttonStyle(.plain)
                    Button {
                        router.push(.valuationDetail(code: it.code))
                    } label: {
                        HStack(spacing: 3) {
                            Text("估值台")
                            Image(systemName: "arrow.up.right")
                        }
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(theme.blue)
                    }
                    .buttonStyle(.plain)
                }
            }

            // 6 大定投策略切换
            VStack(alignment: .leading, spacing: 6) {
                Text("智能定投策略模式").font(.system(size: 12, weight: .bold)).foregroundStyle(theme.inkSecondary)
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 7), GridItem(.flexible(), spacing: 7)], spacing: 7) {
                    ForEach(DCAStrategyMode.allCases) { m in
                        let active = strategyMode == m
                        Button {
                            RadarHaptics.selection()
                            strategyMode = m
                        } label: {
                            Text(m.shortTitle)
                                .font(.system(size: 11.5, weight: active ? .bold : .medium))
                                .foregroundStyle(active ? theme.onAccent : theme.inkSecondary)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 8)
                                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(active ? theme.accent : theme.cardSecondary))
                        }.buttonStyle(.plain)
                    }
                }
                Text(strategyMode.description)
                    .font(.system(size: 11))
                    .foregroundStyle(theme.inkMuted)
                    .lineSpacing(2.5)
            }

            // 定投频率
            HStack(spacing: 6) {
                Text("定投频率").font(.system(size: 12, weight: .semibold)).foregroundStyle(theme.inkSecondary)
                Spacer()
                ForEach(DCAFrequencyOption.allCases) { f in
                    let active = frequency == f
                    Button {
                        RadarHaptics.selection()
                        frequency = f
                    } label: {
                        Text(f.title)
                            .font(.system(size: 11, weight: active ? .bold : .medium))
                            .foregroundStyle(active ? theme.onAccent : theme.inkSecondary)
                            .padding(.horizontal, 10).padding(.vertical, 5)
                            .background(Capsule().fill(active ? theme.accent : theme.cardSecondary))
                    }.buttonStyle(.plain)
                }
            }

            // 回测周期
            HStack(spacing: 5) {
                Text("回测区间").font(.system(size: 12, weight: .semibold)).foregroundStyle(theme.inkSecondary)
                Spacer()
                ForEach(DCAHorizonOption.allCases) { h in
                    let active = horizon == h
                    Button {
                        RadarHaptics.selection()
                        horizon = h
                    } label: {
                        Text(h.title)
                            .font(.system(size: 10.5, weight: active ? .bold : .medium))
                            .foregroundStyle(active ? theme.onAccent : theme.inkSecondary)
                            .padding(.horizontal, 8).padding(.vertical, 5)
                            .background(Capsule().fill(active ? theme.blue : theme.cardSecondary))
                    }.buttonStyle(.plain)
                }
            }

            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text("\(frequency.title)基准投入").font(.system(size: 12.5, weight: .semibold)).foregroundStyle(theme.inkSecondary)
                    Spacer()
                    Text("¥\(Fmt.num(perPeriodAmount, digits: 0)) / \(frequency.unitLabel)").font(.system(size: 13.5, weight: .bold, design: .monospaced)).foregroundStyle(theme.accent)
                }
                Slider(value: $perPeriodAmount, in: 500...20000, step: 500).tint(theme.accent)
                let annual = perPeriodAmount * frequency.periodsPerYear
                Text("等额投入折算  ¥\(Fmt.num(annual / 12, digits: 0))/月  ·  ¥\(Fmt.num(annual, digits: 0))/年，智能策略随信号调整。")
                    .font(.caption).foregroundStyle(theme.inkSecondary)
            }

            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text("低估极寒区加仓倍数").font(.system(size: 12.5, weight: .semibold)).foregroundStyle(theme.inkSecondary)
                    Spacer()
                    Text("\(Fmt.num(lowMultiplier, digits: 1))× 倍投").font(.system(size: 13.5, weight: .bold, design: .monospaced)).foregroundStyle(theme.rawGreen)
                }
                Slider(value: $lowMultiplier, in: 1.5...3.0, step: 0.5).tint(theme.rawGreen)
            }

            if strategyMode == .takeProfitRebalance {
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("高估分批止盈触发线").font(.system(size: 12.5, weight: .semibold)).foregroundStyle(theme.inkSecondary)
                        Spacer()
                        Text("温度 ≥ \(Int(takeProfitPct))°").font(.system(size: 13.5, weight: .bold, design: .monospaced)).foregroundStyle(theme.rawRed)
                    }
                    Slider(value: $takeProfitPct, in: 65...90, step: 1).tint(theme.rawRed)
                }
            } else if strategyMode == .targetProfitCycle {
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("目标收益率一键止盈线").font(.system(size: 12.5, weight: .semibold)).foregroundStyle(theme.inkSecondary)
                        Spacer()
                        Text("盈利 ≥ +\(Int(targetProfitPct))%").font(.system(size: 13.5, weight: .bold, design: .monospaced)).foregroundStyle(theme.rawGreen)
                    }
                    Slider(value: $targetProfitPct, in: 15...50, step: 5).tint(theme.rawGreen)
                }
            }

            HStack(spacing: 12) {
                Toggle("按当前股息率估算再投", isOn: $includeDividend).font(.system(size: 11.5, weight: .semibold)).tint(theme.rawGreen)
                Toggle("万1实盘费率", isOn: $useRealFee).font(.system(size: 11.5, weight: .semibold)).tint(theme.blue)
            }
        }.radarCard()
    }

}
