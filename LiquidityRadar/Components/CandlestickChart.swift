import SwiftUI
import Charts
import UIKit

enum KlinePeriod: String, CaseIterable, Identifiable {
    case daily = "日K"
    case weekly = "周K"
    case monthly = "月K"
    var id: String { rawValue }
}

enum KlineWindow: String, CaseIterable, Identifiable {
    case m3 = "3月"
    case y1 = "1年"
    case y3 = "3年"
    case y5 = "5年"
    case y10 = "10年"
    case all = "上市全部"

    var id: String { rawValue }

    var approxDays: Int? {
        switch self {
        case .m3:  return 92
        case .y1:  return 366
        case .y3:  return 366 * 3
        case .y5:  return 366 * 5
        case .y10: return 366 * 10
        case .all: return nil
        }
    }
}

/// 富途 / TradingView 级纯原生 SwiftUI K 线蜡烛图 + 日/周/月K全历史切换 + 均线/布林 + 同步副图（VOL / MACD / RSI-14 / KDJ）
struct CandlestickChartView: View {
    @Environment(\.radarTheme) private var theme

    let bars: [OHLCVBar]
    let unit: String
    let digits: Int
    var title: String = ""
    var weeklyBars: [OHLCVBar] = []
    var monthlyBars: [OHLCVBar] = []
    var isLoadingFullHistory: Bool = false

    @State private var period: KlinePeriod = .daily
    @State private var window: KlineWindow = .y1
    @State private var subPanel: Int = 1 // 0=VOL, 1=MACD, 2=RSI, 3=KDJ
    @State private var showMA5: Bool = true
    @State private var showMA20: Bool = true
    @State private var showMA60: Bool = false
    @State private var showBoll: Bool = false
    @State private var scrubbed: OHLCVBar? = nil
    @State private var scrubIdxInSource: Int? = nil
    @State private var isScrubbing: Bool = false
    @State private var lastHapticDate: String = ""
    @Namespace private var subNS

    private var resolvedWeekly: [OHLCVBar] {
        weeklyBars.isEmpty ? FullHistoryKlineLoader.resample(bars: bars, toWeekly: true) : weeklyBars
    }

    private var resolvedMonthly: [OHLCVBar] {
        monthlyBars.isEmpty ? FullHistoryKlineLoader.resample(bars: bars, toWeekly: false) : monthlyBars
    }

    /// 实际绘制使用的周期源（当选择 5年/10年/上市全部 且日K超320根时，自动切换周K/月K聚合以保证120Hz清晰蜡烛）
    private var effectivePeriodAndSource: (used: KlinePeriod, autoAggregated: Bool, source: [OHLCVBar]) {
        switch period {
        case .monthly:
            return (.monthly, false, resolvedMonthly)
        case .weekly:
            let w = resolvedWeekly
            if window == .all && w.count > 420 && !resolvedMonthly.isEmpty {
                return (.monthly, true, resolvedMonthly)
            }
            return (.weekly, false, w)
        case .daily:
            if window == .all || window == .y10 {
                if resolvedMonthly.count >= 24 && (resolvedWeekly.count > 360 || bars.count > 1200) {
                    return (.monthly, true, resolvedMonthly)
                }
                if !resolvedWeekly.isEmpty {
                    return (.weekly, true, resolvedWeekly)
                }
            } else if window == .y5 || window == .y3 {
                if !resolvedWeekly.isEmpty && bars.count > 400 {
                    return (.weekly, true, resolvedWeekly)
                }
            }
            return (.daily, false, bars)
        }
    }

    private var activeSource: [OHLCVBar] { effectivePeriodAndSource.source }

    private var visibleBars: [OHLCVBar] {
        let src = activeSource
        guard !src.isEmpty else { return [] }
        let sliced: [OHLCVBar]
        if let days = window.approxDays, let lastDate = src.last?.date {
            let cut = lastDate.addingTimeInterval(-Double(days) * 86400.0)
            let sub = src.filter { $0.date >= cut }
            sliced = sub.count >= 5 ? sub : src
        } else {
            sliced = src
        }
        // 保护 120Hz 渲染上限（最多绘制 360 根蜡烛）
        if sliced.count <= 360 { return sliced }
        let step = Double(sliced.count - 1) / 359.0
        var out: [OHLCVBar] = []
        out.reserveCapacity(360)
        for i in 0..<360 {
            let idx = min(sliced.count - 1, Int((Double(i) * step).rounded()))
            if out.last?.dateStr != sliced[idx].dateStr { out.append(sliced[idx]) }
        }
        if let last = sliced.last, out.last?.dateStr != last.dateStr { out.append(last) }
        return out
    }

    private var activeBar: OHLCVBar? { scrubbed ?? visibleBars.last }
    private var closePts: [TimePoint] { activeSource.closePoints() }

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
        return activeSource.macdSeries().filter { $0.date >= start }
    }

    private var rsiVisible: [TimePoint] {
        guard let start = visibleBars.first?.date else { return [] }
        return activeSource.rsiSeries(period: 14).filter { $0.date >= start }
    }

    private var kdjVisible: [KDJPoint] {
        guard let start = visibleBars.first?.date else { return [] }
        return activeSource.kdjSeries(period: 9).filter { $0.date >= start }
    }

    private var hasVolume: Bool { visibleBars.contains { $0.volume > 0 } }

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
        let cnt = visibleBars.count
        if cnt <= 45 { return 6.0 }
        if cnt <= 95 { return 3.4 }
        if cnt <= 180 { return 2.1 }
        return 1.35
    }

    private func pctChangeForActive(_ bar: OHLCVBar) -> Double? {
        let src = activeSource
        let idx = scrubIdxInSource ?? (src.count - 1)
        guard idx > 0, idx < src.count else { return nil }
        let prev = src[idx - 1].close
        guard abs(prev) > 1e-9 else { return nil }
        return (bar.close / prev - 1.0) * 100.0
    }

    var body: some View {
        let eff = effectivePeriodAndSource
        let earliest = resolvedMonthly.first?.dateStr ?? resolvedWeekly.first?.dateStr ?? bars.first?.dateStr ?? ""
        let latest = bars.last?.dateStr ?? resolvedWeekly.last?.dateStr ?? ""

        VStack(alignment: .leading, spacing: 10) {
            // 0. 日K / 周K / 月K 周期栏 + 全历史跨度徽章
            HStack(spacing: 8) {
                FluidSegmentedBar(
                    options: KlinePeriod.allCases.map { ($0, $0.rawValue) },
                    selection: $period
                )
                .frame(width: 156)

                Spacer(minLength: 4)

                if isLoadingFullHistory {
                    HStack(spacing: 4) {
                        ProgressView().scaleEffect(0.65)
                        Text("加载上市全历史…")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(theme.accent)
                    }
                } else if !earliest.isEmpty {
                    Text("\(String(earliest.prefix(7)))→\(String(latest.prefix(7)))")
                        .font(.system(size: 10, weight: .semibold, design: .monospaced))
                        .foregroundStyle(theme.inkMuted)
                        .lineLimit(1)
                }
            }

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
                        if b.volume > 0 { ohlcChip("量", formatVol(b.volume)) }
                        if eff.autoAggregated {
                            Spacer()
                            Text("自动\(eff.used.rawValue)聚合")
                                .font(.system(size: 9.5, weight: .bold))
                                .foregroundStyle(theme.blue)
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
                    RuleMark(x: .value("日期", b.date), yStart: .value("最低", b.low), yEnd: .value("最高", b.high))
                        .lineStyle(StrokeStyle(lineWidth: 1.0))
                        .foregroundStyle(col)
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
                                if let best = vis.min(by: { abs($0.date.timeIntervalSince(d)) < abs($1.date.timeIntervalSince(d)) }) {
                                    if best.dateStr != lastHapticDate {
                                        lastHapticDate = best.dateStr
                                        RadarHaptics.selection()
                                    }
                                    scrubbed = best
                                    scrubIdxInSource = activeSource.firstIndex(where: { $0.dateStr == best.dateStr })
                                }
                            }
                        },
                        onEnd: { isScrubbing = false; scrubbed = nil; scrubIdxInSource = nil; lastHapticDate = "" }
                    )
                }
            }
            .frame(height: 225)
            .chartReveal(trigger: "\(period.rawValue)_\(window.rawValue)")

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

            // 5. 全历史 K 线窗口缩放（支持上市以来全部历史！）
            FluidSegmentedBar(
                options: KlineWindow.allCases.map { ($0, $0.rawValue) },
                selection: $window
            )
        }
        .onChange(of: window) { _ in scrubbed = nil; isScrubbing = false }
        .onChange(of: period) { _ in scrubbed = nil; isScrubbing = false }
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
