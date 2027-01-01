import SwiftUI
import Charts
import UIKit

struct ChartRefLine: Identifiable, Equatable {
    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.value == rhs.value && lhs.label == rhs.label && lhs.color == rhs.color
    }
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

    static func dismantleUIView(_ uiView: UIView, coordinator: Coordinator) {
        coordinator.unlockScrolling()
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

        func unlockScrolling() {
            lockedScrollView?.isScrollEnabled = true
            lockedScrollView = nil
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
                if let sv = findEnclosingScrollView(from: view), sv.isScrollEnabled {
                    lockedScrollView = sv
                    sv.isScrollEnabled = false
                }
                onBegin(loc)
                onChange(loc)
            case .changed:
                onChange(loc)
            case .ended, .cancelled, .failed:
                gr.cancelsTouchesInView = false
                unlockScrolling()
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

final class SeriesScrubStore: ObservableObject {
    @Published private var selection: (point: TimePoint, index: Int?)?
    var point: TimePoint? { selection?.point }
    var index: Int? { selection?.index }
    var lastHapticDate = ""

    func select(_ point: TimePoint, at index: Int?) { selection = (point, index) }
    func clear() {
        lastHapticDate = ""
        if selection != nil { selection = nil }
    }
}

final class SeriesScrubBox: ObservableObject {
    let store = SeriesScrubStore()
}

final class DateScrubStore: ObservableObject {
    @Published var dateStr: String? = nil
    func clear() {
        if dateStr != nil { dateStr = nil }
    }
}

final class DateScrubBox: ObservableObject {
    let store = DateScrubStore()
}

final class IndexScrubStore: ObservableObject {
    @Published var index: Int? = nil
    func clear() {
        if index != nil { index = nil }
    }
}

final class IndexScrubBox: ObservableObject {
    let store = IndexScrubStore()
}

// MARK: - 1. 专业级交互主图（不卡滚动长按锁十字准星 + 静态图与准星彻底隔离 120fps）

struct ChartPairInput: Equatable {
    let a, b: [TimePoint]
    let range: TimeRange
}

// StateObject defers initial sampling until a chart actually enters the tree.
final class ChartSamples: ObservableObject {
    @Published var points: [TimePoint]
    init(_ series: [TimePoint], _ range: TimeRange, _ limit: Int) {
        points = series.chartSamples(in: range, maxPoints: limit)
    }
}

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

    @State private var selectedRange: TimeRange
    @StateObject private var scrubBox = SeriesScrubBox()
    private struct RenderInput: Equatable {
        let points: [TimePoint]
        let range: TimeRange
        let lines: [ChartRefLine]
        let digits: Int
        let indicators, stats, ma20, ma60, boll, quantiles: Bool
        let green, accent, red: Color
    }

    private var renderInput: RenderInput {
        RenderInput(points: points, range: selectedRange, lines: referenceLines, digits: digits,
                    indicators: showIndicators, stats: showPeriodStats, ma20: showMA20, ma60: showMA60,
                    boll: showBoll, quantiles: showQuantiles, green: theme.rawGreen, accent: theme.accent, red: theme.rawRed)
    }
    @State private var rendered: RenderInput?

    @State private var showMA20: Bool = false
    @State private var showMA60: Bool = false
    @State private var showBoll: Bool = false
    @State private var showQuantiles: Bool = false
    @State private var showFullScreen: Bool = false

    private struct SeriesRenderCache {
        var sliced: [TimePoint] = []
        var displayPoints: [TimePoint] = []
        var ma20: [TimePoint] = []
        var ma60: [TimePoint] = []
        var boll: [BollingerPoint] = []
        var refLines: [ChartRefLine] = []
        var yDomain: ClosedRange<Double> = 0...1
        var periodHigh: Double? = nil
        var periodLow: Double? = nil
        var periodMdd: Double? = nil
        var periodVol: Double? = nil
    }

    @State private var cache = SeriesRenderCache()

    init(
        points: [TimePoint],
        accentColor: Color,
        unit: String = "",
        digits: Int = 2,
        defaultRange: TimeRange = .y1,
        referenceLines: [ChartRefLine] = [],
        isStep: Bool = false,
        height: CGFloat = 230,
        showIndicators: Bool = false,
        showPeriodStats: Bool = false,
        chartTitle: String = ""
    ) {
        self.points = points
        self.accentColor = accentColor
        self.unit = unit
        self.digits = digits
        self.defaultRange = defaultRange
        self.referenceLines = referenceLines
        self.isStep = isStep
        self.height = height
        self.showIndicators = showIndicators
        self.showPeriodStats = showPeriodStats
        self.chartTitle = chartTitle
        _selectedRange = State(initialValue: defaultRange)
    }

    private nonisolated static func prepare(_ input: RenderInput) -> SeriesRenderCache {
        let points = input.points, range = input.range, referenceLines = input.lines
        let showIndicators = input.indicators, showPeriodStats = input.stats, digits = input.digits
        let showMA20 = input.ma20, showMA60 = input.ma60, showBoll = input.boll, showQuantiles = input.quantiles
        let sl = points.sliced(range)
        guard !Task.isCancelled else { return SeriesRenderCache() }
        let disp = sl.renderSampled(maxPoints: 110)
        var m20: [TimePoint] = []
        var m60: [TimePoint] = []
        var bl: [BollingerPoint] = []
        if showIndicators, let start = sl.first?.date {
            if showMA20 {
                m20 = points.movingAverage(window: 20).filter { $0.date >= start }.renderSampled(maxPoints: 100)
            }
            if showMA60 {
                m60 = points.movingAverage(window: 60).filter { $0.date >= start }.renderSampled(maxPoints: 100)
            }
            if showBoll {
                let sub = points.bollingerBands(window: 20, k: 2.0).filter { $0.date >= start }
                if sub.count <= 90 {
                    bl = sub
                } else {
                    let step = Double(sub.count - 1) / 89.0
                    bl = (0..<90).map { sub[min(sub.count - 1, Int((Double($0) * step).rounded()))] }
                }
            }
        }
        guard !Task.isCancelled else { return SeriesRenderCache() }
        var lines = referenceLines
        if showIndicators && showQuantiles && sl.count >= 10 {
            let sorted = sl.map(\.value).sorted()
            func at(_ q: Double) -> Double {
                let pos = Double(sorted.count - 1) * q
                let low = Int(pos), high = Int(ceil(pos))
                return sorted[low] + (sorted[high] - sorted[low]) * (pos - Double(low))
            }
            for (q, label, color) in [(0.2, "20%分位", input.green), (0.5, "中位", input.accent), (0.8, "80%分位", input.red)] {
                let v = at(q)
                lines.append(ChartRefLine(value: v, label: "\(label) \(Fmt.num(v, digits: digits))", color: color))
            }
        }
        var lo = Double.greatestFiniteMagnitude
        var hi = -Double.greatestFiniteMagnitude
        for pt in disp {
            if pt.value < lo { lo = pt.value }
            if pt.value > hi { hi = pt.value }
        }
        for r in lines {
            if r.value < lo { lo = r.value }
            if r.value > hi { hi = r.value }
        }
        for pt in m20 {
            if pt.value < lo { lo = pt.value }
            if pt.value > hi { hi = pt.value }
        }
        for pt in m60 {
            if pt.value < lo { lo = pt.value }
            if pt.value > hi { hi = pt.value }
        }
        for bp in bl {
            if bp.lower < lo { lo = bp.lower }
            if bp.upper > hi { hi = bp.upper }
        }
        if !lo.isFinite || !hi.isFinite || lo > hi { lo = 0; hi = 1 }
        let pad = max((hi - lo) * 0.12, abs(hi) * 0.02, 0.05)

        var pHi: Double? = nil
        var pLo: Double? = nil
        var pMdd: Double? = nil
        var pVol: Double? = nil
        if showPeriodStats && sl.count >= 4 {
            pHi = sl.map(\.value).max()
            pLo = sl.map(\.value).min()
            pMdd = sl.maxDrawdown()
            pVol = sl.annualizedVolatility()
        }

        return SeriesRenderCache(
            sliced: sl,
            displayPoints: disp,
            ma20: m20,
            ma60: m60,
            boll: bl,
            refLines: lines,
            yDomain: (lo - pad)...(hi + pad),
            periodHigh: pHi,
            periodLow: pLo,
            periodMdd: pMdd,
            periodVol: pVol
        )
    }

    private var sliced: [TimePoint] { cache.sliced }
    private var displayPoints: [TimePoint] { cache.displayPoints }
    private var ma20Full: [TimePoint] { cache.ma20 }
    private var ma60Full: [TimePoint] { cache.ma60 }
    private var bollPoints: [BollingerPoint] { cache.boll }
    private var effectiveRefLines: [ChartRefLine] { cache.refLines.isEmpty ? referenceLines : cache.refLines }
    private var yDomain: ClosedRange<Double> { cache.displayPoints.isEmpty ? 0...1 : cache.yDomain }

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            InteractiveSeriesHeaderReadout(
                scrub: scrubBox.store,
                sliced: sliced,
                accentColor: accentColor,
                unit: unit,
                digits: digits,
                selectedRange: rendered?.range ?? selectedRange,
                showFullScreenButton: showIndicators,
                onTapFullScreen: {
                    RadarHaptics.light()
                    showFullScreen = true
                }
            )
            if showIndicators && !isStep { indicatorToolbar }

            if displayPoints.count >= 2 {
                ZStack(alignment: .topLeading) {
                    chartCanvas
                        .frame(height: height)
                        .padding(.trailing, 4)

                    // 隔离订阅 scrub 的悬浮十字准星 HUD（无离屏阴影模糊，120Hz 零重绘底层图表）
                    InteractiveSeriesHudOverlay(
                        scrub: scrubBox.store,
                        displayPoints: displayPoints,
                        accentColor: accentColor,
                        unit: unit,
                        digits: digits
                    )
                    .padding(.top, 4)
                    .padding(.leading, 4)
                }
            } else if rendered == nil && points.count >= 2 {
                ProgressView().frame(maxWidth: .infinity).frame(height: height)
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
        .task(id: renderInput) {
            let input = renderInput
            guard input != rendered, !Task.isCancelled else { return }
            scrubBox.store.clear()
            let worker = Task.detached(priority: .userInitiated) { Self.prepare(input) }
            let result = await withTaskCancellationHandler(operation: { await worker.value },
                                                           onCancel: { worker.cancel() })
            guard !Task.isCancelled else { return }
            scrubBox.store.clear()
            cache = result
            rendered = input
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
                    .fill(active ? color.opacity(0.14) : theme.cardSecondary.opacity(0.75))
                    .overlay(Capsule().strokeBorder(active ? color.opacity(0.5) : theme.hairline, lineWidth: 0.8))
            )
        }
        .buttonStyle(.plain)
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
                ZStack {
                    InteractiveSeriesCrosshairCanvas(
                        scrub: scrubBox.store,
                        proxy: proxy,
                        plotRect: geo[proxy.plotAreaFrame],
                        accentColor: accentColor,
                        cardBg: theme.card
                    )

                    ChartScrubOverlay(
                        onBegin: { _ in
                            RadarHaptics.drag()
                        },
                        onChange: { loc in
                            let plot = geo[proxy.plotAreaFrame]
                            let clampedX = min(max(loc.x - plot.origin.x, 0), plot.width)
                            if let targetDate: Date = proxy.value(atX: clampedX),
                               let hit = nearestPointWithIndex(to: targetDate, in: displayPoints) {
                                if hit.point.dateStr != scrubBox.store.lastHapticDate {
                                    scrubBox.store.lastHapticDate = hit.point.dateStr
                                    RadarHaptics.drag()
                                }
                                if scrubBox.store.index != hit.index {
                                    scrubBox.store.select(hit.point, at: hit.index)
                                }
                            }
                        },
                        onEnd: {
                            scrubBox.store.clear()
                        }
                    )
                }
            }
        }
    }

    private var periodStatsStrip: some View {
        let hi = cache.periodHigh ?? sliced.map(\.value).max()
        let lo = cache.periodLow ?? sliced.map(\.value).min()
        let mdd = cache.periodMdd
        let vol = cache.periodVol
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

    fileprivate static func formatAxisDate(_ date: Date, range: TimeRange) -> String {
        switch range {
        case .m1, .m3: return FastDateFmt.mmdd(date)
        default:       return FastDateFmt.yymm(date)
        }
    }

    private func nearestPointWithIndex(to target: Date, in list: [TimePoint]) -> (index: Int, point: TimePoint)? {
        guard let i = list.closestChartIndex(to: target) else { return nil }
        return (i, list[i])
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

// MARK: - 1b. InteractiveSeriesChart 隔离的 120Hz 读数与十字准星子视图

private struct InteractiveSeriesHeaderReadout: View {
    @Environment(\.radarTheme) private var theme
    @ObservedObject var scrub: SeriesScrubStore
    let sliced: [TimePoint]
    let accentColor: Color
    let unit: String
    let digits: Int
    let selectedRange: TimeRange
    let showFullScreenButton: Bool
    let onTapFullScreen: () -> Void

    private var activePoint: TimePoint? { scrub.point ?? sliced.last }
    private var periodChange: (delta: Double, pct: Double)? {
        guard let first = sliced.first?.value, let cur = activePoint?.value else { return nil }
        let d = cur - first
        return (d, abs(first) > 1e-9 ? (d / abs(first) * 100.0) : 0)
    }

    var body: some View {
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
                    Text(scrub.point.map { "● 锁定 \($0.dateStr)" } ?? "最新 \(sliced.last?.dateStr ?? "—") · 长按查值")
                        .font(.system(size: 11, weight: .semibold, design: .monospaced))
                        .foregroundStyle(scrub.point != nil ? accentColor : theme.inkMuted)
                        .lineLimit(1)
                    if let chg = periodChange {
                        let dir = chg.delta > 0 ? 1 : (chg.delta < 0 ? -1 : 0)
                        let txt = unit == "%" ? "\(Fmt.signed(chg.delta, digits: 2)) pct" : "\(Fmt.signed(chg.pct, digits: 1, suffix: "%"))"
                        DeltaPill(text: "\(selectedRange.title) \(txt)", direction: dir)
                    }
                }
            }
            Spacer()
            if showFullScreenButton {
                Button(action: onTapFullScreen) {
                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(theme.inkSecondary)
                        .frame(width: 31, height: 31)
                        .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(theme.cardSecondary))
                }
                .buttonStyle(.plain)
            }
        }
    }
}

private struct InteractiveSeriesHudOverlay: View {
    @Environment(\.radarTheme) private var theme
    @ObservedObject var scrub: SeriesScrubStore
    let displayPoints: [TimePoint]
    let accentColor: Color
    let unit: String
    let digits: Int

    var body: some View {
        if let pt = scrub.point {
            let dayChg: (delta: Double, pct: Double)? = {
                guard let idx = scrub.index, idx > 0, idx < displayPoints.count else { return nil }
                let prev = displayPoints[idx - 1].value
                let d = pt.value - prev
                let p = abs(prev) > 1e-9 ? (d / abs(prev) * 100.0) : 0
                return (d, p)
            }()
            HStack(spacing: 8) {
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
            .background(
                Capsule()
                    .fill(theme.surfaceElevated)
                    .overlay(Capsule().strokeBorder(accentColor.opacity(0.45), lineWidth: 0.9))
            )
            .allowsHitTesting(false)
        }
    }
}

private struct InteractiveSeriesCrosshairCanvas: View {
    @ObservedObject var scrub: SeriesScrubStore
    let proxy: ChartProxy
    let plotRect: CGRect
    let accentColor: Color
    let cardBg: Color

    var body: some View {
        if let sel = scrub.point,
           let px = proxy.position(forX: sel.date),
           let py = proxy.position(forY: sel.value) {
            let sx = plotRect.origin.x + px
            let sy = plotRect.origin.y + py
            Canvas { ctx, _ in
                var vLine = Path()
                vLine.move(to: CGPoint(x: sx, y: plotRect.minY))
                vLine.addLine(to: CGPoint(x: sx, y: plotRect.maxY))
                ctx.stroke(vLine, with: .color(accentColor.opacity(0.85)), style: StrokeStyle(lineWidth: 1.1, dash: [3, 3]))

                var hLine = Path()
                hLine.move(to: CGPoint(x: plotRect.minX, y: sy))
                hLine.addLine(to: CGPoint(x: plotRect.maxX, y: sy))
                ctx.stroke(hLine, with: .color(accentColor.opacity(0.45)), style: StrokeStyle(lineWidth: 0.8, dash: [3, 3]))

                ctx.fill(Path(ellipseIn: CGRect(x: sx - 8, y: sy - 8, width: 16, height: 16)), with: .color(accentColor.opacity(0.22)))
                ctx.fill(Path(ellipseIn: CGRect(x: sx - 4.5, y: sy - 4.5, width: 9, height: 9)), with: .color(accentColor))
                ctx.fill(Path(ellipseIn: CGRect(x: sx - 2.2, y: sy - 2.2, width: 4.4, height: 4.4)), with: .color(cardBg))
            }
            .allowsHitTesting(false)
        }
    }
}

