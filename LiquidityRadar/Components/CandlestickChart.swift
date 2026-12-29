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

    private struct KlineRenderCache {
        var usedPeriod: KlinePeriod = .daily
        var autoAggregated: Bool = false
        var source: [OHLCVBar] = []
        var visibleBars: [OHLCVBar] = []
        var ma5Pts: [TimePoint] = []
        var ma20Pts: [TimePoint] = []
        var ma60Pts: [TimePoint] = []
        var bollPts: [BollingerPoint] = []
        var macdVisible: [MACDPoint] = []
        var rsiVisible: [TimePoint] = []
        var kdjVisible: [KDJPoint] = []
        var macdByDate: [String: MACDPoint] = [:]
        var rsiByDate: [String: TimePoint] = [:]
        var kdjByDate: [String: KDJPoint] = [:]
        var sourceIndexByDate: [String: Int] = [:]
        var priceDomain: ClosedRange<Double> = 0...1
        var hasVolume: Bool = false
        var earliest: String = ""
        var latest: String = ""
    }

    @State private var cache = KlineRenderCache()

    private var cacheSignature: String {
        "\(bars.count)|\(bars.last?.dateStr ?? "")|\(Int(((bars.last?.close ?? 0) * 1000).rounded()))|\(weeklyBars.count)|\(monthlyBars.count)|\(period.rawValue)|\(window.rawValue)|\(showMA5)|\(showMA20)|\(showMA60)|\(showBoll)"
    }

    private nonisolated static func computeKlineCache(
        bars: [OHLCVBar],
        weeklyBars: [OHLCVBar],
        monthlyBars: [OHLCVBar],
        period: KlinePeriod,
        window: KlineWindow,
        showMA5: Bool,
        showMA20: Bool,
        showMA60: Bool,
        showBoll: Bool
    ) -> KlineRenderCache {
        let needWeekly = period == .weekly || (period == .daily && (window == .all || window == .y10 || window == .y5 || window == .y3))
        let needMonthly = period == .monthly || (period == .weekly && window == .all) || (period == .daily && (window == .all || window == .y10))
        let resolvedW = needWeekly ? (weeklyBars.isEmpty ? FullHistoryKlineLoader.resample(bars: bars, toWeekly: true) : weeklyBars) : weeklyBars
        let resolvedM = needMonthly ? (monthlyBars.isEmpty ? FullHistoryKlineLoader.resample(bars: bars, toWeekly: false) : monthlyBars) : monthlyBars

        let usedPeriod: KlinePeriod
        let autoAgg: Bool
        let src: [OHLCVBar]
        switch period {
        case .monthly:
            usedPeriod = .monthly; autoAgg = false; src = resolvedM
        case .weekly:
            if window == .all && resolvedW.count > 420 && !resolvedM.isEmpty {
                usedPeriod = .monthly; autoAgg = true; src = resolvedM
            } else {
                usedPeriod = .weekly; autoAgg = false; src = resolvedW
            }
        case .daily:
            if window == .all || window == .y10 {
                if resolvedM.count >= 24 && (resolvedW.count > 360 || bars.count > 1200) {
                    usedPeriod = .monthly; autoAgg = true; src = resolvedM
                } else if !resolvedW.isEmpty {
                    usedPeriod = .weekly; autoAgg = true; src = resolvedW
                } else {
                    usedPeriod = .daily; autoAgg = false; src = bars
                }
            } else if (window == .y5 || window == .y3) && !resolvedW.isEmpty && bars.count > 400 {
                usedPeriod = .weekly; autoAgg = true; src = resolvedW
            } else {
                usedPeriod = .daily; autoAgg = false; src = bars
            }
        }

        let sliced: [OHLCVBar]
        if let days = window.approxDays, let lastDate = src.last?.date {
            let cut = lastDate.addingTimeInterval(-Double(days) * 86400.0)
            let sub = src.filter { $0.date >= cut }
            sliced = sub.count >= 5 ? sub : src
        } else {
            sliced = src
        }

        // 120Hz 渲染上限：最多绘制 180 根蜡烛（在 iPhone 屏幕宽度下最锐利且帧率恒定满帧）
        let vis: [OHLCVBar]
        if sliced.count <= 180 {
            vis = sliced
        } else {
            let step = Double(sliced.count - 1) / 179.0
            var out: [OHLCVBar] = []
            out.reserveCapacity(180)
            for i in 0..<180 {
                let idx = min(sliced.count - 1, Int((Double(i) * step).rounded()))
                if out.last?.dateStr != sliced[idx].dateStr { out.append(sliced[idx]) }
            }
            if let last = sliced.last, out.last?.dateStr != last.dateStr { out.append(last) }
            vis = out
        }

        let startDate = vis.first?.date
        let closePts = src.closePoints()
        let ma5 = (showMA5 && startDate != nil) ? closePts.movingAverage(window: 5).filter { $0.date >= (startDate ?? Date.distantFuture) }.renderSampled(maxPoints: 140) : []
        let ma20 = (showMA20 && startDate != nil) ? closePts.movingAverage(window: 20).filter { $0.date >= (startDate ?? Date.distantFuture) }.renderSampled(maxPoints: 140) : []
        let ma60 = (showMA60 && startDate != nil) ? closePts.movingAverage(window: 60).filter { $0.date >= (startDate ?? Date.distantFuture) }.renderSampled(maxPoints: 140) : []
        let boll: [BollingerPoint] = {
            guard showBoll, let sd = startDate else { return [] }
            let sub = closePts.bollingerBands(window: 20, k: 2.0).filter { $0.date >= sd }
            if sub.count <= 120 { return sub }
            let step = Double(sub.count - 1) / 119.0
            return (0..<120).map { sub[min(sub.count - 1, Int((Double($0) * step).rounded()))] }
        }()

        let macdAll = startDate.map { sd in src.macdSeries().filter { $0.date >= sd } } ?? []
        let rsiAll = startDate.map { sd in src.rsiSeries(period: 14).filter { $0.date >= sd } } ?? []
        let kdjAll = startDate.map { sd in src.kdjSeries(period: 9).filter { $0.date >= sd } } ?? []

        func capArray<T>(_ arr: [T], maxN: Int) -> [T] {
            guard arr.count > maxN else { return arr }
            let step = Double(arr.count - 1) / Double(maxN - 1)
            return (0..<maxN).map { arr[min(arr.count - 1, Int((Double($0) * step).rounded()))] }
        }
        let macdVis = capArray(macdAll, maxN: 140)
        let rsiVis = rsiAll.renderSampled(maxPoints: 140)
        let kdjVis = capArray(kdjAll, maxN: 140)

        var macdMap: [String: MACDPoint] = [:]
        macdMap.reserveCapacity(macdAll.count)
        for m in macdAll { macdMap[m.dateStr] = m }

        var rsiMap: [String: TimePoint] = [:]
        rsiMap.reserveCapacity(rsiAll.count)
        for r in rsiAll { rsiMap[r.dateStr] = r }

        var kdjMap: [String: KDJPoint] = [:]
        kdjMap.reserveCapacity(kdjAll.count)
        for k in kdjAll { kdjMap[k.dateStr] = k }

        var idxMap: [String: Int] = [:]
        idxMap.reserveCapacity(src.count)
        for (i, b) in src.enumerated() { idxMap[b.dateStr] = i }

        var lo = vis.map(\.low).min() ?? 0
        var hi = vis.map(\.high).max() ?? 1
        if !boll.isEmpty {
            lo = min(lo, boll.map(\.lower).min() ?? lo)
            hi = max(hi, boll.map(\.upper).max() ?? hi)
        }
        let pad = max((hi - lo) * 0.08, abs(hi) * 0.005, 0.01)

        return KlineRenderCache(
            usedPeriod: usedPeriod,
            autoAggregated: autoAgg,
            source: src,
            visibleBars: vis,
            ma5Pts: ma5,
            ma20Pts: ma20,
            ma60Pts: ma60,
            bollPts: boll,
            macdVisible: macdVis,
            rsiVisible: rsiVis,
            kdjVisible: kdjVis,
            macdByDate: macdMap,
            rsiByDate: rsiMap,
            kdjByDate: kdjMap,
            sourceIndexByDate: idxMap,
            priceDomain: (lo - pad)...(hi + pad),
            hasVolume: vis.contains { $0.volume > 0 },
            earliest: monthlyBars.first?.dateStr ?? weeklyBars.first?.dateStr ?? bars.first?.dateStr ?? resolvedM.first?.dateStr ?? resolvedW.first?.dateStr ?? "",
            latest: bars.last?.dateStr ?? weeklyBars.last?.dateStr ?? resolvedW.last?.dateStr ?? ""
        )
    }

    private var activeSource: [OHLCVBar] { cache.source }
    private var visibleBars: [OHLCVBar] { cache.visibleBars }
    private var activeBar: OHLCVBar? { scrubbed ?? visibleBars.last }
    private var ma5Pts: [TimePoint] { cache.ma5Pts }
    private var ma20Pts: [TimePoint] { cache.ma20Pts }
    private var ma60Pts: [TimePoint] { cache.ma60Pts }
    private var bollPts: [BollingerPoint] { cache.bollPts }
    private var macdVisible: [MACDPoint] { cache.macdVisible }
    private var rsiVisible: [TimePoint] { cache.rsiVisible }
    private var kdjVisible: [KDJPoint] { cache.kdjVisible }
    private var hasVolume: Bool { cache.hasVolume }
    private var priceDomain: ClosedRange<Double> { cache.priceDomain }

    private var candleWidth: CGFloat {
        let cnt = visibleBars.count
        if cnt <= 45 { return 6.0 }
        if cnt <= 95 { return 3.6 }
        if cnt <= 140 { return 2.4 }
        return 1.8
    }

    private func pctChangeForActive(_ bar: OHLCVBar) -> Double? {
        let src = activeSource
        let idx = scrubIdxInSource ?? (src.count - 1)
        guard idx > 0, idx < src.count else { return nil }
        let prev = src[idx - 1].close
        guard abs(prev) > 1e-9 else { return nil }
        return (bar.close / prev - 1.0) * 100.0
    }

    private func nearestBar(to target: Date, in list: [OHLCVBar]) -> OHLCVBar? {
        guard !list.isEmpty else { return nil }
        var lo = 0, hi = list.count - 1
        while lo < hi {
            let mid = (lo + hi) / 2
            if list[mid].date < target { lo = mid + 1 } else { hi = mid }
        }
        if lo > 0 && abs(list[lo - 1].date.timeIntervalSince(target)) < abs(list[lo].date.timeIntervalSince(target)) {
            return list[lo - 1]
        }
        return list[lo]
    }

    var body: some View {
        let earliest = cache.earliest
        let latest = cache.latest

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
                        if cache.autoAggregated {
                            Spacer()
                            Text("自动\(cache.usedPeriod.rawValue)聚合")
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
                    ZStack {
                        if let sel = scrubbed {
                            let plot = geo[proxy.plotAreaFrame]
                            if let px = proxy.position(forX: sel.date),
                               let py = proxy.position(forY: sel.close) {
                                let sx = plot.origin.x + px
                                let sy = plot.origin.y + py
                                Canvas { ctx, _ in
                                    var vLine = Path()
                                    vLine.move(to: CGPoint(x: sx, y: plot.minY))
                                    vLine.addLine(to: CGPoint(x: sx, y: plot.maxY))
                                    ctx.stroke(vLine, with: .color(theme.accent), style: StrokeStyle(lineWidth: 1.0, dash: [3, 3]))

                                    var hLine = Path()
                                    hLine.move(to: CGPoint(x: plot.minX, y: sy))
                                    hLine.addLine(to: CGPoint(x: plot.maxX, y: sy))
                                    ctx.stroke(hLine, with: .color(theme.inkMuted.opacity(0.6)), style: StrokeStyle(lineWidth: 0.8, dash: [3, 3]))
                                }
                                .allowsHitTesting(false)
                            }
                        }

                        ChartScrubOverlay(
                            onBegin: { _ in
                                isScrubbing = true
                                RadarHaptics.medium()
                            },
                            onChange: { loc in
                                let plot = geo[proxy.plotAreaFrame]
                                let x = min(max(loc.x - plot.origin.x, 0), plot.width)
                                if let d: Date = proxy.value(atX: x),
                                   let best = nearestBar(to: d, in: visibleBars) {
                                    if best.dateStr != lastHapticDate {
                                        lastHapticDate = best.dateStr
                                        RadarHaptics.selection()
                                    }
                                    scrubbed = best
                                    scrubIdxInSource = cache.sourceIndexByDate[best.dateStr]
                                }
                            },
                            onEnd: { isScrubbing = false; scrubbed = nil; scrubIdxInSource = nil; lastHapticDate = "" }
                        )
                    }
                }
            }
            .frame(height: 225)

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
            }
            .padding(10)
            .liquidGlassInset(cornerRadius: 14)

            // 5. 全历史 K 线窗口缩放（支持上市以来全部历史！）
            FluidSegmentedBar(
                options: KlineWindow.allCases.map { ($0, $0.rawValue) },
                selection: $window
            )
        }
        .task(id: cacheSignature) {
            guard !bars.isEmpty || !weeklyBars.isEmpty || !monthlyBars.isEmpty else { return }
            let b = bars, w = weeklyBars, m = monthlyBars
            let p = period, win = window
            let m5 = showMA5, m20 = showMA20, m60 = showMA60, bl = showBoll
            let built = await Task.detached(priority: .userInitiated) {
                Self.computeKlineCache(
                    bars: b, weeklyBars: w, monthlyBars: m,
                    period: p, window: win,
                    showMA5: m5, showMA20: m20, showMA60: m60, showBoll: bl
                )
            }.value
            guard !Task.isCancelled else { return }
            cache = built
        }
        .onChange(of: window) { _ in scrubbed = nil; scrubIdxInSource = nil; isScrubbing = false }
        .onChange(of: period) { _ in scrubbed = nil; scrubIdxInSource = nil; isScrubbing = false }
    }

    @ViewBuilder
    private var subReadoutText: some View {
        if subPanel == 1, let m = (scrubbed.flatMap { cache.macdByDate[$0.dateStr] } ?? macdVisible.last) {
            Text("DIF \(Fmt.num(m.dif, digits: 2))  DEA \(Fmt.num(m.dea, digits: 2))")
                .font(.system(size: 10, design: .monospaced)).foregroundStyle(theme.inkSecondary).lineLimit(1)
        } else if subPanel == 2, let r = (scrubbed.flatMap { cache.rsiByDate[$0.dateStr] } ?? rsiVisible.last) {
            let col = r.value >= 70 ? theme.rawRed : (r.value <= 30 ? theme.rawGreen : theme.purple)
            Text("RSI(14) \(Fmt.num(r.value, digits: 1))")
                .font(.system(size: 10.5, weight: .bold, design: .monospaced)).foregroundStyle(col)
        } else if subPanel == 3, let k = (scrubbed.flatMap { cache.kdjByDate[$0.dateStr] } ?? kdjVisible.last) {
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
