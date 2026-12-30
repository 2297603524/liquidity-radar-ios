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

    @State private var scannerMode: Int = 1 // 0=日线评分, 1=A股全库36表雷达, 2=跨资产快照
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
                FluidSegmentedBar(
                    options: [(1, "A股全库雷达"), (0, "日线评分"), (2, "跨资产快照")],
                    selection: $scannerMode
                )
                if scannerMode == 1 {
                    AShareDeepQuantRadarSection()
                } else if scannerMode == 0 {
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
                scannerMode = initialTag == "全部" ? 1 : 2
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
        .marketTask(id: store.data?.generatedAt) {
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

private struct AShareDeepQuantRadarSection: View {
    @EnvironmentObject private var store: MarketStore
    @EnvironmentObject private var router: AppRouter
    @Environment(\.radarTheme) private var theme

    @State private var preset: String = "全维Alpha Top"
    @State private var sortBy: String = "alpha"
    @State private var query: String = ""
    @State private var onlySafe: Bool = true
    @State private var minFScore: Double = 0
    @State private var rows: [AShareQuantDeepItem] = []
    @State private var regimeDays: [AShareMarketRegimeDay] = []
    @State private var regimeHorizon: Int = 180 // 120 / 250 / 500 / 1009
    @State private var isLoading: Bool = true

    private var regimeSignalStats: (iceDays: Int, iceMed20: Double, iceWin20: Double, hotDays: Int, hotMed20: Double) {
        guard regimeDays.count >= 40 else { return (0, 0, 0, 0, 0) }
        // regimeDays 按日期倒序，反转后 idx+20 即未来 20 个交易日
        let asc = Array(regimeDays.reversed())
        var iceF: [Double] = []
        var hotF: [Double] = []
        for i in 0..<(asc.count - 20) {
            let p = asc[i].pctAboveMa20
            let fwd = asc[i + 20].medianRet20d
            if p <= 20.0 { iceF.append(fwd) }
            else if p >= 80.0 { hotF.append(fwd) }
        }
        func med(_ a: [Double]) -> Double {
            guard !a.isEmpty else { return 0 }
            let s = a.sorted()
            return s[s.count / 2]
        }
        let iceWin = iceF.isEmpty ? 0 : Double(iceF.filter { $0 > 0 }.count) / Double(iceF.count) * 100.0
        return (iceF.count, med(iceF), iceWin, hotF.count, med(hotF))
    }

    private let presets = ["全维Alpha Top", "F-Score≥7质优", "聪明钱共振", "连季高增奶牛", "行业低估高息", "筹码连缩突破", "近期催化异动", "含转债正股"]

    private var reloadKey: String {
        "\(preset)|\(sortBy)|\(query)|\(onlySafe)|\(Int(minFScore))"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            // 1. A股全市场宽度与体制卡（来自 5,414,487 根日K实时聚合表 a_share_market_regime）
            if let latest = regimeDays.first {
                let tagCol: Color = latest.regimeTag.contains("冰点") || latest.regimeTag.contains("底部") ? theme.rawGreen : (latest.regimeTag.contains("过热") ? theme.rawRed : (latest.regimeTag.contains("多头") || latest.regimeTag.contains("强势") ? theme.upRed : theme.accent))
                VStack(alignment: .leading, spacing: 9) {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("A 股全市场宽度体制 (\(latest.dt))").font(.system(size: 13.5, weight: .bold)).foregroundStyle(theme.ink)
                            Text("活跃 \(latest.activeCount) 股 · 涨 \(latest.advCount) / 跌 \(latest.decCount) · 中位 \(Fmt.signed(latest.medianRet1d, digits: 2, suffix: "%"))")
                                .font(.system(size: 10.5, design: .monospaced)).foregroundStyle(theme.inkMuted)
                        }
                        Spacer()
                        Text(latest.regimeTag)
                            .font(.system(size: 11, weight: .heavy))
                            .foregroundStyle(tagCol)
                            .padding(.horizontal, 9).padding(.vertical, 3.5)
                            .background(Capsule().fill(tagCol.opacity(0.15)))
                    }
                    HStack(spacing: 7) {
                        regimeMini("%站上MA20", "\(Fmt.num(latest.pctAboveMa20, digits: 1))%", latest.pctAboveMa20 <= 25 ? theme.rawGreen : (latest.pctAboveMa20 >= 75 ? theme.rawRed : theme.accent))
                        regimeMini("%站上MA60", "\(Fmt.num(latest.pctAboveMa60, digits: 1))%", latest.pctAboveMa60 <= 25 ? theme.rawGreen : (latest.pctAboveMa60 >= 72 ? theme.rawRed : theme.blue))
                        regimeMini("%站上MA250", "\(Fmt.num(latest.pctAboveMa250, digits: 1))%", latest.pctAboveMa250 <= 25 ? theme.rawGreen : theme.purple)
                        regimeMini("涨跌停估", "\(latest.limitUpEst)/\(latest.limitDownEst)", theme.ink)
                    }
                    if regimeDays.count >= 20 {
                        HStack(spacing: 5) {
                            Text("全A宽度择时曲线").font(.system(size: 11, weight: .bold)).foregroundStyle(theme.inkSecondary)
                            Spacer()
                            ForEach([(120, "半年"), (250, "1年"), (500, "2年"), (1010, "全量")], id: \.0) { cnt, lbl in
                                let act = regimeHorizon == cnt
                                Button {
                                    RadarHaptics.selection()
                                    regimeHorizon = cnt
                                } label: {
                                    Text(lbl).font(.system(size: 9.5, weight: act ? .bold : .medium))
                                        .foregroundStyle(act ? theme.onAccent : theme.inkMuted)
                                        .padding(.horizontal, 7).padding(.vertical, 3)
                                        .background(Capsule().fill(act ? theme.accent : theme.cardSecondary))
                                }.buttonStyle(.plain)
                            }
                        }
                        let sliced = Array(regimeDays.prefix(regimeHorizon).reversed())
                        let ma20Pts = sliced.map { TimePoint(dateStr: $0.dt, value: $0.pctAboveMa20) }.renderSampled(maxPoints: 140)
                        let ma60Pts = sliced.map { TimePoint(dateStr: $0.dt, value: $0.pctAboveMa60) }.renderSampled(maxPoints: 140)
                        Chart {
                            RuleMark(y: .value("Ice", 20)).lineStyle(StrokeStyle(lineWidth: 0.7, dash: [3, 3])).foregroundStyle(theme.rawGreen.opacity(0.65))
                            RuleMark(y: .value("Hot", 80)).lineStyle(StrokeStyle(lineWidth: 0.7, dash: [3, 3])).foregroundStyle(theme.rawRed.opacity(0.65))
                            ForEach(ma20Pts) { pt in
                                LineMark(x: .value("D", pt.date), y: .value("MA20", pt.value), series: .value("S", "MA20"))
                                    .lineStyle(StrokeStyle(lineWidth: 1.9)).foregroundStyle(tagCol)
                            }
                            ForEach(ma60Pts) { pt in
                                LineMark(x: .value("D", pt.date), y: .value("MA60", pt.value), series: .value("S", "MA60"))
                                    .lineStyle(StrokeStyle(lineWidth: 1.2, dash: [3, 2])).foregroundStyle(theme.blue.opacity(0.75))
                            }
                        }
                        .chartYScale(domain: 0...100)
                        .chartXAxis { AxisMarks(values: .automatic(desiredCount: 4)) { _ in AxisValueLabel().font(.system(size: 8.5, design: .monospaced)).foregroundStyle(theme.inkMuted) } }
                        .chartYAxis { AxisMarks(position: .trailing, values: [20, 50, 80]) { _ in AxisGridLine(stroke: StrokeStyle(lineWidth: 0.4)).foregroundStyle(theme.hairline); AxisValueLabel().font(.system(size: 8.5, design: .monospaced)).foregroundStyle(theme.inkMuted) } }
                        .frame(height: 120)

                        let st = regimeSignalStats
                        if st.iceDays > 0 || st.hotDays > 0 {
                            HStack(spacing: 6) {
                                Text("历史冰点(≤20% · \(st.iceDays)日)：后20日胜率 \(Fmt.num(st.iceWin20, digits: 0))% / 中位 \(Fmt.signed(st.iceMed20, digits: 1, suffix: "%"))")
                                    .font(.system(size: 9.8, weight: .semibold, design: .monospaced))
                                    .foregroundStyle(theme.rawGreen)
                                    .lineLimit(1).minimumScaleFactor(0.78)
                            }
                        }
                    }
                }.radarCard(padding: 13, highlight: true)
            }

            // 2. 筛选与 8 大深度策略预设
            HStack(spacing: 8) {
                HStack(spacing: 7) {
                    Image(systemName: "magnifyingglass").font(.system(size: 13)).foregroundStyle(theme.inkMuted)
                    TextField("搜代码/名称/行业/标签/转债…", text: $query)
                        .font(.system(size: 13)).foregroundStyle(theme.ink).autocorrectionDisabled()
                    if !query.isEmpty {
                        Button { query = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(theme.inkMuted) }
                    }
                }
                .padding(.horizontal, 11).padding(.vertical, 8.5)
                .liquidGlassInset(cornerRadius: 11)

                Button {
                    RadarHaptics.selection()
                    onlySafe.toggle()
                } label: {
                    Text(onlySafe ? "已排雷" : "含风险")
                        .font(.system(size: 11.5, weight: .bold))
                        .foregroundStyle(onlySafe ? theme.onAccent : theme.rawRed)
                        .padding(.horizontal, 10).padding(.vertical, 8.5)
                        .background(RoundedRectangle(cornerRadius: 11).fill(onlySafe ? theme.rawGreen : theme.rawRed.opacity(0.14)))
                }.buttonStyle(.plain)
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(presets, id: \.self) { p in
                        let active = preset == p
                        Button {
                            RadarHaptics.selection()
                            preset = p
                        } label: {
                            Text(p)
                                .font(.system(size: 11.5, weight: active ? .bold : .medium))
                                .foregroundStyle(active ? theme.onAccent : theme.inkSecondary)
                                .padding(.horizontal, 10.5).padding(.vertical, 6)
                                .background(Capsule().fill(active ? theme.accent : theme.cardSecondary))
                        }.buttonStyle(.plain)
                    }
                }
            }

            HStack {
                Text("命中 \(rows.count) 只 · 36 表全维 Alpha 引擎")
                    .font(.system(size: 10.5, design: .monospaced)).foregroundStyle(theme.inkMuted)
                Spacer()
                Menu {
                    Button("全维 Alpha 总分↓") { sortBy = "alpha" }
                    Button("Piotroski F-Score↓") { sortBy = "fscore" }
                    Button("聪明钱共振分↓") { sortBy = "smart" }
                    Button("事件催化分↓") { sortBy = "catalyst" }
                    Button("12-1 月动量↓") { sortBy = "mom" }
                    Button("年化 Sortino↓") { sortBy = "sortino" }
                    Button("行业内 PE 分位↑") { sortBy = "indPe" }
                    Button("关联转债双低↑") { sortBy = "cbond" }
                } label: {
                    Label("排序", systemImage: "arrow.up.arrow.down")
                        .font(.system(size: 11.5, weight: .bold)).foregroundStyle(theme.accent)
                }
            }

            if isLoading {
                RadarLoadingSkeletonView(rows: 4, message: "正在筛选 5,504 只 A 股 36 表量化因子…")
            } else if rows.isEmpty {
                RadarEmptyStateView(icon: "sparkles.rectangle.stack", title: "无匹配标的", message: "可放宽搜索词、关闭排雷开关或切换策略预设。", primaryTitle: "重置条件") {
                    preset = "全维Alpha Top"; query = ""; onlySafe = false; minFScore = 0
                }
            } else {
                LazyVStack(spacing: 9) {
                    ForEach(rows) { r in
                        deepRadarCard(r)
                    }
                }
            }
        }
        .marketTask(id: 0) {
            do {
                regimeDays = await Task.detached(priority: .utility) {
                    UniverseDB.shared.fetchMarketRegimeHistory(limit: 1050)
                }.value
            }
        }
        .marketTask(id: reloadKey) {
            isLoading = true
            let p = preset, q = query, sb = sortBy, safe = onlySafe, mf = Int(minFScore)
            let res = await Task.detached(priority: .userInitiated) {
                UniverseDB.shared.queryQuantDeepRadar(
                    preset: p, query: q, minFScore: mf, maxIndustryPePct: 100,
                    minSmartMoney: 0, onlySafe: safe, sortBy: sb, limit: 80
                )
            }.value
            guard !Task.isCancelled else { return }
            rows = res
            isLoading = false
        }
    }

    private func regimeMini(_ t: String, _ v: String, _ c: Color) -> some View {
        VStack(alignment: .leading, spacing: 1.5) {
            Text(t).font(.system(size: 9)).foregroundStyle(theme.inkMuted).lineLimit(1)
            Text(v).font(.system(size: 11.5, weight: .bold, design: .monospaced)).foregroundStyle(c).lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 7).padding(.vertical, 6)
        .liquidGlassInset(cornerRadius: 8)
    }

    private func deepRadarCard(_ r: AShareQuantDeepItem) -> some View {
        let scCol: Color = r.alphaScore >= 72 ? theme.upRed : (r.alphaScore < 45 ? theme.downGreen : theme.accent)
        return VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 8) {
                Button {
                    router.push(.universeStockDetail(
                        symbol: r.symbol, title: r.name,
                        subtitle: "A股 \(r.code) · \(r.industry) · Alpha #\(r.alphaRank)",
                        market: "CN", currency: "¥", price: 0, pct: 0
                    ))
                } label: {
                    HStack(spacing: 8) {
                        VStack(alignment: .leading, spacing: 2.5) {
                            HStack(spacing: 5) {
                                Text("#\(r.alphaRank)").font(.system(size: 10.5, weight: .heavy, design: .monospaced)).foregroundStyle(theme.accent)
                                Text(r.name).font(.system(size: 15, weight: .bold)).foregroundStyle(theme.ink)
                                Text(r.code).font(.system(size: 10.5, design: .monospaced)).foregroundStyle(theme.inkMuted)
                                Text(r.industry).font(.system(size: 9.5, weight: .semibold)).foregroundStyle(theme.blue)
                                    .padding(.horizontal, 5.5).padding(.vertical, 1.5).background(Capsule().fill(theme.blue.opacity(0.12)))
                            }
                            if !r.catalystTags.isEmpty {
                                Text(r.catalystTags.replacingOccurrences(of: ",", with: " · "))
                                    .font(.system(size: 10, weight: .semibold)).foregroundStyle(theme.inkSecondary).lineLimit(1)
                            }
                        }
                        Spacer(minLength: 4)
                        Text("\(Fmt.num(r.alphaScore, digits: 1))")
                            .font(.system(size: 14, weight: .heavy, design: .monospaced))
                            .foregroundStyle(theme.onAccent)
                            .padding(.horizontal, 8).padding(.vertical, 3.5)
                            .background(Capsule().fill(scCol))
                    }
                    .contentShape(Rectangle())
                }.buttonStyle(.plain)

                UniversalWatchStarButton(item: UniversalWatchItem(
                    kind: .stock, key: r.symbol, title: r.name,
                    subtitle: "A股 \(r.code) · \(r.industry) · Alpha \(Fmt.num(r.alphaScore, digits: 1))",
                    market: "CN", currency: "¥", extraCode: r.code
                ))
            }
            HStack(spacing: 6) {
                regimeMini("F-Score", "F-\(r.piotroskiF)/9", r.piotroskiF >= 7 ? theme.rawGreen : theme.inkSecondary)
                regimeMini("聪明钱", "\(r.smartMoneyScore)", r.smartMoneyScore >= 65 ? theme.upRed : theme.blue)
                regimeMini("催化分", "\(r.eventCatalystScore)", r.eventCatalystScore >= 60 ? theme.orange : theme.inkMuted)
                regimeMini("行业PE分位", "\(Int(r.industryPePct))%", r.industryPePct <= 35 ? theme.rawGreen : theme.inkSecondary)
                regimeMini("12-1动量", Fmt.signed(r.mom12_1, digits: 0, suffix: "%"), r.mom12_1 >= 0 ? theme.upRed : theme.downGreen)
            }
            if !r.cbondName.isEmpty {
                Text("关联可转债：\(r.cbondName)(\(r.cbondCode)) · 双低 \(Fmt.num(r.cbondDoubleLow, digits: 1))")
                    .font(.system(size: 10, weight: .semibold, design: .monospaced))
                    .foregroundStyle(theme.orange)
            }
        }
        .radarCard(padding: 12)
    }
}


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

    @State private var dcaLabTab: Int = 0 // 0=单指数精测, 1=四象限组合定投
    @State private var chartMode: Int = 0 // 0=收益率曲线, 1=微笑曲线(市价vs成本)
    @State private var selectedCode: String = "SH000300"
    @State private var selectedName: String = "沪深300"
    @State private var selectedKlineSymbol: String = "sh000300"
    @State private var strategyMode: DCAStrategyMode = .takeProfitRebalance
    @State private var frequency: DCAFrequencyOption = .monthly
    @State private var horizon: DCAHorizonOption = .all
    @State private var perPeriodAmount: Double = 3000
    @State private var lowMultiplier: Double = 2.0
    @State private var takeProfitPct: Double = 78.0
    @State private var targetProfitPct: Double = 25.0
    @State private var loadedBars: [OHLCVBar] = []
    @State private var isLoadingBars: Bool = false
    @State private var includeDividend: Bool = false
    @State private var useRealFee: Bool = true
    @State private var cachedSimResult: DCAResult? = nil
    @State private var dcaArena: [ValuationDCAEngine.DCAStrategyPKRow] = []
    @State private var rollingStats: [ValuationDCAEngine.DCARollingHorizonStat] = []
    @State private var isComputingSim: Bool = false
    @State private var activeSheet: DCASheetTarget? = nil
    @State private var didInit: Bool = false

    // 四象限组合定投回测状态
    @State private var portPresetIdx: Int = 0
    @State private var portRebalanceAnnual: Bool = true
    @State private var portMonthlyBudget: Double = 5000
    @State private var portResult: ValuationDCAEngine.PortfolioDCAResult? = nil
    @State private var isComputingPort: Bool = false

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

    private var portfolioPresets: [(title: String, desc: String, legs: [(code: String, sym: String, name: String, weight: Double, div: Double)])] {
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

    private var dcaPKArenaCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("全 7 大定投策略同台 PK 榜（按 XIRR 排序 · 点击秒切）", systemImage: "trophy.fill")
                .font(.system(size: 13.5, weight: .bold)).foregroundStyle(theme.ink)
            ForEach(Array(dcaArena.enumerated()), id: \.element.id) { idx, row in
                let active = row.modeId == strategyMode.rawValue
                Button {
                    if let m = DCAStrategyMode(rawValue: row.modeId) {
                        RadarHaptics.selection()
                        strategyMode = m
                    }
                } label: {
                    HStack(spacing: 8) {
                        Text("\(idx + 1)")
                            .font(.system(size: 10.5, weight: .heavy, design: .monospaced))
                            .foregroundStyle(idx < 2 ? theme.onAccent : theme.inkMuted)
                            .frame(width: 20, height: 20)
                            .background(Circle().fill(idx == 0 ? theme.accent : (idx == 1 ? theme.rawGreen : theme.cardSecondary)))
                        VStack(alignment: .leading, spacing: 1.5) {
                            Text(row.title).font(.system(size: 12.5, weight: active ? .heavy : .bold)).foregroundStyle(active ? theme.accent : theme.ink)
                            Text("投入 ¥\(Fmt.num(row.invested / 10000.0, digits: 1))万 · 回撤 \(Fmt.num(row.maxDD, digits: 1))% · 期末 ¥\(Fmt.num(row.finalValue / 10000.0, digits: 1))万")
                                .font(.system(size: 10, design: .monospaced)).foregroundStyle(theme.inkMuted)
                        }
                        Spacer()
                        VStack(alignment: .trailing, spacing: 1.5) {
                            Text("XIRR \(row.xirr.map { Fmt.signed($0, digits: 1, suffix: "%") } ?? "—")")
                                .font(.system(size: 11.5, weight: .bold, design: .monospaced))
                                .foregroundStyle((row.xirr ?? 0) >= 0 ? theme.rawGreen : theme.rawRed)
                            Text("总收益 \(Fmt.signed(row.totalRet, digits: 1, suffix: "%"))")
                                .font(.system(size: 10, design: .monospaced)).foregroundStyle(theme.inkSecondary)
                        }
                    }
                    .padding(.horizontal, 9).padding(.vertical, 7)
                    .background(RoundedRectangle(cornerRadius: 10).fill(active ? theme.accent.opacity(0.14) : theme.cardSecondary.opacity(0.55)))
                }.buttonStyle(.plain)
            }
        }.radarCard(padding: 13)
    }

    private var rollingWinRateCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("任意月份起投 · 历史滚动定投胜率矩阵", systemImage: "chart.bar.fill")
                .font(.system(size: 13.5, weight: .bold)).foregroundStyle(theme.ink)
            Text("每月等额投入，在最后一笔的次月末估值，不计股息和费用。区间互有重叠，胜率为历史正收益占比。")
                .font(.system(size: 10.5)).foregroundStyle(theme.inkMuted)
            HStack(spacing: 6) {
                Text("持有期").frame(width: 56, alignment: .leading)
                Text("胜率").frame(maxWidth: .infinity, alignment: .trailing)
                Text("中位收益").frame(maxWidth: .infinity, alignment: .trailing)
                Text("最差区间").frame(maxWidth: .infinity, alignment: .trailing)
                Text("样本").frame(width: 36, alignment: .trailing)
            }
            .font(.system(size: 10, weight: .semibold)).foregroundStyle(theme.inkMuted)
            Divider().overlay(theme.hairline)
            ForEach(rollingStats) { st in
                HStack(spacing: 6) {
                    Text(st.label).font(.system(size: 11.5, weight: .bold)).foregroundStyle(theme.ink).frame(width: 56, alignment: .leading)
                    Text("\(Fmt.num(st.winRatePct, digits: 1))%")
                        .font(.system(size: 11.5, weight: .heavy, design: .monospaced))
                        .foregroundStyle(st.winRatePct >= 80 ? theme.rawGreen : (st.winRatePct >= 60 ? theme.accent : theme.rawRed))
                        .frame(maxWidth: .infinity, alignment: .trailing)
                    Text(Fmt.signed(st.medianReturnPct, digits: 1, suffix: "%"))
                        .font(.system(size: 11, design: .monospaced)).foregroundStyle(theme.ink)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                    Text(Fmt.signed(st.worstReturnPct, digits: 1, suffix: "%"))
                        .font(.system(size: 11, design: .monospaced)).foregroundStyle(theme.downGreen)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                    Text("\(st.sampleCount)").font(.system(size: 10.5, design: .monospaced)).foregroundStyle(theme.inkMuted).frame(width: 36, alignment: .trailing)
                }.padding(.vertical, 2)
                Text("中间 50% 的收益区间 \(Fmt.signed(st.p25ReturnPct, digits: 1, suffix: "%")) 至 \(Fmt.signed(st.p75ReturnPct, digits: 1, suffix: "%")) · XIRR 中位 \(Fmt.signed(st.medianXIRR, digits: 1, suffix: "%"))")
                    .font(.caption2.monospacedDigit()).foregroundStyle(theme.inkSecondary)
                Divider().overlay(theme.hairline)
            }
        }.radarCard(padding: 13)
    }

    private func resultChartCard(_ res: DCAResult) -> some View {
        let alpha = res.smartRet - res.normalRet
        return VStack(alignment: .leading, spacing: 11) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("收益率对比 (\(res.periods) 期 · \(frequency.title))").font(.system(size: 15, weight: .bold)).foregroundStyle(theme.ink)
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
                DeltaPill(text: "相差 \(Fmt.signed(alpha, digits: 1, suffix: "个百分点"))", direction: alpha >= 0 ? 1 : -1)
            }

            Text("按上一期信号成交，现金收益为零。温度用 PE、PB 的历史分位，估值超过 45 天或不足 6 个观测时改用另一项。两者都缺时参考价格分位，价格不足 6 期按中性处理。")
                .font(.caption).foregroundStyle(theme.inkSecondary).fixedSize(horizontal: false, vertical: true)
            FluidSegmentedBar(
                options: [(0, "收益率三线对比"), (1, "微笑曲线(市价vs持仓成本)")],
                selection: $chartMode
            )

            if chartMode == 0 {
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
                    HStack(spacing: 4) { Circle().fill(theme.orange).frame(width: 7, height: 7); Text("期初买入 (\(Fmt.signed(res.lumpSumRet, digits: 0, suffix: "%")))").font(.system(size: 10.5, weight: .semibold)).foregroundStyle(theme.inkSecondary) }
                    Spacer()
                }
            } else {
                Chart {
                    ForEach(res.priceCurve) { pt in
                        LineMark(x: .value("D", pt.date), y: .value("市场净值", pt.value), series: .value("S", "PX"))
                            .lineStyle(StrokeStyle(lineWidth: 2.0)).foregroundStyle(theme.accent)
                    }
                    ForEach(res.normCostCurve) { pt in
                        LineMark(x: .value("D", pt.date), y: .value("普通均价", pt.value), series: .value("S", "NC"))
                            .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [4, 3])).foregroundStyle(theme.blue)
                    }
                    ForEach(res.smartCostCurve) { pt in
                        LineMark(x: .value("D", pt.date), y: .value("智能均价", pt.value), series: .value("S", "SC"))
                            .lineStyle(StrokeStyle(lineWidth: 2.1)).foregroundStyle(theme.rawGreen)
                    }
                }
                .chartXAxis { AxisMarks(values: .automatic(desiredCount: 4)) { _ in AxisValueLabel().font(.system(size: 9.5, design: .monospaced)).foregroundStyle(theme.inkMuted) } }
                .chartYAxis { AxisMarks(position: .trailing, values: .automatic(desiredCount: 4)) { _ in AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5)).foregroundStyle(theme.hairline); AxisValueLabel().font(.system(size: 9.5, design: .monospaced)).foregroundStyle(theme.inkMuted) } }
                .frame(height: 220)

                HStack(spacing: 10) {
                    HStack(spacing: 4) { Circle().fill(theme.accent).frame(width: 7, height: 7); Text("市场价(Base100)").font(.system(size: 10.5, weight: .semibold)).foregroundStyle(theme.inkSecondary) }
                    HStack(spacing: 4) { Circle().fill(theme.rawGreen).frame(width: 7, height: 7); Text("智能持仓均价").font(.system(size: 10.5, weight: .semibold)).foregroundStyle(theme.inkSecondary) }
                    HStack(spacing: 4) { Circle().fill(theme.blue).frame(width: 7, height: 7); Text("普通持仓均价").font(.system(size: 10.5, weight: .semibold)).foregroundStyle(theme.inkSecondary) }
                    Spacer()
                }
                Text("以起投时市价为 100。卖出按比例结转持仓成本，已实现损益不冲减剩余份额成本。")
                    .font(.system(size: 10)).foregroundStyle(theme.inkMuted)
            }
        }.radarCard(highlight: true)
    }

    private func bearStressCard(_ res: DCAResult) -> some View {
        return VStack(alignment: .leading, spacing: 9) {
            Label("历史浮亏与资金压力", systemImage: "shield.lefthalf.filled")
                .font(.system(size: 13.5, weight: .bold)).foregroundStyle(theme.ink)
            HStack(spacing: 7) {
                zoneMini("最深历史浮亏", "¥\(Fmt.num(res.maxFloatingLossYuan / 10000.0, digits: 2))万", theme.downGreen)
                zoneMini("最长连续浮亏", "\(res.maxUnderwaterPeriods) 期", theme.orange)
                zoneMini("智能夏普", res.smartSharpe.map { Fmt.num($0, digits: 2) } ?? "—", theme.accent)
                zoneMini("单期最高投入", "¥\(Fmt.num(res.peakPeriodAmount, digits: 0))", theme.blue)
            }
            Text("样本中连续 365 天内最高累计新增投入 ¥\(Fmt.num(res.peakYearAmount, digits: 0))，不含止盈现金再投入。样本不足一年时以实际区间计算。")
                .font(.system(size: 10.5)).foregroundStyle(theme.inkMuted).lineSpacing(2.2)
        }.radarCard(padding: 13)
    }

    @ViewBuilder
    private var portfolioDCASection: some View {
        let preset = portfolioPresets[min(portPresetIdx, portfolioPresets.count - 1)]
        VStack(alignment: .leading, spacing: 11) {
            Text("选择四象限跨市场定投组合（真实 SQLite 多指数日K月度联合回测）")
                .font(.system(size: 12, weight: .bold)).foregroundStyle(theme.inkSecondary)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 7) {
                    ForEach(Array(portfolioPresets.enumerated()), id: \.offset) { idx, p in
                        let act = portPresetIdx == idx
                        Button {
                            RadarHaptics.selection()
                            portPresetIdx = idx
                        } label: {
                            Text(p.title)
                                .font(.system(size: 12, weight: act ? .bold : .medium))
                                .foregroundStyle(act ? theme.onAccent : theme.inkSecondary)
                                .padding(.horizontal, 11).padding(.vertical, 6.5)
                                .background(Capsule().fill(act ? theme.accent : theme.cardSecondary))
                        }.buttonStyle(.plain)
                    }
                }
            }
            Text(preset.desc).font(.system(size: 11)).foregroundStyle(theme.inkMuted)

            VStack(alignment: .leading, spacing: 3) {
                HStack {
                    Text("每月组合定投总预算").font(.system(size: 12, weight: .semibold)).foregroundStyle(theme.inkSecondary)
                    Spacer()
                    Text("¥\(Fmt.num(portMonthlyBudget, digits: 0)) / 月").font(.system(size: 13.5, weight: .bold, design: .monospaced)).foregroundStyle(theme.accent)
                }
                Slider(value: $portMonthlyBudget, in: 1000...30000, step: 1000).tint(theme.accent)
            }

            HStack(spacing: 12) {
                Toggle("年度动态再平衡", isOn: $portRebalanceAnnual).font(.system(size: 11.5, weight: .semibold)).tint(theme.rawGreen)
                Toggle("用预设股息率再投", isOn: $includeDividend).font(.system(size: 11.5, weight: .semibold)).tint(theme.blue)
            }
        }.radarCard(padding: 13)

        Toggle("单边交易费率 0.01%", isOn: $useRealFee).font(.subheadline).tint(theme.accent)
        Text("以各市场最近的连续共同月份为准，每满 12 期检查一次，任一权重偏离至少 3 个百分点才再平衡。跨市场按各自币种的涨跌幅模拟，未计汇率、税费与跟踪误差。")
            .font(.caption).foregroundStyle(theme.inkSecondary)
        if isComputingPort {
            RadarLoadingSkeletonView(rows: 3, message: "正在联合回测多指数四象限定投组合…")
        } else if let pr = portResult {
            let ddSaved = pr.ddReductionPct
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(preset.title) vs 单一沪深300定投").font(.system(size: 14.5, weight: .bold)).foregroundStyle(theme.ink)
                        Text("\(pr.dateRangeText) · 共 \(pr.periods) 个月 · 再平衡 \(pr.rebalanceCount) 次")
                            .font(.system(size: 10.5, design: .monospaced)).foregroundStyle(theme.inkMuted)
                    }
                    Spacer()
                    DeltaPill(text: ddSaved >= 0 ? "回撤少\(Fmt.num(ddSaved, digits: 1))个百分点" : "回撤多\(Fmt.num(-ddSaved, digits: 1))个百分点", direction: ddSaved >= 0 ? 1 : 0)
                }

                Chart {
                    RuleMark(y: .value("0", 0)).lineStyle(StrokeStyle(lineWidth: 0.7, dash: [3, 3])).foregroundStyle(theme.inkMuted.opacity(0.5))
                    ForEach(pr.curvePort) { pt in
                        LineMark(x: .value("D", pt.date), y: .value("四象限组合", pt.value), series: .value("S", "PORT"))
                            .lineStyle(StrokeStyle(lineWidth: 2.3)).foregroundStyle(theme.rawGreen)
                    }
                    ForEach(pr.curveBench) { pt in
                        LineMark(x: .value("D", pt.date), y: .value("单一沪深300", pt.value), series: .value("S", "BENCH"))
                            .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [4, 3])).foregroundStyle(theme.blue)
                    }
                }
                .chartXAxis { AxisMarks(values: .automatic(desiredCount: 4)) { _ in AxisValueLabel().font(.system(size: 9.5, design: .monospaced)).foregroundStyle(theme.inkMuted) } }
                .chartYAxis { AxisMarks(position: .trailing, values: .automatic(desiredCount: 4)) { _ in AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5)).foregroundStyle(theme.hairline); AxisValueLabel().font(.system(size: 9.5, design: .monospaced)).foregroundStyle(theme.inkMuted) } }
                .frame(height: 215)

                HStack(spacing: 12) {
                    HStack(spacing: 4) { Circle().fill(theme.rawGreen).frame(width: 7, height: 7); Text("组合定投 (\(Fmt.signed(pr.totalRet, digits: 1, suffix: "%")))").font(.system(size: 10.5, weight: .semibold)).foregroundStyle(theme.inkSecondary) }
                    HStack(spacing: 4) { Circle().fill(theme.blue).frame(width: 7, height: 7); Text("单投沪深300 (\(Fmt.signed(pr.benchRet, digits: 1, suffix: "%")))").font(.system(size: 10.5, weight: .semibold)).foregroundStyle(theme.inkSecondary) }
                }
            }.radarCard(highlight: true)

            LazyVGrid(columns: [GridItem(.flexible(), spacing: 9), GridItem(.flexible(), spacing: 9)], spacing: 9) {
                StatTile(title: "组合年化 XIRR", value: pr.xirr.map { Fmt.signed($0, digits: 1) } ?? "—", suffix: pr.xirr != nil ? "%" : "")
                StatTile(title: "沪深300 XIRR", value: pr.benchXIRR.map { Fmt.signed($0, digits: 1) } ?? "—", suffix: pr.benchXIRR != nil ? "%" : "")
                StatTile(title: "组合最大回撤", value: Fmt.num(pr.maxDD, digits: 1), suffix: "%")
                StatTile(title: "沪深300最大回撤", value: Fmt.num(pr.benchMaxDD, digits: 1), suffix: "%")
                StatTile(title: "组合夏普比率", value: pr.sharpe.map { Fmt.num($0, digits: 2) } ?? "—", suffix: "")
                StatTile(title: "期末总资产", value: "¥\(Fmt.num(pr.finalValue / 10000.0, digits: 1))", suffix: "万")
            }

            VStack(alignment: .leading, spacing: 8) {
                Text("各资产腿期末贡献与权重漂移").font(.system(size: 13.5, weight: .bold)).foregroundStyle(theme.ink)
                ForEach(pr.legSummaries) { leg in
                    HStack {
                        Text(leg.name).font(.system(size: 13, weight: .bold)).foregroundStyle(theme.ink)
                        Text("目标 \(Int(leg.targetWeightPct))% → 期末 \(Int(leg.endWeightPct))%")
                            .font(.system(size: 10.5, design: .monospaced)).foregroundStyle(theme.inkMuted)
                        Spacer()
                        Text("¥\(Fmt.num(leg.finalValue / 10000.0, digits: 1))万")
                            .font(.system(size: 12.5, weight: .bold, design: .monospaced)).foregroundStyle(theme.accent)
                    }.padding(.vertical, 3)
                }
            }.radarCard(padding: 13)
        } else {
            Label("组合需要所有标的至少 12 个连续的共同交易月。当前样本不足，请切换组合或更新数据库。", systemImage: "calendar.badge.exclamationmark")
                .font(.footnote).foregroundStyle(theme.inkSecondary).radarCard()
        }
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
                StatTile(title: "期初买入最大回撤", value: Fmt.num(res.lumpSumMaxDD, digits: 1), suffix: "%", showChevron: true)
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

            Canvas { ctx, size in
                let gap: CGFloat = 2
                let segs: [(Double, Color)] = [(lowP, theme.rawGreen), (midP, theme.accent), (highP, theme.rawRed)].filter { $0.0 > 0 }
                guard !segs.isEmpty else { return }
                let usableW = max(1, size.width - gap * CGFloat(segs.count - 1))
                var x: CGFloat = 0
                for (pct, col) in segs {
                    let w = max(2, usableW * CGFloat(pct / 100.0))
                    ctx.fill(Path(roundedRect: CGRect(x: x, y: 0, width: w, height: size.height), cornerRadius: size.height / 2), with: .color(col))
                    x += w + gap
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
        let hotCodes = ["SH000300", "SZ399006", "SH000905", "SH000852", "SH000016", "SH000688", "BJ899050", "SH000922", "NDX", "SP500", "HKHSI", "HKHSTECH"]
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
            .marketTask(id: query) {
                let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
                lookingUp = !q.isEmpty
                hits = []
                let eva = store.data?.eva.items ?? []
                let found = await Task.detached(priority: .userInitiated) {
                    PinyinSearchEngine.shared.search(query: q, evaItems: eva, limit: 100).filter {
                        if $0.kind == .catalog { return FullHistoryKlineLoader.tencentSymbol(forCatalogId: $0.symbol) != nil }
                        return [.stock, .etf, .valuation, .flagship].contains($0.kind)
                    }
                }.value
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
        let nx = min(max(x / 100.0, 0.05), 0.95)
        let ny = 1.0 - min(max(y / 100.0, 0.05), 0.95)
        return ZStack {
            RoundedRectangle(cornerRadius: 14, style: .continuous).fill(theme.cardSecondary.opacity(0.6))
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

            Canvas { ctx, size in
                let w = size.width, h = size.height
                var p = Path()
                p.move(to: CGPoint(x: w / 2, y: 0)); p.addLine(to: CGPoint(x: w / 2, y: h))
                p.move(to: CGPoint(x: 0, y: h / 2)); p.addLine(to: CGPoint(x: w, y: h / 2))
                ctx.stroke(p, with: .color(theme.hairline), style: StrokeStyle(lineWidth: 1, dash: [4, 4]))

                let cx = w * CGFloat(nx), cy = h * CGFloat(ny)
                ctx.fill(Path(ellipseIn: CGRect(x: cx - 15, y: cy - 15, width: 30, height: 30)), with: .color(theme.accent.opacity(0.28)))
                let dot = Path(ellipseIn: CGRect(x: cx - 6, y: cy - 6, width: 12, height: 12))
                ctx.fill(dot, with: .color(theme.accent))
                ctx.stroke(dot, with: .color(.white), lineWidth: 2)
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
        .marketTask(id: 0) {
            guard dbChapters.isEmpty else { return }
            let fetched = await Task.detached(priority: .userInitiated) {
                UniverseDB.shared.fetchResearchChapters()
            }.value
            guard !Task.isCancelled else { return }
            dbChapters = fetched
        }
    }
}
