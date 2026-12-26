import SwiftUI
import Charts
import UIKit

struct ChartRefLine: Identifiable {
    let id = UUID()
    let value: Double
    let label: String
    let color: Color
}

/// 顶级金融 App 标准图表查值手势层（UIKit UILongPressGestureRecognizer）：
/// - 上下快速/慢速滑动 ScrollView 时 0 延迟让位给 UIScrollView（allowableMovement = 8pt），绝不卡顿/锁死滚动
/// - 静止长按 0.24s 后触发震动并精准锁定十字准星，平滑拖动查值，松手自动释放
struct ChartScrubOverlay: UIViewRepresentable {
    let onBegin: (CGPoint) -> Void
    let onChange: (CGPoint) -> Void
    let onEnd: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onBegin: onBegin, onChange: onChange, onEnd: onEnd)
    }

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.backgroundColor = .clear
        view.isUserInteractionEnabled = true

        let lp = UILongPressGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleLongPress(_:)))
        lp.minimumPressDuration = 0.24
        lp.allowableMovement = 8.0
        lp.cancelsTouchesInView = false
        lp.delaysTouchesBegan = false
        lp.delegate = context.coordinator
        view.addGestureRecognizer(lp)
        return view
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        context.coordinator.onBegin = onBegin
        context.coordinator.onChange = onChange
        context.coordinator.onEnd = onEnd
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var onBegin: (CGPoint) -> Void
        var onChange: (CGPoint) -> Void
        var onEnd: () -> Void
        private weak var lockedScrollView: UIScrollView?

        init(onBegin: @escaping (CGPoint) -> Void, onChange: @escaping (CGPoint) -> Void, onEnd: @escaping () -> Void) {
            self.onBegin = onBegin
            self.onChange = onChange
            self.onEnd = onEnd
        }

        deinit {
            lockedScrollView?.isScrollEnabled = true
        }

        private func findEnclosingScrollView(from view: UIView) -> UIScrollView? {
            var cur: UIView? = view.superview
            while let v = cur {
                if let sv = v as? UIScrollView, sv.contentSize.height > sv.bounds.height + 1 {
                    return sv
                }
                cur = v.superview
            }
            return nil
        }

        @objc func handleLongPress(_ gr: UILongPressGestureRecognizer) {
            guard let view = gr.view else { return }
            let loc = gr.location(in: view)
            switch gr.state {
            case .began:
                gr.cancelsTouchesInView = true
                if let sv = findEnclosingScrollView(from: view) {
                    lockedScrollView = sv
                    sv.isScrollEnabled = false
                }
                onBegin(loc)
                onChange(loc)
            case .changed:
                onChange(loc)
            case .ended, .cancelled, .failed:
                gr.cancelsTouchesInView = false
                lockedScrollView?.isScrollEnabled = true
                lockedScrollView = nil
                onEnd()
            default:
                break
            }
        }

        // 未长按激活前允许与父级 ScrollView 同步识别，垂直滑动立刻响应不卡顿；长按激活后锁定滚动专心查值
        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool {
            return gestureRecognizer.state == .possible
        }
    }
}

// MARK: - 1. 专业级交互主图（不卡滚动长按 0.14s 锁十字准星 + 悬浮毛玻璃 HUD + MA/BOLL/分位/全屏）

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
    @State private var isScrubbing: Bool = false
    @State private var lastHapticDate: String = ""
    @State private var initializedRange = false

    @State private var showMA20: Bool = false
    @State private var showMA60: Bool = false
    @State private var showBoll: Bool = false
    @State private var showQuantiles: Bool = false
    @State private var showFullScreen: Bool = false

    private var sliced: [TimePoint] { points.sliced(selectedRange) }
    private var displayPoints: [TimePoint] { sliced.renderSampled(maxPoints: 120) }
    private var activePoint: TimePoint? { scrubbed ?? sliced.last }

    private var ma20Full: [TimePoint] {
        guard showIndicators && showMA20, let start = sliced.first?.date else { return [] }
        return points.movingAverage(window: 20).filter { $0.date >= start }.renderSampled(maxPoints: 110)
    }

    private var ma60Full: [TimePoint] {
        guard showIndicators && showMA60, let start = sliced.first?.date else { return [] }
        return points.movingAverage(window: 60).filter { $0.date >= start }.renderSampled(maxPoints: 110)
    }

    private var bollPoints: [BollingerPoint] {
        guard showIndicators && showBoll, let start = sliced.first?.date else { return [] }
        let sub = points.bollingerBands(window: 20, k: 2.0).filter { $0.date >= start }
        if sub.count <= 100 { return sub }
        let step = Double(sub.count - 1) / 99.0
        return (0..<100).map { sub[min(sub.count - 1, Int((Double($0) * step).rounded()))] }
    }

    private var effectiveRefLines: [ChartRefLine] {
        var lines = referenceLines
        if showIndicators && showQuantiles && sliced.count >= 10 {
            if let q20 = sliced.quantile(0.2) { lines.append(ChartRefLine(value: q20, label: "20%分位 \(Fmt.num(q20, digits: digits))", color: theme.rawGreen)) }
            if let q50 = sliced.quantile(0.5) { lines.append(ChartRefLine(value: q50, label: "中位 \(Fmt.num(q50, digits: digits))", color: theme.accent)) }
            if let q80 = sliced.quantile(0.8) { lines.append(ChartRefLine(value: q80, label: "80%分位 \(Fmt.num(q80, digits: digits))", color: theme.rawRed)) }
        }
        return lines
    }

    private var periodChange: (delta: Double, pct: Double)? {
        guard let first = sliced.first?.value, let cur = activePoint?.value else { return nil }
        let d = cur - first
        return (d, abs(first) > 1e-9 ? (d / abs(first) * 100.0) : 0)
    }

    private func scrubbedDayDelta(_ pt: TimePoint) -> (delta: Double, pct: Double)? {
        guard let idx = displayPoints.firstIndex(where: { $0.dateStr == pt.dateStr }), idx > 0 else { return nil }
        let prev = displayPoints[idx - 1].value
        let d = pt.value - prev
        let p = abs(prev) > 1e-9 ? (d / abs(prev) * 100.0) : 0
        return (d, p)
    }

    private var yDomain: ClosedRange<Double> {
        var vals = displayPoints.map(\.value) + effectiveRefLines.map(\.value)
        if !ma20Full.isEmpty { vals.append(contentsOf: ma20Full.map(\.value)) }
        if !ma60Full.isEmpty { vals.append(contentsOf: ma60Full.map(\.value)) }
        if !bollPoints.isEmpty { vals.append(contentsOf: bollPoints.map(\.upper) + bollPoints.map(\.lower)) }
        if vals.isEmpty { vals = [0, 1] }
        let lo = vals.min() ?? 0, hi = vals.max() ?? 1
        let pad = max((hi - lo) * 0.12, abs(hi) * 0.02, 0.05)
        return (lo - pad)...(hi + pad)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            headerReadout
            if showIndicators && !isStep { indicatorToolbar }

            if displayPoints.count >= 2 {
                ZStack(alignment: .topLeading) {
                    chartCanvas
                        .frame(height: height)
                        .padding(.trailing, 4)

                    // 悬浮毛玻璃十字准星 HUD
                    if let sel = scrubbed {
                        crosshairHudPill(for: sel)
                            .padding(.top, 4)
                            .padding(.leading, 4)
                    }
                }
            } else {
                Text("暂无足够历史序列")
                    .font(.footnote)
                    .foregroundStyle(theme.inkMuted)
                    .frame(maxWidth: .infinity, minHeight: 110)
            }

            FluidSegmentedBar(
                options: TimeRange.allCases.map { ($0, $0.title) },
                selection: $selectedRange
            )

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
        .onChange(of: selectedRange) { _ in
            scrubbed = nil
            isScrubbing = false
            lastHapticDate = ""
        }
        .fullScreenCover(isPresented: $showFullScreen) {
            FullScreenChartSheet(
                title: chartTitle.isEmpty ? "全屏专业看盘" : chartTitle,
                points: points, accentColor: accentColor, unit: unit, digits: digits,
                defaultRange: selectedRange, referenceLines: referenceLines, isStep: isStep
            )
            .environment(\.radarTheme, theme)
            .preferredColorScheme(theme.colorScheme)
        }
    }

    private func crosshairHudPill(for pt: TimePoint) -> some View {
        let dayChg = scrubbedDayDelta(pt)
        return HStack(spacing: 8) {
            HStack(spacing: 4) {
                Circle().fill(accentColor).frame(width: 6, height: 6)
                Text(pt.dateStr)
                    .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(theme.inkSecondary)
            }
            Text(Fmt.num(pt.value, digits: digits) + unit)
                .font(.system(size: 12, weight: .bold, design: .monospaced))
                .monospacedDigit()
                .foregroundStyle(theme.ink)
            if let dc = dayChg {
                let dir = dc.delta > 0 ? 1 : (dc.delta < 0 ? -1 : 0)
                let col = dir > 0 ? theme.upRed : (dir < 0 ? theme.downGreen : theme.inkMuted)
                Text(unit == "%" ? Fmt.signed(dc.delta, digits: 2) : Fmt.signed(dc.pct, digits: 2, suffix: "%"))
                    .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(col)
            }
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 5.5)
        .liquidGlassBubble(highlighted: true)
        .shadow(color: Color.black.opacity(0.24), radius: 10, x: 0, y: 4)
        .allowsHitTesting(false)
    }

    private var headerReadout: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    Text(Fmt.num(activePoint?.value, digits: digits))
                        .font(.system(size: 27, weight: .bold, design: .monospaced))
                        .monospacedDigit()
                        .foregroundStyle(theme.ink)
                    if !unit.isEmpty {
                        Text(unit)
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(theme.inkMuted)
                    }
                }
                HStack(spacing: 6) {
                    Text(scrubbed.map { "● 锁定 \($0.dateStr)" } ?? "最新 \(sliced.last?.dateStr ?? "—") · 长按查值")
                        .font(.system(size: 11, weight: .semibold, design: .monospaced))
                        .foregroundStyle(scrubbed != nil ? accentColor : theme.inkMuted)
                        .lineLimit(1)
                    if let chg = periodChange {
                        let dir = chg.delta > 0 ? 1 : (chg.delta < 0 ? -1 : 0)
                        let txt = unit == "%" ? "\(Fmt.signed(chg.delta, digits: 2)) pct" : "\(Fmt.signed(chg.pct, digits: 1, suffix: "%"))"
                        DeltaPill(text: "\(selectedRange.title) \(txt)", direction: dir)
                    }
                }
            }
            Spacer()
            if showIndicators {
                Button {
                    RadarHaptics.light()
                    showFullScreen = true
                } label: {
                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(theme.inkSecondary)
                        .frame(width: 31, height: 31)
                        .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(theme.cardSecondary))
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
                indPill("分位线", active: showQuantiles, color: theme.teal) { showQuantiles.toggle() }
            }
        }
    }

    private func indPill(_ label: String, active: Bool, color: Color, action: @escaping () -> Void) -> some View {
        Button {
            RadarHaptics.selection()
            withAnimation(.spring(response: 0.28, dampingFraction: 0.78)) { action() }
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
                    .fill(active ? color.opacity(0.14) : theme.cardSecondary.opacity(0.75))
                    .overlay(Capsule().strokeBorder(active ? color.opacity(0.5) : theme.hairline, lineWidth: 0.8))
            )
        }
    }

    private var chartCanvas: some View {
        Chart {
            ForEach(effectiveRefLines) { ref in
                RuleMark(y: .value(ref.label, ref.value))
                    .lineStyle(StrokeStyle(lineWidth: 0.9, dash: [4, 4]))
                    .foregroundStyle(ref.color.opacity(0.55))
                    .annotation(position: .top, alignment: .leading, spacing: 2) {
                        Text(ref.label)
                            .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                            .foregroundStyle(ref.color)
                            .padding(.horizontal, 5).padding(.vertical, 1.5)
                            .background(Capsule().fill(theme.bg.opacity(0.88)))
                    }
            }

            if !bollPoints.isEmpty {
                ForEach(bollPoints) { bp in
                    AreaMark(x: .value("日期", bp.date), yStart: .value("下轨", bp.lower), yEnd: .value("上轨", bp.upper))
                        .foregroundStyle(theme.blue.opacity(0.10))
                    LineMark(x: .value("日期", bp.date), y: .value("上轨", bp.upper), series: .value("S", "BOLL_U"))
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3])).foregroundStyle(theme.blue.opacity(0.55))
                    LineMark(x: .value("日期", bp.date), y: .value("下轨", bp.lower), series: .value("S", "BOLL_L"))
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3])).foregroundStyle(theme.blue.opacity(0.55))
                }
            }

            ForEach(displayPoints) { pt in
                AreaMark(x: .value("日期", pt.date), yStart: .value("基线", yDomain.lowerBound), yEnd: .value("数值", pt.value))
                    .interpolationMethod(isStep ? .stepEnd : .linear)
                    .foregroundStyle(LinearGradient(colors: [accentColor.opacity(0.24), accentColor.opacity(0.0)], startPoint: .top, endPoint: .bottom))
                LineMark(x: .value("日期", pt.date), y: .value("数值", pt.value), series: .value("S", "MAIN"))
                    .interpolationMethod(isStep ? .stepEnd : .linear)
                    .lineStyle(StrokeStyle(lineWidth: 2.1, lineCap: .round, lineJoin: .round))
                    .foregroundStyle(accentColor)
            }

            if !ma20Full.isEmpty {
                ForEach(ma20Full) { pt in
                    LineMark(x: .value("日期", pt.date), y: .value("MA20", pt.value), series: .value("S", "MA20"))
                        .lineStyle(StrokeStyle(lineWidth: 1.35)).foregroundStyle(theme.orange)
                }
            }
            if !ma60Full.isEmpty {
                ForEach(ma60Full) { pt in
                    LineMark(x: .value("日期", pt.date), y: .value("MA60", pt.value), series: .value("S", "MA60"))
                        .lineStyle(StrokeStyle(lineWidth: 1.35)).foregroundStyle(theme.purple)
                }
            }

            if let sel = scrubbed {
                RuleMark(x: .value("选中", sel.date)).lineStyle(StrokeStyle(lineWidth: 1.1, dash: [3, 3])).foregroundStyle(accentColor.opacity(0.9))
                RuleMark(y: .value("选中值", sel.value)).lineStyle(StrokeStyle(lineWidth: 0.8, dash: [3, 3])).foregroundStyle(accentColor.opacity(0.45))
                PointMark(x: .value("选中", sel.date), y: .value("数值", sel.value)).symbolSize(210).foregroundStyle(accentColor.opacity(0.22))
                PointMark(x: .value("选中", sel.date), y: .value("数值", sel.value)).symbolSize(96).foregroundStyle(accentColor)
                PointMark(x: .value("选中", sel.date), y: .value("数值", sel.value)).symbolSize(36).foregroundStyle(theme.card)
            }
        }
        .chartYScale(domain: yDomain)
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: 4)) { value in
                AxisValueLabel {
                    if let dt = value.as(Date.self) {
                        Text(Self.formatAxisDate(dt, range: selectedRange))
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundStyle(theme.inkMuted)
                    }
                }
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
                ChartScrubOverlay(
                    onBegin: { _ in
                        isScrubbing = true
                        RadarHaptics.medium()
                    },
                    onChange: { loc in
                        let plot = geo[proxy.plotAreaFrame]
                        let clampedX = min(max(loc.x - plot.origin.x, 0), plot.width)
                        if let targetDate: Date = proxy.value(atX: clampedX),
                           let nearest = nearestPoint(to: targetDate, in: displayPoints) {
                            if nearest.dateStr != lastHapticDate {
                                lastHapticDate = nearest.dateStr
                                RadarHaptics.selection()
                            }
                            scrubbed = nearest
                        }
                    },
                    onEnd: {
                        isScrubbing = false
                        scrubbed = nil
                        lastHapticDate = ""
                    }
                )
            }
        }
    }

    private var periodStatsStrip: some View {
        let hi = sliced.map(\.value).max(), lo = sliced.map(\.value).min()
        let mdd = sliced.maxDrawdown(), vol = sliced.annualizedVolatility()
        return HStack(spacing: 0) {
            miniStat("区间高", Fmt.num(hi, digits: digits))
            miniStat("区间低", Fmt.num(lo, digits: digits))
            miniStat("最大回撤", mdd.map { "\(Fmt.num($0, digits: 1))%" } ?? "—")
            miniStat("年化波动", vol.map { "\(Fmt.num($0, digits: 1))%" } ?? "—")
        }
        .padding(.vertical, 8).padding(.horizontal, 10)
        .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(theme.cardSecondary.opacity(0.75)))
    }

    private func miniStat(_ label: String, _ val: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.system(size: 10)).foregroundStyle(theme.inkMuted)
            Text(val).font(.system(size: 12, weight: .bold, design: .monospaced)).monospacedDigit().foregroundStyle(theme.ink).lineLimit(1).minimumScaleFactor(0.75)
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private static let fmtShort: DateFormatter = {
        let f = DateFormatter(); f.dateFormat = "MM/dd"; return f
    }()
    private static let fmtMonth: DateFormatter = {
        let f = DateFormatter(); f.dateFormat = "yy/MM"; return f
    }()
    fileprivate static func formatAxisDate(_ date: Date, range: TimeRange) -> String {
        switch range {
        case .m1, .m3: return fmtShort.string(from: date)
        default:       return fmtMonth.string(from: date)
        }
    }

    private func nearestPoint(to target: Date, in list: [TimePoint]) -> TimePoint? {
        guard !list.isEmpty else { return nil }
        var lo = 0, hi = list.count - 1
        while lo < hi {
            let mid = (lo + hi) / 2
            if list[mid].date < target { lo = mid + 1 } else { hi = mid }
        }
        if lo > 0 && abs(list[lo - 1].date.timeIntervalSince(target)) < abs(list[lo].date.timeIntervalSince(target)) { return list[lo - 1] }
        return list[lo]
    }
}

struct FullScreenChartSheet: View {
    @Environment(\.radarTheme) private var theme
    @Environment(\.dismiss) private var dismiss
    let title: String; let points: [TimePoint]; let accentColor: Color
    let unit: String; let digits: Int; let defaultRange: TimeRange
    let referenceLines: [ChartRefLine]; let isStep: Bool

    var body: some View {
        NavigationStack {
            ScrollView {
                InteractiveSeriesChart(
                    points: points, accentColor: accentColor, unit: unit, digits: digits,
                    defaultRange: defaultRange, referenceLines: referenceLines, isStep: isStep,
                    height: 360, showIndicators: true, showPeriodStats: true, chartTitle: title
                )
                .radarCard()
                .padding(16)
            }
            .background(AmbientCanvasBackground())
            .navigationTitle(title + " · 全屏看盘")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("关闭") { dismiss() }.fontWeight(.bold)
                }
            }
        }
    }
}

// MARK: - 2. 红绿零轴柱状图（不卡滚动长按查值）

struct DivergingBarChart: View {
    @Environment(\.radarTheme) private var theme
    let points: [TimePoint]
    var unit: String = "亿元"
    var digits: Int = 2
    var defaultRange: TimeRange = .m3
    var height: CGFloat = 185

    @State private var selectedRange: TimeRange = .m3
    @State private var scrubbed: TimePoint? = nil
    @State private var isScrubbing: Bool = false
    @State private var initialized = false

    private var sliced: [TimePoint] { points.sliced(selectedRange).renderSampled(maxPoints: 90) }
    private var active: TimePoint? { scrubbed ?? sliced.last }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                let v = active?.value
                let dir = (v ?? 0) > 0 ? 1 : ((v ?? 0) < 0 ? -1 : 0)
                Text(Fmt.signed(v, digits: digits))
                    .font(.system(size: 22, weight: .bold, design: .monospaced)).monospacedDigit()
                    .foregroundStyle(dir > 0 ? theme.upRed : (dir < 0 ? theme.downGreen : theme.ink))
                Text(unit).font(.system(size: 12)).foregroundStyle(theme.inkMuted)
                Spacer()
                Text(scrubbed.map { "● \($0.dateStr)" } ?? ((sliced.last?.dateStr ?? "—") + " · 长按"))
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(scrubbed != nil ? theme.accent : theme.inkMuted)
            }

            if sliced.count >= 2 {
                Chart {
                    RuleMark(y: .value("零轴", 0)).lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3])).foregroundStyle(theme.inkMuted.opacity(0.6))
                    ForEach(sliced) { pt in
                        BarMark(x: .value("日期", pt.date), y: .value("净额", pt.value))
                            .foregroundStyle(pt.value >= 0 ? theme.upRed : theme.downGreen)
                            .opacity(scrubbed == nil || scrubbed?.dateStr == pt.dateStr ? 0.92 : 0.32)
                    }
                    if let sel = scrubbed {
                        RuleMark(x: .value("选中", sel.date)).lineStyle(StrokeStyle(lineWidth: 1, dash: [2, 2])).foregroundStyle(theme.accent)
                    }
                }
                .chartXAxis {
                    AxisMarks(values: .automatic(desiredCount: 4)) { value in
                        AxisValueLabel {
                            if let dt = value.as(Date.self) {
                                Text(InteractiveSeriesChart.formatAxisDate(dt, range: selectedRange))
                                    .font(.system(size: 10, design: .monospaced))
                                    .foregroundStyle(theme.inkMuted)
                            }
                        }
                    }
                }
                .chartYAxis { AxisMarks(position: .trailing, values: .automatic(desiredCount: 4)) { _ in AxisGridLine(stroke: StrokeStyle(lineWidth: 0.6)).foregroundStyle(theme.hairline); AxisValueLabel().font(.system(size: 10, design: .monospaced)).foregroundStyle(theme.inkMuted) } }
                .chartOverlay { proxy in
                    GeometryReader { geo in
                        ChartScrubOverlay(
                            onBegin: { _ in
                                isScrubbing = true
                                RadarHaptics.medium()
                            },
                            onChange: { loc in
                                let plot = geo[proxy.plotAreaFrame]
                                let x = min(max(loc.x - plot.origin.x, 0), plot.width)
                                if let d: Date = proxy.value(atX: x),
                                   let near = sliced.min(by: { abs($0.date.timeIntervalSince(d)) < abs($1.date.timeIntervalSince(d)) }) {
                                    if scrubbed?.dateStr != near.dateStr { RadarHaptics.selection(); scrubbed = near }
                                }
                            },
                            onEnd: { isScrubbing = false; scrubbed = nil }
                        )
                    }
                }
                .frame(height: height)
                .chartReveal(trigger: selectedRange)
            }

            FluidSegmentedBar(
                options: [(.m1, "1月"), (.m3, "3月"), (.y1, "1年"), (.y3, "3年")],
                selection: $selectedRange
            )
        }
        .onAppear { if !initialized { selectedRange = defaultRange; initialized = true } }
        .onChange(of: selectedRange) { _ in scrubbed = nil; isScrubbing = false }
    }
}

// MARK: - 3. 双线同图叠加（不卡滚动长按查值）

struct DualSeriesChart: View {
    @Environment(\.radarTheme) private var theme
    let nameA: String; let seriesA: [TimePoint]; let colorA: Color
    let nameB: String; let seriesB: [TimePoint]; let colorB: Color
    var unit: String = "%"; var digits: Int = 1; var defaultRange: TimeRange = .y5; var height: CGFloat = 215

    @State private var range: TimeRange = .y5
    @State private var scrubbedDate: String? = nil
    @State private var isScrubbing: Bool = false
    @State private var initialized = false

    private var dispA: [TimePoint] { seriesA.sliced(range).renderSampled(maxPoints: 110) }
    private var dispB: [TimePoint] { seriesB.sliced(range).renderSampled(maxPoints: 110) }
    private var activeA: TimePoint? { scrubbedDate.flatMap { d in dispA.first { $0.dateStr == d } } ?? dispA.last }
    private var activeB: TimePoint? { scrubbedDate.flatMap { d in dispB.first { $0.dateStr == d } } ?? dispB.last }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                legendItem(nameA, color: colorA, val: activeA?.value)
                legendItem(nameB, color: colorB, val: activeB?.value)
                Spacer()
                Text(scrubbedDate.map { "● \($0)" } ?? (activeA?.dateStr ?? "—"))
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundStyle(scrubbedDate != nil ? theme.accent : theme.inkMuted)
            }

            if dispA.count >= 2 && dispB.count >= 2 {
                Chart {
                    RuleMark(y: .value("0", 0)).lineStyle(StrokeStyle(lineWidth: 0.8, dash: [4, 4])).foregroundStyle(theme.inkMuted.opacity(0.5))
                    ForEach(dispA) { pt in LineMark(x: .value("D", pt.date), y: .value("V", pt.value), series: .value("L", "A")).lineStyle(StrokeStyle(lineWidth: 2.0, lineCap: .round)).foregroundStyle(colorA) }
                    ForEach(dispB) { pt in LineMark(x: .value("D", pt.date), y: .value("V", pt.value), series: .value("L", "B")).lineStyle(StrokeStyle(lineWidth: 2.0, lineCap: .round)).foregroundStyle(colorB) }
                    if let d = scrubbedDate, let ptA = dispA.first(where: { $0.dateStr == d }) {
                        RuleMark(x: .value("选中", ptA.date)).lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3])).foregroundStyle(theme.accent)
                    }
                }
                .chartXAxis {
                    AxisMarks(values: .automatic(desiredCount: 4)) { value in
                        AxisValueLabel {
                            if let dt = value.as(Date.self) {
                                Text(InteractiveSeriesChart.formatAxisDate(dt, range: range))
                                    .font(.system(size: 10, design: .monospaced))
                                    .foregroundStyle(theme.inkMuted)
                            }
                        }
                    }
                }
                .chartYAxis { AxisMarks(position: .trailing, values: .automatic(desiredCount: 4)) { _ in AxisGridLine(stroke: StrokeStyle(lineWidth: 0.6)).foregroundStyle(theme.hairline); AxisValueLabel().font(.system(size: 10, design: .monospaced)).foregroundStyle(theme.inkMuted) } }
                .chartOverlay { proxy in
                    GeometryReader { geo in
                        ChartScrubOverlay(
                            onBegin: { _ in
                                isScrubbing = true
                                RadarHaptics.medium()
                            },
                            onChange: { loc in
                                let plot = geo[proxy.plotAreaFrame]
                                let x = min(max(loc.x - plot.origin.x, 0), plot.width)
                                if let target: Date = proxy.value(atX: x),
                                   let near = dispA.min(by: { abs($0.date.timeIntervalSince(target)) < abs($1.date.timeIntervalSince(target)) }) {
                                    if scrubbedDate != near.dateStr { RadarHaptics.selection(); scrubbedDate = near.dateStr }
                                }
                            },
                            onEnd: { isScrubbing = false; scrubbedDate = nil }
                        )
                    }
                }
                .frame(height: height)
            }

            FluidSegmentedBar(options: [(.y1, "1年"), (.y3, "3年"), (.y5, "5年"), (.all, "全部")], selection: $range)
        }
        .onAppear { if !initialized { range = defaultRange; initialized = true } }
        .onChange(of: range) { _ in scrubbedDate = nil; isScrubbing = false }
    }

    private func legendItem(_ title: String, color: Color, val: Double?) -> some View {
        HStack(spacing: 4) {
            Circle().fill(color).frame(width: 7.5, height: 7.5)
            Text(title).font(.system(size: 11.5, weight: .semibold)).foregroundStyle(theme.inkSecondary).lineLimit(1)
            Text(Fmt.num(val, digits: digits) + unit)
                .font(.system(size: 12, weight: .bold, design: .monospaced))
                .monospacedDigit()
                .foregroundStyle(theme.ink)
        }
    }
}

// MARK: - 4. 彭博跨资产归一化叠加图（Base 100 + 实时皮尔逊 r + 不卡滚动长按查值）

struct ComparisonOverlayChart: View {
    @Environment(\.radarTheme) private var theme
    let lhsTitle: String; let lhsPoints: [TimePoint]; let lhsColor: Color
    let rhsTitle: String; let rhsPoints: [TimePoint]; let rhsColor: Color
    @Binding var range: TimeRange
    var height: CGFloat = 235

    @State private var scrubbedIdx: Int? = nil
    @State private var isScrubbing: Bool = false

    private var computed: (lhs: [TimePoint], rhs: [TimePoint], correlation: Double?) {
        let res = Array<TimePoint>.normalizedCompare(lhsPoints, rhsPoints, range: range)
        let n = min(res.lhs.count, res.rhs.count)
        guard n > 180 else { return res }
        let step = Double(n - 1) / 179.0
        var a: [TimePoint] = [], b: [TimePoint] = []
        for i in 0..<180 {
            let idx = min(n - 1, Int((Double(i) * step).rounded()))
            a.append(res.lhs[idx]); b.append(res.rhs[idx])
        }
        return (a, b, res.correlation)
    }

    private func corrTag(_ r: Double) -> (text: String, color: Color) {
        if r >= 0.65 { return ("强正相关", theme.rawRed) }
        if r >= 0.30 { return ("中等正相关", theme.accent) }
        if r <= -0.65 { return ("强负相关", theme.blue) }
        if r <= -0.30 { return ("中等负相关", theme.teal) }
        return ("弱相关/脱钩", theme.inkMuted)
    }

    var body: some View {
        let pack = computed
        let activeIdx = scrubbedIdx.map { min(max($0, 0), max(pack.lhs.count - 1, 0)) } ?? max(pack.lhs.count - 1, 0)
        let aCur = pack.lhs.indices.contains(activeIdx) ? pack.lhs[activeIdx] : nil
        let bCur = pack.rhs.indices.contains(activeIdx) ? pack.rhs[activeIdx] : nil

        VStack(alignment: .leading, spacing: 11) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Circle().fill(lhsColor).frame(width: 8, height: 8)
                        Text(lhsTitle).font(.system(size: 12, weight: .bold)).foregroundStyle(theme.ink)
                        if let v = aCur?.value { Text(Fmt.signed(v - 100.0, digits: 1, suffix: "%")).font(.system(size: 12, weight: .bold, design: .monospaced)).foregroundStyle(lhsColor) }
                    }
                    HStack(spacing: 6) {
                        Circle().fill(rhsColor).frame(width: 8, height: 8)
                        Text(rhsTitle).font(.system(size: 12, weight: .bold)).foregroundStyle(theme.ink)
                        if let v = bCur?.value { Text(Fmt.signed(v - 100.0, digits: 1, suffix: "%")).font(.system(size: 12, weight: .bold, design: .monospaced)).foregroundStyle(rhsColor) }
                    }
                    if let d = aCur?.dateStr, scrubbedIdx != nil {
                        Text("● 追踪日期 \(d)").font(.system(size: 10.5, weight: .semibold, design: .monospaced)).foregroundStyle(theme.accent)
                    }
                }
                Spacer()
                if let r = pack.correlation {
                    let meta = corrTag(r)
                    VStack(alignment: .trailing, spacing: 2) {
                        Text("r = \(Fmt.signed(r, digits: 2))").font(.system(size: 15, weight: .bold, design: .monospaced)).foregroundStyle(meta.color)
                        Text(meta.text).font(.system(size: 10.5, weight: .bold)).foregroundStyle(meta.color)
                            .padding(.horizontal, 7).padding(.vertical, 2).background(Capsule().fill(meta.color.opacity(0.14)))
                    }
                }
            }

            if pack.lhs.count >= 3 {
                Chart {
                    RuleMark(y: .value("100", 100.0)).lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4])).foregroundStyle(theme.inkMuted.opacity(0.55))
                    ForEach(pack.lhs) { pt in LineMark(x: .value("D", pt.date), y: .value("V", pt.value), series: .value("S", "A")).lineStyle(StrokeStyle(lineWidth: 2.1, lineCap: .round)).foregroundStyle(lhsColor) }
                    ForEach(pack.rhs) { pt in LineMark(x: .value("D", pt.date), y: .value("V", pt.value), series: .value("S", "B")).lineStyle(StrokeStyle(lineWidth: 2.1, lineCap: .round)).foregroundStyle(rhsColor) }
                    if let idx = scrubbedIdx, pack.lhs.indices.contains(idx) {
                        RuleMark(x: .value("T", pack.lhs[idx].date)).lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3])).foregroundStyle(theme.accent)
                    }
                }
                .chartXAxis {
                    AxisMarks(values: .automatic(desiredCount: 4)) { value in
                        AxisValueLabel {
                            if let dt = value.as(Date.self) {
                                Text(InteractiveSeriesChart.formatAxisDate(dt, range: range))
                                    .font(.system(size: 10, design: .monospaced))
                                    .foregroundStyle(theme.inkMuted)
                            }
                        }
                    }
                }
                .chartYAxis { AxisMarks(position: .trailing, values: .automatic(desiredCount: 4)) { _ in AxisGridLine(stroke: StrokeStyle(lineWidth: 0.6)).foregroundStyle(theme.hairline); AxisValueLabel().font(.system(size: 10, design: .monospaced)).foregroundStyle(theme.inkMuted) } }
                .chartOverlay { proxy in
                    GeometryReader { geo in
                        ChartScrubOverlay(
                            onBegin: { _ in
                                isScrubbing = true
                                RadarHaptics.medium()
                            },
                            onChange: { loc in
                                let plot = geo[proxy.plotAreaFrame]
                                let x = min(max(loc.x - plot.origin.x, 0), plot.width)
                                if let d: Date = proxy.value(atX: x) {
                                    var best = 0, bestDist = Double.greatestFiniteMagnitude
                                    for (i, pt) in pack.lhs.enumerated() {
                                        let dist = abs(pt.date.timeIntervalSince(d))
                                        if dist < bestDist { bestDist = dist; best = i }
                                    }
                                    if scrubbedIdx != best { RadarHaptics.selection(); scrubbedIdx = best }
                                }
                            },
                            onEnd: { isScrubbing = false; scrubbedIdx = nil }
                        )
                    }
                }
                .frame(height: height)
                .chartReveal(trigger: range)
            } else {
                Text("两序列在该时间窗口重合点不足，请切换更长周期").font(.footnote).foregroundStyle(theme.inkMuted).frame(maxWidth: .infinity, minHeight: 110)
            }

            FluidSegmentedBar(options: TimeRange.allCases.map { ($0, $0.title) }, selection: $range)
        }
    }
}

// MARK: - 5. 行内 Sparkline + 弹簧动画环形表盘 + 刻度条

struct SparklineChart: View {
    let points: [TimePoint]
    let color: Color

    private var sample: [TimePoint] { Array(points.suffix(60)).renderSampled(maxPoints: 36) }
    private var domain: ClosedRange<Double> {
        let vals = sample.map(\.value)
        let lo = vals.min() ?? 0, hi = vals.max() ?? 1
        let pad = max((hi - lo) * 0.1, 0.001)
        return (lo - pad)...(hi + pad)
    }

    var body: some View {
        if sample.count >= 2 {
            Chart(sample) { pt in
                AreaMark(x: .value("D", pt.date), yStart: .value("L", domain.lowerBound), yEnd: .value("V", pt.value))
                    .foregroundStyle(LinearGradient(colors: [color.opacity(0.28), color.opacity(0.0)], startPoint: .top, endPoint: .bottom))
                LineMark(x: .value("D", pt.date), y: .value("V", pt.value))
                    .lineStyle(StrokeStyle(lineWidth: 1.65, lineCap: .round)).foregroundStyle(color)
            }
            .chartYScale(domain: domain).chartXAxis(.hidden).chartYAxis(.hidden).allowsHitTesting(false)
        }
    }
}

struct RadialLiquidityGauge: View {
    @Environment(\.radarTheme) private var theme
    let title: String
    let value: Double
    let tag: String
    var customColor: Color? = nil

    @State private var animatedRatio: Double = 0

    private var clamped: Double { min(max(value, 0), 100) / 100.0 }
    private var ringColor: Color {
        if let c = customColor { return c }
        return value >= 55 ? theme.rawGreen : (value <= 35 ? theme.rawRed : theme.accent)
    }

    var body: some View {
        VStack(spacing: 7) {
            ZStack {
                Circle()
                    .trim(from: 0.14, to: 0.86)
                    .stroke(theme.hairline, style: StrokeStyle(lineWidth: 7.5, lineCap: .round))
                    .rotationEffect(.degrees(90))
                Circle()
                    .trim(from: 0.14, to: 0.14 + 0.72 * animatedRatio)
                    .stroke(ringColor, style: StrokeStyle(lineWidth: 7.5, lineCap: .round))
                    .shadow(color: ringColor.opacity(0.45), radius: 5)
                    .rotationEffect(.degrees(90))
                VStack(spacing: 1) {
                    Text(Fmt.num(value, digits: 1))
                        .font(.system(size: 19, weight: .bold, design: .monospaced))
                        .monospacedDigit()
                        .contentTransition(.numericText())
                        .foregroundStyle(theme.ink)
                        .animation(RadarMotion.fluid, value: value)
                    Text(tag)
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundStyle(ringColor)
                        .lineLimit(1)
                }
            }
            .frame(width: 78, height: 78)

            Text(title)
                .font(.system(size: 11.5, weight: .bold))
                .foregroundStyle(theme.inkSecondary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .padding(.horizontal, 6)
        .liquidGlassBubble(cornerRadius: 17)
        .onAppear {
            withAnimation(.spring(response: 0.85, dampingFraction: 0.82)) {
                animatedRatio = clamped
            }
        }
        .onChange(of: value) { _ in
            withAnimation(.spring(response: 0.65, dampingFraction: 0.82)) {
                animatedRatio = clamped
            }
        }
    }
}

struct LiquidityGaugeBar: View {
    @Environment(\.radarTheme) private var theme
    let title: String
    let value: Double
    let tag: String

    @State private var animatedRatio: Double = 0

    private var clamped: Double { min(max(value, 0), 100) / 100.0 }
    private var tagColor: Color { value >= 60 ? theme.rawRed : (value <= 30 ? theme.rawGreen : theme.accent) }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(title).font(.system(size: 11.5, weight: .semibold)).foregroundStyle(theme.inkMuted)
                Spacer()
                Text(tag).font(.system(size: 10.5, weight: .bold)).foregroundStyle(tagColor)
                    .padding(.horizontal, 7).padding(.vertical, 2).background(Capsule().fill(tagColor.opacity(0.15)))
            }
            Text("\(Fmt.num(value, digits: 1))%")
                .font(.system(size: 22, weight: .bold, design: .monospaced)).monospacedDigit()
                .contentTransition(.numericText())
                .foregroundStyle(theme.ink)
                .animation(RadarMotion.fluid, value: value)
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(LinearGradient(colors: [theme.rawGreen, theme.accent, theme.rawRed], startPoint: .leading, endPoint: .trailing)).frame(height: 6)
                    Circle().fill(Color.white).overlay(Circle().strokeBorder(theme.ink, lineWidth: 2))
                        .frame(width: 14, height: 14).shadow(color: tagColor.opacity(0.45), radius: 4)
                        .offset(x: max(0, min(geo.size.width - 14, geo.size.width * animatedRatio - 7)))
                }
            }
            .frame(height: 14)
        }
        .padding(12)
        .liquidGlassBubble(cornerRadius: 16)
        .onAppear {
            withAnimation(.spring(response: 0.72, dampingFraction: 0.78)) { animatedRatio = clamped }
        }
        .onChange(of: value) { _ in
            withAnimation(.spring(response: 0.55, dampingFraction: 0.80)) { animatedRatio = clamped }
        }
    }
}
