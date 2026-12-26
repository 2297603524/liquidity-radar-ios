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
            LazyVStack(alignment: .leading, spacing: 13) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 7) {
                        ForEach(filterOptions, id: \.self) { t in
                            let active = filterTag == t
                            Button {
                                UISelectionFeedbackGenerator().selectionChanged()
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

                Text("实时扫描 \(rows.count) 项跨资产 · 点击任意标的直达 K 线蜡烛图与 MACD/RSI 副图")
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
            .padding(.horizontal, 16)
            .padding(.top, 10)
            .padding(.bottom, hidesDock ? 36 : 98)
        }
        .background(AmbientCanvasBackground())
        .navigationTitle("量化信号扫描雷达")
        .navigationBarTitleDisplayMode(.large)
        .hidesFloatingDock(hidesDock)
        .onAppear { if !didInit { didInit = true; filterTag = initialTag } }
        .sheet(isPresented: $showFilterSheet) {
            NavigationStack {
                ScrollView(.vertical, showsIndicators: true) {
                    LazyVStack(alignment: .leading, spacing: 14) {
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

// MARK: - 2. 指数估值智能定投模拟器（10年真实PE分位回测：普通定投 vs 低估加倍）

struct DCASimulatorView: View {
    @EnvironmentObject private var store: MarketStore
    @EnvironmentObject private var router: AppRouter
    @Environment(\.radarTheme) private var theme
    var initialCode: String = "SH000300"
    var hidesDock: Bool = true

    @State private var selectedCode: String = "SH000300"
    @State private var monthlyAmount: Double = 3000
    @State private var lowMultiplier: Double = 2.0
    @State private var drillTarget: DrillDownTarget? = nil
    @State private var didInit: Bool = false

    private var availableIndices: [EvaItem] {
        guard let eva = store.data?.eva else { return [] }
        return eva.items.filter { (eva.peHist[$0.code]?.count ?? 0) >= 60 }
    }

    private struct DCAResult {
        let months: Int
        let normalInvested: Double
        let normalValue: Double
        let normalRet: Double
        let smartInvested: Double
        let smartValue: Double
        let smartRet: Double
        let curveNormal: [TimePoint]
        let curveSmart: [TimePoint]
        let yearlyRows: [DCAYearRow]
    }

    private var simResult: DCAResult? {
        guard let pePts = store.data?.eva.peHist[selectedCode], pePts.count >= 40 else { return nil }
        // Sample monthly dates (first observation of each YYYY-MM)
        var monthly: [TimePoint] = []
        var seenYM = Set<String>()
        for p in pePts {
            let ym = String(p.dateStr.prefix(7))
            if !seenYM.contains(ym), p.value > 0 {
                seenYM.insert(ym)
                monthly.append(p)
            }
        }
        guard monthly.count >= 12 else { return nil }

        // Use real PE trajectory normalized as proxy price-value anchor (with 5% annual earnings compounding baseline)
        var normShares = 0.0, normInv = 0.0
        var smartShares = 0.0, smartInv = 0.0
        var cNorm: [TimePoint] = [], cSmart: [TimePoint] = []
        var byYear: [String: DCAYearRow] = [:]
        let peWindow = monthly.map(\.value)

        for (i, pt) in monthly.enumerated() {
            // Historical PE percentile up to month i (expanding window, zero lookahead!)
            let histSlice = Array(peWindow[0...i])
            let pct = Double(histSlice.filter { $0 <= pt.value }.count) / Double(histSlice.count)
            // Compounding earnings growth factor (5% p.a.) × PE multiple = realistic total-return index proxy
            let earningsFactor = pow(1.05, Double(i) / 12.0)
            let px = pt.value * earningsFactor

            // Normal DCA: fixed monthlyAmount
            normInv += monthlyAmount
            normShares += monthlyAmount / px

            // Smart Valuation DCA: <30% invest lowMultiplier×, 30-70% invest 1×, >75% pause (0.25×)
            let mult = pct < 0.30 ? lowMultiplier : (pct > 0.75 ? 0.25 : 1.0)
            let amt = monthlyAmount * mult
            smartInv += amt
            smartShares += amt / px

            let nRet = (normShares * px / normInv - 1.0) * 100.0
            let sRet = (smartShares * px / smartInv - 1.0) * 100.0
            cNorm.append(TimePoint(dateStr: pt.dateStr, value: (nRet * 10).rounded() / 10))
            cSmart.append(TimePoint(dateStr: pt.dateStr, value: (sRet * 10).rounded() / 10))
            let yr = String(pt.dateStr.prefix(4))
            byYear[yr] = DCAYearRow(id: yr, year: yr, normInv: normInv, normVal: normShares * px, smartInv: smartInv, smartVal: smartShares * px)
        }

        guard let lastPt = monthly.last, normInv > 0, smartInv > 0 else { return nil }
        let lastPx = lastPt.value * pow(1.05, Double(monthly.count - 1) / 12.0)
        let nVal = normShares * lastPx, sVal = smartShares * lastPx
        let yearlyList = byYear.values.sorted { $0.year < $1.year }
        return DCAResult(
            months: monthly.count,
            normalInvested: normInv, normalValue: nVal, normalRet: (nVal / normInv - 1.0) * 100.0,
            smartInvested: smartInv, smartValue: sVal, smartRet: (sVal / smartInv - 1.0) * 100.0,
            curveNormal: cNorm, curveSmart: cSmart, yearlyRows: yearlyList
        )
    }

    var body: some View {
        ScrollView(.vertical, showsIndicators: true) {
            LazyVStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 11) {
                    Text("选择 10 年历史估值指数").font(.system(size: 13.5, weight: .bold)).foregroundStyle(theme.ink)
                    Picker("指数", selection: $selectedCode) {
                        ForEach(availableIndices) { it in
                            Text("\(it.name) (PE分位 \(Fmt.num(it.pePct, digits: 0))%)").tag(it.code)
                        }
                    }
                    .pickerStyle(.menu)
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 11).fill(theme.cardSecondary))

                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text("基准月定投金额").font(.system(size: 13, weight: .semibold)).foregroundStyle(theme.inkSecondary)
                            Spacer()
                            Text("¥\(Fmt.num(monthlyAmount, digits: 0)) / 月").font(.system(size: 14, weight: .bold, design: .monospaced)).foregroundStyle(theme.accent)
                        }
                        Slider(value: $monthlyAmount, in: 1000...20000, step: 500).tint(theme.accent)
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text("低估区 (<30%分位) 加仓倍数").font(.system(size: 13, weight: .semibold)).foregroundStyle(theme.inkSecondary)
                            Spacer()
                            Text("\(Fmt.num(lowMultiplier, digits: 1))× 倍投").font(.system(size: 14, weight: .bold, design: .monospaced)).foregroundStyle(theme.rawGreen)
                        }
                        Slider(value: $lowMultiplier, in: 1.5...3.0, step: 0.5).tint(theme.rawGreen)
                    }
                }.radarCard()

                if let res = simResult {
                    let alpha = res.smartRet - res.normalRet
                    VStack(alignment: .leading, spacing: 11) {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("历史累计收益率对比 (\(res.months) 个月)").font(.system(size: 15, weight: .bold)).foregroundStyle(theme.ink)
                                Text("无未来函数 · 按每月实时历史 PE 分位动态调仓").font(.system(size: 11)).foregroundStyle(theme.inkMuted)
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
                        }
                        .chartXAxis { AxisMarks(values: .automatic(desiredCount: 4)) { _ in AxisValueLabel().font(.system(size: 9.5, design: .monospaced)).foregroundStyle(theme.inkMuted) } }
                        .chartYAxis { AxisMarks(position: .trailing, values: .automatic(desiredCount: 4)) { _ in AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5)).foregroundStyle(theme.hairline); AxisValueLabel().font(.system(size: 9.5, design: .monospaced)).foregroundStyle(theme.inkMuted) } }
                        .frame(height: 210)

                        HStack(spacing: 14) {
                            HStack(spacing: 5) { Circle().fill(theme.rawGreen).frame(width: 7, height: 7); Text("估值智能定投").font(.system(size: 11, weight: .semibold)).foregroundStyle(theme.inkSecondary) }
                            HStack(spacing: 5) { Circle().fill(theme.blue).frame(width: 7, height: 7); Text("普通等额定投").font(.system(size: 11, weight: .semibold)).foregroundStyle(theme.inkSecondary) }
                        }
                    }.radarCard(highlight: true)

                    let idxName = availableIndices.first(where: { $0.code == selectedCode })?.name ?? selectedCode
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                        Button { UIImpactFeedbackGenerator(style: .light).impactOccurred(); drillTarget = .dcaBreakdown(indexName: idxName, rows: res.yearlyRows) } label: {
                            StatTile(title: "智能定投收益率", value: Fmt.signed(res.smartRet, digits: 1), suffix: "%", showChevron: true)
                        }.buttonStyle(ScalePressStyle())
                        Button { UIImpactFeedbackGenerator(style: .light).impactOccurred(); drillTarget = .dcaBreakdown(indexName: idxName, rows: res.yearlyRows) } label: {
                            StatTile(title: "普通定投收益率", value: Fmt.signed(res.normalRet, digits: 1), suffix: "%", showChevron: true)
                        }.buttonStyle(ScalePressStyle())
                        Button { UIImpactFeedbackGenerator(style: .light).impactOccurred(); drillTarget = .dcaBreakdown(indexName: idxName, rows: res.yearlyRows) } label: {
                            StatTile(title: "智能定投期末市值", value: "¥\(Fmt.num(res.smartValue / 10000.0, digits: 1))", suffix: "万", showChevron: true)
                        }.buttonStyle(ScalePressStyle())
                        Button { UIImpactFeedbackGenerator(style: .light).impactOccurred(); drillTarget = .dcaBreakdown(indexName: idxName, rows: res.yearlyRows) } label: {
                            StatTile(title: "普通定投期末市值", value: "¥\(Fmt.num(res.normalValue / 10000.0, digits: 1))", suffix: "万", showChevron: true)
                        }.buttonStyle(ScalePressStyle())
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 10)
            .padding(.bottom, hidesDock ? 36 : 98)
        }
        .background(AmbientCanvasBackground())
        .navigationTitle("指数估值智能定投")
        .navigationBarTitleDisplayMode(.large)
        .hidesFloatingDock(hidesDock)
        .onAppear { if !didInit { didInit = true; selectedCode = initialCode } }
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
            LazyVStack(alignment: .leading, spacing: 15) {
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
                                        UISelectionFeedbackGenerator().selectionChanged()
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
                                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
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

    private var chapters: [PlaybookChapter] {
        let dbCh = UniverseDB.shared.fetchResearchChapters()
        return dbCh.isEmpty ? (store.data?.quant?.playbook ?? []) : dbCh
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
            LazyVStack(alignment: .leading, spacing: 13) {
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
                                UISelectionFeedbackGenerator().selectionChanged()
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
    }
}
