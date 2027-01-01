import SwiftUI
import Charts

// MARK: - 2. 红绿零轴柱状图（120Hz 静态柱图与十字准星彻底隔离）

struct DivergingBarChart: View {
    @Environment(\.radarTheme) private var theme
    let points: [TimePoint]
    var unit: String = "亿元"
    var digits: Int = 2
    var defaultRange: TimeRange = .m3
    var height: CGFloat = 185

    @State private var selectedRange: TimeRange
    @StateObject private var scrubBox = SeriesScrubBox()
    @StateObject private var samples: ChartSamples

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
        _samples = StateObject(wrappedValue: ChartSamples(points, defaultRange, 90))
    }

    private var dataSignature: ChartPairInput { ChartPairInput(a: points, b: [], range: selectedRange) }
    private var sliced: [TimePoint] { samples.points }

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
                                onBegin: { _ in RadarHaptics.drag() },
                                onChange: { loc in
                                    let plot = geo[proxy.plotAreaFrame]
                                    let x = min(max(loc.x - plot.origin.x, 0), plot.width)
                                    if let d: Date = proxy.value(atX: x),
                                       let index = sliced.closestChartIndex(to: d) {
                                        let near = sliced[index]
                                        if scrubBox.store.point?.dateStr != near.dateStr {
                                            RadarHaptics.drag()
                                            scrubBox.store.select(near, at: nil)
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
        .onChange(of: dataSignature) { input in
            scrubBox.store.clear()
            samples.points = input.a.chartSamples(in: input.range, maxPoints: 90)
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
    @StateObject private var scrubBox = DateScrubBox()
    @StateObject private var cacheA: ChartSamples
    @StateObject private var cacheB: ChartSamples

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
        _cacheA = StateObject(wrappedValue: ChartSamples(seriesA, defaultRange, 110))
        _cacheB = StateObject(wrappedValue: ChartSamples(seriesB, defaultRange, 110))
    }

    private var dataSignature: ChartPairInput { ChartPairInput(a: seriesA, b: seriesB, range: range) }
    private var dispA: [TimePoint] { cacheA.points }
    private var dispB: [TimePoint] { cacheB.points }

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
                                onBegin: { _ in RadarHaptics.drag() },
                                onChange: { loc in
                                    let plot = geo[proxy.plotAreaFrame]
                                    let x = min(max(loc.x - plot.origin.x, 0), plot.width)
                                    if let target: Date = proxy.value(atX: x),
                                       let index = dispA.closestChartIndex(to: target) {
                                        let near = dispA[index]
                                        if scrubBox.store.dateStr != near.dateStr {
                                            RadarHaptics.drag()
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
        .onChange(of: dataSignature) { input in
            scrubBox.store.clear()
            cacheA.points = input.a.chartSamples(in: input.range, maxPoints: 110)
            cacheB.points = input.b.chartSamples(in: input.range, maxPoints: 110)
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

    @StateObject private var scrubBox = IndexScrubBox()
    @State private var cachedPack: (lhs: [TimePoint], rhs: [TimePoint], correlation: Double?) = ([], [], nil)
    @State private var cachedKey: ChartPairInput?
    private var compareKey: ChartPairInput {
        ChartPairInput(a: lhsPoints, b: rhsPoints, range: range)
    }

    private nonisolated static func computePack(lhsPoints: [TimePoint], rhsPoints: [TimePoint], range: TimeRange) -> (lhs: [TimePoint], rhs: [TimePoint], correlation: Double?) {
        guard !Task.isCancelled else { return ([], [], nil) }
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
        let pack = cachedPack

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
                                onBegin: { _ in RadarHaptics.drag() },
                                onChange: { loc in
                                    let plot = geo[proxy.plotAreaFrame]
                                    let x = min(max(loc.x - plot.origin.x, 0), plot.width)
                                    if let d: Date = proxy.value(atX: x), let best = pack.lhs.closestChartIndex(to: d) {
                                        if scrubBox.store.index != best {
                                            RadarHaptics.drag()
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
            } else if cachedKey == nil {
                ProgressView().frame(maxWidth: .infinity).frame(height: height)
            } else {
                Text("两序列在该时间窗口重合点不足，请切换更长周期").font(.footnote).foregroundStyle(theme.inkMuted).frame(maxWidth: .infinity, minHeight: 110)
            }

            FluidSegmentedBar(options: TimeRange.allCases.map { ($0, $0.title) }, selection: $range)
        }
        .task(id: compareKey) {
            let input = compareKey
            guard cachedKey != input, !Task.isCancelled else { return }
            scrubBox.store.clear()
            let worker = Task.detached(priority: .userInitiated) {
                Self.computePack(lhsPoints: input.a, rhsPoints: input.b, range: input.range)
            }
            let result = await withTaskCancellationHandler(operation: { await worker.value },
                                                            onCancel: { worker.cancel() })
            guard !Task.isCancelled else { return }
            scrubBox.store.clear()
            cachedPack = result
            cachedKey = input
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

