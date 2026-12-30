import SwiftUI

// MARK: - 观潮 v12.1 国家队宽基 ETF 份额实时与历史追踪终端（12 大核心宽基 ETF + 历史走势 + 净申赎柱状图 + 季报重仓辅栏）

struct NationalTeamView: View {
    @EnvironmentObject private var store: MarketStore
    @EnvironmentObject private var router: AppRouter
    @Environment(\.radarTheme) private var theme

    var initialTab: Int = 0
    var hidesDock: Bool = true

    @State private var tab: Int = 0                 // 0=份额走势, 1=12只明细, 2=季报重仓股
    @State private var categoryFilter: String = "全部12只"
    @State private var etfSortMode: Int = 0         // 0=总份额↓, 1=20日增减↓, 2=5日增减↓, 3=1日增减↓

    // ETF 份额实时与快照状态
    @State private var liveShares: [String: LiveETFShareSnapshot] = [:]
    @State private var fundSnapshots: [String: CNFundItem] = [:]
    @State private var isLoadingETF: Bool = false

    // 季报重仓股辅栏（按需加载，不拖慢首屏）
    @State private var holdings: [NationalTeamHoldingItem] = []
    @State private var holdingGroupFilter: String = "全部"
    @State private var query: String = ""
    @State private var sortMode: Int = 0
    @State private var isLoadingHoldings: Bool = false
    @State private var didInit: Bool = false
    @State private var cachedRows: [NationalTeamETFComputedRow] = []
    @State private var cachedAllAgg: NationalTeamAggregateStats? = nil
    @State private var cachedActiveAgg: NationalTeamAggregateStats? = nil
    @State private var cachedCatSummaries: [NationalTeamCategorySummary] = []

    private var etfComputeKey: String {
        let baseDate = store.data?.capital.etf.updated ?? ""
        let baseCnt = store.data?.capital.etf.funds.count ?? 0
        let liveCnt = liveShares.count
        let liveStamp = liveShares.values.map(\.updatedDate).max() ?? ""
        let snapCnt = fundSnapshots.count
        let qCnt = NationalTeamEngine.coreBroadETFs.reduce(0) { $0 + (store.liveQuote(for: $1.symbol) != nil ? 1 : 0) }
        return "\(baseDate)|\(baseCnt)|\(liveCnt)|\(liveStamp)|\(snapCnt)|\(qCnt)|\(categoryFilter)"
    }

    private let tabs: [(Int, String)] = [
        (0, "份额走势"),
        (1, "12只明细"),
        (2, "季报重仓股")
    ]

    private let holdingGroups: [String] = ["全部", "中央汇金", "证金公司", "国新/诚通", "梧桐树"]

    private var computedRows: [NationalTeamETFComputedRow] {
        if !cachedRows.isEmpty { return cachedRows }
        let baseFunds = store.data?.capital.etf.funds ?? []
        var quotesMap: [String: LiveQuotePatch] = [:]
        for etf in NationalTeamEngine.coreBroadETFs {
            if let q = store.liveQuote(for: etf.symbol) {
                quotesMap[etf.symbol] = q
            }
        }
        return NationalTeamEngine.computeRows(
            baseFunds: baseFunds,
            liveShares: liveShares,
            liveQuotes: quotesMap,
            dbSnapshots: fundSnapshots
        )
    }

    private var sortedETFRows: [NationalTeamETFComputedRow] {
        let rows = computedRows.filter { categoryFilter == "全部12只" || $0.core.indexLabel == categoryFilter }
        switch etfSortMode {
        case 1:
            return rows.sorted { ($0.chg20d ?? -1e9) > ($1.chg20d ?? -1e9) }
        case 2:
            return rows.sorted { ($0.chg5d ?? -1e9) > ($1.chg5d ?? -1e9) }
        case 3:
            return rows.sorted { ($0.chg1d ?? -1e9) > ($1.chg1d ?? -1e9) }
        default:
            return rows.sorted { $0.latestSharesYi > $1.latestSharesYi }
        }
    }

    private var filteredHoldings: [NationalTeamHoldingItem] {
        let base = holdings.filter { item in
            let matchGroup = (holdingGroupFilter == "全部") || (item.group.rawValue == holdingGroupFilter)
            return matchGroup && PinyinHelper.matches(query: query, name: item.name, code: item.code, extra: item.holderName)
        }
        switch sortMode {
        case 1:
            return base.sorted { $0.freeRatioPct > $1.freeRatioPct }
        case 2:
            return base.sorted { a, b in
                let pa = (a.changeTag == "新进" ? 3 : (a.changeTag == "增持" ? 2 : (a.changeTag == "不变" ? 1 : 0)))
                let pb = (b.changeTag == "新进" ? 3 : (b.changeTag == "增持" ? 2 : (b.changeTag == "不变" ? 1 : 0)))
                return pa != pb ? pa > pb : a.estMvYi > b.estMvYi
            }
        default:
            return base.sorted { $0.estMvYi > $1.estMvYi }
        }
    }

    var body: some View {
        let rows = cachedRows.isEmpty ? computedRows : cachedRows
        let allAgg = cachedAllAgg ?? NationalTeamEngine.computeAggregate(rows: rows, categoryFilter: "全部12只")
        let activeAgg = cachedActiveAgg ?? (categoryFilter == "全部12只" ? allAgg : NationalTeamEngine.computeAggregate(rows: rows, categoryFilter: categoryFilter))
        let catSummaries = cachedCatSummaries.isEmpty ? NationalTeamEngine.computeCategorySummaries(rows: rows) : cachedCatSummaries

        ScrollView(.vertical, showsIndicators: true) {
            VStack(alignment: .leading, spacing: 14) {
                heroSummaryCard(agg: allAgg)

                FluidSegmentedBar(options: tabs, selection: $tab)

                if tab == 0 {
                    shareTrendSection(agg: activeAgg, catSummaries: catSummaries)
                } else if tab == 1 {
                    etfDetailListSection
                } else {
                    holdingsListSection
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 10)
            .padding(.bottom, hidesDock ? 36 : 98)
        }
        .marketTask(id: etfComputeKey) {
            let baseFunds = store.data?.capital.etf.funds ?? []
            var quotesMap: [String: LiveQuotePatch] = [:]
            for etf in NationalTeamEngine.coreBroadETFs {
                if let q = store.liveQuote(for: etf.symbol) {
                    quotesMap[etf.symbol] = q
                }
            }
            let liveCopy = liveShares
            let snapCopy = fundSnapshots
            let catCopy = categoryFilter
            let built = await Task.detached(priority: .userInitiated) {
                let r = NationalTeamEngine.computeRows(
                    baseFunds: baseFunds,
                    liveShares: liveCopy,
                    liveQuotes: quotesMap,
                    dbSnapshots: snapCopy
                )
                let allA = NationalTeamEngine.computeAggregate(rows: r, categoryFilter: "全部12只")
                let actA = catCopy == "全部12只" ? allA : NationalTeamEngine.computeAggregate(rows: r, categoryFilter: catCopy)
                let cats = NationalTeamEngine.computeCategorySummaries(rows: r)
                return (r, allA, actA, cats)
            }.value
            guard !Task.isCancelled else { return }
            cachedRows = built.0
            cachedAllAgg = built.1
            cachedActiveAgg = built.2
            cachedCatSummaries = built.3
        }
        .refreshable {
            await loadETFData(force: true)
            if tab == 2 {
                await loadHoldingsData(force: true)
            }
        }
        .background(AmbientCanvasBackground())
        .navigationTitle("国家队 ETF 份额")
        .navigationBarTitleDisplayMode(.large)
        .hidesFloatingDock(hidesDock)
        .onAppear {
            if !didInit {
                didInit = true
                tab = min(max(initialTab, 0), 2)
            }
        }
        .onChange(of: tab) { newTab in
            if newTab == 2 && holdings.isEmpty && !isLoadingHoldings {
                Task { await loadHoldingsData(force: false) }
            }
        }
        .marketTask(id: 0) {
            await loadETFData(force: false)
            if tab == 2 && holdings.isEmpty {
                await loadHoldingsData(force: false)
            }
        }
    }

    // MARK: - 数据加载（全部异步后台执行，零主线程 SQLite 查询）

    private func loadETFData(force: Bool) async {
        guard !isLoadingETF else { return }
        isLoadingETF = true
        defer { isLoadingETF = false }

        async let liveTask = NationalTeamEngine.fetchLiveETFShares()
        async let quotesTask: Void = store.refreshLiveBatchQuotes(
            symbols: NationalTeamEngine.coreBroadETFs.map { ($0.symbol, "ETF") },
            force: force
        )
        let snapshots = await Task.detached(priority: .utility) {
            var map: [String: CNFundItem] = [:]
            for etf in NationalTeamEngine.coreBroadETFs {
                map[etf.code] = UniverseDB.shared.queryCNFunds(query: etf.code, limit: 10).first { $0.code == etf.code }
            }
            return map
        }.value

        let liveMap = await liveTask
        _ = await quotesTask
        guard !Task.isCancelled else { return }
        fundSnapshots = snapshots
        if !liveMap.isEmpty {
            liveShares = liveMap
        }
        if force {
            store.showToast(liveMap.isEmpty ? "暂未获取到最新实时份额，已展示云端历史" : "已刷新 \(liveMap.count)/12 只国家队 ETF 实时份额")
        }
    }

    private func loadHoldingsData(force: Bool) async {
        guard !isLoadingHoldings else { return }
        isLoadingHoldings = true
        defer { isLoadingHoldings = false }
        let list = await NationalTeamEngine.fetchLiveNationalTeamHoldings()
        guard !Task.isCancelled else { return }
        holdings = list
        if force {
            store.showToast(list.isEmpty ? "暂未获取到披露持仓，请稍后重试" : "已刷新季报重仓股披露")
        }
    }

    // MARK: - 顶部总览英雄卡

    private func heroSummaryCard(agg: NationalTeamAggregateStats) -> some View {
        let chg20Col = (agg.chg20dYi ?? 0) >= 0 ? theme.upRed : theme.downGreen
        let flowCol = (agg.estFlow20dYi ?? 0) >= 0 ? theme.upRed : theme.downGreen
        let statusText = agg.liveCount > 0
            ? "实时联网 \(agg.liveCount)/\(agg.etfCount) · \(agg.latestDate)"
            : "云端历史 · \(agg.latestDate)"

        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Image(systemName: "shield.lefthalf.filled")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(theme.upRed)
                        Text("国家队宽基 ETF 份额总览")
                            .font(.system(size: 15.5, weight: .bold))
                            .foregroundStyle(theme.ink)
                    }
                    Text(statusText)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(agg.liveCount > 0 ? theme.upRed : theme.inkMuted)
                }
                Spacer()
                Button {
                    RadarHaptics.light()
                    Task {
                        await loadETFData(force: true)
                        if tab == 2 { await loadHoldingsData(force: true) }
                    }
                } label: {
                    if isLoadingETF {
                        ProgressView().controlSize(.small)
                    } else {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 13.5, weight: .bold))
                            .foregroundStyle(theme.accent)
                            .frame(width: 32, height: 32)
                            .liquidGlassBubble()
                    }
                }
                .buttonStyle(.plain)
            }

            HStack(spacing: 8) {
                statMini("12只总份额", "\(Fmt.num(agg.totalSharesYi, digits: 1))亿份", theme.ink)
                statMini("估算总规模", agg.totalAumYi > 0 ? "\(Fmt.num(agg.totalAumYi / 10000.0, digits: 2))万亿" : "—", theme.blue)
                statMini(
                    "20日净申赎",
                    agg.chg20dYi.map { Fmt.signed($0, digits: 1, suffix: "亿") } ?? "—",
                    chg20Col
                )
                statMini(
                    "20日估算流",
                    agg.estFlow20dYi.map { Fmt.signed($0, digits: 0, suffix: "亿") } ?? "—",
                    flowCol
                )
            }

            Text("追踪中央汇金系 12 只核心宽基 ETF 官方总份额（沪市 8 只含上交所日频历史，深市 4 只含季报+每日实时累积）；总份额含全市场申赎。")
                .font(.caption)
                .foregroundStyle(theme.inkMuted)
                .lineSpacing(2)
        }
        .radarCard(padding: 14, highlight: true)
    }

    // MARK: - 宽基分类筛选胶囊（Tab 0 / Tab 1 共用）

    private var categoryFilterBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 7) {
                ForEach(NationalTeamEngine.categories, id: \.self) { cat in
                    let active = categoryFilter == cat
                    Button {
                        RadarHaptics.selection()
                        categoryFilter = cat
                    } label: {
                        Text(cat)
                            .font(.system(size: 12, weight: active ? .bold : .medium))
                            .foregroundStyle(active ? theme.onAccent : theme.inkSecondary)
                            .padding(.horizontal, 11.5).padding(.vertical, 6.5)
                            .background(Capsule().fill(active ? theme.accent : theme.cardSecondary))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    // MARK: - Tab 0: 国家队 ETF 总份额历史走势 + 净申赎柱状图 + 6 大宽基占比

    @ViewBuilder
    private func shareTrendSection(agg: NationalTeamAggregateStats, catSummaries: [NationalTeamCategorySummary]) -> some View {
        categoryFilterBar

        // 1. 合计总份额历史曲线
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(categoryFilter) 合计总份额历史走势")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(theme.ink)
                    Text("最新 \(Fmt.num(agg.totalSharesYi, digits: 2)) 亿份 · 历史分位 \(agg.percentile.map { "\(Fmt.num($0, digits: 1))%" } ?? "—")")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(theme.inkMuted)
                }
                Spacer()
                if let c20 = agg.chg20dYi {
                    DeltaPill(text: "20日 \(Fmt.signed(c20, digits: 1, suffix: "亿"))", direction: c20 > 0 ? 1 : (c20 < 0 ? -1 : 0))
                }
            }

            if agg.totalSharesSeries.count >= 2 {
                InteractiveSeriesChart(
                    points: agg.totalSharesSeries,
                    accentColor: theme.upRed,
                    unit: "亿份",
                    digits: 1,
                    defaultRange: .y3,
                    height: 235,
                    showIndicators: true,
                    showPeriodStats: true,
                    chartTitle: "\(categoryFilter) 总份额"
                )
            } else {
                Text("正在加载国家队 ETF 历史份额曲线…")
                    .font(.footnote)
                    .foregroundStyle(theme.inkMuted)
                    .padding(.vertical, 20)
            }
        }
        .radarCard()

        // 2. 多周期增减速览 + 单期净申赎柱状图
        VStack(alignment: .leading, spacing: 10) {
            Text("各周期份额增减与单期净申赎（红增绿减）")
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(theme.ink)

            HStack(spacing: 8) {
                deltaMini("近1日", agg.chg1dYi)
                deltaMini("近5日", agg.chg5dYi)
                deltaMini("近20日", agg.chg20dYi)
                deltaMini("近60日", agg.chg60dYi)
            }

            if agg.deltaSeries.count >= 2 {
                DivergingBarChart(
                    points: agg.deltaSeries,
                    unit: "亿份",
                    digits: 2,
                    defaultRange: .m3,
                    height: 185
                )
            }
        }
        .radarCard()

        // 3. 6 大宽基板块份额分布对比（点击切筛选）
        if !catSummaries.isEmpty {
            let maxShares = max(catSummaries.map(\.totalSharesYi).max() ?? 1.0, 1.0)
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("6 大宽基 ETF 份额分布（点选筛选走势）")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(theme.ink)
                    Spacer()
                    Button {
                        RadarHaptics.light()
                        tab = 1
                    } label: {
                        Text("看12只明细 ›")
                            .font(.system(size: 11.5, weight: .bold))
                            .foregroundStyle(theme.accent)
                    }
                }

                VStack(spacing: 10) {
                    ForEach(catSummaries) { item in
                        let isSelected = categoryFilter == item.category
                        let barCol = (item.chg20dYi ?? 0) >= 0 ? theme.upRed : theme.downGreen
                        Button {
                            RadarHaptics.selection()
                            categoryFilter = isSelected ? "全部12只" : item.category
                        } label: {
                            VStack(alignment: .leading, spacing: 5) {
                                HStack(spacing: 6) {
                                    Text(item.category)
                                        .font(.system(size: 13.5, weight: .bold))
                                        .foregroundStyle(isSelected ? theme.accent : theme.ink)
                                    Text("\(item.etfCount)只 · 占\(Fmt.num(item.shareRatioPct, digits: 1))%")
                                        .font(.system(size: 10.5, design: .monospaced))
                                        .foregroundStyle(theme.inkMuted)
                                    Spacer()
                                    Text("\(Fmt.num(item.totalSharesYi, digits: 1))亿份")
                                        .font(.system(size: 13, weight: .bold, design: .monospaced))
                                        .foregroundStyle(theme.ink)
                                    if let c20 = item.chg20dYi {
                                        Text(Fmt.signed(c20, digits: 1, suffix: "亿"))
                                            .font(.system(size: 11, weight: .bold, design: .monospaced))
                                            .foregroundStyle(barCol)
                                            .frame(minWidth: 54, alignment: .trailing)
                                    }
                                }
                                ProgressBarSlim(ratio: item.totalSharesYi / maxShares, color: isSelected ? theme.accent : barCol)
                                    .frame(height: 5)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .radarCard()
        }
    }

    // MARK: - Tab 1: 12 只国家队核心 ETF 明细列表（点击进入单只历史份额详情页）

    @ViewBuilder
    private var etfDetailListSection: some View {
        categoryFilterBar

        HStack(spacing: 7) {
            ForEach([(0, "总份额↓"), (1, "20日增减↓"), (2, "5日增减↓"), (3, "1日增减↓")], id: \.0) { mode, label in
                let active = etfSortMode == mode
                Button {
                    RadarHaptics.selection()
                    etfSortMode = mode
                } label: {
                    Text(label)
                        .font(.system(size: 11.5, weight: active ? .bold : .medium))
                        .foregroundStyle(active ? theme.onAccent : theme.inkSecondary)
                        .padding(.horizontal, 10).padding(.vertical, 5.5)
                        .background(Capsule().fill(active ? theme.blue : theme.cardSecondary))
                }
                .buttonStyle(.plain)
            }
            Spacer()
        }

        LazyVStack(spacing: 9) {
            ForEach(sortedETFRows) { row in
                let etf = row.core
                let watchItem = UniversalWatchItem(
                    kind: .etf, key: etf.symbol, title: etf.name,
                    subtitle: "国家队宽基 ETF · \(etf.indexLabel) (\(etf.code))",
                    market: "ETF", currency: "¥", extraCode: etf.code
                )
                let trendCol = (row.chg20d ?? 0) >= 0 ? theme.upRed : theme.downGreen

                HStack(spacing: 8) {
                    Button {
                        router.push(.etfDetail(code: etf.code))
                    } label: {
                        VStack(alignment: .leading, spacing: 7) {
                            HStack(spacing: 6) {
                                Text(etf.name)
                                    .font(.system(size: 14, weight: .bold))
                                    .foregroundStyle(theme.ink)
                                    .lineLimit(1)
                                Text(etf.code)
                                    .font(.system(size: 10.5, design: .monospaced))
                                    .foregroundStyle(theme.inkMuted)
                                Text(etf.indexLabel)
                                    .font(.system(size: 9.5, weight: .bold))
                                    .foregroundStyle(theme.blue)
                                    .padding(.horizontal, 5.5).padding(.vertical, 1.5)
                                    .background(Capsule().fill(theme.blue.opacity(0.14)))
                                Spacer(minLength: 4)
                                if row.price > 0 {
                                    Text("¥\(Fmt.num(row.price, digits: 3))")
                                        .font(.system(size: 12.5, weight: .bold, design: .monospaced))
                                        .foregroundStyle(theme.ink)
                                    DeltaPill(text: Fmt.signed(row.pct, digits: 2, suffix: "%"), direction: row.pct >= 0 ? 1 : -1)
                                }
                            }

                            HStack(spacing: 8) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("\(Fmt.num(row.latestSharesYi, digits: 2)) 亿份")
                                        .font(.system(size: 16, weight: .bold, design: .monospaced))
                                        .foregroundStyle(theme.ink)
                                    Text("\(etf.frequencyHint) · 规模约 \(Fmt.num(row.estAumYi, digits: 0))亿 · \(row.latestDate)")
                                        .font(.system(size: 10, design: .monospaced))
                                        .foregroundStyle(theme.inkMuted)
                                        .lineLimit(1)
                                }
                                Spacer(minLength: 4)
                                if row.series.count >= 2 {
                                    SparklineChart(points: row.series, color: trendCol)
                                        .equatable()
                                        .frame(width: 68, height: 28)
                                }
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundStyle(theme.inkMuted.opacity(0.6))
                            }

                            HStack(spacing: 10) {
                                inlineDelta("1日", row.chg1d)
                                inlineDelta("5日", row.chg5d)
                                inlineDelta("20日", row.chg20d)
                                inlineDelta("60日", row.chg60d)
                                Spacer()
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                    UniversalWatchStarButton(item: watchItem)
                }
                .radarCard(padding: 12)
            }
        }
    }

    // MARK: - Tab 2: 季报十大流通股东披露（辅助参考）

    @ViewBuilder
    private var holdingsListSection: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 7) {
                ForEach(holdingGroups, id: \.self) { g in
                    let active = holdingGroupFilter == g
                    Button {
                        RadarHaptics.selection()
                        holdingGroupFilter = g
                    } label: {
                        Text(g)
                            .font(.system(size: 12, weight: active ? .bold : .medium))
                            .foregroundStyle(active ? theme.onAccent : theme.inkSecondary)
                            .padding(.horizontal, 11).padding(.vertical, 6)
                            .background(Capsule().fill(active ? theme.accent : theme.cardSecondary))
                    }
                    .buttonStyle(.plain)
                }
            }
        }

        HStack(spacing: 8) {
            HStack(spacing: 7) {
                Image(systemName: "magnifyingglass").font(.system(size: 13)).foregroundStyle(theme.inkMuted)
                TextField("搜国家队季报重仓股（代码/名称/拼音）", text: $query)
                    .font(.system(size: 13)).foregroundStyle(theme.ink)
                    .autocorrectionDisabled().textInputAutocapitalization(.never)
                if !query.isEmpty {
                    Button { query = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(theme.inkMuted) }
                }
            }
            .padding(.horizontal, 11).padding(.vertical, 9)
            .liquidGlassInset(cornerRadius: 12)

            Menu {
                Button("按估算市值↓") { sortMode = 0 }
                Button("按占流通比↓") { sortMode = 1 }
                Button("新进/增持优先") { sortMode = 2 }
            } label: {
                Image(systemName: "arrow.up.arrow.down")
                    .font(.system(size: 13.5, weight: .bold))
                    .foregroundStyle(theme.accent)
                    .frame(width: 38, height: 38)
                    .liquidGlassInset(cornerRadius: 11)
            }
        }

        let list = filteredHoldings
        if isLoadingHoldings && list.isEmpty {
            RadarLoadingSkeletonView(rows: 5, message: "正在拉取中央汇金/证金/国新最新季报十大流通股东…")
        } else if holdings.isEmpty {
            RadarEmptyStateView(icon: "arrow.clockwise", title: "暂未获取到披露持仓", message: "请检查网络或稍后重试。", primaryTitle: "重新加载") {
                Task { await loadHoldingsData(force: true) }
            }
        } else if list.isEmpty {
            RadarEmptyStateView(icon: "magnifyingglass", title: "暂无匹配的季报持仓", message: "可清空搜索词或切换机构分栏。", primaryTitle: "清空搜索") {
                query = ""
            }
        } else {
            LazyVStack(spacing: 9) {
                ForEach(list) { item in
                    let tagCol: Color = {
                        switch item.changeTag {
                        case "新进", "增持": return theme.upRed
                        case "减持": return theme.downGreen
                        default: return theme.inkMuted
                        }
                    }()
                    let watchItem = UniversalWatchItem(
                        kind: .stock, key: item.symbol, title: item.name,
                        subtitle: "国家队(\(item.group.rawValue))重仓 · \(item.code)",
                        market: "CN", currency: "¥", extraCode: item.code
                    )

                    HStack(spacing: 8) {
                        Button {
                            let live = store.liveQuote(for: item.symbol)
                            router.push(.universeStockDetail(
                                symbol: item.symbol, title: item.name,
                                subtitle: "\(item.group.rawValue)重仓 \(item.code) · 占流通 \(Fmt.num(item.freeRatioPct, digits: 2))%",
                                market: "CN", currency: "¥", price: live?.price ?? 0, pct: live?.pct ?? 0
                            ))
                        } label: {
                            VStack(alignment: .leading, spacing: 5.5) {
                                HStack(spacing: 6) {
                                    Text(item.name).font(.system(size: 14.5, weight: .bold)).foregroundStyle(theme.ink)
                                    Text(item.code).font(.system(size: 11, design: .monospaced)).foregroundStyle(theme.inkMuted)
                                    Text(item.group.rawValue)
                                        .font(.system(size: 9.5, weight: .bold))
                                        .foregroundStyle(theme.accent)
                                        .padding(.horizontal, 6).padding(.vertical, 1.5)
                                        .background(Capsule().fill(theme.accent.opacity(0.14)))
                                    Text(item.changeTag)
                                        .font(.system(size: 9.5, weight: .bold))
                                        .foregroundStyle(tagCol)
                                        .padding(.horizontal, 6).padding(.vertical, 1.5)
                                        .background(Capsule().fill(tagCol.opacity(0.14)))
                                    Spacer()
                                    if item.estMvYi > 0 {
                                        Text("约\(Fmt.num(item.estMvYi, digits: 1))亿")
                                            .font(.system(size: 13.5, weight: .bold, design: .monospaced))
                                            .foregroundStyle(theme.upRed)
                                    }
                                }
                                HStack {
                                    Text("持股 \(Fmt.num(item.holdSharesYi, digits: 2))亿股 · 占流通 \(Fmt.num(item.freeRatioPct, digits: 2))%")
                                        .font(.system(size: 11, design: .monospaced))
                                        .foregroundStyle(theme.inkSecondary)
                                    Spacer()
                                    Text(item.reportDate)
                                        .font(.system(size: 10, design: .monospaced))
                                        .foregroundStyle(theme.inkMuted)
                                }
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)

                        UniversalWatchStarButton(item: watchItem)
                    }
                    .radarCard(padding: 12)
                }
            }
        }
    }

    // MARK: - 小组件

    private func statMini(_ t: String, _ v: String, _ col: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(t).font(.system(size: 9.5)).foregroundStyle(theme.inkMuted).lineLimit(1)
            Text(v).font(.system(size: 11.5, weight: .bold, design: .monospaced)).foregroundStyle(col).lineLimit(1).minimumScaleFactor(0.72)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 8).padding(.vertical, 7)
        .liquidGlassInset(cornerRadius: 9)
    }

    private func deltaMini(_ label: String, _ val: Double?) -> some View {
        let col: Color = {
            guard let v = val else { return theme.inkMuted }
            return v > 0 ? theme.upRed : (v < 0 ? theme.downGreen : theme.inkSecondary)
        }()
        let txt = val.map { Fmt.signed($0, digits: 1, suffix: "亿") } ?? "—"
        return statMini(label, txt, col)
    }

    private func inlineDelta(_ label: String, _ val: Double?) -> some View {
        let col: Color = {
            guard let v = val else { return theme.inkMuted }
            return v > 0 ? theme.upRed : (v < 0 ? theme.downGreen : theme.inkMuted)
        }()
        let txt = val.map { Fmt.signed($0, digits: 1) } ?? "—"
        return HStack(spacing: 2.5) {
            Text(label)
                .font(.system(size: 10))
                .foregroundStyle(theme.inkMuted)
            Text(txt)
                .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                .foregroundStyle(col)
        }
    }
}
