import SwiftUI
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

private final class KlineScrubStore: ObservableObject {
    struct Hit {
        let bar: OHLCVBar
        let visible: Int
        let source: Int?
    }

    @Published var hit: Hit?
    var scrubbedBar: OHLCVBar? { hit?.bar }
    var scrubbedVisibleIndex: Int? { hit?.visible }
    var scrubbedSourceIndex: Int? { hit?.source }
    var lastHapticDate = ""

    func clear() {
        lastHapticDate = ""
        if hit != nil { hit = nil }
    }
}

private final class KlineScrubBox: ObservableObject {
    let store = KlineScrubStore()
}

struct KlineRenderCache {
    let signature = UUID()
    var usedPeriod: KlinePeriod = .daily
    var autoAggregated: Bool = false
    var source: [OHLCVBar] = []
    var visibleBars: [OHLCVBar] = []
    var ma5ByDate: [String: Double] = [:]
    var ma20ByDate: [String: Double] = [:]
    var ma60ByDate: [String: Double] = [:]
    var bollByDate: [String: BollingerPoint] = [:]
    var macdByDate: [String: MACDPoint] = [:]
    var rsiByDate: [String: Double] = [:]
    var kdjByDate: [String: KDJPoint] = [:]
    var sourceIndexByDate: [String: Int] = [:]
    var priceMin: Double = 0
    var priceMax: Double = 1
    var hasVolume: Bool = false
    var maxVolume: Double = 1
    var macdAbsMax: Double = 1
    var earliest: String = ""
    var latest: String = ""
}

/// The inputs retain copy-on-write buffers, so unchanged arrays compare by storage.
private struct KlineInput: Equatable {
    let bars, weekly, monthly: [OHLCVBar]
    let period: KlinePeriod
    let window: KlineWindow
    let ma5, ma20, ma60, boll: Bool
}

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
    @State private var cache = KlineRenderCache()
    @State private var rendered: KlineInput?
    @StateObject private var scrubBox = KlineScrubBox()

    init(
        bars: [OHLCVBar],
        unit: String,
        digits: Int,
        title: String = "",
        weeklyBars: [OHLCVBar] = [],
        monthlyBars: [OHLCVBar] = [],
        isLoadingFullHistory: Bool = false
    ) {
        self.bars = bars
        self.unit = unit
        self.digits = digits
        self.title = title
        self.weeklyBars = weeklyBars
        self.monthlyBars = monthlyBars
        self.isLoadingFullHistory = isLoadingFullHistory
    }

    private var request: KlineInput {
        KlineInput(bars: bars, weekly: weeklyBars, monthly: monthlyBars,
                   period: period, window: window, ma5: showMA5, ma20: showMA20, ma60: showMA60, boll: showBoll)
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
        guard !bars.isEmpty || !weeklyBars.isEmpty || !monthlyBars.isEmpty else {
            return KlineRenderCache()
        }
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

        // 最多绘制 150 根蜡烛（在 iPhone 屏幕宽度下最锐利、无重叠毛刺且 GPU 单帧 <0.6ms）
        let vis: [OHLCVBar]
        if sliced.count <= 150 {
            vis = sliced
        } else {
            let step = Double(sliced.count - 1) / 149.0
            var out: [OHLCVBar] = []
            out.reserveCapacity(150)
            for i in 0..<150 {
                let idx = min(sliced.count - 1, Int((Double(i) * step).rounded()))
                if out.last?.dateStr != sliced[idx].dateStr { out.append(sliced[idx]) }
            }
            if let last = sliced.last, out.last?.dateStr != last.dateStr { out.append(last) }
            vis = out
        }

        guard !Task.isCancelled else { return KlineRenderCache() }
        // Preserve the full warm-up history but retain lookup tables only for drawable candles.
        let visibleDates = Set(vis.map(\.dateStr))
        let closePts = src.closePoints()
        var ma5Map: [String: Double] = [:]
        var ma20Map: [String: Double] = [:]
        var ma60Map: [String: Double] = [:]
        var bollMap: [String: BollingerPoint] = [:]

        if showMA5 {
            for pt in closePts.movingAverage(window: 5) where visibleDates.contains(pt.dateStr) { ma5Map[pt.dateStr] = pt.value }
        }
        if showMA20 {
            for pt in closePts.movingAverage(window: 20) where visibleDates.contains(pt.dateStr) { ma20Map[pt.dateStr] = pt.value }
        }
        if showMA60 {
            for pt in closePts.movingAverage(window: 60) where visibleDates.contains(pt.dateStr) { ma60Map[pt.dateStr] = pt.value }
        }
        if showBoll {
            for bp in closePts.bollingerBands(window: 20, k: 2.0) where visibleDates.contains(bp.dateStr) { bollMap[bp.dateStr] = bp }
        }

        guard !Task.isCancelled else { return KlineRenderCache() }
        var macdMap: [String: MACDPoint] = [:]
        for m in src.macdSeries() where visibleDates.contains(m.dateStr) { macdMap[m.dateStr] = m }

        var rsiMap: [String: Double] = [:]
        for r in src.rsiSeries(period: 14) where visibleDates.contains(r.dateStr) { rsiMap[r.dateStr] = r.value }

        guard !Task.isCancelled else { return KlineRenderCache() }
        var kdjMap: [String: KDJPoint] = [:]
        for k in src.kdjSeries(period: 9) where visibleDates.contains(k.dateStr) { kdjMap[k.dateStr] = k }

        var idxMap: [String: Int] = [:]
        idxMap.reserveCapacity(vis.count)
        for (i, b) in src.enumerated() where visibleDates.contains(b.dateStr) { idxMap[b.dateStr] = i }

        var lo = Double.greatestFiniteMagnitude
        var hi = -Double.greatestFiniteMagnitude
        var maxVol = 0.0
        var macdAbs = 0.0001
        for b in vis {
            if b.low < lo { lo = b.low }
            if b.high > hi { hi = b.high }
            if b.volume > maxVol { maxVol = b.volume }
            if let v = ma5Map[b.dateStr] { lo = min(lo, v); hi = max(hi, v) }
            if let v = ma20Map[b.dateStr] { lo = min(lo, v); hi = max(hi, v) }
            if let v = ma60Map[b.dateStr] { lo = min(lo, v); hi = max(hi, v) }
            if let bp = bollMap[b.dateStr] { lo = min(lo, bp.lower); hi = max(hi, bp.upper) }
            if let m = macdMap[b.dateStr] {
                macdAbs = max(macdAbs, abs(m.hist), abs(m.dif), abs(m.dea))
            }
        }
        if !lo.isFinite || !hi.isFinite || lo > hi { lo = 0; hi = 1 }
        let pad = max((hi - lo) * 0.08, abs(hi) * 0.005, 0.01)

        return KlineRenderCache(
            usedPeriod: usedPeriod,
            autoAggregated: autoAgg,
            source: src,
            visibleBars: vis,
            ma5ByDate: ma5Map,
            ma20ByDate: ma20Map,
            ma60ByDate: ma60Map,
            bollByDate: bollMap,
            macdByDate: macdMap,
            rsiByDate: rsiMap,
            kdjByDate: kdjMap,
            sourceIndexByDate: idxMap,
            priceMin: lo - pad,
            priceMax: hi + pad,
            hasVolume: maxVol > 0,
            maxVolume: max(maxVol, 1.0),
            macdAbsMax: macdAbs * 1.12,
            earliest: monthlyBars.first?.dateStr ?? weeklyBars.first?.dateStr ?? bars.first?.dateStr ?? resolvedM.first?.dateStr ?? resolvedW.first?.dateStr ?? "",
            latest: bars.last?.dateStr ?? weeklyBars.last?.dateStr ?? resolvedW.last?.dateStr ?? ""
        )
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

            // 1. 隔离订阅 scrub 的 OHLCV 抬头读数（长按拖动时仅此小区域 120Hz 刷新）
            if rendered == nil {
                ProgressView().frame(maxWidth: .infinity).frame(height: 48)
            } else {
                KlineHeaderReadout(scrub: scrubBox.store, cache: cache, unit: unit, digits: digits)
                    .frame(minHeight: 48)
            }

            // 2. 主图叠加技术线开关（零弹簧事务，秒切）
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 7) {
                    pillToggle("MA5", active: showMA5, color: theme.accent) { showMA5.toggle() }
                    pillToggle("MA20", active: showMA20, color: theme.orange) { showMA20.toggle() }
                    pillToggle("MA60", active: showMA60, color: theme.purple) { showMA60.toggle() }
                    pillToggle("BOLL", active: showBoll, color: theme.blue) { showBoll.toggle() }
                }
            }

            // 3. 纯 GPU Canvas 蜡烛 K 线主图 + 独立十字准星层（120fps 锁满）
            ZStack {
                CandlestickPlotCanvas(
                    cache: cache,
                    digits: digits,
                    showMA5: showMA5,
                    showMA20: showMA20,
                    showMA60: showMA60,
                    showBoll: showBoll,
                    theme: theme
                )
                .equatable()

                KlineCrosshairOverlay(
                    scrub: scrubBox.store,
                    cache: cache,
                    theme: theme
                )
            }
            .frame(height: 228)

            // 4. 同步副图指标（VOL / MACD / RSI-14 / KDJ）· 纯 GPU Canvas 零掉帧
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    subPanelTab(1, "MACD")
                    subPanelTab(2, "RSI-14")
                    subPanelTab(3, "KDJ")
                    if cache.hasVolume { subPanelTab(0, "成交量") }
                    Spacer()
                    KlineSubReadout(scrub: scrubBox.store, cache: cache, subPanel: subPanel)
                }
                ZStack {
                    KlineSubPlotCanvas(
                        cache: cache,
                        subPanel: subPanel,
                        theme: theme
                    )
                    .equatable()

                    KlineSubCrosshairOverlay(
                        scrub: scrubBox.store,
                        barCount: cache.visibleBars.count,
                        theme: theme
                    )
                }
                .frame(height: 90)
            }
            .padding(10)
            .liquidGlassInset(cornerRadius: 14)

            // 5. 全历史 K 线窗口缩放
            FluidSegmentedBar(
                options: KlineWindow.allCases.map { ($0, $0.rawValue) },
                selection: $window
            )
        }
        .task(id: request) {
            let input = request
            guard rendered != input, !Task.isCancelled else { return }
            let worker = Task.detached(priority: .userInitiated) {
                Self.computeKlineCache(
                    bars: input.bars, weeklyBars: input.weekly, monthlyBars: input.monthly,
                    period: input.period, window: input.window, showMA5: input.ma5,
                    showMA20: input.ma20, showMA60: input.ma60, showBoll: input.boll
                )
            }
            let built = await withTaskCancellationHandler(operation: { await worker.value },
                                                          onCancel: { worker.cancel() })
            guard !Task.isCancelled else { return }
            scrubBox.store.clear()
            cache = built
            rendered = input
        }
        .onChange(of: window) { _ in scrubBox.store.clear() }
        .onChange(of: period) { _ in scrubBox.store.clear() }
    }

    private func pillToggle(_ label: String, active: Bool, color: Color, action: @escaping () -> Void) -> some View {
        Button {
            RadarHaptics.selection()
            action()
        } label: {
            HStack(spacing: 4) {
                Circle().fill(active ? color : theme.inkMuted.opacity(0.4)).frame(width: 6, height: 6)
                Text(label).font(.system(size: 11, weight: .semibold, design: .monospaced)).foregroundStyle(active ? color : theme.inkMuted)
            }
            .padding(.horizontal, 9).padding(.vertical, 4)
            .background(Capsule().fill(active ? color.opacity(0.14) : theme.cardSecondary.opacity(0.75)))
        }
        .buttonStyle(.plain)
    }

    private func subPanelTab(_ idx: Int, _ label: String) -> some View {
        let active = subPanel == idx
        return Button {
            if subPanel != idx {
                RadarHaptics.selection()
                subPanel = idx
            }
        } label: {
            Text(label).font(.system(size: 10.5, weight: .bold, design: .monospaced))
                .foregroundStyle(active ? theme.onAccent : theme.inkMuted)
                .padding(.horizontal, 8.5).padding(.vertical, 4)
                .background(Capsule().fill(active ? theme.accent : theme.cardSecondary))
        }
        .buttonStyle(.plain)
    }
}

