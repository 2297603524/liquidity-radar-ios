import SwiftUI
import Charts
import UIKit

// MARK: - 1. 全市场 39 资产量化信号扫描雷达（RSI / MACD / 均线 / 52W回撤 / 夏普）

struct SignalScannerView: View {
    @EnvironmentObject private var store: MarketStore
    @EnvironmentObject private var router: AppRouter
    @Environment(\.radarTheme) private var theme
    var initialTag: String = "全部"
    var hidesDock: Bool = true

    @State private var useDaily = true
    @State private var filterTag: String = "全部"
    @State private var sortMode: Int = 0 // 0=趋势得分, 1=20日动量, 2=RSI最低(超卖), 3=夏普最高
    @State private var catFilter: String = "全部"
    @State private var minScore: Double = 0
    @State private var showFilterSheet: Bool = false
    @State private var didInit: Bool = false

    private let filterOptions = ["全部", "多头突破", "MACD金叉", "RSI超卖坑", "均线空头", "震荡蓄势"]

    private var categories: [String] {
        var out = ["全部"]
        for s in (store.data?.quant?.signals ?? []) { if !out.contains(s.category) { out.append(s.category) } }
        return out
    }

    private var rows: [QuantSignalRow] {
        let all = store.data?.quant?.signals ?? []
        let sub = all.filter { r in
            (filterTag == "全部" || r.signalTag == filterTag) &&
            (catFilter == "全部" || r.category == catFilter) &&
            Double(r.trendScore) >= minScore
        }
        switch sortMode {
        case 1: return sub.sorted { $0.chg20d > $1.chg20d }
        case 2: return sub.sorted { $0.rsi14 < $1.rsi14 }
        case 3: return sub.sorted { ($0.sharpe ?? -99) > ($1.sharpe ?? -99) }
        default: return sub.sorted { $0.trendScore > $1.trendScore }
        }
    }

    private func tagColor(_ tag: String) -> Color {
        switch tag {
        case "多头突破":   return theme.upRed
        case "MACD金叉":   return theme.accent
        case "RSI超卖坑":  return theme.rawGreen
        case "均线空头":   return theme.downGreen
        case "RSI超买区":  return theme.orange
        default:           return theme.blue
        }
    }

    var body: some View {
        ScrollView(.vertical, showsIndicators: true) {
            VStack(alignment: .leading, spacing: 13) {
                Picker("信号来源", selection: $useDaily) {
                    Text("日线评分").tag(true)
                    Text("跨资产快照").tag(false)
                }.pickerStyle(.segmented)
                if useDaily {
                    DailySignalList()
                } else {
                    snapshotContent
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 10)
            .padding(.bottom, hidesDock ? 36 : 98)
        }
        .background(AmbientCanvasBackground())
        .navigationTitle("量化信号扫描雷达")
        .navigationBarTitleDisplayMode(.large)
        .hidesFloatingDock(hidesDock)
        .onAppear {
            if !didInit {
                didInit = true
                filterTag = initialTag
                useDaily = initialTag == "全部"
            }
        }
    }

    private var snapshotContent: some View {
        LazyVStack(alignment: .leading, spacing: 13) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 7) {
                    ForEach(filterOptions, id: \.self) { t in
                        let active = filterTag == t
                        Button {
                            RadarHaptics.selection()
                            filterTag = t
                        } label: {
                            Text(t).font(.system(size: 12, weight: .bold))
                                .foregroundStyle(active ? theme.onAccent : theme.inkSecondary)
                                .padding(.horizontal, 12).padding(.vertical, 6.5)
                                .background(Capsule().fill(active ? theme.accent : theme.cardSecondary))
                        }
                    }
                }
            }

            HStack {
                FluidSegmentedBar(
                    options: [(0, "趋势分"), (1, "20日强"), (2, "RSI低"), (3, "夏普高")],
                    selection: $sortMode
                )
                FilterTriggerButton(title: "筛选", activeCount: (catFilter != "全部" ? 1 : 0) + (minScore > 0 ? 1 : 0)) {
                    showFilterSheet = true
                }
            }

            ActiveFilterChipsBar(
                chips: [
                    catFilter != "全部" ? ActiveFilterChip(id: "c", label: "类别: \(catFilter)") { catFilter = "全部" } : nil,
                    minScore > 0 ? ActiveFilterChip(id: "s", label: "趋势分 ≥ \(Int(minScore))") { minScore = 0 } : nil
                ].compactMap { $0 }
            ) { filterTag = "全部"; catFilter = "全部"; minScore = 0 }

            Text("快照筛选 \(rows.count) 项 · \(store.data?.quant?.updated ?? "日期缺失") · 点入查看日线分析")
                .font(.system(size: 11, design: .monospaced)).foregroundStyle(theme.inkMuted)

            if rows.isEmpty {
                RadarEmptyStateView(
                    icon: "dot.radiowaves.left.and.right",
                    title: "没有符合条件的量化信号",
                    message: "当前标签或趋势分阈值下暂无命中资产，可重置筛选查看全部 39 项跨资产雷达。",
                    primaryTitle: "重置信号筛选",
                    primaryAction: { filterTag = "全部"; catFilter = "全部"; minScore = 0 }
                )
            } else {
                LazyVStack(spacing: 9) {
                    ForEach(rows) { r in
                        Button {
                            router.openSmartAsset(id: r.id)
                        } label: {
                            signalCard(r)
                        }.buttonStyle(ScalePressStyle())
                    }
                }
            }
        }
        .sheet(isPresented: $showFilterSheet) {
            NavigationStack {
                ScrollView(.vertical, showsIndicators: true) {
                    VStack(alignment: .leading, spacing: 14) {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("资产大类").font(.system(size: 14, weight: .bold))
                            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                                ForEach(categories, id: \.self) { c in
                                    let active = catFilter == c
                                    Button { catFilter = c } label: {
                                        Text(c).font(.system(size: 12, weight: .bold))
                                            .foregroundStyle(active ? theme.onAccent : theme.inkSecondary)
                                            .frame(maxWidth: .infinity).padding(.vertical, 8)
                                            .background(RoundedRectangle(cornerRadius: 10).fill(active ? theme.accent : theme.cardSecondary))
                                    }
                                }
                            }
                        }.radarCard()
                        VStack(alignment: .leading, spacing: 5) {
                            HStack { Text("最低趋势评分").font(.system(size: 13.5, weight: .bold)); Spacer(); Text("≥ \(Int(minScore)) 分").font(.system(size: 13, weight: .bold, design: .monospaced)).foregroundStyle(theme.accent) }
                            Slider(value: $minScore, in: 0...90, step: 10).tint(theme.accent)
                        }.radarCard()
                        HStack(spacing: 10) {
                            Button("重置") { catFilter = "全部"; minScore = 0; filterTag = "全部" }
                                .font(.system(size: 14, weight: .bold)).foregroundStyle(theme.inkSecondary)
                                .frame(maxWidth: .infinity).padding(.vertical, 12).background(RoundedRectangle(cornerRadius: 12).fill(theme.cardSecondary))
                            Button("查看 \(rows.count) 项信号") { showFilterSheet = false }
                                .font(.system(size: 14, weight: .bold)).foregroundStyle(theme.onAccent)
                                .frame(maxWidth: .infinity).padding(.vertical, 12).background(RoundedRectangle(cornerRadius: 12).fill(theme.accent))
                        }
                    }.padding(16)
                }
                .background(AmbientCanvasBackground())
                .navigationTitle("量化雷达高级筛选")
                .navigationBarTitleDisplayMode(.inline)
            }
            .environment(\.radarTheme, theme)
            .preferredColorScheme(theme.colorScheme)
            .presentationDetents([.medium])
            .presentationDragIndicator(.visible)
            .liquidGlassSheetBackdrop()
        }
    }

    private func signalCard(_ r: QuantSignalRow) -> some View {
        let tc = tagColor(r.signalTag)
        let scoreCol = r.trendScore >= 65 ? theme.upRed : (r.trendScore <= 35 ? theme.downGreen : theme.accent)
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(r.name).font(.system(size: 14.5, weight: .bold)).foregroundStyle(theme.ink)
                        Text(r.category).font(.system(size: 9.5, weight: .semibold)).foregroundStyle(theme.inkMuted)
                            .padding(.horizontal, 6).padding(.vertical, 2).background(Capsule().fill(theme.cardSecondary))
                    }
                    Text("\(Fmt.num(r.price, digits: r.digits))\(r.unit) · \(r.date)")
                        .font(.system(size: 11.5, design: .monospaced)).foregroundStyle(theme.inkSecondary)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 4) {
                    Text(r.signalTag).font(.system(size: 11, weight: .bold)).foregroundStyle(tc)
                        .padding(.horizontal, 8).padding(.vertical, 3).background(Capsule().fill(tc.opacity(0.15)))
                    Text("趋势 \(r.trendScore) 分").font(.system(size: 11.5, weight: .bold, design: .monospaced)).foregroundStyle(scoreCol)
                }
            }

            ProgressBarSlim(ratio: Double(r.trendScore) / 100.0, color: scoreCol).frame(height: 4.5)

            HStack(spacing: 0) {
                miniMetric("20日", r.unit == "%" ? Fmt.signed(r.chg20d, digits: 2) : Fmt.signed(r.chg20d, digits: 1, suffix: "%"), r.chg20d >= 0 ? theme.upRed : theme.downGreen)
                miniMetric("年内YTD", r.unit == "%" ? Fmt.signed(r.ytd, digits: 2) : Fmt.signed(r.ytd, digits: 1, suffix: "%"), r.ytd >= 0 ? theme.upRed : theme.downGreen)
                miniMetric("RSI(14)", Fmt.num(r.rsi14, digits: 1), r.rsi14 <= 32 ? theme.rawGreen : (r.rsi14 >= 70 ? theme.rawRed : theme.ink))
                miniMetric("距52W高", "\(Fmt.num(r.dd52w, digits: 1))%", theme.inkSecondary)
                miniMetric("夏普", r.sharpe.map { Fmt.num($0, digits: 2) } ?? "—", theme.accent)
            }
        }
        .radarCard(padding: 13)
    }

    private func miniMetric(_ l: String, _ v: String, _ c: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(l).font(.system(size: 9.5)).foregroundStyle(theme.inkMuted)
            Text(v).font(.system(size: 11.5, weight: .bold, design: .monospaced)).monospacedDigit().foregroundStyle(c).lineLimit(1).minimumScaleFactor(0.75)
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct DailySignalList: View {
    @EnvironmentObject private var store: MarketStore
    @EnvironmentObject private var router: AppRouter
    @Environment(\.radarTheme) private var theme
    private struct Row: Identifiable {
        let id, name, date: String
        let score, change: Int
        let atrPct: Double
        let hasVolume: Bool
    }
    @State private var rows: [Row] = []
    @State private var mode = 0
    @State private var loading = true

    private var ranked: [Row] {
        switch mode {
        case 1: return rows.sorted { $0.change > $1.change }
        case 2: return rows.sorted { $0.score < $1.score }
        case 3: return rows.sorted { $0.atrPct < $1.atrPct }
        default: return rows.sorted { $0.score > $1.score }
        }
    }

    var body: some View {
        LazyVStack(alignment: .leading, spacing: 12) {
            FluidSegmentedBar(options: [(0, "强势"), (1, "升分快"), (2, "弱势"), (3, "低波动")], selection: $mode)
            if loading {
                ProgressView("正在计算本地日线…").font(.caption)
            } else if rows.isEmpty {
                Text("暂无可比较的日线，请切换到跨资产快照。").font(.subheadline)
            } else {
                Text("本地日线 \(rows.count) 项 · 偏多 \(rows.filter { $0.score >= 60 }.count) · 偏空 \(rows.filter { $0.score <= 40 }.count)")
                    .font(.subheadline.bold()).foregroundStyle(theme.ink)
                Text("对比 5 个交易日前的分数。各市场截止日期不同，进入详情后可联网补充行情。")
                    .font(.caption).foregroundStyle(theme.inkMuted)
                ForEach(ranked) { row in
                    Button { router.push(.assetDetail(id: row.id)) } label: {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text(row.name).foregroundStyle(theme.ink)
                                Spacer()
                                Text("\(row.score) 分").foregroundStyle(row.score >= 60 ? theme.upRed : (row.score <= 40 ? theme.downGreen : theme.inkSecondary))
                            }.font(.subheadline.bold())
                            HStack {
                                Text(row.date)
                                Spacer()
                                Text("5 日 \(Fmt.signed(Double(row.change), digits: 0)) 分")
                                Text("ATR \(Fmt.num(row.atrPct))%")
                            }.font(.caption).foregroundStyle(theme.inkSecondary)
                            if !row.hasVolume { Text("量价未计分").font(.caption2).foregroundStyle(theme.inkMuted) }
                            Divider()
                        }.monospacedDigit().contentShape(Rectangle())
                    }.buttonStyle(.plain)
                }
            }
        }
        .task(id: store.data?.generatedAt) {
            let snapshot = store.data?.ohlcv ?? [:]
            let names = MarketStore.catalog.map { ($0.id, $0.title) }
            loading = true
            let job = Task.detached(priority: .utility) { () -> [Row] in
                var result: [Row] = []
                for (id, title) in names {
                    if Task.isCancelled { break }
                    guard let code = FullHistoryKlineLoader.offlineSymbol(for: id) else { continue }
                    let local = UniverseDB.shared.fetchKlineBars(symbol: code, limit: 25000)
                    let bars = FullHistoryKlineLoader.mergeBars(local, snapshot[id] ?? []).researchBars()
                    guard bars.count >= QuantResearch.minimum + 5, let last = bars.last else { continue }
                    let study = QuantResearch(clean: bars, wilder: bars.wilder())
                    guard let now = study.readings[bars.count-1], let prev = study.readings[bars.count-6] else { continue }
                    result.append(Row(id: id, name: title, date: last.dateStr,
                        score: now.score, change: now.score - prev.score,
                        atrPct: now.wilder.atr / last.close * 100, hasVolume: now.mfi != nil))
                }
                return result
            }
            let result = await withTaskCancellationHandler(operation: { await job.value }, onCancel: { job.cancel() })
            guard !Task.isCancelled else { return }
            rows = result
            loading = false
        }
    }
}


// MARK: - 2. 指数估值智能定投实验室（4大策略 × 真实ETF复权行情 × XIRR年化 × 止盈再平衡）

enum DCAStrategyMode: Int, CaseIterable, Identifiable {
    case valuationTemp = 0
    case takeProfitRebalance = 1
    case grahamEarningsYield = 2
    case maDeviationDual = 3

    var id: Int { rawValue }

    var shortTitle: String {
        switch self {
        case .valuationTemp:       return "估值温度倍投"
        case .takeProfitRebalance: return "倍投+止盈轮动"
        case .grahamEarningsYield: return "盈利收益率法"
        case .maDeviationDual:     return "估值×年线双核"
        }
    }

    var description: String {
        switch self {
        case .valuationTemp:
            return "无未来函数计算历史 PE+PB 综合分位：冰点(<15%)全倍投、低估(15-30%)加速、合理(30-70%)标准投、高估(>75%)暂停。"
        case .takeProfitRebalance:
            return "解决“会买不会卖”！低估倍投收集筹码；估值突破止盈线时每月分批兑现 20% 转入 2.2% 货基现金池，回落至 <35% 自动加仓回流！"
        case .grahamEarningsYield:
            return "经典格雷厄姆法则：盈利收益率(1/PE) ≥10% 重仓倍投，8%-10% 稳步加仓，6.4%-8% 减量持有，<6.4% 停止加仓并分批止盈 15%。"
        case .maDeviationDual:
            return "估值 + 趋势双核增强：低估区叠加跌破 12 月均线超 8% 时额外 +0.5× 抄底；高于 12 月均线超 25% 且高估时坚决停投。"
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

private enum DCASheetTarget: Identifiable {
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
    @EnvironmentObject private var store: MarketStore
    @EnvironmentObject private var router: AppRouter
    @Environment(\.radarTheme) private var theme
    var initialCode: String = "SH000300"
    var hidesDock: Bool = true

    @State private var selectedCode: String = "SH000300"
    @State private var selectedName: String = "沪深300"
    @State private var selectedKlineSymbol: String = "sh000300"
    @State private var strategyMode: DCAStrategyMode = .takeProfitRebalance
    @State private var frequency: DCAFrequencyOption = .monthly
    @State private var horizon: DCAHorizonOption = .all
    @State private var perPeriodAmount: Double = 3000
    @State private var lowMultiplier: Double = 2.0
    @State private var takeProfitPct: Double = 78.0
    @State private var loadedBars: [OHLCVBar] = []
    @State private var isLoadingBars: Bool = false
    @State private var activeSheet: DCASheetTarget? = nil
    @State private var didInit: Bool = false

    private var availableIndices: [EvaItem] {
        store.data?.eva.items ?? []
    }

    private var selectedItem: EvaItem? {
        availableIndices.first(where: { $0.code.uppercased() == selectedCode.uppercased() })
    }

    private struct DCAResult {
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
    }

    private func resolveKlineSymbol(for code: String) -> String {
        let up = code.uppercased()
        if let item = store.data?.eva.items.first(where: { $0.code.uppercased() == up }) {
            let prof = ValuationDCAEngine.profile(for: item)
            if let sym = prof.primaryEtfSymbol, !sym.isEmpty { return sym }
        }
        if up.hasPrefix("SH") || up.hasPrefix("SZ") || up.hasPrefix("BJ") {
            return up.lowercased()
        }
        return code
    }

    private func loadFullHistoryForCurrent() async {
        isLoadingBars = true
        let sym = selectedKlineSymbol
        let local = await Task.detached(priority: .userInitiated) {
            let mapped = FullHistoryKlineLoader.tencentSymbol(forCatalogId: sym)?.sym ?? sym
            return UniverseDB.shared.fetchKlineBars(symbol: mapped, limit: 25000)
        }.value
        guard !Task.isCancelled else { return }
        let fetched = await FullHistoryKlineLoader.shared.loadDaily(symbol: sym, existingBars: local)
        await MainActor.run {
            if !Task.isCancelled && self.selectedKlineSymbol == sym {
                self.loadedBars = fetched
                self.isLoadingBars = false
            }
        }
    }

    private var simResult: DCAResult? {
        let eva = store.data?.eva
        let pePts = eva?.peHist[selectedCode] ?? []
        let pbPts = eva?.pbHist[selectedCode] ?? []
        let weeks = frequency == .monthly ? 0 : (frequency == .weekly ? 1 : 2)
        let fullPoints = HistoricalSampling.samples(loadedBars, weeks: weeks).map {
            (dateStr: $0.dateStr, date: $0.date, price: $0.close)
        }
        guard fullPoints.count >= 8 else { return nil }

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .current
        guard let endDate = fullPoints.last?.date else { return nil }
        let cutoff = calendar.date(byAdding: .month, value: -horizon.rawValue, to: endDate) ?? .distantPast
        let startIndex = horizon == .all ? 0 : (fullPoints.firstIndex { $0.date > cutoff } ?? fullPoints.count)
        let activeCount = fullPoints.count - startIndex
        guard activeCount >= 6 else { return nil }

        // 预计算历史价格序列（用于无PE时的动态估值分位回退，严格无未来函数）
        let allPrices = fullPoints.map(\.price)
        let dates = fullPoints.map(\.dateStr)
        let allPEHistory = HistoricalSampling.values(pePts, on: dates)
        let allPBHistory = HistoricalSampling.values(pbPts, on: dates)

        var normShares = 0.0, normInv = 0.0
        var smartShares = 0.0, smartInv = 0.0, smartCash = 0.0
        // 时间加权单位净值（消除后续追加本金对最大回撤的稀释/扭曲）
        var normUnits = 0.0, normUnitNav = 1.0
        var smartUnits = 0.0, smartUnitNav = 1.0
        var peSignalPeriods = 0, priceFallbackPeriods = 0
        var lowInv = 0.0, midInv = 0.0, highInv = 0.0
        var tpEvents = 0
        var normWins = 0, smartWins = 0
        var normPeakNav = 1.0, normMaxDD = 0.0
        var smartPeakNav = 1.0, smartMaxDD = 0.0
        var lumpPeakNav = 1.0, lumpMaxDD = 0.0
        var normCF: [(days: Double, amount: Double)] = []
        var smartCF: [(days: Double, amount: Double)] = []
        var cNorm: [TimePoint] = [], cSmart: [TimePoint] = [], cLump: [TimePoint] = []
        var byYear: [String: (normInv: Double, normVal: Double, smartInv: Double, smartVal: Double, tempSum: Double, tempCnt: Int, cash: Double)] = [:]

        let startDate = fullPoints[startIndex].date
        let startPrice = max(0.0001, fullPoints[startIndex].price)
        var previousDays = 0.0
        let maWindow = max(12, Int(round(frequency.periodsPerYear))) // ~1年均线周期

        for globalIdx in startIndex..<fullPoints.count {
            let pt = fullPoints[globalIdx]
            let px = pt.price
            let daysSinceStart = max(0.0, pt.date.timeIntervalSince(startDate) / 86400.0)

            // 1) 无未来函数估值温度（优先 PE+PB 扩展窗口分位，无估值历史时采用价格相对年线偏离+扩展窗口分位，并计数透明披露）
            let tempPct: Double
            let peVal = allPEHistory[globalIdx] ?? 0
            if peVal > 0 {
                peSignalPeriods += 1
                let peHistSlice = allPEHistory[0...globalIdx].compactMap { $0 }
                let pePct = Double(peHistSlice.filter { $0 <= peVal }.count) / Double(max(1, peHistSlice.count)) * 100.0
                if let curPb = allPBHistory[globalIdx], curPb > 0 {
                    let pbSlice = allPBHistory[0...globalIdx].compactMap { $0 }
                    if pbSlice.count >= 6 {
                        let pbPct = Double(pbSlice.filter { $0 <= curPb }.count) / Double(pbSlice.count) * 100.0
                        tempPct = 0.65 * pePct + 0.35 * pbPct
                    } else {
                        tempPct = pePct
                    }
                } else {
                    tempPct = pePct
                }
            } else {
                priceFallbackPeriods += 1
                // 使用过去3年窗口价格分位（无PE数据标的也可用，但在结果页明确标示为价格分位近似）
                let winStart = max(0, globalIdx - maWindow * 3)
                let slicePx = allPrices[winStart...globalIdx]
                tempPct = Double(slicePx.filter { $0 <= px }.count) / Double(max(1, slicePx.count)) * 100.0
            }

            // 2) 现金池计提 2.2% 年化货基收益，并在追加资金前结算当前单位净值
            if smartCash > 0 { smartCash *= pow(1.022, (daysSinceStart - previousDays) / 365.0) }
            previousDays = daysSinceStart
            if normUnits > 0 { normUnitNav = (normShares * px) / normUnits }
            if smartUnits > 0 { smartUnitNav = (smartShares * px + smartCash) / smartUnits }

            // 3) 普通等额定投（按当期单位净值折算新增份额）
            normInv += perPeriodAmount
            normShares += perPeriodAmount / px
            normUnits += perPeriodAmount / max(normUnitNav, 1e-6)
            normCF.append((daysSinceStart, -perPeriodAmount))

            // 4) 四大智能定投策略决策
            var mult = 1.0
            switch strategyMode {
            case .valuationTemp:
                if tempPct < 15 { mult = lowMultiplier }
                else if tempPct < 30 { mult = (1.0 + lowMultiplier) * 0.5 }
                else if tempPct < 70 { mult = 1.0 }
                else if tempPct < 80 { mult = 0.4 }
                else { mult = 0.0 }

            case .takeProfitRebalance:
                if tempPct < 15 { mult = lowMultiplier }
                else if tempPct < 30 { mult = (1.0 + lowMultiplier) * 0.5 }
                else if tempPct < 65 { mult = 1.0 }
                else if tempPct < takeProfitPct { mult = 0.35 }
                else {
                    mult = 0.0
                    let redeemRatio = frequency == .monthly ? 0.20 : (frequency == .biweekly ? 0.12 : 0.06)
                    if smartShares > 0 {
                        let redeemShares = smartShares * redeemRatio
                        smartShares -= redeemShares
                        smartCash += redeemShares * px
                        tpEvents += 1
                    }
                }
                if tempPct < 35 && smartCash > 100 {
                    let redeploy = smartCash * (frequency == .monthly ? 0.35 : 0.18)
                    smartCash -= redeploy
                    smartShares += redeploy / px
                }

            case .grahamEarningsYield:
                if peVal > 0 {
                    let ey = 100.0 / peVal
                    if ey >= 10.0 { mult = lowMultiplier }
                    else if ey >= 8.0 { mult = 1.25 }
                    else if ey >= 6.4 { mult = 0.75 }
                    else {
                        mult = 0.0
                        if smartShares > 0 {
                            let redeemShares = smartShares * (frequency == .monthly ? 0.15 : 0.05)
                            smartShares -= redeemShares
                            smartCash += redeemShares * px
                            tpEvents += 1
                        }
                    }
                } else {
                    if tempPct < 25 { mult = lowMultiplier }
                    else if tempPct < 60 { mult = 1.0 }
                    else if tempPct < 80 { mult = 0.5 }
                    else { mult = 0.0 }
                }

            case .maDeviationDual:
                let maStart = max(0, globalIdx - maWindow + 1)
                let maSlice = allPrices[maStart...globalIdx]
                let maVal = maSlice.reduce(0, +) / Double(max(1, maSlice.count))
                let devPct = maVal > 0 ? ((px / maVal - 1.0) * 100.0) : 0
                if tempPct < 30 {
                    mult = lowMultiplier + (devPct <= -8.0 ? 0.5 : 0.0)
                } else if tempPct < 70 {
                    mult = devPct <= -10.0 ? 1.3 : 1.0
                } else {
                    mult = devPct >= 20.0 ? 0.0 : 0.35
                }
            }

            let amt = perPeriodAmount * mult
            if amt > 0 {
                smartInv += amt
                smartShares += amt / px
                smartUnits += amt / max(smartUnitNav, 1e-6)
                smartCF.append((daysSinceStart, -amt))
                if tempPct < 30 { lowInv += amt }
                else if tempPct < 70 { midInv += amt }
                else { highInv += amt }
            }

            // 5) 收益曲线与时间加权单位净值最大回撤（剥离现金流入干扰）
            let nVal = normShares * px
            let sVal = smartShares * px + smartCash
            let nRet = normInv > 0 ? (nVal / normInv - 1.0) * 100.0 : 0
            let sRet = smartInv > 0 ? (sVal / smartInv - 1.0) * 100.0 : 0
            let lRet = (px / startPrice - 1.0) * 100.0
            if nRet > 0 { normWins += 1 }
            if sRet > 0 { smartWins += 1 }

            let nNav = normUnits > 0 ? (nVal / normUnits) : 1.0
            let sNav = smartUnits > 0 ? (sVal / smartUnits) : 1.0
            let lNav = px / startPrice
            if nNav > normPeakNav { normPeakNav = nNav }
            if sNav > smartPeakNav { smartPeakNav = sNav }
            if lNav > lumpPeakNav { lumpPeakNav = lNav }
            if normPeakNav > 0 { normMaxDD = min(normMaxDD, (nNav / normPeakNav - 1.0) * 100.0) }
            if smartPeakNav > 0 { smartMaxDD = min(smartMaxDD, (sNav / smartPeakNav - 1.0) * 100.0) }
            if lumpPeakNav > 0 { lumpMaxDD = min(lumpMaxDD, (lNav / lumpPeakNav - 1.0) * 100.0) }

            cNorm.append(TimePoint(dateStr: pt.dateStr, value: (nRet * 10).rounded() / 10))
            cSmart.append(TimePoint(dateStr: pt.dateStr, value: (sRet * 10).rounded() / 10))
            cLump.append(TimePoint(dateStr: pt.dateStr, value: (lRet * 10).rounded() / 10))

            let yr = String(pt.dateStr.prefix(4))
            let prev = byYear[yr]
            byYear[yr] = (normInv, nVal, smartInv, sVal, (prev?.tempSum ?? 0) + tempPct, (prev?.tempCnt ?? 0) + 1, smartCash)
        }

        guard normInv > 0, smartInv > 0, let lastPt = fullPoints.last else { return nil }
        let finalDays = max(30.0, lastPt.date.timeIntervalSince(startDate) / 86400.0)
        let nValFinal = normShares * lastPt.price
        let sValFinal = smartShares * lastPt.price + smartCash
        normCF.append((finalDays, nValFinal))
        smartCF.append((finalDays, sValFinal))

        let normAvgCost = normShares > 0 ? (normInv / normShares) : lastPt.price
        let smartAvgCost = smartShares > 0 ? (max(0, smartInv - smartCash) / smartShares) : lastPt.price
        let costAdv = normAvgCost > 0 ? ((1.0 - smartAvgCost / normAvgCost) * 100.0) : 0

        let yearlyList = byYear.keys.sorted().compactMap { yr -> DCAYearRow? in
            guard let v = byYear[yr] else { return nil }
            return DCAYearRow(
                id: yr, year: yr,
                normInv: v.normInv, normVal: v.normVal,
                smartInv: v.smartInv, smartVal: v.smartVal,
                avgTempPct: v.tempCnt > 0 ? (v.tempSum / Double(v.tempCnt)) : 50.0,
                realizedCash: v.cash
            )
        }

        let rangeText = "\(fullPoints[startIndex].dateStr) → \(lastPt.dateStr)"
        let sigTag: String
        if peSignalPeriods == activeCount {
            sigTag = "真实历史PE分位(\(peSignalPeriods)期)"
        } else if peSignalPeriods > 0 {
            sigTag = "PE分位\(peSignalPeriods)期 + 价格分位近似\(priceFallbackPeriods)期"
        } else {
            sigTag = "缺历史PE·用价格分位近似(\(priceFallbackPeriods)期)"
        }
        let priceLabel = "\(selectedKlineSymbol.uppercased()) · \(sigTag) · 单位净值回撤"

        return DCAResult(
            periods: activeCount,
            dateRangeText: rangeText,
            priceSourceLabel: priceLabel,
            isRealPrice: true,
            normalInvested: normInv, normalValue: nValFinal,
            normalRet: (nValFinal / normInv - 1.0) * 100.0,
            normalXIRR: ValuationDCAEngine.solveXIRR(cashFlows: normCF),
            normalMaxDD: normMaxDD,
            normalWinRate: Double(normWins) / Double(activeCount) * 100.0,
            smartInvested: smartInv, smartValue: sValFinal, smartCashPool: smartCash,
            smartRet: (sValFinal / smartInv - 1.0) * 100.0,
            smartXIRR: ValuationDCAEngine.solveXIRR(cashFlows: smartCF),
            smartMaxDD: smartMaxDD,
            smartWinRate: Double(smartWins) / Double(activeCount) * 100.0,
            lumpSumRet: (lastPt.price / startPrice - 1.0) * 100.0,
            lumpSumMaxDD: lumpMaxDD,
            costAdvantagePct: costAdv,
            lowZoneInvested: lowInv, midZoneInvested: midInv, highZoneInvested: highInv,
            takeProfitEvents: tpEvents,
            curveNormal: cNorm.renderSampled(maxPoints: 180),
            curveSmart: cSmart.renderSampled(maxPoints: 180),
            curveLumpSum: cLump.renderSampled(maxPoints: 180),
            yearlyRows: yearlyList
        )
    }

    var body: some View {
        ScrollView(.vertical, showsIndicators: true) {
            VStack(alignment: .leading, spacing: 14) {
                configPanel
                if isLoadingBars && loadedBars.isEmpty {
                    HStack(spacing: 10) {
                        ProgressView().tint(theme.accent)
                        Text("正在拉取 \(selectedName) 历史行情…")
                            .font(.system(size: 12.5)).foregroundStyle(theme.inkSecondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .radarCard()
                }
                if let res = simResult {
                    resultChartCard(res)
                    resultMetricsGrid(res)
                    zoneAllocationCard(res)
                } else if !isLoadingBars && didInit {
                    Text("当前标的没有足够的历史成交价或有效投入期。请稍后重试，或调整周期、策略与标的。")
                        .font(.footnote).foregroundStyle(theme.inkSecondary).radarCard()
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
        .task(id: selectedKlineSymbol) {
            if !didInit {
                didInit = true
                selectedCode = initialCode
                if let it = store.data?.eva.items.first(where: { $0.code.uppercased() == initialCode.uppercased() }) {
                    selectedName = it.name
                } else {
                    selectedName = initialCode
                }
                selectedKlineSymbol = resolveKlineSymbol(for: initialCode)
            }
            await loadFullHistoryForCurrent()
        }
        .sheet(item: $activeSheet) { sheet in
            switch sheet {
            case .picker:
                DCATargetPickerSheet(
                    selectedName: selectedName,
                    onSelect: { code, name, klineSym in
                        selectedCode = code
                        selectedName = name
                        if klineSym != selectedKlineSymbol {
                            loadedBars = []
                            selectedKlineSymbol = klineSym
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
                HStack(spacing: 8) {
                    Text("PE分位 \(Fmt.num(it.pePct, digits: 0))%")
                        .font(.system(size: 11, weight: .bold, design: .monospaced))
                        .foregroundStyle(theme.accent)
                    Spacer()
                    Button {
                        router.push(.valuationDetail(code: it.code))
                    } label: {
                        HStack(spacing: 3) {
                            Text("查看当下估值作战台")
                            Image(systemName: "arrow.up.right")
                        }
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(theme.blue)
                    }
                    .buttonStyle(.plain)
                }
            }

            // 4 大定投策略切换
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
                    Text("基准每\(frequency.unitLabel)定投金额").font(.system(size: 12.5, weight: .semibold)).foregroundStyle(theme.inkSecondary)
                    Spacer()
                    Text("¥\(Fmt.num(perPeriodAmount, digits: 0)) / \(frequency.unitLabel)").font(.system(size: 13.5, weight: .bold, design: .monospaced)).foregroundStyle(theme.accent)
                }
                Slider(value: $perPeriodAmount, in: 500...20000, step: 500).tint(theme.accent)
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
            }
        }.radarCard()
    }

    private func resultChartCard(_ res: DCAResult) -> some View {
        let alpha = res.smartRet - res.normalRet
        return VStack(alignment: .leading, spacing: 11) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("三曲线收益率对比 (\(res.periods) 期 · \(frequency.title))").font(.system(size: 15, weight: .bold)).foregroundStyle(theme.ink)
                    Text(res.dateRangeText).font(.system(size: 10.5, design: .monospaced)).foregroundStyle(theme.inkMuted)
                    HStack(spacing: 5) {
                        Image(systemName: res.isRealPrice ? "checkmark.seal.fill" : "waveform.path")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(res.isRealPrice ? theme.rawGreen : theme.accent)
                        Text(res.priceSourceLabel)
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(res.isRealPrice ? theme.rawGreen : theme.inkMuted)
                    }
                }
                Spacer()
                DeltaPill(text: "超额 \(Fmt.signed(alpha, digits: 1, suffix: "%"))", direction: alpha >= 0 ? 1 : -1)
            }

            Chart {
                RuleMark(y: .value("0", 0)).lineStyle(StrokeStyle(lineWidth: 0.7, dash: [3, 3])).foregroundStyle(theme.inkMuted.opacity(0.5))
                ForEach(res.curveSmart) { pt in
                    LineMark(x: .value("D", pt.date), y: .value("智能定投", pt.value), series: .value("S", "SMART"))
                        .lineStyle(StrokeStyle(lineWidth: 2.3)).foregroundStyle(theme.rawGreen)
                }
                ForEach(res.curveNormal) { pt in
                    LineMark(x: .value("D", pt.date), y: .value("普通定投", pt.value), series: .value("S", "NORM"))
                        .lineStyle(StrokeStyle(lineWidth: 1.6, dash: [4, 3])).foregroundStyle(theme.blue)
                }
                ForEach(res.curveLumpSum) { pt in
                    LineMark(x: .value("D", pt.date), y: .value("一次性买入", pt.value), series: .value("S", "LUMP"))
                        .lineStyle(StrokeStyle(lineWidth: 1.3, dash: [2, 3])).foregroundStyle(theme.orange.opacity(0.85))
                }
            }
            .chartXAxis { AxisMarks(values: .automatic(desiredCount: 4)) { _ in AxisValueLabel().font(.system(size: 9.5, design: .monospaced)).foregroundStyle(theme.inkMuted) } }
            .chartYAxis { AxisMarks(position: .trailing, values: .automatic(desiredCount: 4)) { _ in AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5)).foregroundStyle(theme.hairline); AxisValueLabel().font(.system(size: 9.5, design: .monospaced)).foregroundStyle(theme.inkMuted) } }
            .frame(height: 220)

            HStack(spacing: 10) {
                HStack(spacing: 4) { Circle().fill(theme.rawGreen).frame(width: 7, height: 7); Text(strategyMode.shortTitle).font(.system(size: 10.5, weight: .semibold)).foregroundStyle(theme.inkSecondary) }
                HStack(spacing: 4) { Circle().fill(theme.blue).frame(width: 7, height: 7); Text("普通定投").font(.system(size: 10.5, weight: .semibold)).foregroundStyle(theme.inkSecondary) }
                HStack(spacing: 4) { Circle().fill(theme.orange).frame(width: 7, height: 7); Text("期初梭哈 (\(Fmt.signed(res.lumpSumRet, digits: 0, suffix: "%")))").font(.system(size: 10.5, weight: .semibold)).foregroundStyle(theme.inkSecondary) }
                Spacer()
            }
        }.radarCard(highlight: true)
    }

    private func resultMetricsGrid(_ res: DCAResult) -> some View {
        let openYearly = {
            RadarHaptics.light()
            activeSheet = .drill(.dcaBreakdown(indexName: selectedName, rows: res.yearlyRows))
        }
        return LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
            Button(action: openYearly) {
                StatTile(title: "智能累计收益率", value: Fmt.signed(res.smartRet, digits: 1), suffix: "%", showChevron: true)
            }.buttonStyle(ScalePressStyle())
            Button(action: openYearly) {
                StatTile(title: "普通累计收益率", value: Fmt.signed(res.normalRet, digits: 1), suffix: "%", showChevron: true)
            }.buttonStyle(ScalePressStyle())
            Button(action: openYearly) {
                StatTile(title: "智能年化 XIRR", value: res.smartXIRR.map { Fmt.signed($0, digits: 1) } ?? "—", suffix: res.smartXIRR != nil ? "%" : "", showChevron: true)
            }.buttonStyle(ScalePressStyle())
            Button(action: openYearly) {
                StatTile(title: "普通年化 XIRR", value: res.normalXIRR.map { Fmt.signed($0, digits: 1) } ?? "—", suffix: res.normalXIRR != nil ? "%" : "", showChevron: true)
            }.buttonStyle(ScalePressStyle())
            Button(action: openYearly) {
                StatTile(title: "智能最大回撤", value: Fmt.num(res.smartMaxDD, digits: 1), suffix: "%", showChevron: true)
            }.buttonStyle(ScalePressStyle())
            Button(action: openYearly) {
                StatTile(title: "期初梭哈最大回撤", value: Fmt.num(res.lumpSumMaxDD, digits: 1), suffix: "%", showChevron: true)
            }.buttonStyle(ScalePressStyle())
            Button(action: openYearly) {
                StatTile(title: "智能期末总资产", value: "¥\(Fmt.num(res.smartValue / 10000.0, digits: 1))", suffix: "万", showChevron: true)
            }.buttonStyle(ScalePressStyle())
            Button(action: openYearly) {
                StatTile(title: "普通期末市值", value: "¥\(Fmt.num(res.normalValue / 10000.0, digits: 1))", suffix: "万", showChevron: true)
            }.buttonStyle(ScalePressStyle())
        }
    }

    private func zoneAllocationCard(_ res: DCAResult) -> some View {
        let tot = max(1.0, res.lowZoneInvested + res.midZoneInvested + res.highZoneInvested)
        let lowP = res.lowZoneInvested / tot * 100.0
        let midP = res.midZoneInvested / tot * 100.0
        let highP = res.highZoneInvested / tot * 100.0
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("智能定投资金落点与成本剖析").font(.system(size: 14.5, weight: .bold)).foregroundStyle(theme.ink)
                Spacer()
                Text("点击上方指标看逐年明细")
                    .font(.system(size: 10)).foregroundStyle(theme.inkMuted)
            }

            GeometryReader { geo in
                let w = max(1, geo.size.width)
                HStack(spacing: 2) {
                    if lowP > 0 { Capsule().fill(theme.rawGreen).frame(width: w * CGFloat(lowP / 100.0)) }
                    if midP > 0 { Capsule().fill(theme.accent).frame(width: w * CGFloat(midP / 100.0)) }
                    if highP > 0 { Capsule().fill(theme.rawRed) }
                }
            }.frame(height: 7)

            HStack(spacing: 8) {
                zoneMini("低估区投入", "¥\(Fmt.num(res.lowZoneInvested / 10000, digits: 1))万 (\(Int(lowP))%)", theme.rawGreen)
                zoneMini("合理区投入", "¥\(Fmt.num(res.midZoneInvested / 10000, digits: 1))万 (\(Int(midP))%)", theme.accent)
                zoneMini("高估区投入", "¥\(Fmt.num(res.highZoneInvested / 10000, digits: 1))万 (\(Int(highP))%)", theme.rawRed)
            }

            HStack(spacing: 8) {
                zoneMini("智能总本金", "¥\(Fmt.num(res.smartInvested / 10000, digits: 1))万", theme.ink)
                zoneMini("盈利期胜率", "\(Fmt.num(res.smartWinRate, digits: 0))% vs \(Fmt.num(res.normalWinRate, digits: 0))%", theme.blue)
                if res.smartCashPool > 100 {
                    zoneMini("止盈现金池", "¥\(Fmt.num(res.smartCashPool / 10000, digits: 2))万", theme.teal)
                } else {
                    zoneMini("成本优化", res.costAdvantagePct >= 0 ? "低 \(Fmt.num(res.costAdvantagePct, digits: 1))%" : "高 \(Fmt.num(-res.costAdvantagePct, digits: 1))%", res.costAdvantagePct >= 0 ? theme.rawGreen : theme.orange)
                }
            }
        }.radarCard(padding: 13)
    }

    private func zoneMini(_ t: String, _ v: String, _ col: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(t).font(.system(size: 9.5)).foregroundStyle(theme.inkMuted).lineLimit(1)
            Text(v).font(.system(size: 11, weight: .bold, design: .monospaced)).foregroundStyle(col).lineLimit(1).minimumScaleFactor(0.75)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 8).padding(.vertical, 7)
        .liquidGlassInset(cornerRadius: 9)
    }
}

private struct DCATargetPickerSheet: View {
    @EnvironmentObject private var store: MarketStore
    @Environment(\.radarTheme) private var theme
    @Environment(\.dismiss) private var dismiss
    let selectedName: String
    let onSelect: (_ code: String, _ name: String, _ klineSymbol: String) -> Void

    @State private var query: String = ""
    @FocusState private var focused: Bool

    @State private var hits: [OmniSearchEntry] = []
    @State private var lookingUp = false

    private var popularEva: [EvaItem] {
        let items = store.data?.eva.items ?? []
        let hotCodes = ["SH000300", "SZ399006", "SH000905", "SH000852", "SH000016", "SH000688", "BJ899050", "SH000922", "NDX", "SPX", "HSI", "HSTECH"]
        var out: [EvaItem] = []
        for c in hotCodes {
            if let it = items.first(where: { $0.code.uppercased() == c }) { out.append(it) }
        }
        for it in items where !out.contains(where: { $0.code == it.code }) {
            out.append(it)
        }
        return out
    }

    @ViewBuilder
    private var defaultEvaList: some View {
        Text("全市场核心宽基与行业指数（点击切换）")
            .font(.system(size: 11.5, weight: .bold)).foregroundStyle(theme.inkMuted)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 4)

        ForEach(popularEva) { it in
            Button {
                let prof = ValuationDCAEngine.profile(for: it)
                let sym = prof.primaryEtfSymbol ?? it.code.lowercased()
                onSelect(it.code, it.name, sym)
            } label: {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(it.name).font(.system(size: 14, weight: .bold)).foregroundStyle(theme.ink)
                        Text("\(it.code) · PE分位 \(Fmt.num(it.pePct, digits: 0))%").font(.system(size: 11, design: .monospaced)).foregroundStyle(theme.inkMuted)
                    }
                    Spacer()
                    if it.name == selectedName {
                        Image(systemName: "checkmark.circle.fill").foregroundStyle(theme.accent)
                    }
                }
                .padding(11)
                .background(RoundedRectangle(cornerRadius: 12).fill(theme.cardSecondary.opacity(0.65)))
            }.buttonStyle(.plain)
        }
    }

    @ViewBuilder
    private var searchHitsList: some View {
        if lookingUp {
            ProgressView().padding()
        } else if hits.isEmpty {
            Text("未找到匹配的定投标的").font(.system(size: 13)).foregroundStyle(theme.inkMuted).padding(.top, 30)
        } else {
            ForEach(hits) { h in
                Button {
                    onSelect(h.code, h.name, h.symbol)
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
                    TextField("搜指数/ETF/股票或拼音缩写 (如 hs300, cyb, zjky, nvda)", text: $query)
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
                            defaultEvaList
                        } else {
                            searchHitsList
                        }
                    }
                    .padding(.horizontal, 16).padding(.bottom, 24)
                }
            }
            .background(AmbientCanvasBackground())
            .navigationTitle("选择定投标的")
            .task(id: query) {
                let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
                lookingUp = !q.isEmpty
                hits = []
                let found = await PinyinSearchEngine.shared.lookup(q, historical: true)
                guard !Task.isCancelled else { return }
                hits = found
                lookingUp = false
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

// MARK: - 3. 宏观周期时钟 & 2021-2026 历史同象限大类资产胜率矩阵

struct MacroClockView: View {
    @EnvironmentObject private var store: MarketStore
    @EnvironmentObject private var router: AppRouter
    @Environment(\.radarTheme) private var theme
    var initialRegime: String = ""
    var hidesDock: Bool = true

    @State private var selectedRegime: String = ""
    @State private var drillTarget: DrillDownTarget? = nil
    @State private var didInit: Bool = false

    var body: some View {
        ScrollView(.vertical, showsIndicators: true) {
            VStack(alignment: .leading, spacing: 15) {
                if let rs = store.data?.quant?.regimeStats {
                    // 1. GLI × CLI 流动性四象限坐标时钟
                    VStack(alignment: .leading, spacing: 11) {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("GLI × CLI 流动性周期四象限时钟").font(.system(size: 15.5, weight: .bold)).foregroundStyle(theme.ink)
                                Text("横轴 CLI 中国流动性 (\(Fmt.num(rs.clockX, digits: 1))) · 纵轴 GLI 全球流动性 (\(Fmt.num(rs.clockY, digits: 1)))")
                                    .font(.system(size: 11, design: .monospaced)).foregroundStyle(theme.inkMuted)
                            }
                            Spacer()
                            Text(rs.currentRegime).font(.system(size: 11.5, weight: .bold)).foregroundStyle(theme.accent)
                                .padding(.horizontal, 9).padding(.vertical, 4).background(Capsule().fill(theme.accent.opacity(0.16)))
                        }

                        quadrantCanvas(x: rs.clockX, y: rs.clockY)
                            .frame(height: 195)

                        Text(rs.advice)
                            .font(.system(size: 12.5)).lineSpacing(3.5).foregroundStyle(theme.inkSecondary)
                            .padding(10)
                            .background(RoundedRectangle(cornerRadius: 11).fill(theme.cardSecondary.opacity(0.75)))
                    }.radarCard(highlight: true)

                    // 2. 历史同象限 60 日大类资产实测收益率与胜率榜
                    let activeRegName = selectedRegime.isEmpty ? rs.currentRegime : selectedRegime
                    VStack(alignment: .leading, spacing: 11) {
                        SectionHeaderRow(title: "历史同象限 60日胜率实测", trailing: "2021–2026 真数据回测")

                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 7) {
                                ForEach(rs.regimes) { reg in
                                    let active = reg.regime == activeRegName
                                    Button {
                                        RadarHaptics.selection()
                                        selectedRegime = reg.regime
                                    } label: {
                                        HStack(spacing: 4) {
                                            if reg.isCurrent { Circle().fill(active ? theme.onAccent : theme.accent).frame(width: 6, height: 6) }
                                            Text("\(reg.regime) (\(reg.days)日)").font(.system(size: 11.5, weight: .bold))
                                        }
                                        .foregroundStyle(active ? theme.onAccent : theme.inkSecondary)
                                        .padding(.horizontal, 11).padding(.vertical, 6.5)
                                        .background(Capsule().fill(active ? theme.accent : theme.cardSecondary))
                                    }
                                }
                            }
                        }

                        if let bucket = rs.regimes.first(where: { $0.regime == activeRegName }) {
                            VStack(spacing: 9) {
                                ForEach(bucket.assets) { a in
                                    let col = a.avgRet60d >= 0 ? theme.upRed : theme.downGreen
                                    Button {
                                        RadarHaptics.light()
                                        drillTarget = .macroClockAsset(assetName: a.name, assetId: clockAssetId(a.id), regimes: rs.regimes)
                                    } label: {
                                        HStack(spacing: 10) {
                                            Text(a.name).font(.system(size: 13.5, weight: .bold)).foregroundStyle(theme.ink).frame(width: 64, alignment: .leading)
                                            ProgressBarSlim(ratio: a.winRate / 100.0, color: a.winRate >= 60 ? theme.rawGreen : (a.winRate <= 40 ? theme.rawRed : theme.accent))
                                                .frame(height: 6.5)
                                            Text("胜率 \(Fmt.num(a.winRate, digits: 0))%")
                                                .font(.system(size: 11.5, weight: .semibold, design: .monospaced)).foregroundStyle(theme.inkSecondary).frame(width: 64, alignment: .trailing)
                                            Text(Fmt.signed(a.avgRet60d, digits: 1, suffix: "%"))
                                                .font(.system(size: 12.5, weight: .bold, design: .monospaced)).foregroundStyle(col).frame(width: 56, alignment: .trailing)
                                            Image(systemName: "chevron.right").font(.system(size: 9.5)).foregroundStyle(theme.inkMuted.opacity(0.6))
                                        }
                                        .contentShape(Rectangle())
                                    }.buttonStyle(.plain)
                                }
                            }.radarCard(padding: 13)
                        }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 10)
            .padding(.bottom, hidesDock ? 36 : 98)
        }
        .background(AmbientCanvasBackground())
        .navigationTitle("宏观周期与历史胜率")
        .navigationBarTitleDisplayMode(.large)
        .hidesFloatingDock(hidesDock)
        .onAppear { if !didInit { didInit = true; selectedRegime = initialRegime } }
        .sheet(item: $drillTarget) { target in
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

    private func clockAssetId(_ raw: String) -> String? {
        store.asset(for: raw) != nil ? raw : nil
    }

    private func quadrantCanvas(x: Double, y: Double) -> some View {
        GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height
            let px = min(max(x / 100.0, 0.05), 0.95) * w
            let py = (1.0 - min(max(y / 100.0, 0.05), 0.95)) * h
            ZStack {
                RoundedRectangle(cornerRadius: 14, style: .continuous).fill(theme.cardSecondary.opacity(0.6))
                // 4 quadrant tint boxes
                VStack(spacing: 0) {
                    HStack(spacing: 0) {
                        quadBox("外宽内紧", theme.blue.opacity(0.10))
                        quadBox("全球共振宽松", theme.rawGreen.opacity(0.13))
                    }
                    HStack(spacing: 0) {
                        quadBox("双重收紧", theme.rawRed.opacity(0.12))
                        quadBox("外紧内宽", theme.accent.opacity(0.13))
                    }
                }.clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))

                // Crosshair axes at 50/50
                Path { p in
                    p.move(to: CGPoint(x: w / 2, y: 0)); p.addLine(to: CGPoint(x: w / 2, y: h))
                    p.move(to: CGPoint(x: 0, y: h / 2)); p.addLine(to: CGPoint(x: w, y: h / 2))
                }.stroke(theme.hairline, style: StrokeStyle(lineWidth: 1, dash: [4, 4]))

                // Glowing current position dot
                Circle().fill(theme.accent.opacity(0.28)).frame(width: 30, height: 30).position(x: px, y: py)
                Circle().fill(theme.accent).frame(width: 12, height: 12)
                    .overlay(Circle().strokeBorder(Color.white, lineWidth: 2))
                    .shadow(color: theme.accent, radius: 6)
                    .position(x: px, y: py)
            }
        }
    }

    private func quadBox(_ title: String, _ fill: Color) -> some View {
        ZStack {
            fill
            Text(title).font(.system(size: 11.5, weight: .bold)).foregroundStyle(theme.inkSecondary.opacity(0.85))
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - 4. 机构投研百科手册（离线内置 24 章实战框架）

struct PlaybookView: View {
    @EnvironmentObject private var store: MarketStore
    @EnvironmentObject private var router: AppRouter
    @Environment(\.radarTheme) private var theme
    var initialCat: String = "全部"
    var hidesDock: Bool = true

    @State private var selectedCat: String = "全部"
    @State private var query: String = ""
    @State private var didInit: Bool = false
    @State private var dbChapters: [PlaybookChapter] = []

    private var chapters: [PlaybookChapter] {
        dbChapters.isEmpty ? (store.data?.quant?.playbook ?? []) : dbChapters
    }

    private var categories: [String] {
        var out = ["全部"]
        for c in chapters { if !out.contains(c.cat) { out.append(c.cat) } }
        return out
    }

    private var filtered: [PlaybookChapter] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return chapters.filter { ch in
            (selectedCat == "全部" || ch.cat == selectedCat) &&
            (q.isEmpty || ch.title.lowercased().contains(q) || ch.summary.lowercased().contains(q) || ch.keyRule.lowercased().contains(q))
        }
    }

    var body: some View {
        ScrollView(.vertical, showsIndicators: true) {
            VStack(alignment: .leading, spacing: 13) {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass").font(.system(size: 13.5)).foregroundStyle(theme.inkMuted)
                    TextField("搜索 60 章宏观、估值、量化与行为金融框架（如 DCF、海龟、ERP）", text: $query)
                        .font(.system(size: 13.5)).foregroundStyle(theme.ink)
                    if !query.isEmpty { Button { query = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(theme.inkMuted) } }
                }
                .padding(.horizontal, 12).padding(.vertical, 10)
                .liquidGlassInset(cornerRadius: 13)

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 7) {
                        ForEach(categories, id: \.self) { cat in
                            let active = selectedCat == cat
                            Button {
                                RadarHaptics.selection()
                                selectedCat = cat
                            } label: {
                                Text(cat).font(.system(size: 12, weight: .bold))
                                    .foregroundStyle(active ? theme.onAccent : theme.inkSecondary)
                                    .padding(.horizontal, 12).padding(.vertical, 6.5)
                                    .background(Capsule().fill(active ? theme.accent : theme.cardSecondary))
                            }
                        }
                    }
                }

                if filtered.isEmpty {
                    RadarEmptyStateView(
                        icon: "book.closed",
                        title: "没有匹配的投研章节",
                        message: "可清空搜索关键词或切换至「全部」分类浏览 60 章完整机构投研框架。",
                        primaryTitle: "查看全部 60 章",
                        primaryAction: { query = ""; selectedCat = "全部" }
                    )
                } else {
                    LazyVStack(spacing: 10) {
                        ForEach(filtered) { ch in
                            Button {
                                router.push(.playbookDetail(id: ch.id))
                            } label: {
                                VStack(alignment: .leading, spacing: 8) {
                                    HStack {
                                        Text(ch.cat).font(.system(size: 10, weight: .bold)).foregroundStyle(theme.accent)
                                            .padding(.horizontal, 7).padding(.vertical, 2.5).background(Capsule().fill(theme.accent.opacity(0.15)))
                                        Spacer()
                                        Text(ch.id.uppercased()).font(.system(size: 10, design: .monospaced)).foregroundStyle(theme.inkMuted)
                                        Image(systemName: "chevron.right").font(.system(size: 9.5, weight: .semibold)).foregroundStyle(theme.inkMuted.opacity(0.65))
                                    }
                                    Text(ch.title).font(.system(size: 15, weight: .bold)).foregroundStyle(theme.ink).multilineTextAlignment(.leading)
                                    Text(ch.summary).font(.system(size: 13)).lineSpacing(3.5).foregroundStyle(theme.inkSecondary).multilineTextAlignment(.leading).lineLimit(3)
                                    HStack(alignment: .top, spacing: 6) {
                                        Image(systemName: "lightbulb.fill").font(.system(size: 11.5)).foregroundStyle(theme.accent).padding(.top, 2)
                                        Text(ch.keyRule).font(.system(size: 12, weight: .semibold)).lineSpacing(3).foregroundStyle(theme.ink).multilineTextAlignment(.leading).lineLimit(2)
                                    }
                                    .padding(9)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .background(RoundedRectangle(cornerRadius: 10).fill(theme.accent.opacity(0.09)))
                                }.radarCard(padding: 14)
                            }.buttonStyle(ScalePressStyle())
                        }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 10)
            .padding(.bottom, hidesDock ? 36 : 98)
        }
        .background(AmbientCanvasBackground())
        .navigationTitle("机构量化投研手册")
        .navigationBarTitleDisplayMode(.large)
        .hidesFloatingDock(hidesDock)
        .onAppear { if !didInit { didInit = true; selectedCat = initialCat } }
        .task {
            guard dbChapters.isEmpty else { return }
            let fetched = await Task.detached(priority: .userInitiated) {
                UniverseDB.shared.fetchResearchChapters()
            }.value
            guard !Task.isCancelled else { return }
            dbChapters = fetched
        }
    }
}
