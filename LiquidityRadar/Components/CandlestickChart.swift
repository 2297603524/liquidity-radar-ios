import SwiftUI
import Charts
import UIKit

/// 富途 / TradingView 级纯原生 SwiftUI K 线蜡烛图 + 均线/布林 + 同步副图（VOL / MACD / RSI-14 / KDJ）
struct CandlestickChartView: View {
    @Environment(\.radarTheme) private var theme

    let bars: [OHLCVBar]
    let unit: String
    let digits: Int
    var title: String = ""

    @State private var windowBars: Int = 90
    @State private var subPanel: Int = 1 // 0=VOL, 1=MACD, 2=RSI, 3=KDJ
    @State private var showMA5: Bool = true
    @State private var showMA20: Bool = true
    @State private var showMA60: Bool = false
    @State private var showBoll: Bool = false
    @State private var scrubbed: OHLCVBar? = nil
    @State private var scrubIdxInBars: Int? = nil
    @State private var isScrubbing: Bool = false
    @State private var lastHapticDate: String = ""
    @Namespace private var subNS

    private var visibleBars: [OHLCVBar] {
        guard !bars.isEmpty else { return [] }
        return Array(bars.suffix(windowBars))
    }

    private var activeBar: OHLCVBar? { scrubbed ?? visibleBars.last }

    private var closePts: [TimePoint] { bars.closePoints() }

    private var ma5Pts: [TimePoint] {
        guard showMA5, let start = visibleBars.first?.date else { return [] }
        return closePts.movingAverage(window: 5).filter { $0.date >= start }
    }

    private var ma20Pts: [TimePoint] {
        guard showMA20, let start = visibleBars.first?.date else { return [] }
        return closePts.movingAverage(window: 20).filter { $0.date >= start }
    }

    private var ma60Pts: [TimePoint] {
        guard showMA60, let start = visibleBars.first?.date else { return [] }
        return closePts.movingAverage(window: 60).filter { $0.date >= start }
    }

    private var bollPts: [BollingerPoint] {
        guard showBoll, let start = visibleBars.first?.date else { return [] }
        return closePts.bollingerBands(window: 20, k: 2.0).filter { $0.date >= start }
    }

    private var macdVisible: [MACDPoint] {
        guard let start = visibleBars.first?.date else { return [] }
        return bars.macdSeries().filter { $0.date >= start }
    }

    private var rsiVisible: [TimePoint] {
        guard let start = visibleBars.first?.date else { return [] }
        return bars.rsiSeries(period: 14).filter { $0.date >= start }
    }

    private var kdjVisible: [KDJPoint] {
        guard let start = visibleBars.first?.date else { return [] }
        return bars.kdjSeries(period: 9).filter { $0.date >= start }
    }

    private var hasVolume: Bool {
        visibleBars.contains { $0.volume > 0 }
    }

    private var priceDomain: ClosedRange<Double> {
        var lo = visibleBars.map(\.low).min() ?? 0
        var hi = visibleBars.map(\.high).max() ?? 1
        if !bollPts.isEmpty {
            lo = min(lo, bollPts.map(\.lower).min() ?? lo)
            hi = max(hi, bollPts.map(\.upper).max() ?? hi)
        }
        let pad = max((hi - lo) * 0.08, abs(hi) * 0.005, 0.01)
        return (lo - pad)...(hi + pad)
    }

    private var candleWidth: CGFloat {
        if windowBars <= 45 { return 6.2 }
        if windowBars <= 90 { return 3.6 }
        if windowBars <= 180 { return 2.2 }
        return 1.5
    }

    private func pctChangeForActive(_ bar: OHLCVBar) -> Double? {
        let idx = scrubIdxInBars ?? (bars.count - 1)
        guard idx > 0, idx < bars.count else { return nil }
        let prev = bars[idx - 1].close
        guard abs(prev) > 1e-9 else { return nil }
        return (bar.close / prev - 1.0) * 100.0
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            // 1. 专业 OHLCV 抬头读数（长按十字锁实时更新 · 120Hz 零动画直出）
            if let b = activeBar {
                let chg = pctChangeForActive(b) ?? ((b.open > 0) ? (b.close / b.open - 1.0) * 100.0 : 0)
                let col = chg >= 0 ? theme.upRed : theme.downGreen
                VStack(alignment: .leading, spacing: 5) {
                    HStack(alignment: .firstTextBaseline, spacing: 7) {
                        Text(Fmt.num(b.close, digits: digits) + unit)
                            .font(.system(size: 25, weight: .bold, design: .monospaced))
                            .monospacedDigit()
                            .foregroundStyle(col)
                        DeltaPill(text: Fmt.signed(chg, digits: 2, suffix: "%"), direction: chg > 0 ? 1 : (chg < 0 ? -1 : 0))
                        Spacer()
                        Text(scrubbed != nil ? "● \(b.dateStr)" : "\(b.dateStr) · 长按查K线")
                            .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                            .foregroundStyle(scrubbed != nil ? theme.accent : theme.inkMuted)
                    }
                    HStack(spacing: 10) {
                        ohlcChip("开", Fmt.num(b.open, digits: digits))
                        ohlcChip("高", Fmt.num(b.high, digits: digits), theme.upRed)
                        ohlcChip("低", Fmt.num(b.low, digits: digits), theme.downGreen)
                        if b.volume > 0 {
                            ohlcChip("量", formatVol(b.volume))
                        }
                    }
                }
            }

            // 2. 主图叠加技术线开关
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 7) {
                    pillToggle("MA5", active: showMA5, color: theme.accent) { showMA5.toggle() }
                    pillToggle("MA20", active: showMA20, color: theme.orange) { showMA20.toggle() }
                    pillToggle("MA60", active: showMA60, color: theme.purple) { showMA60.toggle() }
                    pillToggle("BOLL", active: showBoll, color: theme.blue) { showBoll.toggle() }
                }
            }

            // 3. 主图蜡烛 K 线画布
            Chart {
                if !bollPts.isEmpty {
                    ForEach(bollPts) { bp in
                        AreaMark(x: .value("D", bp.date), yStart: .value("L", bp.lower), yEnd: .value("U", bp.upper))
                            .foregroundStyle(theme.blue.opacity(0.09))
                        LineMark(x: .value("D", bp.date), y: .value("U", bp.upper), series: .value("S", "BU"))
                            .lineStyle(StrokeStyle(lineWidth: 0.9, dash: [3, 3])).foregroundStyle(theme.blue.opacity(0.55))
                        LineMark(x: .value("D", bp.date), y: .value("L", bp.lower), series: .value("S", "BL"))
                            .lineStyle(StrokeStyle(lineWidth: 0.9, dash: [3, 3])).foregroundStyle(theme.blue.opacity(0.55))
                    }
                }

                ForEach(visibleBars) { b in
                    let col = b.isUp ? theme.upRed : theme.downGreen
                    let bodyLo = min(b.open, b.close)
                    let bodyHi = max(b.open, b.close)
                    // 上下影线
                    RuleMark(
                        x: .value("日期", b.date),
                        yStart: .value("最低", b.low),
                        yEnd: .value("最高", b.high)
                    )
                    .lineStyle(StrokeStyle(lineWidth: 1.0))
                    .foregroundStyle(col)

                    // K线实体柱
                    BarMark(
                        x: .value("日期", b.date),
                        yStart: .value("实体底", bodyLo),
                        yEnd: .value("实体顶", bodyHi == bodyLo ? bodyHi + (priceDomain.upperBound - priceDomain.lowerBound) * 0.002 : bodyHi),
                        width: .fixed(candleWidth)
                    )
                    .foregroundStyle(col)
                }

                ForEach(ma5Pts) { pt in
                    LineMark(x: .value("D", pt.date), y: .value("MA5", pt.value), series: .value("S", "MA5"))
                        .lineStyle(StrokeStyle(lineWidth: 1.15)).foregroundStyle(theme.accent)
                }
                ForEach(ma20Pts) { pt in
                    LineMark(x: .value("D", pt.date), y: .value("MA20", pt.value), series: .value("S", "MA20"))
                        .lineStyle(StrokeStyle(lineWidth: 1.25)).foregroundStyle(theme.orange)
                }
                ForEach(ma60Pts) { pt in
                    LineMark(x: .value("D", pt.date), y: .value("MA60", pt.value), series: .value("S", "MA60"))
                        .lineStyle(StrokeStyle(lineWidth: 1.25)).foregroundStyle(theme.purple)
                }

                if let sel = scrubbed {
                    RuleMark(x: .value("选中", sel.date))
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
                        .foregroundStyle(theme.accent)
                    RuleMark(y: .value("收盘", sel.close))
                        .lineStyle(StrokeStyle(lineWidth: 0.8, dash: [3, 3]))
                        .foregroundStyle(theme.inkMuted.opacity(0.6))
                }
            }
            .chartYScale(domain: priceDomain)
            .chartXAxis {
                AxisMarks(values: .automatic(desiredCount: 4)) { _ in
                    AxisValueLabel().font(.system(size: 9.5, design: .monospaced)).foregroundStyle(theme.inkMuted)
                }
            }
            .chartYAxis {
                AxisMarks(position: .trailing, values: .automatic(desiredCount: 4)) { _ in
                    AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5)).foregroundStyle(theme.hairline)
                    AxisValueLabel().font(.system(size: 9.5, design: .monospaced)).foregroundStyle(theme.inkMuted)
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
                            let x = min(max(loc.x - plot.origin.x, 0), plot.width)
                            if let d: Date = proxy.value(atX: x) {
                                let vis = visibleBars
                                let baseOffset = max(0, bars.count - vis.count)
                                if let best = vis.enumerated().min(by: { abs($0.element.date.timeIntervalSince(d)) < abs($1.element.date.timeIntervalSince(d)) }) {
                                    if best.element.dateStr != lastHapticDate {
                                        lastHapticDate = best.element.dateStr
                                        RadarHaptics.selection()
                                    }
                                    scrubbed = best.element
                                    scrubIdxInBars = baseOffset + best.offset
                                }
                            }
                        },
                        onEnd: { isScrubbing = false; scrubbed = nil; scrubIdxInBars = nil; lastHapticDate = "" }
                    )
                }
            }
            .frame(height: 225)
            .chartReveal(trigger: windowBars)

            // 4. 同步副图指标（VOL / MACD / RSI-14 / KDJ）
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    subPanelTab(1, "MACD")
                    subPanelTab(2, "RSI-14")
                    subPanelTab(3, "KDJ")
                    if hasVolume { subPanelTab(0, "成交量") }
                    Spacer()
                    subReadoutText
                }
                subIndicatorChart
                    .frame(height: 92)
                    .id(subPanel)
                    .transition(.opacity.combined(with: .scale(scale: 0.985, anchor: .center)))
                    .animation(RadarMotion.snappy, value: subPanel)
            }
            .padding(10)
            .liquidGlassInset(cornerRadius: 14)

            // 5. K 线窗口缩放
            FluidSegmentedBar(
                options: [(40, "2月"), (90, "4月"), (180, "9月"), (300, "1.5年"), (520, "全2年")],
                selection: $windowBars
            )
        }
        .onChange(of: windowBars) { _ in scrubbed = nil; isScrubbing = false }
    }

    @ViewBuilder
    private var subReadoutText: some View {
        if subPanel == 1, let m = (scrubbed.flatMap { sb in macdVisible.first { $0.dateStr == sb.dateStr } } ?? macdVisible.last) {
            Text("DIF \(Fmt.num(m.dif, digits: 2))  DEA \(Fmt.num(m.dea, digits: 2))")
                .font(.system(size: 10, design: .monospaced)).foregroundStyle(theme.inkSecondary).lineLimit(1)
        } else if subPanel == 2, let r = (scrubbed.flatMap { sb in rsiVisible.first { $0.dateStr == sb.dateStr } } ?? rsiVisible.last) {
            let col = r.value >= 70 ? theme.rawRed : (r.value <= 30 ? theme.rawGreen : theme.purple)
            Text("RSI(14) \(Fmt.num(r.value, digits: 1))")
                .font(.system(size: 10.5, weight: .bold, design: .monospaced)).foregroundStyle(col)
        } else if subPanel == 3, let k = (scrubbed.flatMap { sb in kdjVisible.first { $0.dateStr == sb.dateStr } } ?? kdjVisible.last) {
            Text("K \(Fmt.num(k.k, digits: 0)) D \(Fmt.num(k.d, digits: 0)) J \(Fmt.num(k.j, digits: 0))")
                .font(.system(size: 10, design: .monospaced)).foregroundStyle(theme.inkSecondary)
        } else if subPanel == 0, let b = activeBar {
            Text("VOL \(formatVol(b.volume))")
                .font(.system(size: 10.5, weight: .semibold, design: .monospaced)).foregroundStyle(theme.inkSecondary)
        }
    }

    @ViewBuilder
    private var subIndicatorChart: some View {
        if subPanel == 0 && hasVolume {
            Chart(visibleBars) { b in
                BarMark(x: .value("D", b.date), y: .value("V", b.volume), width: .fixed(candleWidth))
                    .foregroundStyle((b.isUp ? theme.upRed : theme.downGreen).opacity(0.8))
            }
            .chartXAxis(.hidden)
            .chartYAxis { AxisMarks(position: .trailing, values: .automatic(desiredCount: 2)) { _ in AxisValueLabel().font(.system(size: 8.5, design: .monospaced)).foregroundStyle(theme.inkMuted) } }
        } else if subPanel == 1 && !macdVisible.isEmpty {
            Chart {
                RuleMark(y: .value("0", 0)).lineStyle(StrokeStyle(lineWidth: 0.7, dash: [3, 3])).foregroundStyle(theme.inkMuted.opacity(0.5))
                ForEach(macdVisible) { m in
                    BarMark(x: .value("D", m.date), y: .value("H", m.hist), width: .fixed(max(1.2, candleWidth * 0.8)))
                        .foregroundStyle(m.hist >= 0 ? theme.upRed.opacity(0.75) : theme.downGreen.opacity(0.75))
                    LineMark(x: .value("D", m.date), y: .value("DIF", m.dif), series: .value("S", "DIF"))
                        .lineStyle(StrokeStyle(lineWidth: 1.2)).foregroundStyle(theme.accent)
                    LineMark(x: .value("D", m.date), y: .value("DEA", m.dea), series: .value("S", "DEA"))
                        .lineStyle(StrokeStyle(lineWidth: 1.2)).foregroundStyle(theme.blue)
                }
            }
            .chartXAxis(.hidden)
            .chartYAxis { AxisMarks(position: .trailing, values: .automatic(desiredCount: 3)) { _ in AxisValueLabel().font(.system(size: 8.5, design: .monospaced)).foregroundStyle(theme.inkMuted) } }
        } else if subPanel == 2 && !rsiVisible.isEmpty {
            Chart {
                RuleMark(y: .value("70", 70)).lineStyle(StrokeStyle(lineWidth: 0.8, dash: [3, 3])).foregroundStyle(theme.rawRed.opacity(0.6))
                RuleMark(y: .value("30", 30)).lineStyle(StrokeStyle(lineWidth: 0.8, dash: [3, 3])).foregroundStyle(theme.rawGreen.opacity(0.6))
                ForEach(rsiVisible) { pt in
                    LineMark(x: .value("D", pt.date), y: .value("RSI", pt.value))
                        .lineStyle(StrokeStyle(lineWidth: 1.6)).foregroundStyle(theme.purple)
                }
            }
            .chartYScale(domain: 0...100)
            .chartXAxis(.hidden)
            .chartYAxis { AxisMarks(position: .trailing, values: [30, 50, 70]) { _ in AxisValueLabel().font(.system(size: 8.5, design: .monospaced)).foregroundStyle(theme.inkMuted) } }
        } else if !kdjVisible.isEmpty {
            Chart {
                RuleMark(y: .value("80", 80)).lineStyle(StrokeStyle(lineWidth: 0.7, dash: [3, 3])).foregroundStyle(theme.rawRed.opacity(0.5))
                RuleMark(y: .value("20", 20)).lineStyle(StrokeStyle(lineWidth: 0.7, dash: [3, 3])).foregroundStyle(theme.rawGreen.opacity(0.5))
                ForEach(kdjVisible) { pt in
                    LineMark(x: .value("D", pt.date), y: .value("K", pt.k), series: .value("S", "K")).lineStyle(StrokeStyle(lineWidth: 1.2)).foregroundStyle(theme.accent)
                    LineMark(x: .value("D", pt.date), y: .value("D", pt.d), series: .value("S", "D")).lineStyle(StrokeStyle(lineWidth: 1.2)).foregroundStyle(theme.blue)
                    LineMark(x: .value("D", pt.date), y: .value("J", pt.j), series: .value("S", "J")).lineStyle(StrokeStyle(lineWidth: 1.1)).foregroundStyle(theme.purple)
                }
            }
            .chartXAxis(.hidden)
            .chartYAxis { AxisMarks(position: .trailing, values: [20, 50, 80]) { _ in AxisValueLabel().font(.system(size: 8.5, design: .monospaced)).foregroundStyle(theme.inkMuted) } }
        }
    }

    private func ohlcChip(_ label: String, _ val: String, _ color: Color? = nil) -> some View {
        HStack(spacing: 3) {
            Text(label).font(.system(size: 10)).foregroundStyle(theme.inkMuted)
            Text(val).font(.system(size: 11, weight: .semibold, design: .monospaced)).monospacedDigit().foregroundStyle(color ?? theme.inkSecondary)
        }
    }

    private func pillToggle(_ label: String, active: Bool, color: Color, action: @escaping () -> Void) -> some View {
        Button {
            RadarHaptics.selection()
            withAnimation(.spring(response: 0.25, dampingFraction: 0.8)) { action() }
        } label: {
            HStack(spacing: 4) {
                Circle().fill(active ? color : theme.inkMuted.opacity(0.4)).frame(width: 6, height: 6)
                Text(label).font(.system(size: 11, weight: .semibold, design: .monospaced)).foregroundStyle(active ? color : theme.inkMuted)
            }
            .padding(.horizontal, 9).padding(.vertical, 4)
            .background(Capsule().fill(active ? color.opacity(0.14) : theme.cardSecondary.opacity(0.75)))
        }
    }

    private func subPanelTab(_ idx: Int, _ label: String) -> some View {
        let active = subPanel == idx
        return Button {
            RadarHaptics.selection()
            withAnimation(RadarMotion.snappy) { subPanel = idx }
        } label: {
            Text(label).font(.system(size: 10.5, weight: .bold, design: .monospaced))
                .foregroundStyle(active ? theme.onAccent : theme.inkMuted)
                .padding(.horizontal, 8.5).padding(.vertical, 4)
                .background {
                    if active {
                        Capsule()
                            .fill(theme.accent)
                            .matchedGeometryEffect(id: "kSubPill", in: subNS)
                            .shadow(color: theme.accent.opacity(0.32), radius: 5, x: 0, y: 1)
                    } else {
                        Capsule().fill(theme.cardSecondary)
                    }
                }
        }
        .buttonStyle(.plain)
    }

    private func formatVol(_ v: Double) -> String {
        if v >= 1e8 { return String(format: "%.2f亿", v / 1e8) }
        if v >= 1e4 { return String(format: "%.0f万", v / 1e4) }
        return String(format: "%.0f", v)
    }
}
