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

