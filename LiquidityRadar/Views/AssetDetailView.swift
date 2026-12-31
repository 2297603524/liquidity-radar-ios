import SwiftUI
import UIKit

struct AssetDetailView: View {
    @EnvironmentObject private var store: MarketStore
    @EnvironmentObject private var router: AppRouter
    @Environment(\.radarTheme) private var theme

    let dest: AssetDestination
    var defaultRange: TimeRange = .y1
    var isStep: Bool = false
    var hidesDock: Bool = true

    @State private var chartStyle: Int = 0 // 0=蜡烛K线(若支持), 1=专业折线
    @State private var fullBundle: FullKlineBundle? = nil
    @State private var isLoadingFull: Bool = false
    @State private var cachedMergedSeries: [TimePoint] = []
    @State private var cachedAssetReport: IndexDynamicReport? = nil
    @State private var cachedDriverReport: IndexDriverReport? = nil
    @State private var cachedQuantDiag: QuantTechDiagnosis? = nil
    @State private var cachedEvaReport: ComprehensiveValuationReport? = nil
    @State private var cachedSeriesHigh: Double? = nil
    @State private var cachedSeriesLow: Double? = nil
    @State private var cachedSeriesPctAll: Double? = nil

    private var linkedEvaItem: EvaItem? {
        guard let items = store.data?.eva.items else { return nil }
        let up = dest.id.uppercased()
        let alias: String
        switch up {
        case "HS300": alias = "SH000300"
        case "NASDAQ": alias = "NDX"
        case "USINX": alias = "SP500"
        default: alias = up
        }
        return items.first { $0.code.uppercased() == alias || $0.code.uppercased() == up }
    }

    private var baseSeries: [TimePoint] { store.series(for: dest.id) }
    private var baseOhlcvBars: [OHLCVBar] { store.ohlcv(for: dest.id) }

    /// 优先使用上市以来全历史 K 线（覆盖创业板2010起 / 沪深300 2005起 / 上证1990起等）
    private var ohlcvBars: [OHLCVBar] {
        if let fb = fullBundle, !fb.daily.isEmpty { return fb.daily }
        return baseOhlcvBars
    }

    private var series: [TimePoint] {
        cachedMergedSeries.isEmpty ? baseSeries : cachedMergedSeries
    }

    private var techSignal: QuantSignalRow? { store.signal(for: dest.id) }
    private var liveQuantDiag: QuantTechDiagnosis? { cachedQuantDiag }
    private var accentColor: Color { theme.semanticColor(dest.accentHex) }
    private var isWatched: Bool { store.isWatched(dest.id) }

    private func recomputeAnalysisAsync(bundle: FullKlineBundle?) async {
        let destCopy = dest
        let baseS = baseSeries
        let baseBars = baseOhlcvBars
        let snap = store.data
        let evaIt = linkedEvaItem
        let result = await Task.detached(priority: .userInitiated) { () -> ([TimePoint], IndexDynamicReport?, IndexDriverReport, QuantTechDiagnosis?, ComprehensiveValuationReport?, Double?, Double?, Double?) in
            let mergedS: [TimePoint]
            if let fb = bundle {
                let extraPts = fb.daily.count >= 50 ? fb.daily.closePoints() : fb.weekly.closePoints()
                if !extraPts.isEmpty {
                    var map = Dictionary(extraPts.map { ($0.dateStr, $0) }, uniquingKeysWith: { _, new in new })
                    for p in baseS { map[p.dateStr] = p }
                    mergedS = map.keys.sorted().compactMap { map[$0] }
                } else {
                    mergedS = baseS
                }
            } else {
                mergedS = baseS
            }
            let activeBars = (bundle?.daily.isEmpty == false) ? (bundle?.daily ?? baseBars) : baseBars
            let diag = DynamicAnalysisEngine.computeInstitutionalTech(bars: activeBars)
            let assetRep = mergedS.isEmpty ? nil : DynamicAnalysisEngine.analyzeAsset(dest: destCopy, series: mergedS, ohlcv: diag?.bars ?? activeBars, snapshot: snap)
            let driverRep = DynamicAnalysisEngine.analyzeIndexDrivers(codeOrId: destCopy.id, name: destCopy.title, snapshot: snap)
            let evaRep = evaIt.map { ValuationDCAEngine.analyze(item: $0, snapshot: snap) }
            var hi: Double? = nil
            var lo: Double? = nil
            for pt in mergedS {
                if hi == nil || pt.value > (hi ?? pt.value) { hi = pt.value }
                if lo == nil || pt.value < (lo ?? pt.value) { lo = pt.value }
            }
            let pctAll = mergedS.latestPercentile()
            return (mergedS, assetRep, driverRep, diag, evaRep, hi, lo, pctAll)
        }.value
        guard !Task.isCancelled else { return }
        cachedMergedSeries = result.0
        cachedAssetReport = result.1
        cachedDriverReport = result.2
        cachedQuantDiag = result.3
        cachedEvaReport = result.4
        cachedSeriesHigh = result.5
        cachedSeriesLow = result.6
        cachedSeriesPctAll = result.7
    }

    private var refLines: [ChartRefLine] {
        if let v = dest.refLine, let lbl = dest.refLabel {
            return [ChartRefLine(value: v, label: lbl, color: theme.inkMuted)]
        }
        return []
    }

    private var defaultComparePeer: String {
        switch dest.id {
        case "gold":       return "realYield"
        case "silver":     return "gold"
        case "oil":        return "dxy"
        case "brent":      return "oil"
        case "natgas":     return "oil"
        case "realYield":  return "gold"
        case "us10":       return "tlt"
        case "tlt":        return "us10"
        case "usSpread":   return "us10"
        case "breakeven":  return "oil"
        case "dxy":        return "eurusd"
        case "eurusd":     return "dxy"
        case "gbpusd":     return "dxy"
        case "audusd":     return "copper"
        case "jpy":        return "us10"
        case "usdcnh":     return "usCnSpread"
        case "hyg":        return "vix"
        case "vix":        return "usINX"
        case "netLiq":     return "nasdaq"
        case "gli":        return "nasdaq"
        case "cli":        return "hs300"
        case "bondCn10":   return "sh000922"
        case "debt":       return "gold"
        case "btc":        return "nasdaq"
        case "nasdaq":     return "btc"
        case "usINX":      return "realYield"
        case "usDJI":      return "usINX"
        case "hkHSI":      return "realYield"
        case "hkHSTECH":   return "realYield"
        case "hs300":      return "hs300Erp"
        case "hs300Erp":   return "hs300"
        case "usCnSpread": return "usdcnh"
        case "margin":     return "hs300"
        case "copper":     return "gold"
        case "copperLme":  return "copper"
        case "copperShfe": return "copper"
        case "goldSilverRatio": return "vix"
        case "copperGoldRatio": return "us10"
        case "goldReserve": return "gold"
        default:           return "hs300"
        }
    }

    private var shareSummary: String {
        let ver = (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "11.0"
        return "【观潮 v\(ver)】\(dest.title)：\(Fmt.num(series.last?.value, digits: dest.digits))\(dest.unit)（\(series.last?.dateStr ?? "")）\n\(dest.summary)"
    }

    var body: some View {
        ScrollView(.vertical, showsIndicators: true) {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(dest.title).font(.system(size: 17, weight: .bold)).foregroundStyle(theme.ink).lineLimit(2)
                            Text(dest.subtitle).font(.system(size: 12.5, weight: .medium)).foregroundStyle(theme.inkMuted)
                        }
                        Spacer()
                        if let pct = series.dayPct {
                            let dir = pct > 0 ? 1 : (pct < 0 ? -1 : 0)
                            let txt = dest.unit == "%" ? "较前日 \(Fmt.signed(series.dayDelta, digits: 2))" : "较前日 \(Fmt.signed(pct, digits: 2, suffix: "%"))"
                            DeltaPill(text: txt, direction: dir)
                        }
                    }

                    if !ohlcvBars.isEmpty {
                        FluidSegmentedBar(options: [(0, "蜡烛K线 + 副图"), (1, "折线分位分析")], selection: $chartStyle)
                    }

                    if !ohlcvBars.isEmpty && chartStyle == 0 {
                        CandlestickChartView(
                            bars: ohlcvBars,
                            unit: dest.unit,
                            digits: dest.digits,
                            title: dest.title,
                            weeklyBars: fullBundle?.weekly ?? [],
                            monthlyBars: fullBundle?.monthly ?? [],
                            isLoadingFullHistory: isLoadingFull
                        )
                    } else {
                        InteractiveSeriesChart(
                            points: series, accentColor: accentColor, unit: dest.unit, digits: dest.digits,
                            defaultRange: defaultRange, referenceLines: refLines, isStep: isStep,
                            height: 260, showIndicators: !isStep, showPeriodStats: true, chartTitle: dest.title
                        )
                    }
                }
                .radarCard()

                HStack(spacing: 8) {
                    quickBtn(icon: isWatched ? "star.fill" : "star", title: isWatched ? "已自选" : "加自选", tint: isWatched ? theme.accent : theme.inkSecondary) {
                        RadarHaptics.light(); store.toggleWatchlist(dest.id)
                    }
                    quickBtn(icon: "bell.badge.plus", title: "设预警", tint: theme.rawRed) {
                        router.presentSheet(.createAlert(assetId: dest.id))
                    }
                    quickBtn(icon: "arrow.left.arrow.right", title: "对比", tint: theme.blue) {
                        router.presentModal(.compareLab(lhs: dest.id, rhs: defaultComparePeer))
                    }
                    quickBtn(icon: "arrow.up.left.and.arrow.down.right", title: "全屏", tint: theme.purple) {
                        router.presentModal(.fullscreenChart(assetId: dest.id))
                    }
                }

                // 实时估值温度 & 智能定投直达卡（当该资产为估值矩阵主流指数时自动显现，结果已后台缓存）
                if let evaIt = linkedEvaItem, let rep = cachedEvaReport {
                    let tCol: Color = rep.stage.tone >= 1 ? theme.rawGreen : (rep.stage.tone == 0 ? theme.accent : theme.rawRed)
                    VStack(alignment: .leading, spacing: 9) {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("实时估值温度与智能定投").font(.system(size: 13.5, weight: .bold)).foregroundStyle(theme.ink)
                                Text("PE \(Fmt.num(evaIt.pe, digits: 1))x (\(Fmt.num(evaIt.pePct, digits: 0))%) · PB \(Fmt.num(evaIt.pb, digits: 2))x · 股息 \(Fmt.num(evaIt.div, digits: 2))%")
                                    .font(.system(size: 10.5, design: .monospaced)).foregroundStyle(theme.inkMuted)
                            }
                            Spacer()
                            VStack(alignment: .trailing, spacing: 1) {
                                Text("\(Fmt.num(rep.temperature, digits: 1))°").font(.system(size: 20, weight: .heavy, design: .monospaced)).foregroundStyle(tCol)
                                Text("\(rep.stage.title) · \(Fmt.num(rep.baseMultiplier, digits: 1))×").font(.system(size: 10, weight: .bold)).foregroundStyle(tCol)
                            }
                        }
                        HStack(spacing: 8) {
                            Button {
                                router.push(.valuationDetail(code: evaIt.code))
                            } label: {
                                Text("估值作战台").font(.system(size: 12, weight: .bold)).foregroundStyle(theme.onAccent)
                                    .frame(maxWidth: .infinity).padding(.vertical, 8)
                                    .background(RoundedRectangle(cornerRadius: 10).fill(theme.accent))
                            }.buttonStyle(.plain)
                            Button {
                                router.push(.dcaSimulator(initialCode: evaIt.code))
                            } label: {
                                Text("智能定投回测").font(.system(size: 12, weight: .bold)).foregroundStyle(theme.blue)
                                    .frame(maxWidth: .infinity).padding(.vertical, 8)
                                    .background(RoundedRectangle(cornerRadius: 10).fill(theme.blue.opacity(0.14)))
                            }.buttonStyle(.plain)
                        }
                    }.radarCard(padding: 13, highlight: true)
                }

                // 实时宏观联动动态研判卡（后台异步计算，滚动与切图零掉帧）
                if let assetRep = cachedAssetReport {
                    IndexDynamicAnalysisCard(report: assetRep)
                }

                // 核心驱动归因卡（「受什么影响最大？」· 实时权重与多空灯 · 点因子直达）
                if let driverRep = cachedDriverReport {
                    IndexDriverAttributionCard(report: driverRep, currentAssetId: dest.id) { linkedId in
                        if linkedId != dest.id {
                            router.push(.assetDetail(id: linkedId))
                        }
                    }
                }

                // 仅使用有效日线。快照信号单独标注。
                if let diag = liveQuantDiag {
                    QuantTechDiagnosisCard(diag: diag, unit: dest.unit, digits: dest.digits,
                        symbol: dest.id, name: dest.title)
                } else if let sig = techSignal {
                    let scoreCol = sig.trendScore >= 65 ? theme.upRed : (sig.trendScore <= 35 ? theme.downGreen : theme.accent)
                    VStack(alignment: .leading, spacing: 9) {
                        HStack {
                            Label("快照信号 · \(sig.date)", systemImage: "cpu.fill")
                                .font(.system(size: 13.5, weight: .bold)).foregroundStyle(theme.accent)
                            Spacer()
                            Text("\(sig.signalTag) · \(sig.trendScore)分")
                                .font(.system(size: 11.5, weight: .bold, design: .monospaced)).foregroundStyle(scoreCol)
                                .padding(.horizontal, 8).padding(.vertical, 3).background(Capsule().fill(scoreCol.opacity(0.15)))
                        }
                        ProgressBarSlim(ratio: Double(sig.trendScore) / 100.0, color: scoreCol).frame(height: 5)
                        HStack(spacing: 0) {
                            diagItem("RSI(14)", Fmt.num(sig.rsi14, digits: 1))
                            diagItem("MACD柱", Fmt.signed(sig.macdHist, digits: 2))
                            diagItem("20日", sig.unit == "%" ? Fmt.signed(sig.chg20d, digits: 2) : Fmt.signed(sig.chg20d, digits: 1, suffix: "%"))
                            diagItem("52W回撤", "\(Fmt.num(sig.dd52w, digits: 1))%")
                            diagItem("夏普", sig.sharpe.map { Fmt.num($0, digits: 2) } ?? "—")
                        }
                    }.radarCard(padding: 13)
                }

                LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                    StatTile(title: "全历史最高", value: Fmt.num(cachedSeriesHigh, digits: dest.digits), suffix: dest.unit)
                    StatTile(title: "全历史最低", value: Fmt.num(cachedSeriesLow, digits: dest.digits), suffix: dest.unit)
                    StatTile(title: "全历史分位", value: cachedSeriesPctAll.map { "\(Fmt.num($0, digits: 1))%" } ?? "—", suffix: "")
                    StatTile(title: "最新日期", value: series.last?.dateStr ?? "—", suffix: "")
                }

                if !dest.summary.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Label("机构信号解读", systemImage: "text.quote").font(.system(size: 14, weight: .bold)).foregroundStyle(accentColor)
                        Text(dest.summary).font(.system(size: 14)).lineSpacing(4).foregroundStyle(theme.inkSecondary)
                    }.frame(maxWidth: .infinity, alignment: .leading).radarCard()
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 10)
            .padding(.bottom, 36)
        }
        .background(AmbientCanvasBackground())
        .navigationTitle(dest.title)
        .navigationBarTitleDisplayMode(.inline)
        .hidesFloatingDock(hidesDock)
        .toolbar {
            ToolbarItemGroup(placement: .navigationBarTrailing) {
                Button {
                    RadarHaptics.light(); store.toggleWatchlist(dest.id)
                } label: { Image(systemName: isWatched ? "star.fill" : "star").foregroundStyle(isWatched ? theme.accent : theme.inkSecondary) }
                .accessibilityLabel(isWatched ? "移出自选" : "加入自选")
                ShareLink(item: shareSummary) { Image(systemName: "square.and.arrow.up").foregroundStyle(theme.inkSecondary) }
            }
        }
        .marketTask(id: dest.id) {
            let mapped = FullHistoryKlineLoader.tencentSymbol(forCatalogId: dest.id)?.sym
            let code = FullHistoryKlineLoader.offlineSymbol(for: dest.id)
            let seed = baseOhlcvBars
            if let code {
                let offline = await Task.detached(priority: .userInitiated) {
                    let local = UniverseDB.shared.fetchKlineBars(symbol: code, limit: 25000)
                    return FullHistoryKlineLoader.combined(FullHistoryKlineLoader.mergeBars(local, seed))
                }.value
                guard !Task.isCancelled else { return }
                fullBundle = offline
            }
            await recomputeAnalysisAsync(bundle: fullBundle)
            guard let mapped, !Task.isCancelled else { return }
            isLoadingFull = true
            let history = await FullHistoryKlineLoader.shared.loadFullHistory(forCatalogId: dest.id, existingBars: ohlcvBars)
            guard !Task.isCancelled else { return }
            let tail: [OHLCVBar] = mapped.hasPrefix("us") ? [] : await UniverseDB.fetchLiveKlineTail(symbol: mapped, market: "CN")
            let loaded = await Task.detached(priority: .utility) {
                tail.isEmpty ? history : FullHistoryKlineLoader.combined(tail, with: history)
            }.value
            guard !Task.isCancelled else { return }
            await recomputeAnalysisAsync(bundle: loaded)
            guard !Task.isCancelled else { return }
            fullBundle = loaded
            isLoadingFull = false
        }
    }

    private func diagItem(_ l: String, _ v: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(l).font(.system(size: 10)).foregroundStyle(theme.inkMuted)
            Text(v).font(.system(size: 12, weight: .bold, design: .monospaced)).monospacedDigit().foregroundStyle(theme.ink).lineLimit(1).minimumScaleFactor(0.75)
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private func quickBtn(icon: String, title: String, tint: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: icon).font(.system(size: 13, weight: .semibold)).foregroundStyle(tint)
                Text(title).font(.system(size: 13, weight: .semibold)).foregroundStyle(theme.ink)
            }
            .frame(maxWidth: .infinity).padding(.vertical, 10)
            .liquidGlassInset(cornerRadius: 13)
        }.buttonStyle(ScalePressStyle())
    }
}

struct StatTile: View {
    @Environment(\.radarTheme) private var theme
    let title: String; let value: String; let suffix: String
    var showChevron: Bool = false

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 4) {
                Text(title).font(.system(size: 11.5, weight: .medium)).foregroundStyle(theme.inkMuted).lineLimit(1)
                Spacer(minLength: 0)
                if showChevron {
                    Image(systemName: "arrow.up.right").font(.system(size: 9.5, weight: .bold)).foregroundStyle(theme.accent.opacity(0.75))
                }
            }
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(value)
                    .font(.system(size: 17, weight: .bold, design: .monospaced))
                    .monospacedDigit()
                    .foregroundStyle(theme.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.72)
                if !suffix.isEmpty { Text(suffix).font(.system(size: 11)).foregroundStyle(theme.inkMuted) }
            }
        }.frame(maxWidth: .infinity, alignment: .leading).radarCard(padding: 13)
    }
}

struct EtfDetailView: View {
    @EnvironmentObject private var router: AppRouter
    @Environment(\.radarTheme) private var theme
    let fund: EtfFund
    var hidesDock: Bool = true

    private let etfSymbol: String
    private let chg1d: Double?
    private let chg5d: Double?
    private let chg20d: Double?
    private let chg60d: Double?
    private let deltaSeries: [TimePoint]
    private let latestPercentile: Double?
    private let seriesMax: Double?
    private let recentHistoryRows: [(date: String, shares: Double, delta: Double?)]

    init(fund: EtfFund, hidesDock: Bool = true) {
        self.fund = fund
        self.hidesDock = hidesDock
        self.etfSymbol = fund.code.hasPrefix("5") ? "sh\(fund.code)" : "sz\(fund.code)"
        self.chg1d = NationalTeamEngine.changeOverDays(series: fund.series, calendarDays: 1)
        self.chg5d = NationalTeamEngine.changeOverDays(series: fund.series, calendarDays: 7, maxToleranceDays: 10)
        self.chg20d = NationalTeamEngine.changeOverDays(series: fund.series, calendarDays: 28, maxToleranceDays: 18)
        self.chg60d = NationalTeamEngine.changeOverDays(series: fund.series, calendarDays: 88, maxToleranceDays: 35)
        self.deltaSeries = NationalTeamEngine.buildDeltaSeries(from: fund.series)
        self.latestPercentile = fund.series.latestPercentile()
        self.seriesMax = fund.series.map(\.value).max()
        let total = fund.series.count
        if total > 0 {
            let start = max(0, total - 25)
            var out: [(String, Double, Double?)] = []
            out.reserveCapacity(total - start)
            for idx in stride(from: total - 1, through: start, by: -1) {
                let pt = fund.series[idx]
                let d: Double? = idx > 0 ? (pt.value - fund.series[idx - 1].value) : nil
                out.append((pt.dateStr, pt.value, d))
            }
            self.recentHistoryRows = out
        } else {
            self.recentHistoryRows = []
        }
    }

    var body: some View {
        ScrollView(.vertical, showsIndicators: true) {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 10) {
                    Text(fund.name).font(.system(size: 18, weight: .bold)).foregroundStyle(theme.ink).lineLimit(2)
                    HStack {
                        Text("\(fund.code) · \(fund.cat)").font(.system(size: 12.5, weight: .semibold, design: .monospaced)).foregroundStyle(theme.inkMuted)
                        Spacer()
                        if let chg = chg20d {
                            DeltaPill(text: "20日 \(Fmt.signed(chg, digits: 2, suffix: "亿份"))", direction: chg > 0 ? 1 : (chg < 0 ? -1 : 0))
                        }
                        Button {
                            RadarHaptics.light()
                            router.push(.universeStockDetail(
                                symbol: etfSymbol, title: fund.name,
                                subtitle: "\(fund.cat) ETF · \(fund.code)",
                                market: "ETF", currency: "¥", price: 0, pct: 0
                            ))
                        } label: {
                            Text("看K线 ›")
                                .font(.system(size: 11.5, weight: .bold))
                                .foregroundStyle(theme.accent)
                                .padding(.horizontal, 8).padding(.vertical, 4)
                                .background(Capsule().fill(theme.accent.opacity(0.14)))
                        }
                        .buttonStyle(.plain)
                    }
                    InteractiveSeriesChart(
                        points: fund.series,
                        accentColor: theme.blue,
                        unit: "亿份",
                        digits: 2,
                        defaultRange: .y3,
                        height: 245,
                        showIndicators: true,
                        showPeriodStats: true,
                        chartTitle: fund.name
                    )
                }.radarCard()

                LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                    StatTile(title: "最新份额", value: Fmt.num(fund.series.last?.value, digits: 2), suffix: "亿份")
                    StatTile(title: "历史分位", value: latestPercentile.map { "\(Fmt.num($0, digits: 1))%" } ?? "—", suffix: "")
                    StatTile(title: "期间最高", value: Fmt.num(seriesMax, digits: 2), suffix: "亿份")
                    StatTile(title: "最新日期", value: fund.series.last?.dateStr ?? "—", suffix: "")
                }

                VStack(alignment: .leading, spacing: 10) {
                    Text("多周期份额增减与单期净申赎（红增绿减）")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(theme.ink)
                    HStack(spacing: 8) {
                        etfDeltaMini("近1日", chg1d)
                        etfDeltaMini("近5日", chg5d)
                        etfDeltaMini("近20日", chg20d)
                        etfDeltaMini("近60日", chg60d)
                    }
                    if deltaSeries.count >= 2 {
                        DivergingBarChart(points: deltaSeries, unit: "亿份", digits: 2, defaultRange: .m3, height: 185)
                    }
                }.radarCard()

                if !recentHistoryRows.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("历史份额明细（最近 \(recentHistoryRows.count) 期）")
                                .font(.system(size: 15, weight: .bold))
                                .foregroundStyle(theme.ink)
                            Spacer()
                            Text("共 \(fund.series.count) 条记录")
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(theme.inkMuted)
                        }
                        HStack {
                            Text("日期").font(.system(size: 11, weight: .semibold)).foregroundStyle(theme.inkMuted)
                            Spacer()
                            Text("总份额(亿份)").font(.system(size: 11, weight: .semibold)).foregroundStyle(theme.inkMuted)
                            Text("较上期").font(.system(size: 11, weight: .semibold)).foregroundStyle(theme.inkMuted).frame(width: 78, alignment: .trailing)
                        }
                        Divider().overlay(theme.hairline)
                        ForEach(Array(recentHistoryRows.enumerated()), id: \.offset) { idx, r in
                            let col: Color = {
                                guard let d = r.delta else { return theme.inkMuted }
                                return d > 0 ? theme.upRed : (d < 0 ? theme.downGreen : theme.inkMuted)
                            }()
                            HStack {
                                Text(r.date).font(.system(size: 12, design: .monospaced)).foregroundStyle(theme.inkSecondary)
                                Spacer()
                                Text(Fmt.num(r.shares, digits: 2)).font(.system(size: 12.5, weight: .semibold, design: .monospaced)).foregroundStyle(theme.ink)
                                Text(r.delta.map { Fmt.signed($0, digits: 2) } ?? "—")
                                    .font(.system(size: 12, weight: .bold, design: .monospaced))
                                    .foregroundStyle(col)
                                    .frame(width: 78, alignment: .trailing)
                            }
                            .padding(.vertical, 3)
                            if idx < recentHistoryRows.count - 1 {
                                Divider().overlay(theme.hairline.opacity(0.5))
                            }
                        }
                    }.radarCard()
                }
            }.padding(.horizontal, 16).padding(.top, 10).padding(.bottom, 36)
        }
        .background(AmbientCanvasBackground())
        .navigationTitle(fund.name)
        .navigationBarTitleDisplayMode(.inline)
        .hidesFloatingDock(hidesDock)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                UniversalWatchStarButton(item: UniversalWatchItem(
                    kind: .etf, key: etfSymbol,
                    title: fund.name, subtitle: "\(fund.cat) · \(fund.code)",
                    market: "ETF", currency: "¥", extraCode: fund.code
                ))
            }
        }
    }

    private func etfDeltaMini(_ label: String, _ val: Double?) -> some View {
        let col: Color = {
            guard let v = val else { return theme.inkMuted }
            return v > 0 ? theme.upRed : (v < 0 ? theme.downGreen : theme.inkSecondary)
        }()
        return VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.system(size: 9.5)).foregroundStyle(theme.inkMuted).lineLimit(1)
            Text(val.map { Fmt.signed($0, digits: 1, suffix: "亿") } ?? "—")
                .font(.system(size: 11.5, weight: .bold, design: .monospaced))
                .foregroundStyle(col)
                .lineLimit(1).minimumScaleFactor(0.72)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 8).padding(.vertical, 7)
        .liquidGlassInset(cornerRadius: 9)
    }
}

struct ValuationDetailView: View {
    @EnvironmentObject private var store: MarketStore
    @EnvironmentObject private var router: AppRouter
    @Environment(\.radarTheme) private var theme
    let item: EvaItem
    var hidesDock: Bool = true
    @State private var metricTab: Int = 0
    @State private var linkedETFs: [CNFundItem] = []
    @State private var latestRegime: AShareMarketRegimeDay? = nil
    @State private var forwardStats: [IndexValuationStatRow] = []
    @State private var cachedDriverReport: IndexDriverReport? = nil
    @State private var cachedPeQuantiles: (q20: Double?, q50: Double?, q80: Double?) = (nil, nil, nil)
    @State private var cachedPbQuantiles: (q20: Double?, q50: Double?, q80: Double?) = (nil, nil, nil)

    private var linkedCatalogId: String? {
        let up = item.code.uppercased()
        let map: [String: String] = [
            "SH000300": "hs300", "SH000001": "sh000001", "SH000510": "sh000510",
            "SH000016": "sh000016", "SZ399001": "sz399001", "SZ399006": "sz399006",
            "SH000688": "sh000688", "SH000698": "sh000698", "BJ899050": "bj899050",
            "SH000905": "sh000905", "SH000852": "sh000852", "SZ399303": "sz399303",
            "SH000922": "sh000922", "SH000993": "sh000993", "SZ399417": "sz399417",
            "SZ399967": "sz399967", "SZ399997": "sz399997", "SH000932": "sh000932",
            "SZ399989": "sz399989", "SH000991": "sh000991", "SZ399975": "sz399975",
            "SZ399986": "sz399986", "SH000819": "sh000819",
            "HKHSI": "hkHSI", "HKHSTECH": "hkHSTECH", "NDX": "nasdaq", "SP500": "usINX"
        ]
        if let cid = map[up], MarketStore.catalogById[cid] != nil { return cid }
        return nil
    }

    private var peSeries: [TimePoint] { store.data?.eva.peHist[item.code] ?? [] }
    private var pbSeries: [TimePoint] { store.data?.eva.pbHist[item.code] ?? [] }
    private var activeSeries: [TimePoint] { metricTab == 0 ? peSeries : pbSeries }

    private var report: ComprehensiveValuationReport {
        ValuationDCAEngine.analyze(item: item, snapshot: store.data)
    }

    private var activeRefs: [ChartRefLine] {
        let q = (metricTab == 0) ? cachedPeQuantiles : cachedPbQuantiles
        var lines: [ChartRefLine] = []
        if let q20 = q.q20 { lines.append(ChartRefLine(value: q20, label: "20%极低 \(Fmt.num(q20, digits: 1))", color: theme.rawGreen)) }
        if let q50 = q.q50 { lines.append(ChartRefLine(value: q50, label: "中位 \(Fmt.num(q50, digits: 1))", color: theme.accent)) }
        if let q80 = q.q80 { lines.append(ChartRefLine(value: q80, label: "80%警戒 \(Fmt.num(q80, digits: 1))", color: theme.rawRed)) }
        return lines
    }

    var body: some View {
        let rep = report
        let has10Y = peSeries.count >= 60
        ScrollView(.vertical, showsIndicators: true) {
            VStack(alignment: .leading, spacing: 14) {
                // 1. 综合估值温度仪表盘 + 方法论 + PE/PB 双分位 + 背离警示
                ValuationTemperatureHeroCard(report: rep)

                // 快捷联动操作栏（加入我的定投计划 + 设温度预警 + 看日K量化 + 定投回测）
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 7), GridItem(.flexible(), spacing: 7)], spacing: 7) {
                    Button {
                        RadarHaptics.medium()
                        DCAPlanStore.shared.addOrUpdatePlan(
                            code: item.code,
                            name: item.name,
                            etfSymbol: rep.profile.primaryEtfSymbol ?? "",
                            baseMonthlyAmount: 2000
                        )
                        store.showToast("已将「\(item.name)」加入我的定投计划（默认 ¥2,000/月）")
                    } label: {
                        Label("加入定投计划", systemImage: "plus.circle.fill")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(theme.onAccent)
                            .frame(maxWidth: .infinity).padding(.vertical, 9)
                            .background(RoundedRectangle(cornerRadius: 11).fill(theme.rawGreen))
                    }.buttonStyle(.plain)

                    Button {
                        router.presentSheet(.createAlert(assetId: item.code))
                    } label: {
                        Label("设温度预警", systemImage: "bell.badge.plus")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(theme.rawRed)
                            .frame(maxWidth: .infinity).padding(.vertical, 9)
                            .background(RoundedRectangle(cornerRadius: 11).fill(theme.rawRed.opacity(0.12)))
                    }.buttonStyle(.plain)

                    Button {
                        router.push(.dcaSimulator(initialCode: item.code))
                    } label: {
                        Label("定投回测/微笑曲线", systemImage: "calendar.badge.clock")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(theme.accent)
                            .frame(maxWidth: .infinity).padding(.vertical, 9)
                            .background(RoundedRectangle(cornerRadius: 11).fill(theme.accent.opacity(0.13)))
                    }.buttonStyle(.plain)

                    if let cid = linkedCatalogId {
                        Button {
                            router.push(.assetDetail(id: cid))
                        } label: {
                            Label("看日K与量化", systemImage: "chart.xyaxis.line")
                                .font(.system(size: 12, weight: .bold))
                                .foregroundStyle(theme.blue)
                                .frame(maxWidth: .infinity).padding(.vertical, 9)
                                .background(RoundedRectangle(cornerRadius: 11).fill(theme.blue.opacity(0.12)))
                        }.buttonStyle(.plain)
                    }
                }

                // 历史同温区间未来 1年/3年 真实胜率实证卡（来自 index_valuation_stats）
                if !forwardStats.isEmpty {
                    HistoricalTempForwardReturnCard(
                        indexName: item.name,
                        currentTemp: rep.temperature,
                        rows: forwardStats
                    )
                }

                // 全市场宽度共振验证条（来自 a_share_market_regime）
                if let rg = latestRegime, (rep.profile.category != .global) {
                    let rCol: Color = rg.pctAboveMa60 <= 25 ? theme.rawGreen : (rg.pctAboveMa60 >= 75 ? theme.rawRed : theme.accent)
                    HStack(spacing: 8) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("A股宽度共振验证 (\(rg.dt))").font(.system(size: 11.5, weight: .bold)).foregroundStyle(theme.ink)
                            Text("站上MA20 \(Fmt.num(rg.pctAboveMa20, digits: 1))% · MA60 \(Fmt.num(rg.pctAboveMa60, digits: 1))% · MA250 \(Fmt.num(rg.pctAboveMa250, digits: 1))%")
                                .font(.system(size: 10.2, design: .monospaced)).foregroundStyle(theme.inkSecondary)
                        }
                        Spacer()
                        Text(rg.regimeTag).font(.system(size: 10.5, weight: .bold)).foregroundStyle(rCol)
                            .padding(.horizontal, 8).padding(.vertical, 3.5)
                            .background(Capsule().fill(rCol.opacity(0.15)))
                    }.radarCard(padding: 11)
                }

                // 1.5 核心驱动归因卡（「受什么影响最大？」· 后台缓存零主线程重算）
                if let driverRep = cachedDriverReport {
                    IndexDriverAttributionCard(
                        report: driverRep,
                        currentAssetId: linkedCatalogId
                    ) { linkedId in
                        router.push(.assetDetail(id: linkedId))
                    }
                }

                // 2. 交互式专属智能定投作战台（预算/频率/风险偏好实时演算 + 止盈方案 + 一键回测）
                InteractiveDCAPlanCard(report: rep, hasTenYearChart: has10Y) {
                    router.push(.dcaSimulator(initialCode: item.code))
                }

                // 3. 6 档全周期「买-持-卖」触发纪律阶梯表
                DCADisciplineLadderCard(report: rep)

                // 4. 博格公式预期年化收益拆解 + 格雷厄姆安全边际 + 四维机构打分
                BogleAndFourDimCard(report: rep)

                // 5. 历史估值分位通道图 + 精密统计带（Z-Score / 7 档分位 / 盈亏比）
                if !peSeries.isEmpty || !pbSeries.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            Text("历史估值分位通道").font(.system(size: 15, weight: .bold)).foregroundStyle(theme.ink)
                            Spacer()
                            FluidSegmentedBar(options: [(0, "PE"), (1, "PB")], selection: $metricTab).frame(width: 118)
                        }
                        InteractiveSeriesChart(
                            points: activeSeries, accentColor: metricTab == 0 ? theme.accent : theme.blue,
                            unit: "x", digits: 2, defaultRange: .y5, referenceLines: activeRefs,
                            height: 250, showIndicators: true, showPeriodStats: true, chartTitle: "\(item.name) \(metricTab == 0 ? "PE" : "PB")"
                        )
                    }.radarCard()

                    if let band = (metricTab == 0 ? (rep.peBand ?? rep.pbBand) : (rep.pbBand ?? rep.peBand)) {
                        ValuationBandStatsCard(band: band)
                    }
                } else {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("实时多维估值锚快照").font(.system(size: 14, weight: .bold)).foregroundStyle(theme.ink)
                        Text("PE 观测 \(item.peAsOf ?? "日期未提供") · PE 曲线至 \(peSeries.last?.dateStr ?? "—") · PB 曲线至 \(pbSeries.last?.dateStr ?? "—")")
                            .font(.system(size: 12.5)).foregroundStyle(theme.inkSecondary).lineSpacing(3.2)
                    }.frame(maxWidth: .infinity, alignment: .leading).radarCard()
                }

                // 6. 实盘场内主力跟踪 ETF / 场外精准指数基金直达卡
                LinkedETFsCard(indexName: item.name, etfs: linkedETFs, otcFunds: rep.profile.otcFunds) { etf in
                    router.push(.universeStockDetail(
                        symbol: etf.symbol, title: etf.name,
                        subtitle: "\(etf.fundType) \(etf.code) · 跟踪 \(item.name)",
                        market: "ETF", currency: "¥", price: etf.price, pct: etf.pct
                    ))
                }

                // 7. 基础核心财务指标 4 宫格
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                    StatTile(title: "市盈率 PE-TTM", value: rep.hasPeDistortion ? "失真" : Fmt.num(item.pe, digits: 2), suffix: rep.hasPeDistortion ? "" : "倍")
                    StatTile(title: "市净率 PB", value: Fmt.num(item.pb, digits: 2), suffix: "倍")
                    StatTile(title: "净资产收益率 ROE", value: Fmt.num(item.roe, digits: 2), suffix: "%")
                    StatTile(title: "股息率 Dividend", value: Fmt.num(item.div, digits: 2), suffix: "%")
                }

                // 8. 专属风控与避坑指南
                ValuationRiskChecklistCard(warnings: rep.riskWarnings)
            }.padding(.horizontal, 16).padding(.top, 10).padding(.bottom, 36)
        }
        .background(AmbientCanvasBackground())
        .navigationTitle(item.name)
        .navigationBarTitleDisplayMode(.inline)
        .hidesFloatingDock(hidesDock)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                UniversalWatchStarButton(item: UniversalWatchItem(
                    kind: .valuation, key: item.code, title: item.name,
                    subtitle: "\(item.code) · PE \(Fmt.num(item.pe, digits: 1))",
                    market: "EVA", currency: "", extraCode: item.code
                ))
            }
        }
        .marketTask(id: item.code) {
            let target = item
            let snap = store.data
            let peS = peSeries
            let pbS = pbSeries
            let (funds, reg, fStats, drv, peQ, pbQ) = await Task.detached(priority: .userInitiated) {
                let peQRes: (Double?, Double?, Double?) = peS.count >= 10
                    ? (peS.quantile(0.2), peS.quantile(0.5), peS.quantile(0.8)) : (nil, nil, nil)
                let pbQRes: (Double?, Double?, Double?) = pbS.count >= 10
                    ? (pbS.quantile(0.2), pbS.quantile(0.5), pbS.quantile(0.8)) : (nil, nil, nil)
                return (
                    ValuationDCAEngine.resolveETFs(for: target),
                    UniverseDB.shared.fetchMarketRegimeHistory(limit: 1).first,
                    UniverseDB.shared.fetchIndexValuationStats(code: target.code),
                    DynamicAnalysisEngine.analyzeIndexDrivers(codeOrId: target.code, name: target.name, snapshot: snap),
                    peQRes,
                    pbQRes
                )
            }.value
            guard !Task.isCancelled else { return }
            linkedETFs = funds
            latestRegime = reg
            forwardStats = fStats
            cachedDriverReport = drv
            cachedPeQuantiles = peQ
            cachedPbQuantiles = pbQ
        }
        .onAppear {
            if rep.hasPeDistortion && !pbSeries.isEmpty {
                metricTab = 1
            }
        }
    }
}
