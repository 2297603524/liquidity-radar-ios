import SwiftUI
import Charts
import UIKit

struct ChartRefLine: Identifiable {
    let id = UUID()
    let value: Double
    let label: String
    let color: Color
}

// MARK: - 1. 专业级交互主图（MA20 / MA60 / 布林带 / 分位线 / 十字准星 / 动态风险统计 / 全屏看盘）

struct InteractiveSeriesChart: View {
    @Environment(\.radarTheme) private var theme

    let points: [TimePoint]
    let accentColor: Color
    var unit: String = ""
    var digits: Int = 2
    var defaultRange: TimeRange = .y1
    var referenceLines: [ChartRefLine] = []
    var isStep: Bool = false
    var height: CGFloat = 230
    var showIndicators: Bool = false
    var showPeriodStats: Bool = false
    var chartTitle: String = ""

    @State private var selectedRange: TimeRange = .y1
    @State private var scrubbed: TimePoint? = nil
    @State private var lastHapticDate: String = ""
    @State private var initializedRange = false

    @State private var showMA20: Bool = false
    @State private var showMA60: Bool = false
    @State private var showBoll: Bool = false
    @State private var showQuantiles: Bool = false
    @State private var showFullScreen: Bool = false

    private let haptics = UISelectionFeedbackGenerator()

    private var sliced: [TimePoint] {
        points.sliced(selectedRange)
    }

    private var displayPoints: [TimePoint] {
        sliced.renderSampled(maxPoints: 220)
    }

    private var activePoint: TimePoint? {
        scrubbed ?? sliced.last
    }

    private var ma20Full: [TimePoint] {
        guard showIndicators && showMA20 else { return [] }
        let full = points.movingAverage(window: 20)
        guard let start = sliced.first?.date else { return [] }
        return full.filter { $0.date >= start }.renderSampled(maxPoints: 180)
    }

    private var ma60Full: [TimePoint] {
        guard showIndicators && showMA60 else { return [] }
        let full = points.movingAverage(window: 60)
        guard let start = sliced.first?.date else { return [] }
        return full.filter { $0.date >= start }.renderSampled(maxPoints: 180)
    }

    private var bollPoints: [BollingerPoint] {
        guard showIndicators && showBoll else { return [] }
        let full = points.bollingerBands(window: 20, k: 2.0)
        guard let start = sliced.first?.date else { return [] }
        let sub = full.filter { $0.date >= start }
        if sub.count <= 140 { return sub }
        let step = Double(sub.count - 1) / 139.0
        return (0..<140).map { sub[min(sub.count - 1, Int((Double($0) * step).rounded()))] }
    }

    private var effectiveRefLines: [ChartRefLine] {
        var lines = referenceLines
        if showIndicators && showQuantiles && sliced.count >= 10 {
            if let q20 = sliced.quantile(0.2) {
                lines.append(ChartRefLine(value: q20, label: "20%分位 \(Fmt.num(q20, digits: digits))", color: theme.rawGreen))
            }
            if let q50 = sliced.quantile(0.5) {
                lines.append(ChartRefLine(value: q50, label: "中位数 \(Fmt.num(q50, digits: digits))", color: theme.accent))
            }
            if let q80 = sliced.quantile(0.8) {
                lines.append(ChartRefLine(value: q80, label: "80%分位 \(Fmt.num(q80, digits: digits))", color: theme.rawRed))
            }
        }
        return lines
    }

    private var periodChange: (delta: Double, pct: Double)? {
        guard let first = sliced.first?.value, let cur = activePoint?.value else { return nil }
        let d = cur - first
        let pct = abs(first) > 1e-9 ? (d / abs(first) * 100.0) : 0
        return (d, pct)
    }

    private var yDomain: ClosedRange<Double> {
        var vals = displayPoints.map(\.value) + effectiveRefLines.map(\.value)
        if !ma20Full.isEmpty { vals.append(contentsOf: ma20Full.map(\.value)) }
        if !ma60Full.isEmpty { vals.append(contentsOf: ma60Full.map(\.value)) }
        if !bollPoints.isEmpty {
            vals.append(contentsOf: bollPoints.map(\.upper))
            vals.append(contentsOf: bollPoints.map(\.lower))
        }
        if vals.isEmpty { vals = [0, 1] }
        let lo = vals.min() ?? 0
        let hi = vals.max() ?? 1
        let pad = max((hi - lo) * 0.12, abs(hi) * 0.02, 0.05)
        return (lo - pad)...(hi + pad)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            // 1. 顶部 Apple Stocks × 富途读数头
            headerReadout

            // 2. 富途专业技术指标开关条（MA20 / MA60 / BOLL / 分位 / 全屏）
            if showIndicators && !isStep {
                indicatorToolbar
            }

            // 3. Swift Charts 主画布
            if displayPoints.count >= 2 {
                chartCanvas
                    .frame(height: height)
                    .animation(.easeOut(duration: 0.2), value: selectedRange)
            } else {
                Text("暂无足够历史序列")
                    .font(.footnote)
                    .foregroundStyle(theme.inkMuted)
                    .frame(maxWidth: .infinity, minHeight: 120)
            }

            // 4. 原生区间分段器
            Picker("时间范围", selection: $selectedRange) {
                ForEach(TimeRange.allCases) { r in
                    Text(r.title).tag(r)
                }
            }
            .pickerStyle(.segmented)

            // 5. 动态区间风险统计条（区间最高 / 最低 / 最大回撤 / 年化波动）
            if showPeriodStats && sliced.count >= 4 {
                periodStatsStrip
            }
        }
        .onAppear {
            if !initializedRange {
                selectedRange = defaultRange
                initializedRange = true
            }
        }
        .fullScreenCover(isPresented: $showFullScreen) {
            FullScreenChartSheet(
                title: chartTitle.isEmpty ? "全屏看盘" : chartTitle,
                points: points,
                accentColor: accentColor,
                unit: unit,
                digits: digits,
                defaultRange: selectedRange,
                referenceLines: referenceLines,
                isStep: isStep
            )
            .environment(\.radarTheme, theme)
            .preferredColorScheme(theme.colorScheme)
        }
    }

    private var headerReadout: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    Text(Fmt.num(activePoint?.value, digits: digits))
                        .font(.system(size: 28, weight: .bold, design: .monospaced))
                        .monospacedDigit()
                        .foregroundStyle(theme.ink)
                    if !unit.isEmpty {
                        Text(unit)
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(theme.inkMuted)
                    }
                }
                HStack(spacing: 7) {
                    Text(scrubbed != nil ? "十字追踪 \(scrubbed!.dateStr)" : "最新 \(sliced.last?.dateStr ?? "—")")
                        .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                        .foregroundStyle(scrubbed != nil ? accentColor : theme.inkMuted)
                    if let chg = periodChange {
                        let dir = chg.delta > 0 ? 1 : (chg.delta < 0 ? -1 : 0)
                        let txt = unit == "%"
                            ? "\(Fmt.signed(chg.delta, digits: 2)) pct"
                            : "\(Fmt.signed(chg.pct, digits: 1, suffix: "%"))"
                        DeltaPill(text: "\(selectedRange.title) \(txt)", direction: dir)
                    }
                }
            }
            Spacer()
            if showIndicators {
                Button {
                    let g = UIImpactFeedbackGenerator(style: .light)
                    g.impactOccurred()
                    showFullScreen = true
                } label: {
                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(theme.inkSecondary)
                        .frame(width: 30, height: 30)
                        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(theme.cardSecondary))
                }
            }
        }
    }

    private var indicatorToolbar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 7) {
                indPill("MA20", active: showMA20, color: theme.orange) { showMA20.toggle() }
                indPill("MA60", active: showMA60, color: theme.purple) { showMA60.toggle() }
                indPill("BOLL布林", active: showBoll, color: theme.blue) { showBoll.toggle() }
                indPill("历史分位线", active: showQuantiles, color: theme.teal) { showQuantiles.toggle() }
            }
        }
    }

    private func indPill(_ label: String, active: Bool, color: Color, action: @escaping () -> Void) -> some View {
        Button {
            haptics.selectionChanged()
            action()
        } label: {
            HStack(spacing: 4) {
                Circle().fill(active ? color : theme.inkMuted.opacity(0.4)).frame(width: 6, height: 6)
                Text(label)
                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                    .foregroundStyle(active ? color : theme.inkMuted)
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 4.5)
            .background(
                Capsule()
                    .fill(active ? color.opacity(0.14) : theme.cardSecondary.opacity(0.7))
                    .overlay(Capsule().strokeBorder(active ? color.opacity(0.5) : theme.hairline, lineWidth: 0.8))
            )
        }
    }

    private var chartCanvas: some View {
        Chart {
            // 参考线 / 分位线
            ForEach(effectiveRefLines) { ref in
                RuleMark(y: .value(ref.label, ref.value))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                    .foregroundStyle(ref.color.opacity(0.65))
                    .annotation(position: .top, alignment: .trailing) {
                        Text(ref.label)
                            .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                            .foregroundStyle(ref.color)
                            .padding(.horizontal, 4)
                            .background(theme.card.opacity(0.85))
                    }
            }

            // 布林带通道
            if !bollPoints.isEmpty {
                ForEach(bollPoints) { bp in
                    AreaMark(
                        x: .value("日期", bp.date),
                        yStart: .value("下轨", bp.lower),
                        yEnd: .value("上轨", bp.upper)
                    )
                    .foregroundStyle(theme.blue.opacity(0.10))

                    LineMark(x: .value("日期", bp.date), y: .value("上轨", bp.upper), series: .value("系列", "BOLL_U"))
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
                        .foregroundStyle(theme.blue.opacity(0.55))

                    LineMark(x: .value("日期", bp.date), y: .value("下轨", bp.lower), series: .value("系列", "BOLL_L"))
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
                        .foregroundStyle(theme.blue.opacity(0.55))
                }
            }

            // 主面积 + 主折线
            ForEach(displayPoints) { pt in
                AreaMark(
                    x: .value("日期", pt.date),
                    yStart: .value("基线", yDomain.lowerBound),
                    yEnd: .value("数值", pt.value)
                )
                .interpolationMethod(isStep ? .stepEnd : .linear)
                .foregroundStyle(
                    LinearGradient(
                        colors: [accentColor.opacity(0.22), accentColor.opacity(0.0)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )

                LineMark(
                    x: .value("日期", pt.date),
                    y: .value("数值", pt.value),
                    series: .value("系列", "MAIN")
                )
                .interpolationMethod(isStep ? .stepEnd : .linear)
                .lineStyle(StrokeStyle(lineWidth: 2.0, lineCap: .round, lineJoin: .round))
                .foregroundStyle(accentColor)
            }

            // MA20 均线
            if !ma20Full.isEmpty {
                ForEach(ma20Full) { pt in
                    LineMark(x: .value("日期", pt.date), y: .value("MA20", pt.value), series: .value("系列", "MA20"))
                        .lineStyle(StrokeStyle(lineWidth: 1.35))
                        .foregroundStyle(theme.orange)
                }
            }

            // MA60 均线
            if !ma60Full.isEmpty {
                ForEach(ma60Full) { pt in
                    LineMark(x: .value("日期", pt.date), y: .value("MA60", pt.value), series: .value("系列", "MA60"))
                        .lineStyle(StrokeStyle(lineWidth: 1.35))
                        .foregroundStyle(theme.purple)
                }
            }

            // 十字准星（竖线 + 横线 + 双层圆点）
            if let sel = scrubbed {
                RuleMark(x: .value("选中", sel.date))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
                    .foregroundStyle(theme.inkMuted.opacity(0.85))

                RuleMark(y: .value("选中值", sel.value))
                    .lineStyle(StrokeStyle(lineWidth: 0.8, dash: [3, 3]))
                    .foregroundStyle(accentColor.opacity(0.45))

                PointMark(x: .value("选中", sel.date), y: .value("数值", sel.value))
                    .symbolSize(85)
                    .foregroundStyle(accentColor)

                PointMark(x: .value("选中", sel.date), y: .value("数值", sel.value))
                    .symbolSize(32)
                    .foregroundStyle(theme.card)
            }
        }
        .chartYScale(domain: yDomain)
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: 4)) { _ in
                AxisValueLabel()
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(theme.inkMuted)
            }
        }
        .chartYAxis {
            AxisMarks(position: .trailing, values: .automatic(desiredCount: 4)) { _ in
                AxisGridLine(stroke: StrokeStyle(lineWidth: 0.6))
                    .foregroundStyle(theme.hairline)
                AxisValueLabel()
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(theme.inkMuted)
            }
        }
        .chartOverlay { proxy in
            GeometryReader { geo in
                Rectangle()
                    .fill(.clear)
                    .contentShape(Rectangle())
                    .gesture(
                        DragGesture(minimumDistance: 0)
                            .onChanged { value in
                                let plot = geo[proxy.plotAreaFrame]
                                let xPos = value.location.x - plot.origin.x
                                guard xPos >= 0, xPos <= plot.width,
                                      let targetDate: Date = proxy.value(atX: xPos) else { return }
                                if let nearest = nearestPoint(to: targetDate, in: displayPoints) {
                                    if nearest.dateStr != lastHapticDate {
                                        lastHapticDate = nearest.dateStr
                                        haptics.selectionChanged()
                                    }
                                    scrubbed = nearest
                                }
                            }
                            .onEnded { _ in
                                scrubbed = nil
                                lastHapticDate = ""
                            }
                    )
            }
        }
    }

    private var periodStatsStrip: some View {
        let hi = sliced.map(\.value).max()
        let lo = sliced.map(\.value).min()
        let mdd = sliced.maxDrawdown()
        let vol = sliced.annualizedVolatility()

        return HStack(spacing: 0) {
            miniStat("区间高", Fmt.num(hi, digits: digits))
            miniStat("区间低", Fmt.num(lo, digits: digits))
            miniStat("最大回撤", mdd.map { "\(Fmt.num($0, digits: 1))%" } ?? "—")
            miniStat("年化波动", vol.map { "\(Fmt.num($0, digits: 1))%" } ?? "—")
        }
        .padding(.vertical, 8)
        .padding(.horizontal, 10)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(theme.cardSecondary.opacity(0.65))
        )
    }

    private func miniStat(_ label: String, _ val: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(.system(size: 10))
                .foregroundStyle(theme.inkMuted)
            Text(val)
                .font(.system(size: 12, weight: .bold, design: .monospaced))
                .monospacedDigit()
                .foregroundStyle(theme.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func nearestPoint(to target: Date, in list: [TimePoint]) -> TimePoint? {
        guard !list.isEmpty else { return nil }
        var lo = 0
        var hi = list.count - 1
        while lo < hi {
            let mid = (lo + hi) / 2
            if list[mid].date < target { lo = mid + 1 } else { hi = mid }
        }
        if lo > 0 && abs(list[lo - 1].date.timeIntervalSince(target)) < abs(list[lo].date.timeIntervalSince(target)) {
            return list[lo - 1]
        }
        return list[lo]
    }
}

// MARK: - 全屏专业看盘 Modal（富途全屏体验）

struct FullScreenChartSheet: View {
    @Environment(\.radarTheme) private var theme
    @Environment(\.dismiss) private var dismiss

    let title: String
    let points: [TimePoint]
    let accentColor: Color
    let unit: String
    let digits: Int
    let defaultRange: TimeRange
    let referenceLines: [ChartRefLine]
    let isStep: Bool

    var body: some View {
        NavigationStack {
            ScrollView {
                InteractiveSeriesChart(
                    points: points,
                    accentColor: accentColor,
                    unit: unit,
                    digits: digits,
                    defaultRange: defaultRange,
                    referenceLines: referenceLines,
                    isStep: isStep,
                    height: 360,
                    showIndicators: true,
                    showPeriodStats: true,
                    chartTitle: title
                )
                .radarCard()
                .padding(16)
            }
            .background(theme.bg.ignoresSafeArea())
            .navigationTitle(title + " · 全屏专业图")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("关闭") { dismiss() }
                        .fontWeight(.bold)
                }
            }
        }
    }
}

// MARK: - 2. 红绿零轴柱状图（两融日净买入 / M1-M2 剪刀差）

struct DivergingBarChart: View {
    @Environment(\.radarTheme) private var theme

    let points: [TimePoint]
    var unit: String = "亿元"
    var digits: Int = 2
    var defaultRange: TimeRange = .m3
    var height: CGFloat = 185

    @State private var selectedRange: TimeRange = .m3
    @State private var scrubbed: TimePoint? = nil
    @State private var initialized = false
    private let haptics = UISelectionFeedbackGenerator()

    private var sliced: [TimePoint] {
        points.sliced(selectedRange).renderSampled(maxPoints: 90)
    }

    private var active: TimePoint? { scrubbed ?? sliced.last }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                let v = active?.value
                let dir = (v ?? 0) > 0 ? 1 : ((v ?? 0) < 0 ? -1 : 0)
                Text(Fmt.signed(v, digits: digits))
                    .font(.system(size: 22, weight: .bold, design: .monospaced))
                    .monospacedDigit()
                    .foregroundStyle(dir > 0 ? theme.upRed : (dir < 0 ? theme.downGreen : theme.ink))
                Text(unit)
                    .font(.system(size: 12))
                    .foregroundStyle(theme.inkMuted)
                Spacer()
                Text(scrubbed != nil ? "追踪 \(scrubbed!.dateStr)" : (sliced.last?.dateStr ?? "—"))
                    .font(.system(size: 11.5, design: .monospaced))
                    .foregroundStyle(theme.inkMuted)
            }

            if sliced.count >= 2 {
                Chart {
                    RuleMark(y: .value("零轴", 0))
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
                        .foregroundStyle(theme.inkMuted.opacity(0.6))

                    ForEach(sliced) { pt in
                        BarMark(
                            x: .value("日期", pt.date),
                            y: .value("净额", pt.value)
                        )
                        .foregroundStyle(pt.value >= 0 ? theme.upRed : theme.downGreen)
                        .opacity(scrubbed == nil || scrubbed?.dateStr == pt.dateStr ? 0.92 : 0.35)
                    }

                    if let sel = scrubbed {
                        RuleMark(x: .value("选中", sel.date))
                            .lineStyle(StrokeStyle(lineWidth: 1, dash: [2, 2]))
                            .foregroundStyle(theme.inkMuted)
                    }
                }
                .chartXAxis {
                    AxisMarks(values: .automatic(desiredCount: 4)) { _ in
                        AxisValueLabel().font(.system(size: 10, design: .monospaced)).foregroundStyle(theme.inkMuted)
                    }
                }
                .chartYAxis {
                    AxisMarks(position: .trailing, values: .automatic(desiredCount: 4)) { _ in
                        AxisGridLine(stroke: StrokeStyle(lineWidth: 0.6)).foregroundStyle(theme.hairline)
                        AxisValueLabel().font(.system(size: 10, design: .monospaced)).foregroundStyle(theme.inkMuted)
                    }
                }
                .chartOverlay { proxy in
                    GeometryReader { geo in
                        Rectangle().fill(.clear).contentShape(Rectangle())
                            .gesture(
                                DragGesture(minimumDistance: 0)
                                    .onChanged { val in
                                        let plot = geo[proxy.plotAreaFrame]
                                        let x = val.location.x - plot.origin.x
                                        guard x >= 0, x <= plot.width,
                                              let d: Date = proxy.value(atX: x),
                                              let near = sliced.min(by: { abs($0.date.timeIntervalSince(d)) < abs($1.date.timeIntervalSince(d)) }) else { return }
                                        if scrubbed?.dateStr != near.dateStr {
                                            haptics.selectionChanged()
                                            scrubbed = near
                                        }
                                    }
                                    .onEnded { _ in scrubbed = nil }
                            )
                    }
                }
                .frame(height: height)
            }

            Picker("周期", selection: $selectedRange) {
                Text("1月").tag(TimeRange.m1)
                Text("3月").tag(TimeRange.m3)
                Text("1年").tag(TimeRange.y1)
                Text("3年").tag(TimeRange.y3)
            }
            .pickerStyle(.segmented)
        }
        .onAppear {
            if !initialized {
                selectedRange = defaultRange
                initialized = true
            }
        }
    }
}

// MARK: - 3. 双线同图叠加对比（M1 vs M2 同刻度）

struct DualSeriesChart: View {
    @Environment(\.radarTheme) private var theme

    let nameA: String
    let seriesA: [TimePoint]
    let colorA: Color
    let nameB: String
    let seriesB: [TimePoint]
    let colorB: Color
    var unit: String = "%"
    var digits: Int = 1
    var defaultRange: TimeRange = .y5
    var height: CGFloat = 215

    @State private var range: TimeRange = .y5
    @State private var scrubbedDate: String? = nil
    @State private var initialized = false
    private let haptics = UISelectionFeedbackGenerator()

    private var dispA: [TimePoint] { seriesA.sliced(range).renderSampled(maxPoints: 180) }
    private var dispB: [TimePoint] { seriesB.sliced(range).renderSampled(maxPoints: 180) }

    private var activeA: TimePoint? {
        if let d = scrubbedDate, let hit = dispA.first(where: { $0.dateStr == d }) { return hit }
        return dispA.last
    }

    private var activeB: TimePoint? {
        if let d = scrubbedDate, let hit = dispB.first(where: { $0.dateStr == d }) { return hit }
        return dispB.last
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 14) {
                legendItem(nameA, color: colorA, val: activeA?.value)
                legendItem(nameB, color: colorB, val: activeB?.value)
                Spacer()
                Text(scrubbedDate ?? (activeA?.dateStr ?? "—"))
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(theme.inkMuted)
            }

            if dispA.count >= 2 && dispB.count >= 2 {
                Chart {
                    RuleMark(y: .value("0", 0))
                        .lineStyle(StrokeStyle(lineWidth: 0.9, dash: [4, 4]))
                        .foregroundStyle(theme.inkMuted.opacity(0.6))

                    ForEach(dispA) { pt in
                        LineMark(x: .value("日期", pt.date), y: .value("数值", pt.value), series: .value("线", "A"))
                            .lineStyle(StrokeStyle(lineWidth: 2.0, lineCap: .round))
                            .foregroundStyle(colorA)
                    }
                    ForEach(dispB) { pt in
                        LineMark(x: .value("日期", pt.date), y: .value("数值", pt.value), series: .value("线", "B"))
                            .lineStyle(StrokeStyle(lineWidth: 2.0, lineCap: .round))
                            .foregroundStyle(colorB)
                    }
                    if let d = scrubbedDate, let ptA = dispA.first(where: { $0.dateStr == d }) {
                        RuleMark(x: .value("选中", ptA.date))
                            .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
                            .foregroundStyle(theme.inkMuted)
                    }
                }
                .chartXAxis {
                    AxisMarks(values: .automatic(desiredCount: 4)) { _ in
                        AxisValueLabel().font(.system(size: 10, design: .monospaced)).foregroundStyle(theme.inkMuted)
                    }
                }
                .chartYAxis {
                    AxisMarks(position: .trailing, values: .automatic(desiredCount: 4)) { _ in
                        AxisGridLine(stroke: StrokeStyle(lineWidth: 0.6)).foregroundStyle(theme.hairline)
                        AxisValueLabel().font(.system(size: 10, design: .monospaced)).foregroundStyle(theme.inkMuted)
                    }
                }
                .chartOverlay { proxy in
                    GeometryReader { geo in
                        Rectangle().fill(.clear).contentShape(Rectangle())
                            .gesture(
                                DragGesture(minimumDistance: 0)
                                    .onChanged { val in
                                        let plot = geo[proxy.plotAreaFrame]
                                        let x = val.location.x - plot.origin.x
                                        guard x >= 0, x <= plot.width,
                                              let target: Date = proxy.value(atX: x),
                                              let near = dispA.min(by: { abs($0.date.timeIntervalSince(target)) < abs($1.date.timeIntervalSince(target)) }) else { return }
                                        if scrubbedDate != near.dateStr {
                                            haptics.selectionChanged()
                                            scrubbedDate = near.dateStr
                                        }
                                    }
                                    .onEnded { _ in scrubbedDate = nil }
                            )
                    }
                }
                .frame(height: height)
            }

            Picker("周期", selection: $range) {
                Text("1年").tag(TimeRange.y1)
                Text("3年").tag(TimeRange.y3)
                Text("5年").tag(TimeRange.y5)
                Text("全部").tag(TimeRange.all)
            }
            .pickerStyle(.segmented)
        }
        .onAppear {
            if !initialized {
                range = defaultRange
                initialized = true
            }
        }
    }

    private func legendItem(_ title: String, color: Color, val: Double?) -> some View {
        HStack(spacing: 5) {
            Circle().fill(color).frame(width: 8, height: 8)
            Text(title)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(theme.inkSecondary)
            Text(Fmt.num(val, digits: digits) + unit)
                .font(.system(size: 13, weight: .bold, design: .monospaced))
                .monospacedDigit()
                .foregroundStyle(theme.ink)
        }
    }
}

// MARK: - 4. 彭博级跨资产归一化叠加图（Base 100 + 实时皮尔逊相关系数 r）

struct ComparisonOverlayChart: View {
    @Environment(\.radarTheme) private var theme

    let lhsTitle: String
    let lhsPoints: [TimePoint]
    let lhsColor: Color
    let rhsTitle: String
    let rhsPoints: [TimePoint]
    let rhsColor: Color
    @Binding var range: TimeRange
    var height: CGFloat = 235

    @State private var scrubbedIdx: Int? = nil
    private let haptics = UISelectionFeedbackGenerator()

    private var computed: (lhs: [TimePoint], rhs: [TimePoint], correlation: Double?) {
        let res = Array<TimePoint>.normalizedCompare(lhsPoints, rhsPoints, range: range)
        let n = min(res.lhs.count, res.rhs.count)
        guard n > 180 else { return res }
        let step = Double(n - 1) / 179.0
        var a: [TimePoint] = []
        var b: [TimePoint] = []
        for i in 0..<180 {
            let idx = min(n - 1, Int((Double(i) * step).rounded()))
            a.append(res.lhs[idx])
            b.append(res.rhs[idx])
        }
        return (a, b, res.correlation)
    }

    private func corrTag(_ r: Double) -> (text: String, color: Color) {
        if r >= 0.65 { return ("强正相关", theme.upRed) }
        if r >= 0.30 { return ("中等正相关", theme.accent) }
        if r <= -0.65 { return ("强负相关", theme.downGreen) }
        if r <= -0.30 { return ("中等负相关", theme.teal) }
        return ("弱相关/脱钩", theme.inkMuted)
    }

    var body: some View {
        let pack = computed
        let activeIdx = scrubbedIdx.map { min(max($0, 0), max(pack.lhs.count - 1, 0)) } ?? max(pack.lhs.count - 1, 0)
        let aCur = pack.lhs.indices.contains(activeIdx) ? pack.lhs[activeIdx] : nil
        let bCur = pack.rhs.indices.contains(activeIdx) ? pack.rhs[activeIdx] : nil

        VStack(alignment: .leading, spacing: 11) {
            // 相关系数徽章 + 图例读数
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Circle().fill(lhsColor).frame(width: 8, height: 8)
                        Text(lhsTitle)
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(theme.ink)
                        if let v = aCur?.value {
                            Text(Fmt.signed(v - 100.0, digits: 1, suffix: "%"))
                                .font(.system(size: 12, weight: .bold, design: .monospaced))
                                .foregroundStyle(lhsColor)
                        }
                    }
                    HStack(spacing: 6) {
                        Circle().fill(rhsColor).frame(width: 8, height: 8)
                        Text(rhsTitle)
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(theme.ink)
                        if let v = bCur?.value {
                            Text(Fmt.signed(v - 100.0, digits: 1, suffix: "%"))
                                .font(.system(size: 12, weight: .bold, design: .monospaced))
                                .foregroundStyle(rhsColor)
                        }
                    }
                }
                Spacer()
                if let r = pack.correlation {
                    let meta = corrTag(r)
                    VStack(alignment: .trailing, spacing: 2) {
                        Text("r = \(Fmt.signed(r, digits: 2))")
                            .font(.system(size: 15, weight: .bold, design: .monospaced))
                            .foregroundStyle(meta.color)
                        Text(meta.text)
                            .font(.system(size: 10.5, weight: .bold))
                            .foregroundStyle(meta.color)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(meta.color.opacity(0.14)))
                    }
                }
            }

            if pack.lhs.count >= 3 {
                Chart {
                    RuleMark(y: .value("基准100", 100.0))
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                        .foregroundStyle(theme.inkMuted.opacity(0.55))

                    ForEach(pack.lhs) { pt in
                        LineMark(x: .value("日期", pt.date), y: .value("指数", pt.value), series: .value("标的", "LHS"))
                            .lineStyle(StrokeStyle(lineWidth: 2.0, lineCap: .round))
                            .foregroundStyle(lhsColor)
                    }
                    ForEach(pack.rhs) { pt in
                        LineMark(x: .value("日期", pt.date), y: .value("指数", pt.value), series: .value("标的", "RHS"))
                            .lineStyle(StrokeStyle(lineWidth: 2.0, lineCap: .round))
                            .foregroundStyle(rhsColor)
                    }
                    if let idx = scrubbedIdx, pack.lhs.indices.contains(idx) {
                        RuleMark(x: .value("追踪", pack.lhs[idx].date))
                            .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
                            .foregroundStyle(theme.inkMuted)
                    }
                }
                .chartXAxis {
                    AxisMarks(values: .automatic(desiredCount: 4)) { _ in
                        AxisValueLabel().font(.system(size: 10, design: .monospaced)).foregroundStyle(theme.inkMuted)
                    }
                }
                .chartYAxis {
                    AxisMarks(position: .trailing, values: .automatic(desiredCount: 4)) { _ in
                        AxisGridLine(stroke: StrokeStyle(lineWidth: 0.6)).foregroundStyle(theme.hairline)
                        AxisValueLabel().font(.system(size: 10, design: .monospaced)).foregroundStyle(theme.inkMuted)
                    }
                }
                .chartOverlay { proxy in
                    GeometryReader { geo in
                        Rectangle().fill(.clear).contentShape(Rectangle())
                            .gesture(
                                DragGesture(minimumDistance: 0)
                                    .onChanged { val in
                                        let plot = geo[proxy.plotAreaFrame]
                                        let x = val.location.x - plot.origin.x
                                        guard x >= 0, x <= plot.width,
                                              let d: Date = proxy.value(atX: x) else { return }
                                        var best = 0
                                        var bestDist = Double.greatestFiniteMagnitude
                                        for (i, pt) in pack.lhs.enumerated() {
                                            let dist = abs(pt.date.timeIntervalSince(d))
                                            if dist < bestDist { bestDist = dist; best = i }
                                        }
                                        if scrubbedIdx != best {
                                            haptics.selectionChanged()
                                            scrubbedIdx = best
                                        }
                                    }
                                    .onEnded { _ in scrubbedIdx = nil }
                            )
                    }
                }
                .frame(height: height)

                HStack {
                    Text("起点归一 = 100 · \(aCur?.dateStr ?? "")")
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundStyle(theme.inkMuted)
                    Spacer()
                }
            } else {
                Text("两序列在该时间窗口重合点不足，请切换更长周期")
                    .font(.footnote)
                    .foregroundStyle(theme.inkMuted)
                    .frame(maxWidth: .infinity, minHeight: 120)
            }

            Picker("对比周期", selection: $range) {
                ForEach(TimeRange.allCases) { r in
                    Text(r.title).tag(r)
                }
            }
            .pickerStyle(.segmented)
        }
    }
}

// MARK: - 5. Apple Stocks 行内迷你趋势线

struct SparklineChart: View {
    let points: [TimePoint]
    let color: Color

    private var sample: [TimePoint] {
        Array(points.suffix(60)).renderSampled(maxPoints: 36)
    }

    private var domain: ClosedRange<Double> {
        let vals = sample.map(\.value)
        let lo = vals.min() ?? 0
        let hi = vals.max() ?? 1
        let pad = max((hi - lo) * 0.1, 0.001)
        return (lo - pad)...(hi + pad)
    }

    var body: some View {
        if sample.count >= 2 {
            Chart(sample) { pt in
                AreaMark(
                    x: .value("D", pt.date),
                    yStart: .value("L", domain.lowerBound),
                    yEnd: .value("V", pt.value)
                )
                .foregroundStyle(
                    LinearGradient(colors: [color.opacity(0.28), color.opacity(0.0)], startPoint: .top, endPoint: .bottom)
                )
                LineMark(x: .value("D", pt.date), y: .value("V", pt.value))
                    .lineStyle(StrokeStyle(lineWidth: 1.6, lineCap: .round))
                    .foregroundStyle(color)
            }
            .chartYScale(domain: domain)
            .chartXAxis(.hidden)
            .chartYAxis(.hidden)
            .allowsHitTesting(false)
        }
    }
}

// MARK: - 6. Apple Watch × 彭博环形流动性仪表盘 + 条形刻度盘

struct RadialLiquidityGauge: View {
    @Environment(\.radarTheme) private var theme
    let title: String
    let value: Double
    let tag: String

    private var clamped: Double { min(max(value, 0), 100) / 100.0 }
    private var ringColor: Color {
        value >= 60 ? theme.rawRed : (value <= 35 ? theme.rawGreen : theme.accent)
    }

    var body: some View {
        VStack(spacing: 8) {
            ZStack {
                Circle()
                    .trim(from: 0.15, to: 0.85)
                    .stroke(theme.hairline, style: StrokeStyle(lineWidth: 8, lineCap: .round))
                    .rotationEffect(.degrees(90))
                Circle()
                    .trim(from: 0.15, to: 0.15 + 0.70 * clamped)
                    .stroke(
                        AngularGradient(
                            colors: [theme.rawGreen, theme.accent, theme.rawRed],
                            center: .center,
                            startAngle: .degrees(140),
                            endAngle: .degrees(400)
                        ),
                        style: StrokeStyle(lineWidth: 8, lineCap: .round)
                    )
                    .rotationEffect(.degrees(90))
                VStack(spacing: 1) {
                    Text(Fmt.num(value, digits: 1))
                        .font(.system(size: 21, weight: .bold, design: .monospaced))
                        .monospacedDigit()
                        .foregroundStyle(theme.ink)
                    Text(tag)
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(ringColor)
                }
            }
            .frame(width: 86, height: 86)

            Text(title)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(theme.inkSecondary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .padding(.horizontal, 8)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(theme.cardSecondary.opacity(0.75))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(theme.hairline, lineWidth: 0.8))
        )
    }
}

struct LiquidityGaugeBar: View {
    @Environment(\.radarTheme) private var theme
    let title: String
    let value: Double
    let tag: String

    private var clamped: Double {
        min(max(value, 0), 100) / 100.0
    }

    private var tagColor: Color {
        value >= 60 ? theme.rawRed : (value <= 35 ? theme.rawGreen : theme.accent)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(title)
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(theme.inkMuted)
                Spacer()
                Text(tag)
                    .font(.system(size: 10.5, weight: .bold))
                    .foregroundStyle(tagColor)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(tagColor.opacity(0.15)))
            }
            Text(Fmt.num(value, digits: 1))
                .font(.system(size: 24, weight: .bold, design: .monospaced))
                .monospacedDigit()
                .foregroundStyle(theme.ink)
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(
                            LinearGradient(
                                colors: [theme.rawGreen, theme.accent, theme.rawRed],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .frame(height: 6)
                    Circle()
                        .fill(Color.white)
                        .overlay(Circle().strokeBorder(theme.ink, lineWidth: 2))
                        .frame(width: 14, height: 14)
                        .shadow(radius: 3)
                        .offset(x: max(0, min(geo.size.width - 14, geo.size.width * clamped - 7)))
                }
            }
            .frame(height: 14)
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .fill(theme.cardSecondary.opacity(0.8))
                .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous).strokeBorder(theme.hairline, lineWidth: 0.8))
        )
    }
}
