import SwiftUI
import Charts
import UIKit

struct ChartRefLine: Identifiable {
    let id = UUID()
    let value: Double
    let label: String
    let color: Color
}

/// Apple Stocks 风格纯原生交互折线/面积图（支持手指滑动逐日追踪 + 触感震动反馈）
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

    @State private var selectedRange: TimeRange = .y1
    @State private var scrubbed: TimePoint? = nil
    @State private var lastHapticDate: String = ""
    @State private var initializedRange = false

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

    private var periodChange: (delta: Double, pct: Double)? {
        guard let first = sliced.first?.value, let cur = activePoint?.value else { return nil }
        let d = cur - first
        let pct = abs(first) > 1e-9 ? (d / abs(first) * 100.0) : 0
        return (d, pct)
    }

    private var yDomain: ClosedRange<Double> {
        var vals = displayPoints.map(\.value) + referenceLines.map(\.value)
        if vals.isEmpty { vals = [0, 1] }
        let lo = vals.min() ?? 0
        let hi = vals.max() ?? 1
        let pad = max((hi - lo) * 0.12, abs(hi) * 0.02, 0.05)
        return (lo - pad)...(hi + pad)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            // 1. Apple Stocks 风格实时数值 / 手指追踪读数头
            HStack(alignment: .firstTextBaseline) {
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
                    HStack(spacing: 8) {
                        Text(scrubbed != nil ? "追踪 \(scrubbed!.dateStr)" : "最新 \(sliced.last?.dateStr ?? "—")")
                            .font(.system(size: 12, weight: .medium, design: .monospaced))
                            .foregroundStyle(scrubbed != nil ? accentColor : theme.inkMuted)
                        if let chg = periodChange {
                            let dir = chg.delta > 0 ? 1 : (chg.delta < 0 ? -1 : 0)
                            let txt = unit == "%" ? "\(Fmt.signed(chg.delta, digits: 2)) pct"
                                                  : "\(Fmt.signed(chg.pct, digits: 1, suffix: "%"))"
                            DeltaPill(text: "\(selectedRange.title) \(txt)", direction: dir)
                        }
                    }
                }
                Spacer()
            }

            // 2. Apple Swift Charts 主画布
            if displayPoints.count >= 2 {
                Chart {
                    ForEach(referenceLines) { ref in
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

                    ForEach(displayPoints) { pt in
                        AreaMark(
                            x: .value("日期", pt.date),
                            yStart: .value("基线", yDomain.lowerBound),
                            yEnd: .value("数值", pt.value)
                        )
                        .interpolationMethod(isStep ? .stepEnd : .linear)
                        .foregroundStyle(
                            LinearGradient(
                                colors: [accentColor.opacity(0.24), accentColor.opacity(0.0)],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )

                        LineMark(
                            x: .value("日期", pt.date),
                            y: .value("数值", pt.value)
                        )
                        .interpolationMethod(isStep ? .stepEnd : .linear)
                        .lineStyle(StrokeStyle(lineWidth: 2.0, lineCap: .round, lineJoin: .round))
                        .foregroundStyle(accentColor)
                    }

                    if let sel = scrubbed {
                        RuleMark(x: .value("选中", sel.date))
                            .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
                            .foregroundStyle(theme.inkMuted.opacity(0.85))

                        PointMark(x: .value("选中", sel.date), y: .value("数值", sel.value))
                            .symbolSize(80)
                            .foregroundStyle(accentColor)

                        PointMark(x: .value("选中", sel.date), y: .value("数值", sel.value))
                            .symbolSize(30)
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
                .frame(height: height)
                .animation(.easeOut(duration: 0.22), value: selectedRange)
            } else {
                Text("暂无足够历史序列")
                    .font(.footnote)
                    .foregroundStyle(theme.inkMuted)
                    .frame(maxWidth: .infinity, minHeight: 120)
            }

            // 3. 原生区间分段器
            Picker("时间范围", selection: $selectedRange) {
                ForEach(TimeRange.allCases) { r in
                    Text(r.title).tag(r)
                }
            }
            .pickerStyle(.segmented)
        }
        .onAppear {
            if !initializedRange {
                selectedRange = defaultRange
                initializedRange = true
            }
        }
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

/// Apple Stocks 行内迷你趋势线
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

/// 原生流动性仪表刻度条
struct LiquidityGaugeBar: View {
    @Environment(\.radarTheme) private var theme
    let title: String
    let value: Double
    let tag: String

    private var clamped: Double {
        min(max(value, 0), 100) / 100.0
    }

    private var tagColor: Color {
        value >= 60 ? theme.upRed : (value <= 35 ? theme.downGreen : theme.accent)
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
                                colors: [theme.downGreen, theme.accent, theme.upRed],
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
