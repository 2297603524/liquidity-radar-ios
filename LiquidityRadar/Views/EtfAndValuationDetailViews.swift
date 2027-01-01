import SwiftUI
import Charts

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
