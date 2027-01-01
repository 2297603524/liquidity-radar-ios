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


