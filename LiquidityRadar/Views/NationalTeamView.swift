import SwiftUI

// MARK: - 观潮 v12.0 国家队持仓与护盘动向终端（中央汇金 / 证金 / 国新 / 诚通 / 梧桐树 + 8 大宽基 ETF 护盘风向标）

struct NationalTeamView: View {
    @EnvironmentObject private var store: MarketStore
    @EnvironmentObject private var router: AppRouter
    @Environment(\.radarTheme) private var theme

    var initialTab: Int = 0
    var hidesDock: Bool = true

    @State private var tab: Int = 0 // 0=宽基ETF护盘, 1=全部重仓, 2=中央汇金, 3=证金公司, 4=国新/诚通, 5=梧桐树
    @State private var query: String = ""
    @State private var sortMode: Int = 0 // 0=估算市值↓, 1=占流通比↓, 2=新进/增持优先
    @State private var fundSnapshots: [String: CNFundItem] = [:]
    @State private var holdings: [NationalTeamHoldingItem] = []
    @State private var isLoading: Bool = false
    @State private var didInit: Bool = false

    private let tabs: [(Int, String)] = [
        (0, "宽基ETF护盘"),
        (1, "全部重仓"),
        (2, "中央汇金"),
        (3, "证金公司"),
        (4, "国新/诚通"),
        (5, "梧桐树")
    ]

    private var filteredHoldings: [NationalTeamHoldingItem] {
        let base = holdings.filter { item in
            let matchGroup: Bool = {
                switch tab {
                case 2: return item.group == .huijin
                case 3: return item.group == .zhengjin
                case 4: return item.group == .guoxinChengtong
                case 5: return item.group == .wutongshu
                default: return true
                }
            }()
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
        ScrollView(.vertical, showsIndicators: true) {
            LazyVStack(alignment: .leading, spacing: 14) {
                heroSummaryCard

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 7) {
                        ForEach(tabs, id: \.0) { idx, title in
                            let active = tab == idx
                            Button {
                                RadarHaptics.selection()
                                tab = idx
                            } label: {
                                Text(title)
                                    .font(.system(size: 12.5, weight: active ? .bold : .medium))
                                    .foregroundStyle(active ? theme.onAccent : theme.inkSecondary)
                                    .padding(.horizontal, 12).padding(.vertical, 7)
                                    .background(Capsule().fill(active ? theme.accent : theme.cardSecondary))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                if tab == 0 {
                    broadETFTrackerSection
                } else {
                    holdingsListSection
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 10)
            .padding(.bottom, hidesDock ? 36 : 98)
        }
        .refreshable {
            await loadData(force: true)
        }
        .background(AmbientCanvasBackground())
        .navigationTitle("国家队持仓动向")
        .navigationBarTitleDisplayMode(.large)
        .hidesFloatingDock(hidesDock)
        .onAppear {
            if !didInit {
                didInit = true
                tab = initialTab
            }
        }
        .task {
            if holdings.isEmpty {
                await loadData(force: false)
            }
        }
    }

    private func loadData(force: Bool) async {
        guard !isLoading else { return }
        isLoading = true
        defer { isLoading = false }
        async let ntTask = NationalTeamEngine.fetchLiveNationalTeamHoldings()
        async let etfQuotes: Void = store.refreshLiveBatchQuotes(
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
        fundSnapshots = snapshots
        let list = await ntTask
        _ = await etfQuotes
        guard !Task.isCancelled else { return }
        holdings = list
        if force {
            store.showToast(list.isEmpty ? "暂未获取到持仓数据，请稍后重试" : "已刷新披露持仓")
        }
    }

    private var heroSummaryCard: some View {
        let totalEstYi = holdings.map(\.estMvYi).reduce(0, +)
        let addedCnt = holdings.filter { $0.changeTag == "新进" || $0.changeTag == "增持" }.count
        let latestDate = holdings.map(\.reportDate).filter { !$0.isEmpty }.max() ?? "—"

        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Image(systemName: "shield.lefthalf.filled")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(theme.upRed)
                        Text("国家队核心持仓与护盘雷达")
                            .font(.system(size: 15.5, weight: .bold))
                            .foregroundStyle(theme.ink)
                    }
                    Text("覆盖中央汇金 · 证金 · 国新投资 · 中国诚通 · 梧桐树 · 宽基ETF")
                        .font(.system(size: 11))
                        .foregroundStyle(theme.inkMuted)
                }
                Spacer()
                Button {
                    RadarHaptics.light()
                    Task { await loadData(force: true) }
                } label: {
                    if isLoading {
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

            if holdings.isEmpty {
                Text(isLoading ? "正在获取披露持仓…" : "暂未获取到披露持仓，请稍后刷新。")
                    .font(.footnote)
                    .foregroundStyle(theme.inkMuted)
            } else {
                HStack(spacing: 8) {
                    statMini("持仓记录", "\(holdings.count) 笔", theme.ink)
                    statMini("估算持仓市值", "\(Fmt.num(totalEstYi / 10000.0, digits: 2)) 万亿", theme.upRed)
                    statMini("新进/增持", "\(addedCnt) 笔", theme.accent)
                    statMini("最新报告期", latestDate, theme.blue)
                }
                Text("仅统计本次返回的披露记录，各机构报告期可能不同。市值按本地行情快照估算，缺价记录不计入。")
                    .font(.caption).foregroundStyle(theme.inkMuted)
            }
        }
        .radarCard(padding: 14, highlight: true)
    }

    // MARK: - Tab 0: 汇金系 8 大核心宽基 ETF 护盘风向标

    @ViewBuilder
    private var broadETFTrackerSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("宽基 ETF 行情与份额变化")
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(theme.ink)
            Text("以下为宽基 ETF 的行情和份额变化。份额变化包含所有投资者的申赎，不能据此判断某家机构的买卖。")
                .font(.system(size: 12))
                .foregroundStyle(theme.inkSecondary)
                .lineSpacing(3)

            LazyVStack(spacing: 9) {
                ForEach(NationalTeamEngine.coreBroadETFs) { etf in
                    let live = store.liveQuote(for: etf.symbol)
                    let dbFund = fundSnapshots[etf.code]
                    let px = live?.price ?? dbFund?.price ?? 0
                    let pct = live?.pct ?? dbFund?.pct ?? 0
                    let amtYi = dbFund?.amountYi ?? 0
                    let etfFundSeries = store.data?.capital.etf.funds.first(where: { $0.code == etf.code })?.series ?? []
                    let chg20: Double? = {
                        guard etfFundSeries.count >= 21, let last = etfFundSeries.last?.value else { return nil }
                        return last - etfFundSeries[etfFundSeries.count - 21].value
                    }()

                    let watchItem = UniversalWatchItem(
                        kind: .etf, key: etf.symbol, title: etf.name,
                        subtitle: "宽基 ETF · \(etf.indexLabel) (\(etf.code))",
                        market: "ETF", currency: "¥", extraCode: etf.code
                    )

                    HStack(spacing: 8) {
                        Button {
                            router.push(.universeStockDetail(
                                symbol: etf.symbol, title: etf.name,
                                subtitle: "宽基 ETF \(etf.code) · \(etf.indexLabel)",
                                market: "ETF", currency: "¥", price: px, pct: pct
                            ))
                        } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                HStack {
                                    Text(etf.name).font(.system(size: 14.5, weight: .bold)).foregroundStyle(theme.ink)
                                    Text(etf.code).font(.system(size: 11, design: .monospaced)).foregroundStyle(theme.inkMuted)
                                    Text(etf.indexLabel)
                                        .font(.system(size: 9.5, weight: .bold))
                                        .foregroundStyle(theme.blue)
                                        .padding(.horizontal, 6).padding(.vertical, 1.5)
                                        .background(Capsule().fill(theme.blue.opacity(0.14)))
                                    Spacer()
                                    Text(px > 0 ? "¥\(Fmt.num(px, digits: 3))" : "—")
                                        .font(.system(size: 14, weight: .bold, design: .monospaced))
                                        .foregroundStyle(theme.ink)
                                    if px > 0 {
                                        DeltaPill(text: Fmt.signed(pct, digits: 2, suffix: "%"), direction: pct >= 0 ? 1 : -1)
                                    }
                                }
                                HStack {
                                    Text(px <= 0 ? "暂无报价" : (live == nil ? "离线快照" : "联网行情")).font(.system(size: 11)).foregroundStyle(theme.inkSecondary).lineLimit(1)
                                    Spacer()
                                    if let c20 = chg20 {
                                        Text("20日份额 \(Fmt.signed(c20, digits: 1, suffix: "亿份"))")
                                            .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                                            .foregroundStyle(c20 >= 0 ? theme.upRed : theme.downGreen)
                                    } else if amtYi > 0 {
                                        Text("快照成交 \(Fmt.num(amtYi, digits: 1))亿")
                                            .font(.system(size: 10.5, design: .monospaced))
                                            .foregroundStyle(theme.inkMuted)
                                    }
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

    // MARK: - Tab 1~5: 国家队重仓 A 股个股明细

    @ViewBuilder
    private var holdingsListSection: some View {
        HStack(spacing: 8) {
            HStack(spacing: 7) {
                Image(systemName: "magnifyingglass").font(.system(size: 13)).foregroundStyle(theme.inkMuted)
                TextField("搜国家队重仓股（支持代码/名称/拼音首字母）", text: $query)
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
        if isLoading && list.isEmpty {
            RadarLoadingSkeletonView(rows: 5, message: "正在直连拉取中央汇金/证金/国新最新季报重仓数据…")
        } else if holdings.isEmpty {
            RadarEmptyStateView(icon: "arrow.clockwise", title: "暂未获取到持仓数据", message: "请检查网络或稍后重试。", primaryTitle: "重新加载") {
                Task { await loadData(force: true) }
            }
        } else if list.isEmpty {
            RadarEmptyStateView(icon: "magnifyingglass", title: "暂无匹配的国家队持仓", message: "可清空搜索词或切换其他国家队机构分栏。", primaryTitle: "清空搜索") {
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
                            let snap = UniverseDB.shared.fetchCNStockPriceSnapshot(symbolOrCode: item.code)
                            router.push(.universeStockDetail(
                                symbol: item.symbol, title: item.name,
                                subtitle: "\(item.group.rawValue)重仓 \(item.code) · 占流通 \(Fmt.num(item.freeRatioPct, digits: 2))%",
                                market: "CN", currency: "¥", price: snap?.price ?? 0, pct: snap?.pct ?? 0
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

    private func statMini(_ t: String, _ v: String, _ col: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(t).font(.system(size: 9.5)).foregroundStyle(theme.inkMuted).lineLimit(1)
            Text(v).font(.system(size: 11.5, weight: .bold, design: .monospaced)).foregroundStyle(col).lineLimit(1).minimumScaleFactor(0.72)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 8).padding(.vertical, 7)
        .liquidGlassInset(cornerRadius: 9)
    }
}
