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

private final class SeriesScrubStore: ObservableObject {
    @Published var point: TimePoint? = nil
    @Published var index: Int? = nil
    var lastHapticDate: String = ""

    func clear() {
        lastHapticDate = ""
        if point != nil || index != nil {
            point = nil
            index = nil
        }
    }
}

private struct SeriesScrubBox {
    let store = SeriesScrubStore()
}

private final class DateScrubStore: ObservableObject {
    @Published var dateStr: String? = nil
    func clear() {
        if dateStr != nil { dateStr = nil }
    }
}

private struct DateScrubBox {
    let store = DateScrubStore()
}

private final class IndexScrubStore: ObservableObject {
    @Published var index: Int? = nil
    func clear() {
        if index != nil { index = nil }
    }
}

private struct IndexScrubBox {
    let store = IndexScrubStore()
}

// MARK: - 1. 专业级交互主图（不卡滚动长按锁十字准星 + 静态图与准星彻底隔离 120fps）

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
    @State private var scrubBox = SeriesScrubBox()
    @State private var initializedRange: Bool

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

    @State private var cache: SeriesRenderCache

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
        _initializedRange = State(initialValue: true)
        _cache = State(initialValue: Self.buildBaseCache(
            points: points,
            range: defaultRange,
            referenceLines: referenceLines,
            showPeriodStats: showPeriodStats
        ))
    }

    private static func buildBaseCache(
        points: [TimePoint],
        range: TimeRange,
        referenceLines: [ChartRefLine],
        showPeriodStats: Bool
    ) -> SeriesRenderCache {
        let sl = points.sliced(range)
        let disp = sl.renderSampled(maxPoints: 110)
        var lo = Double.greatestFiniteMagnitude
        var hi = -Double.greatestFiniteMagnitude
        for pt in disp {
            if pt.value < lo { lo = pt.value }
            if pt.value > hi { hi = pt.value }
        }
        for r in referenceLines {
            if r.value < lo { lo = r.value }
            if r.value > hi { hi = r.value }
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
            ma20: [],
            ma60: [],
            boll: [],
            refLines: referenceLines,
            yDomain: (lo - pad)...(hi + pad),
            periodHigh: pHi,
            periodLow: pLo,
            periodMdd: pMdd,
            periodVol: pVol
        )
    }

    private var cacheSignature: String {
        "\(points.count)|\(points.last?.dateStr ?? "")|\(Int(((points.last?.value ?? 0) * 1000).rounded()))|\(selectedRange.rawValue)|\(showMA20)|\(showMA60)|\(showBoll)|\(showQuantiles)|\(referenceLines.count)"
    }

    private func rebuildCache(for range: TimeRange) {
        let sl = points.sliced(range)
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
        var lines = referenceLines
        if showIndicators && showQuantiles && sl.count >= 10 {
            if let q20 = sl.quantile(0.2) { lines.append(ChartRefLine(value: q20, label: "20%分位 \(Fmt.num(q20, digits: digits))", color: theme.rawGreen)) }
            if let q50 = sl.quantile(0.5) { lines.append(ChartRefLine(value: q50, label: "中位 \(Fmt.num(q50, digits: digits))", color: theme.accent)) }
            if let q80 = sl.quantile(0.8) { lines.append(ChartRefLine(value: q80, label: "80%分位 \(Fmt.num(q80, digits: digits))", color: theme.rawRed)) }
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

        cache = SeriesRenderCache(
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

    private var sliced: [TimePoint] { cache.sliced.isEmpty ? points.sliced(selectedRange) : cache.sliced }
    private var displayPoints: [TimePoint] { cache.displayPoints.isEmpty ? sliced.renderSampled(maxPoints: 110) : cache.displayPoints }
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
                selectedRange: selectedRange,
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
                rebuildCache(for: defaultRange)
            } else if cache.displayPoints.isEmpty {
                rebuildCache(for: selectedRange)
            }
        }
        .onChange(of: cacheSignature) { _ in
            rebuildCache(for: selectedRange)
        }
        .onChange(of: selectedRange) { newRange in
            scrubBox.store.clear()
            rebuildCache(for: newRange)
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
                            RadarHaptics.medium()
                        },
                        onChange: { loc in
                            let plot = geo[proxy.plotAreaFrame]
                            let clampedX = min(max(loc.x - plot.origin.x, 0), plot.width)
                            if let targetDate: Date = proxy.value(atX: clampedX),
                               let hit = nearestPointWithIndex(to: targetDate, in: displayPoints) {
                                if hit.point.dateStr != scrubBox.store.lastHapticDate {
                                    scrubBox.store.lastHapticDate = hit.point.dateStr
                                    RadarHaptics.selection()
                                }
                                if scrubBox.store.index != hit.index {
                                    scrubBox.store.point = hit.point
                                    scrubBox.store.index = hit.index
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
        guard !list.isEmpty else { return nil }
        var lo = 0, hi = list.count - 1
        while lo < hi {
            let mid = (lo + hi) / 2
            if list[mid].date < target { lo = mid + 1 } else { hi = mid }
        }
        if lo > 0 && abs(list[lo - 1].date.timeIntervalSince(target)) < abs(list[lo].date.timeIntervalSince(target)) {
            return (lo - 1, list[lo - 1])
        }
        return (lo, list[lo])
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

// MARK: - 2. 红绿零轴柱状图（120Hz 静态柱图与十字准星彻底隔离）

struct DivergingBarChart: View {
    @Environment(\.radarTheme) private var theme
    let points: [TimePoint]
    var unit: String = "亿元"
    var digits: Int = 2
    var defaultRange: TimeRange = .m3
    var height: CGFloat = 185

    @State private var selectedRange: TimeRange
    @State private var scrubBox = SeriesScrubBox()
    @State private var cachedSliced: [TimePoint]

    init(
        points: [TimePoint],
        unit: String = "亿元",
        digits: Int = 2,
        defaultRange: TimeRange = .m3,
        height: CGFloat = 185
    ) {
        self.points = points
        self.unit = unit
        self.digits = digits
        self.defaultRange = defaultRange
        self.height = height
        _selectedRange = State(initialValue: defaultRange)
        _cachedSliced = State(initialValue: points.sliced(defaultRange).renderSampled(maxPoints: 90))
    }

    private var dataSignature: String {
        "\(points.count)|\(points.last?.dateStr ?? "")|\(Int(((points.last?.value ?? 0) * 1000).rounded()))|\(selectedRange.rawValue)"
    }

    private var sliced: [TimePoint] { cachedSliced }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            DivergingBarHeaderReadout(scrub: scrubBox.store, fallback: sliced.last, unit: unit, digits: digits)

            if sliced.count >= 2 {
                Chart {
                    RuleMark(y: .value("零轴", 0)).lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3])).foregroundStyle(theme.inkMuted.opacity(0.6))
                    ForEach(sliced) { pt in
                        BarMark(x: .value("日期", pt.date), y: .value("净额", pt.value))
                            .foregroundStyle((pt.value >= 0 ? theme.upRed : theme.downGreen).opacity(0.90))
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
                        ZStack {
                            VerticalRuleCrosshairCanvas(
                                scrub: scrubBox.store,
                                proxy: proxy,
                                plotRect: geo[proxy.plotAreaFrame],
                                color: theme.accent
                            )
                            ChartScrubOverlay(
                                onBegin: { _ in RadarHaptics.medium() },
                                onChange: { loc in
                                    let plot = geo[proxy.plotAreaFrame]
                                    let x = min(max(loc.x - plot.origin.x, 0), plot.width)
                                    if let d: Date = proxy.value(atX: x),
                                       let near = sliced.min(by: { abs($0.date.timeIntervalSince(d)) < abs($1.date.timeIntervalSince(d)) }) {
                                        if scrubBox.store.point?.dateStr != near.dateStr {
                                            RadarHaptics.selection()
                                            scrubBox.store.point = near
                                        }
                                    }
                                },
                                onEnd: { scrubBox.store.clear() }
                            )
                        }
                    }
                }
                .frame(height: height)
            }

            FluidSegmentedBar(
                options: [(.m1, "1月"), (.m3, "3月"), (.y1, "1年"), (.y3, "3年")],
                selection: $selectedRange
            )
        }
        .onChange(of: dataSignature) { _ in
            cachedSliced = points.sliced(selectedRange).renderSampled(maxPoints: 90)
        }
        .onChange(of: selectedRange) { newRange in
            scrubBox.store.clear()
            cachedSliced = points.sliced(newRange).renderSampled(maxPoints: 90)
        }
    }
}

private struct DivergingBarHeaderReadout: View {
    @Environment(\.radarTheme) private var theme
    @ObservedObject var scrub: SeriesScrubStore
    let fallback: TimePoint?
    let unit: String
    let digits: Int

    var body: some View {
        let active = scrub.point ?? fallback
        let v = active?.value
        let dir = (v ?? 0) > 0 ? 1 : ((v ?? 0) < 0 ? -1 : 0)
        HStack(alignment: .firstTextBaseline) {
            Text(Fmt.signed(v, digits: digits))
                .font(.system(size: 22, weight: .bold, design: .monospaced)).monospacedDigit()
                .foregroundStyle(dir > 0 ? theme.upRed : (dir < 0 ? theme.downGreen : theme.ink))
            Text(unit).font(.system(size: 12)).foregroundStyle(theme.inkMuted)
            Spacer()
            Text(scrub.point.map { "● \($0.dateStr)" } ?? ((fallback?.dateStr ?? "—") + " · 长按"))
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(scrub.point != nil ? theme.accent : theme.inkMuted)
        }
    }
}

private struct VerticalRuleCrosshairCanvas: View {
    @ObservedObject var scrub: SeriesScrubStore
    let proxy: ChartProxy
    let plotRect: CGRect
    let color: Color

    var body: some View {
        if let sel = scrub.point, let px = proxy.position(forX: sel.date) {
            let sx = plotRect.origin.x + px
            Canvas { ctx, _ in
                var line = Path()
                line.move(to: CGPoint(x: sx, y: plotRect.minY))
                line.addLine(to: CGPoint(x: sx, y: plotRect.maxY))
                ctx.stroke(line, with: .color(color), style: StrokeStyle(lineWidth: 1.0, dash: [3, 3]))
            }
            .allowsHitTesting(false)
        }
    }
}

// MARK: - 3. 双线同图叠加（120Hz 静态曲线与十字准星彻底隔离）

struct DualSeriesChart: View {
    @Environment(\.radarTheme) private var theme
    let nameA: String; let seriesA: [TimePoint]; let colorA: Color
    let nameB: String; let seriesB: [TimePoint]; let colorB: Color
    var unit: String = "%"; var digits: Int = 1; var defaultRange: TimeRange = .y5; var height: CGFloat = 215

    @State private var range: TimeRange
    @State private var scrubBox = DateScrubBox()
    @State private var cachedA: [TimePoint]
    @State private var cachedB: [TimePoint]

    init(
        nameA: String, seriesA: [TimePoint], colorA: Color,
        nameB: String, seriesB: [TimePoint], colorB: Color,
        unit: String = "%", digits: Int = 1, defaultRange: TimeRange = .y5, height: CGFloat = 215
    ) {
        self.nameA = nameA
        self.seriesA = seriesA
        self.colorA = colorA
        self.nameB = nameB
        self.seriesB = seriesB
        self.colorB = colorB
        self.unit = unit
        self.digits = digits
        self.defaultRange = defaultRange
        self.height = height
        _range = State(initialValue: defaultRange)
        _cachedA = State(initialValue: seriesA.sliced(defaultRange).renderSampled(maxPoints: 110))
        _cachedB = State(initialValue: seriesB.sliced(defaultRange).renderSampled(maxPoints: 110))
    }

    private var dataSignature: String {
        "\(seriesA.count)|\(seriesA.last?.dateStr ?? "")|\(seriesB.count)|\(seriesB.last?.dateStr ?? "")|\(range.rawValue)"
    }

    private var dispA: [TimePoint] { cachedA }
    private var dispB: [TimePoint] { cachedB }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            DualSeriesLegendHeader(
                scrub: scrubBox.store,
                nameA: nameA, dispA: dispA, colorA: colorA,
                nameB: nameB, dispB: dispB, colorB: colorB,
                unit: unit, digits: digits
            )

            if dispA.count >= 2 && dispB.count >= 2 {
                Chart {
                    RuleMark(y: .value("0", 0)).lineStyle(StrokeStyle(lineWidth: 0.8, dash: [4, 4])).foregroundStyle(theme.inkMuted.opacity(0.5))
                    ForEach(dispA) { pt in LineMark(x: .value("D", pt.date), y: .value("V", pt.value), series: .value("L", "A")).lineStyle(StrokeStyle(lineWidth: 2.0, lineCap: .round)).foregroundStyle(colorA) }
                    ForEach(dispB) { pt in LineMark(x: .value("D", pt.date), y: .value("V", pt.value), series: .value("L", "B")).lineStyle(StrokeStyle(lineWidth: 2.0, lineCap: .round)).foregroundStyle(colorB) }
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
                        ZStack {
                            DualDateCrosshairCanvas(
                                scrub: scrubBox.store,
                                dispA: dispA,
                                proxy: proxy,
                                plotRect: geo[proxy.plotAreaFrame],
                                color: theme.accent
                            )
                            ChartScrubOverlay(
                                onBegin: { _ in RadarHaptics.medium() },
                                onChange: { loc in
                                    let plot = geo[proxy.plotAreaFrame]
                                    let x = min(max(loc.x - plot.origin.x, 0), plot.width)
                                    if let target: Date = proxy.value(atX: x),
                                       let near = dispA.min(by: { abs($0.date.timeIntervalSince(target)) < abs($1.date.timeIntervalSince(target)) }) {
                                        if scrubBox.store.dateStr != near.dateStr {
                                            RadarHaptics.selection()
                                            scrubBox.store.dateStr = near.dateStr
                                        }
                                    }
                                },
                                onEnd: { scrubBox.store.clear() }
                            )
                        }
                    }
                }
                .frame(height: height)
            }

            FluidSegmentedBar(options: [(.y1, "1年"), (.y3, "3年"), (.y5, "5年"), (.all, "全部")], selection: $range)
        }
        .onChange(of: dataSignature) { _ in
            cachedA = seriesA.sliced(range).renderSampled(maxPoints: 110)
            cachedB = seriesB.sliced(range).renderSampled(maxPoints: 110)
        }
        .onChange(of: range) { newRange in
            scrubBox.store.clear()
            cachedA = seriesA.sliced(newRange).renderSampled(maxPoints: 110)
            cachedB = seriesB.sliced(newRange).renderSampled(maxPoints: 110)
        }
    }
}

private struct DualSeriesLegendHeader: View {
    @Environment(\.radarTheme) private var theme
    @ObservedObject var scrub: DateScrubStore
    let nameA: String; let dispA: [TimePoint]; let colorA: Color
    let nameB: String; let dispB: [TimePoint]; let colorB: Color
    let unit: String; let digits: Int

    var body: some View {
        let activeA = scrub.dateStr.flatMap { d in dispA.first { $0.dateStr == d } } ?? dispA.last
        let activeB = scrub.dateStr.flatMap { d in dispB.first { $0.dateStr == d } } ?? dispB.last
        HStack(spacing: 10) {
            legendItem(nameA, color: colorA, val: activeA?.value)
            legendItem(nameB, color: colorB, val: activeB?.value)
            Spacer()
            Text(scrub.dateStr.map { "● \($0)" } ?? (activeA?.dateStr ?? "—"))
                .font(.system(size: 10.5, design: .monospaced))
                .foregroundStyle(scrub.dateStr != nil ? theme.accent : theme.inkMuted)
        }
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

private struct DualDateCrosshairCanvas: View {
    @ObservedObject var scrub: DateScrubStore
    let dispA: [TimePoint]
    let proxy: ChartProxy
    let plotRect: CGRect
    let color: Color

    var body: some View {
        if let d = scrub.dateStr,
           let pt = dispA.first(where: { $0.dateStr == d }),
           let px = proxy.position(forX: pt.date) {
            let sx = plotRect.origin.x + px
            Canvas { ctx, _ in
                var line = Path()
                line.move(to: CGPoint(x: sx, y: plotRect.minY))
                line.addLine(to: CGPoint(x: sx, y: plotRect.maxY))
                ctx.stroke(line, with: .color(color), style: StrokeStyle(lineWidth: 1.0, dash: [3, 3]))
            }
            .allowsHitTesting(false)
        }
    }
}

// MARK: - 4. 彭博跨资产归一化叠加图（120Hz 静态曲线与十字准星彻底隔离）

struct ComparisonOverlayChart: View {
    @Environment(\.radarTheme) private var theme
    let lhsTitle: String; let lhsPoints: [TimePoint]; let lhsColor: Color
    let rhsTitle: String; let rhsPoints: [TimePoint]; let rhsColor: Color
    @Binding var range: TimeRange
    var height: CGFloat = 235

    @State private var scrubBox = IndexScrubBox()
    @State private var cachedPack: (lhs: [TimePoint], rhs: [TimePoint], correlation: Double?) = ([], [], nil)
    @State private var cachedKey: String = ""

    private var compareKey: String {
        "\(lhsTitle)|\(lhsPoints.count)|\(lhsPoints.last?.dateStr ?? "")|\(rhsTitle)|\(rhsPoints.count)|\(rhsPoints.last?.dateStr ?? "")|\(range.rawValue)"
    }

    private static func computePack(lhsPoints: [TimePoint], rhsPoints: [TimePoint], range: TimeRange) -> (lhs: [TimePoint], rhs: [TimePoint], correlation: Double?) {
        let res = Array<TimePoint>.normalizedCompare(lhsPoints, rhsPoints, range: range)
        let n = min(res.lhs.count, res.rhs.count)
        guard n > 140 else { return res }
        let step = Double(n - 1) / 139.0
        var a: [TimePoint] = [], b: [TimePoint] = []
        a.reserveCapacity(140); b.reserveCapacity(140)
        for i in 0..<140 {
            let idx = min(n - 1, Int((Double(i) * step).rounded()))
            a.append(res.lhs[idx]); b.append(res.rhs[idx])
        }
        return (a, b, res.correlation)
    }

    var body: some View {
        let pack = (cachedKey == compareKey) ? cachedPack : Self.computePack(lhsPoints: lhsPoints, rhsPoints: rhsPoints, range: range)

        VStack(alignment: .leading, spacing: 11) {
            ComparisonOverlayHeader(
                scrub: scrubBox.store,
                lhsTitle: lhsTitle, lhs: pack.lhs, lhsColor: lhsColor,
                rhsTitle: rhsTitle, rhs: pack.rhs, rhsColor: rhsColor,
                correlation: pack.correlation
            )

            if pack.lhs.count >= 3 {
                Chart {
                    RuleMark(y: .value("100", 100.0)).lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4])).foregroundStyle(theme.inkMuted.opacity(0.55))
                    ForEach(pack.lhs) { pt in LineMark(x: .value("D", pt.date), y: .value("V", pt.value), series: .value("S", "A")).lineStyle(StrokeStyle(lineWidth: 2.1, lineCap: .round)).foregroundStyle(lhsColor) }
                    ForEach(pack.rhs) { pt in LineMark(x: .value("D", pt.date), y: .value("V", pt.value), series: .value("S", "B")).lineStyle(StrokeStyle(lineWidth: 2.1, lineCap: .round)).foregroundStyle(rhsColor) }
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
                        ZStack {
                            ComparisonCrosshairCanvas(
                                scrub: scrubBox.store,
                                lhs: pack.lhs,
                                proxy: proxy,
                                plotRect: geo[proxy.plotAreaFrame],
                                color: theme.accent
                            )
                            ChartScrubOverlay(
                                onBegin: { _ in RadarHaptics.medium() },
                                onChange: { loc in
                                    let plot = geo[proxy.plotAreaFrame]
                                    let x = min(max(loc.x - plot.origin.x, 0), plot.width)
                                    if let d: Date = proxy.value(atX: x) {
                                        var best = 0, bestDist = Double.greatestFiniteMagnitude
                                        for (i, pt) in pack.lhs.enumerated() {
                                            let dist = abs(pt.date.timeIntervalSince(d))
                                            if dist < bestDist { bestDist = dist; best = i }
                                        }
                                        if scrubBox.store.index != best {
                                            RadarHaptics.selection()
                                            scrubBox.store.index = best
                                        }
                                    }
                                },
                                onEnd: { scrubBox.store.clear() }
                            )
                        }
                    }
                }
                .frame(height: height)
            } else {
                Text("两序列在该时间窗口重合点不足，请切换更长周期").font(.footnote).foregroundStyle(theme.inkMuted).frame(maxWidth: .infinity, minHeight: 110)
            }

            FluidSegmentedBar(options: TimeRange.allCases.map { ($0, $0.title) }, selection: $range)
        }
        .onAppear {
            if cachedKey != compareKey {
                cachedPack = Self.computePack(lhsPoints: lhsPoints, rhsPoints: rhsPoints, range: range)
                cachedKey = compareKey
            }
        }
        .onChange(of: compareKey) { newKey in
            scrubBox.store.clear()
            cachedPack = Self.computePack(lhsPoints: lhsPoints, rhsPoints: rhsPoints, range: range)
            cachedKey = newKey
        }
    }
}

private struct ComparisonOverlayHeader: View {
    @Environment(\.radarTheme) private var theme
    @ObservedObject var scrub: IndexScrubStore
    let lhsTitle: String; let lhs: [TimePoint]; let lhsColor: Color
    let rhsTitle: String; let rhs: [TimePoint]; let rhsColor: Color
    let correlation: Double?

    private func corrTag(_ r: Double) -> (text: String, color: Color) {
        if r >= 0.65 { return ("强正相关", theme.rawRed) }
        if r >= 0.30 { return ("中等正相关", theme.accent) }
        if r <= -0.65 { return ("强负相关", theme.blue) }
        if r <= -0.30 { return ("中等负相关", theme.teal) }
        return ("弱相关/脱钩", theme.inkMuted)
    }

    var body: some View {
        let activeIdx = scrub.index.map { min(max($0, 0), max(lhs.count - 1, 0)) } ?? max(lhs.count - 1, 0)
        let aCur = lhs.indices.contains(activeIdx) ? lhs[activeIdx] : nil
        let bCur = rhs.indices.contains(activeIdx) ? rhs[activeIdx] : nil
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
                if let d = aCur?.dateStr, scrub.index != nil {
                    Text("● 追踪日期 \(d)").font(.system(size: 10.5, weight: .semibold, design: .monospaced)).foregroundStyle(theme.accent)
                }
            }
            Spacer()
            if let r = correlation {
                let meta = corrTag(r)
                VStack(alignment: .trailing, spacing: 2) {
                    Text("r = \(Fmt.signed(r, digits: 2))").font(.system(size: 15, weight: .bold, design: .monospaced)).foregroundStyle(meta.color)
                    Text(meta.text).font(.system(size: 10.5, weight: .bold)).foregroundStyle(meta.color)
                        .padding(.horizontal, 7).padding(.vertical, 2).background(Capsule().fill(meta.color.opacity(0.14)))
                }
            }
        }
    }
}

private struct ComparisonCrosshairCanvas: View {
    @ObservedObject var scrub: IndexScrubStore
    let lhs: [TimePoint]
    let proxy: ChartProxy
    let plotRect: CGRect
    let color: Color

    var body: some View {
        if let idx = scrub.index, lhs.indices.contains(idx),
           let px = proxy.position(forX: lhs[idx].date) {
            let sx = plotRect.origin.x + px
            Canvas { ctx, _ in
                var line = Path()
                line.move(to: CGPoint(x: sx, y: plotRect.minY))
                line.addLine(to: CGPoint(x: sx, y: plotRect.maxY))
                ctx.stroke(line, with: .color(color), style: StrokeStyle(lineWidth: 1.0, dash: [3, 3]))
            }
            .allowsHitTesting(false)
        }
    }
}

// MARK: - 5. 120Hz 超轻量 GPU Canvas 行内 Sparkline（Equatable 防无意义重绘）

struct SparklineChart: View, Equatable {
    let points: [TimePoint]
    let color: Color

    static func == (lhs: SparklineChart, rhs: SparklineChart) -> Bool {
        lhs.points.count == rhs.points.count
            && lhs.points.last?.dateStr == rhs.points.last?.dateStr
            && lhs.points.last?.value == rhs.points.last?.value
            && lhs.points.first?.dateStr == rhs.points.first?.dateStr
            && lhs.color == rhs.color
    }

    var body: some View {
        Canvas { ctx, size in
            let total = points.count
            guard total >= 2, size.width > 2, size.height > 2 else { return }
            let startIdx = max(0, total - 60)
            let spanCount = total - startIdx
            let maxSamples = 32
            let step = spanCount > maxSamples ? Double(spanCount - 1) / Double(maxSamples - 1) : 1.0
            let sampleCount = min(spanCount, maxSamples)

            var vals: [Double] = []
            vals.reserveCapacity(sampleCount)
            var lo = Double.greatestFiniteMagnitude
            var hi = -Double.greatestFiniteMagnitude
            for i in 0..<sampleCount {
                let idx = startIdx + min(spanCount - 1, Int((Double(i) * step).rounded()))
                let v = points[idx].value
                vals.append(v)
                if v < lo { lo = v }
                if v > hi { hi = v }
            }
            guard vals.count >= 2 else { return }
            let range = max(hi - lo, 1e-6)
            let padY: CGFloat = 2.0
            let drawH = max(1, size.height - padY * 2)
            let dx = size.width / CGFloat(vals.count - 1)

            var line = Path()
            for (i, v) in vals.enumerated() {
                let x = CGFloat(i) * dx
                let y = padY + drawH * CGFloat(1.0 - (v - lo) / range)
                if i == 0 {
                    line.move(to: CGPoint(x: x, y: y))
                } else {
                    line.addLine(to: CGPoint(x: x, y: y))
                }
            }

            var area = line
            area.addLine(to: CGPoint(x: size.width, y: size.height))
            area.addLine(to: CGPoint(x: 0, y: size.height))
            area.closeSubpath()

            ctx.fill(
                area,
                with: .linearGradient(
                    Gradient(colors: [color.opacity(0.26), color.opacity(0.0)]),
                    startPoint: CGPoint(x: 0, y: 0),
                    endPoint: CGPoint(x: 0, y: size.height)
                )
            )
            ctx.stroke(line, with: .color(color), style: StrokeStyle(lineWidth: 1.6, lineCap: .round, lineJoin: .round))
        }
        .allowsHitTesting(false)
    }
}

struct RadialLiquidityGauge: View {
    @Environment(\.radarTheme) private var theme
    let title: String
    let value: Double
    let tag: String
    var customColor: Color? = nil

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
                    .trim(from: 0.14, to: 0.14 + 0.72 * clamped)
                    .stroke(ringColor, style: StrokeStyle(lineWidth: 7.5, lineCap: .round))
                    .rotationEffect(.degrees(90))
                VStack(spacing: 1) {
                    Text(Fmt.num(value, digits: 1))
                        .font(.system(size: 19, weight: .bold, design: .monospaced))
                        .monospacedDigit()
                        .foregroundStyle(theme.ink)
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
    }
}

struct LiquidityGaugeBar: View {
    @Environment(\.radarTheme) private var theme
    let title: String
    let value: Double
    let tag: String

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
                .foregroundStyle(theme.ink)
            Canvas { ctx, size in
                let barY = (size.height - 6) / 2
                let barRect = CGRect(x: 0, y: barY, width: size.width, height: 6)
                ctx.fill(
                    Path(roundedRect: barRect, cornerRadius: 3),
                    with: .linearGradient(
                        Gradient(colors: [theme.rawGreen, theme.accent, theme.rawRed]),
                        startPoint: CGPoint(x: 0, y: barY),
                        endPoint: CGPoint(x: size.width, y: barY)
                    )
                )
                let dotD: CGFloat = 13
                let dotX = max(0, min(size.width - dotD, size.width * CGFloat(clamped) - dotD / 2.0))
                let dotRect = CGRect(x: dotX, y: (size.height - dotD) / 2.0, width: dotD, height: dotD)
                ctx.fill(Path(ellipseIn: dotRect), with: .color(.white))
                ctx.stroke(Path(ellipseIn: dotRect), with: .color(theme.ink), lineWidth: 1.8)
            }
            .frame(height: 14)
        }
        .padding(12)
        .liquidGlassBubble(cornerRadius: 16)
    }
}
