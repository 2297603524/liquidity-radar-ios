import SwiftUI
import UIKit

// MARK: - 1. 顶级金融终端 Omni-Search 全库拼音秒搜（打开即弹输入法 + 拼音首字母 zjky + 历史 + 热门 + 一键加自选）

struct GlobalSearchSheet: View {
    @EnvironmentObject private var store: MarketStore
    @EnvironmentObject private var router: AppRouter
    @Environment(\.radarTheme) private var theme
    @Environment(\.dismiss) private var dismiss

    @State private var query: String = ""
    @State private var selectedCategory: OmniSearchCategory = .all
    @State private var results: [OmniSearchEntry] = []
    @State private var searchHistory: [String] = []
    @State private var isIndexing: Bool = false
    @FocusState private var isSearchFocused: Bool

    private let hotSearches: [(label: String, query: String)] = [
        ("紫金矿业 (zjky)", "zjky"),
        ("贵州茅台 (gzmt)", "gzmt"),
        ("创业板指", "创业板指"),
        ("北证50", "北证50"),
        ("COMEX黄金", "黄金"),
        ("NVDA", "NVDA"),
        ("沪深300", "沪深300"),
        ("中证A500", "中证A500"),
        ("恒生科技", "恒生科技"),
        ("原油", "原油")
    ]

    private var qTrim: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }

    private func recordHistory(_ text: String) {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        var list = searchHistory.filter { $0.caseInsensitiveCompare(t) != .orderedSame }
        list.insert(t, at: 0)
        searchHistory = Array(list.prefix(12))
        UserDataVault.shared.saveSearchHistory(searchHistory)
    }

    private func openEntry(_ entry: OmniSearchEntry) {
        recordHistory(qTrim.isEmpty ? entry.name : qTrim)
        RadarHaptics.light()
        switch entry.kind {
        case .catalog:
            router.dismissOverlaysAndPush(.assetDetail(id: entry.symbol))
        case .valuation:
            router.dismissOverlaysAndPush(.valuationDetail(code: entry.code))
        case .industry:
            router.dismissOverlaysAndPush(.sectorDetail(code: entry.symbol, name: entry.name, isConcept: false))
        case .chapter:
            router.dismissOverlaysAndPush(.playbookDetail(id: entry.symbol))
        case .crisis:
            router.dismissOverlaysAndPush(.crisisDetail(id: entry.symbol))
        case .cbond:
            router.dismissOverlaysAndPush(.universeStockDetail(
                symbol: entry.extraTargetSymbol.isEmpty ? entry.symbol : entry.extraTargetSymbol,
                title: entry.extraTargetName.isEmpty ? entry.name : entry.extraTargetName,
                subtitle: entry.subtitle, market: "CN", currency: "¥", price: entry.price, pct: entry.pct
            ))
        case .stock, .etf, .flagship:
            let live = store.liveQuote(for: entry.symbol)
            router.dismissOverlaysAndPush(.universeStockDetail(
                symbol: entry.symbol, title: entry.name, subtitle: entry.subtitle,
                market: entry.market, currency: entry.currency,
                price: live?.price ?? entry.price, pct: live?.pct ?? entry.pct
            ))
        }
    }

    private func badgeColor(_ kind: OmniSearchKind) -> Color {
        switch kind {
        case .stock:     return theme.upRed
        case .etf:       return theme.blue
        case .flagship:  return theme.purple
        case .valuation: return theme.rawGreen
        case .cbond:     return theme.orange
        case .industry:  return theme.teal
        default:         return theme.accent
        }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                // 顶部秒弹键盘搜索框（非 .searchable，iOS 16/17/18 100% 自动聚焦弹出输入法）
                HStack(spacing: 10) {
                    HStack(spacing: 8) {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 14.5, weight: .semibold))
                            .foregroundStyle(theme.accent)
                        TextField("输入代码、名称或拼音缩写（如 zjky、gzmt、au）", text: $query)
                            .font(.system(size: 15, weight: .medium))
                            .foregroundStyle(theme.ink)
                            .autocorrectionDisabled()
                            .textInputAutocapitalization(.never)
                            .submitLabel(.search)
                            .focused($isSearchFocused)
                            .onSubmit {
                                if let first = results.first { openEntry(first) }
                            }
                        if !query.isEmpty {
                            Button {
                                query = ""
                                isSearchFocused = true
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .font(.system(size: 15))
                                    .foregroundStyle(theme.inkMuted)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                    .liquidGlassInset(cornerRadius: 14)

                    Button("取消") {
                        isSearchFocused = false
                        dismiss()
                    }
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(theme.accent)
                }
                .padding(.horizontal, 16)
                .padding(.top, 10)
                .padding(.bottom, 8)

                // 分类筛选条
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(OmniSearchCategory.allCases) { cat in
                            let active = selectedCategory == cat
                            Button {
                                RadarHaptics.selection()
                                selectedCategory = cat
                            } label: {
                                Text(cat.rawValue)
                                    .font(.system(size: 12, weight: active ? .bold : .medium))
                                    .foregroundStyle(active ? theme.onAccent : theme.inkSecondary)
                                    .padding(.horizontal, 11)
                                    .padding(.vertical, 6)
                                    .background(Capsule().fill(active ? theme.accent : theme.cardSecondary))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 8)
                }

                Divider().overlay(theme.hairline)

                ScrollView(.vertical, showsIndicators: true) {
                    LazyVStack(alignment: .leading, spacing: 14) {
                        if qTrim.isEmpty {
                            emptyQueryDiscoveryView
                        } else if isIndexing && results.isEmpty {
                            RadarLoadingSkeletonView(rows: 4, message: "正在构建 8,700+ 全市场拼音索引…")
                        } else if results.isEmpty {
                            RadarEmptyStateView(
                                icon: "magnifyingglass",
                                title: "未找到「\(qTrim)」",
                                message: "支持 6 位代码、中文简称及拼音首字母缩写（如 zjky、gzmt、cyb、bz50、au、nvda）。",
                                primaryTitle: "清空搜索词"
                            ) {
                                query = ""
                                isSearchFocused = true
                            }
                        } else {
                            HStack {
                                Text("命中 \(results.count) 条 · 拼音/代码智能排序")
                                    .font(.system(size: 11, design: .monospaced))
                                    .foregroundStyle(theme.inkMuted)
                                Spacer()
                                Text("右侧点星标一键加自选")
                                    .font(.system(size: 10.5))
                                    .foregroundStyle(theme.inkMuted)
                            }
                            .padding(.horizontal, 2)

                            VStack(spacing: 0) {
                                ForEach(Array(results.enumerated()), id: \.element.id) { idx, entry in
                                    searchResultRow(entry)
                                    if idx < results.count - 1 {
                                        Divider().overlay(theme.hairline).padding(.leading, 14)
                                    }
                                }
                            }
                            .radarCard(padding: 0)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                }
                .scrollDismissesKeyboard(.interactively)
            }
            .background(AmbientCanvasBackground())
            .navigationBarHidden(true)
            .onAppear {
                searchHistory = UserDataVault.shared.loadSearchHistory()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
                    isSearchFocused = true
                }
                Task.detached(priority: .userInitiated) {
                    PinyinSearchEngine.shared.ensureIndexBuilt()
                }
            }
            .task(id: "\(query)|\(selectedCategory.rawValue)") {
                let rawQ = qTrim
                let cat = selectedCategory
                guard !rawQ.isEmpty else {
                    isIndexing = false
                    results = []
                    return
                }
                isIndexing = true
                try? await Task.sleep(nanoseconds: 70_000_000)
                guard !Task.isCancelled else { return }
                let evaItems = store.data?.eva.items ?? []
                let hits = await Task.detached(priority: .userInitiated) {
                    PinyinSearchEngine.shared.search(query: rawQ, category: cat, evaItems: evaItems, limit: 60)
                }.value
                guard !Task.isCancelled else { return }
                results = hits
                isIndexing = false
            }
        }
    }

    @ViewBuilder
    private var emptyQueryDiscoveryView: some View {
        // 1. 搜索历史
        if !searchHistory.isEmpty {
            VStack(alignment: .leading, spacing: 9) {
                HStack {
                    Label("最近搜索", systemImage: "clock.arrow.circlepath")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(theme.ink)
                    Spacer()
                    Button("清空") {
                        RadarHaptics.light()
                        searchHistory = []
                        UserDataVault.shared.saveSearchHistory([])
                    }
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(theme.inkMuted)
                }
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 7) {
                        ForEach(searchHistory, id: \.self) { hist in
                            Button {
                                RadarHaptics.selection()
                                query = hist
                            } label: {
                                Text(hist)
                                    .font(.system(size: 12.5, weight: .semibold))
                                    .foregroundStyle(theme.inkSecondary)
                                    .padding(.horizontal, 11).padding(.vertical, 6)
                                    .background(Capsule().fill(theme.cardSecondary))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            .radarCard(padding: 13)
        }

        // 2. 热门秒搜（含拼音首字母示例）
        VStack(alignment: .leading, spacing: 9) {
            Label("热门秒搜（支持拼音首字母如 zjky / gzmt / au）", systemImage: "flame.fill")
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(theme.accent)

            LazyVGrid(columns: [GridItem(.adaptive(minimum: 105), spacing: 8)], spacing: 8) {
                ForEach(hotSearches, id: \.query) { item in
                    Button {
                        RadarHaptics.selection()
                        query = item.query
                    } label: {
                        Text(item.label)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(theme.ink)
                            .lineLimit(1)
                            .frame(maxWidth: .infinity)
                            .padding(.horizontal, 8).padding(.vertical, 7.5)
                            .liquidGlassInset(cornerRadius: 10)
                    }
                    .buttonStyle(ScalePressStyle())
                }
            }
        }
        .radarCard(padding: 13)

        // 3. 高频投研工具直达
        VStack(alignment: .leading, spacing: 9) {
            Text("机构终端直达").font(.system(size: 13, weight: .bold)).foregroundStyle(theme.ink)
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                quickJumpTile("国家队持仓", "汇金/证金/宽基ETF", "shield.lefthalf.filled", theme.upRed) {
                    router.dismissOverlaysAndPush(.nationalTeam(initialTab: 0))
                }
                quickJumpTile("5,504 A股选股", "多因子实时筛股", "line.3.horizontal.decrease.circle.fill", theme.blue) {
                    router.dismissOverlaysAndPush(.stockScreener(initialMode: 0, initialPreset: "成交活跃"))
                }
                quickJumpTile("智能定投实验", "全历史XIRR回测", "calendar.badge.clock", theme.rawGreen) {
                    router.dismissOverlaysAndPush(.dcaSimulator(initialCode: "SH000300"))
                }
                quickJumpTile("策略回测工坊", "8大机构策略验证", "waveform.path.ecg", theme.accent) {
                    router.dismissOverlaysAndPush(.strategyBacktest(symbol: "sh600519", name: "贵州茅台"))
                }
            }
        }
        .radarCard(padding: 13)
    }

    private func quickJumpTile(_ title: String, _ sub: String, _ icon: String, _ col: Color, action: @escaping () -> Void) -> some View {
        Button {
            RadarHaptics.light()
            action()
        } label: {
            HStack(spacing: 9) {
                Image(systemName: icon).font(.system(size: 16, weight: .bold)).foregroundStyle(col)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.system(size: 13, weight: .bold)).foregroundStyle(theme.ink).lineLimit(1)
                    Text(sub).font(.system(size: 10.5)).foregroundStyle(theme.inkMuted).lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .padding(10)
            .liquidGlassInset(cornerRadius: 11)
        }
        .buttonStyle(ScalePressStyle())
    }

    private func searchResultRow(_ entry: OmniSearchEntry) -> some View {
        let live = store.liveQuote(for: entry.symbol)
        let displayPx: Double? = {
            if let lp = live?.price { return lp }
            if entry.kind == .catalog { return store.series(for: entry.symbol).last?.value }
            return entry.price > 0 ? entry.price : nil
        }()
        let displayPct: Double? = {
            if let lp = live?.pct { return lp }
            if entry.kind == .catalog { return store.series(for: entry.symbol).dayPct }
            return entry.kind == .valuation ? nil : entry.pct
        }()
        let col = badgeColor(entry.kind)

        return HStack(spacing: 10) {
            Button {
                openEntry(entry)
            } label: {
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            Text(entry.kind.badgeText)
                                .font(.system(size: 9.5, weight: .bold))
                                .foregroundStyle(col)
                                .padding(.horizontal, 5.5).padding(.vertical, 1.5)
                                .background(Capsule().fill(col.opacity(0.14)))
                            Text(entry.name)
                                .font(.system(size: 14.5, weight: .bold))
                                .foregroundStyle(theme.ink)
                                .lineLimit(1)
                            if !entry.code.isEmpty && entry.code != entry.name {
                                Text(entry.code)
                                    .font(.system(size: 11, design: .monospaced))
                                    .foregroundStyle(theme.inkMuted)
                            }
                        }
                        Text(entry.subtitle)
                            .font(.system(size: 11))
                            .foregroundStyle(theme.inkMuted)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 4)
                    if let px = displayPx {
                        VStack(alignment: .trailing, spacing: 2) {
                            let digits = entry.kind == .etf ? 3 : 2
                            let prefix = entry.kind == .catalog ? "" : entry.currency
                            let suffix = entry.kind == .catalog ? entry.currency : ""
                            Text("\(prefix)\(Fmt.num(px, digits: digits))\(suffix)")
                                .font(.system(size: 13.5, weight: .bold, design: .monospaced))
                                .foregroundStyle(theme.ink)
                            if let pct = displayPct {
                                Text(Fmt.signed(pct, digits: 2, suffix: "%"))
                                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                                    .foregroundStyle(pct > 0 ? theme.upRed : (pct < 0 ? theme.downGreen : theme.inkMuted))
                            }
                        }
                    }
                }
                .padding(.leading, 14)
                .padding(.vertical, 11)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if let wi = entry.watchItem {
                UniversalWatchStarButton(item: wi)
                    .padding(.trailing, 14)
            } else {
                Image(systemName: "chevron.right")
                    .font(.system(size: 10))
                    .foregroundStyle(theme.inkMuted)
                    .padding(.trailing, 14)
            }
        }
    }
}

// MARK: - 1.5 自选观察快捷管理器

struct WatchlistManagerSheet: View {
    @EnvironmentObject private var store: MarketStore
    @Environment(\.radarTheme) private var theme
    @Environment(\.dismiss) private var dismiss

    @State private var query: String = ""

    private var filtered: [AssetDestination] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return MarketStore.catalog }
        return MarketStore.catalog.filter {
            PinyinHelper.matches(query: q, name: $0.title, code: $0.id, extra: $0.subtitle)
        }
    }

    var body: some View {
        NavigationStack {
            List {
                Section("点击星标添加或移出自选（已选 \(store.universalWatchlist.count) 项）") {
                    if filtered.isEmpty {
                        RadarEmptyStateView(
                            icon: "magnifyingglass",
                            title: "未找到「\(query)」",
                            message: "没有匹配的跨资产或宏观指标，点击下方恢复查看全部目录。",
                            primaryTitle: "清空搜索"
                        ) { query = "" }
                    } else {
                        ForEach(filtered) { asset in
                            let starred = store.isWatched(asset.id)
                            Button {
                                RadarHaptics.light()
                                store.toggleWatchlist(asset.id)
                            } label: {
                                HStack(spacing: 12) {
                                    Image(systemName: starred ? "star.fill" : "star")
                                        .font(.system(size: 16, weight: .semibold))
                                        .foregroundStyle(starred ? theme.accent : theme.inkMuted)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(asset.title).font(.system(size: 14.5, weight: .bold)).foregroundStyle(theme.ink)
                                        Text(asset.subtitle).font(.system(size: 11.5)).foregroundStyle(theme.inkMuted).lineLimit(1)
                                    }
                                    Spacer()
                                    let s = store.series(for: asset.id)
                                    Text(Fmt.num(s.last?.value, digits: asset.digits) + asset.unit)
                                        .font(.system(size: 12.5, weight: .semibold, design: .monospaced))
                                        .foregroundStyle(theme.inkSecondary)
                                }
                            }
                        }
                    }
                }
                .listRowBackground(theme.glassListRow)
            }
            .scrollContentBackground(.hidden)
            .scrollDismissesKeyboard(.interactively)
            .background(AmbientCanvasBackground())
            .navigationTitle("管理自选观察")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "筛选宏观与宽基（支持拼音首字母）")
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("恢复推荐") { store.restoreDefaultWatchlist() }
                        .font(.system(size: 13.5, weight: .medium))
                }
                ToolbarItem(placement: .navigationBarTrailing) { Button("完成") { dismiss() }.fontWeight(.bold) }
            }
        }
    }
}

// MARK: - 2. 全面重做的智能阈值预警中心（支持全市场 A股/ETF/全球/宏观 + 距触发进度条 + 4 种触发条件 + 测试推送）

private enum AlertSheetMode: Identifiable {
    case create
    case edit(PriceAlert)

    var id: String {
        switch self {
        case .create: return "create"
        case .edit(let a): return "edit-\(a.id)"
        }
    }
}

struct AlertCenterSheet: View {
    @EnvironmentObject private var store: MarketStore
    @EnvironmentObject private var router: AppRouter
    @Environment(\.radarTheme) private var theme
    @Environment(\.dismiss) private var dismiss

    @State private var activeSheet: AlertSheetMode? = nil
    @State private var showClearConfirm: Bool = false
    @State private var filterTab: Int = 0 // 0=全部, 1=已触发, 2=监控中, 3=已暂停
    @State private var isRefreshing: Bool = false

    private var filteredAlerts: [PriceAlert] {
        store.alerts.filter { alert in
            let snap = store.alertCurrentSnapshot(for: alert)
            let hit = snap.isFresh && alert.isTriggered(currentValue: snap.value, dayPct: snap.dayPct)
            switch filterTab {
            case 1: return hit
            case 2: return alert.enabled && !hit
            case 3: return !alert.enabled
            default: return true
            }
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView(.vertical, showsIndicators: true) {
                LazyVStack(alignment: .leading, spacing: 13) {
                    // 顶部监控仪表盘
                    alertDashboardCard

                    // 4 态分段筛选
                    let hitsCnt = store.triggeredAlerts.count
                    let activeCnt = store.alerts.filter(\.enabled).count
                    FluidSegmentedBar(
                        options: [
                            (0, "全部 \(store.alerts.count)"),
                            (1, "已触发 \(hitsCnt)"),
                            (2, "监控中 \(max(0, activeCnt - hitsCnt))"),
                            (3, "已暂停 \(store.alerts.count - activeCnt)")
                        ],
                        selection: $filterTab
                    )

                    if filteredAlerts.isEmpty {
                        RadarEmptyStateView(
                            icon: filterTab == 1 ? "checkmark.shield" : "bell.slash",
                            title: filterTab == 1 ? "当前暂无触发的预警" : "尚未设置预警规则",
                            message: "支持为全市场 5,504 只 A 股、2,041 只 ETF、527 只全球资产及 61 项宏观指标设置涨超/跌破/日涨跌幅预警。",
                            primaryTitle: "新建智能预警",
                            primaryAction: { activeSheet = .create },
                            secondaryTitle: store.alerts.isEmpty ? "恢复推荐宏观预警" : nil,
                            secondaryAction: store.alerts.isEmpty ? { store.restoreDefaultAlerts() } : nil
                        )
                    } else {
                        LazyVStack(spacing: 10) {
                            ForEach(filteredAlerts) { alert in
                                alertCard(alert)
                            }
                        }
                    }
                }
                .padding(16)
            }
            .refreshable {
                await store.refreshAlertQuotes()
            }
            .background(AmbientCanvasBackground())
            .navigationTitle("智能预警中心")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button {
                        RadarHaptics.light()
                        activeSheet = .create
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "plus.circle.fill")
                            Text("新建")
                        }
                        .font(.system(size: 14, weight: .bold))
                    }
                }
                ToolbarItemGroup(placement: .navigationBarTrailing) {
                    if !store.alerts.isEmpty {
                        Button("清空") { showClearConfirm = true }
                            .font(.system(size: 13.5, weight: .medium))
                            .foregroundStyle(theme.rawRed)
                    }
                    Button("完成") { dismiss() }.fontWeight(.bold)
                }
            }
            .confirmationDialog("确认清空全部 \(store.alerts.count) 条预警规则？", isPresented: $showClearConfirm, titleVisibility: .visible) {
                Button("清空全部预警", role: .destructive) {
                    withAnimation { store.clearAllAlerts() }
                }
                Button("取消", role: .cancel) {}
            }
            .sheet(item: $activeSheet) { mode in
                switch mode {
                case .create:
                    CreateAlertSheet(initialAssetId: "gold")
                        .environmentObject(store)
                        .environment(\.radarTheme, theme)
                        .preferredColorScheme(theme.colorScheme)
                        .liquidGlassSheetBackdrop()
                case .edit(let alert):
                    CreateAlertSheet(initialAssetId: alert.assetId, editingAlert: alert)
                        .environmentObject(store)
                        .environment(\.radarTheme, theme)
                        .preferredColorScheme(theme.colorScheme)
                        .liquidGlassSheetBackdrop()
                }
            }
            .task {
                await store.refreshAlertQuotes()
            }
        }
    }

    private var alertDashboardCard: some View {
        let hits = store.triggeredAlerts.count
        let activeCnt = store.alerts.filter(\.enabled).count
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("全市场实时盯盘预警引擎").font(.system(size: 15, weight: .bold)).foregroundStyle(theme.ink)
                    Text("监控 \(activeCnt) 条 · 已触发 \(hits) 条 · 支持 A股/ETF/全球/宏观")
                        .font(.system(size: 11, design: .monospaced)).foregroundStyle(theme.inkMuted)
                }
                Spacer()
                Button {
                    RadarHaptics.light()
                    Task {
                        isRefreshing = true
                        await store.refreshAlertQuotes()
                        isRefreshing = false
                        store.showToast("已实时拉取最新报价并完成预警检测")
                    }
                } label: {
                    if isRefreshing {
                        ProgressView().controlSize(.small)
                    } else {
                        Label("检测", systemImage: "arrow.clockwise")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(theme.onAccent)
                            .padding(.horizontal, 10).padding(.vertical, 6)
                            .background(Capsule().fill(theme.accent))
                    }
                }
                .buttonStyle(.plain)
            }

            HStack(spacing: 8) {
                Button {
                    if store.notificationsAuthorized {
                        store.sendTestAlertNotification()
                    } else {
                        store.requestNotificationPermission()
                    }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: store.notificationsAuthorized ? "bell.badge.fill" : "bell.slash")
                            .foregroundStyle(store.notificationsAuthorized ? theme.rawGreen : theme.orange)
                        Text(store.notificationsAuthorized ? "系统推送已开启 · 点此测试" : "点击开启系统提醒通知")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(theme.inkSecondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 7.5)
                    .liquidGlassInset(cornerRadius: 10)
                }
                .buttonStyle(.plain)
            }
        }
        .radarCard(padding: 13, highlight: hits > 0)
    }

    private func alertCard(_ alert: PriceAlert) -> some View {
        let snap = store.alertCurrentSnapshot(for: alert)
        let cur = snap.value
        let dayPct = snap.dayPct
        let rawHit = alert.isTriggered(currentValue: cur, dayPct: dayPct)
        let hit = snap.isFresh && rawHit
        let statusCol: Color = hit ? theme.rawRed : (snap.isFresh ? (alert.enabled ? theme.rawGreen : theme.inkMuted) : theme.orange)

        // 计算距离触发百分比与可视化进度条
        let (gapText, progressRatio): (String, Double) = {
            if !snap.isFresh {
                return (rawHit ? "离线参考触线(待连网核验)" : "行情非实时 · 不推送", 0.12)
            }
            if alert.condition.isPctCondition {
                guard let dp = dayPct else { return ("待实时行情", 0.1) }
                let target = alert.condition == .pctUp ? abs(alert.threshold) : -abs(alert.threshold)
                if hit { return ("已触发！当前日涨跌 \(Fmt.signed(dp, digits: 2, suffix: "%"))", 1.0) }
                let ratio = target != 0 ? min(0.96, max(0.06, dp / target)) : 0.1
                let diff = target - dp
                return ("距触发还差 \(Fmt.signed(diff, digits: 2, suffix: "%"))", ratio)
            } else {
                guard let c = cur, abs(c) > 1e-6 else { return ("等待最新价", 0.1) }
                let diffPct = (alert.threshold / c - 1.0) * 100.0
                if hit { return ("已触发！当前 \(Fmt.num(c, digits: 2))\(alert.unit)", 1.0) }
                let dist = abs(diffPct)
                let ratio = min(0.95, max(0.08, 1.0 - min(dist, 25.0) / 25.0))
                return ("距目标还差 \(Fmt.signed(diffPct, digits: 2, suffix: "%"))", ratio)
            }
        }()

        return VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 8) {
                Circle().fill(statusCol).frame(width: 8, height: 8)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(alert.assetTitle)
                            .font(.system(size: 15, weight: .bold))
                            .foregroundStyle(theme.ink)
                            .lineLimit(1)
                        Text(alert.market == "MACRO" ? "宏观" : alert.market)
                            .font(.system(size: 9.5, weight: .bold))
                            .foregroundStyle(theme.blue)
                            .padding(.horizontal, 5.5).padding(.vertical, 1.5)
                            .background(Capsule().fill(theme.blue.opacity(0.13)))
                        Text("\(snap.sourceLabel) \(snap.quoteTime)")
                            .font(.system(size: 9, weight: .semibold, design: .monospaced))
                            .foregroundStyle(snap.isFresh ? theme.rawGreen : theme.orange)
                            .padding(.horizontal, 5.5).padding(.vertical, 1.5)
                            .background(Capsule().fill((snap.isFresh ? theme.rawGreen : theme.orange).opacity(0.12)))
                        if hit {
                            Text("已触发")
                                .font(.system(size: 9.5, weight: .heavy))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 6).padding(.vertical, 1.5)
                                .background(Capsule().fill(theme.rawRed))
                        }
                    }
                    let condUnit = alert.condition.isPctCondition ? "%" : alert.unit
                    Text("条件：\(alert.condition.symbol) \(Fmt.num(alert.threshold, digits: 2))\(condUnit)" + (alert.note.isEmpty ? "" : " · \(alert.note)"))
                        .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                        .foregroundStyle(hit ? theme.rawRed : theme.accent)
                        .lineLimit(1)
                }
                Spacer()
                Toggle("", isOn: Binding(get: { alert.enabled }, set: { _ in RadarHaptics.light(); store.toggleAlert(id: alert.id) }))
                    .labelsHidden()
                    .scaleEffect(0.84)
            }

            // 现值与距触发进度条
            HStack {
                Text("现值 \(Fmt.num(cur, digits: 2))\(alert.unit)")
                    .font(.system(size: 11.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(theme.inkSecondary)
                if let dp = dayPct {
                    Text(Fmt.signed(dp, digits: 2, suffix: "%"))
                        .font(.system(size: 11, weight: .semibold, design: .monospaced))
                        .foregroundStyle(dp >= 0 ? theme.upRed : theme.downGreen)
                }
                Spacer()
                Text(gapText)
                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                    .foregroundStyle(hit ? theme.rawRed : theme.inkMuted)
            }

            ProgressBarSlim(ratio: progressRatio, color: hit ? theme.rawRed : theme.accent).frame(height: 5)

            // 操作按钮栏
            HStack(spacing: 8) {
                Button {
                    let targetId = alert.symbol.isEmpty ? alert.assetId : alert.symbol
                    dismiss()
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                        router.openSmartAsset(id: targetId)
                    }
                } label: {
                    Label("看K线", systemImage: "chart.xyaxis.line")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(theme.blue)
                        .padding(.horizontal, 10).padding(.vertical, 5.5)
                        .background(Capsule().fill(theme.blue.opacity(0.12)))
                }.buttonStyle(.plain)

                Button {
                    RadarHaptics.light()
                    activeSheet = .edit(alert)
                } label: {
                    Label("编辑", systemImage: "pencil")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(theme.accent)
                        .padding(.horizontal, 10).padding(.vertical, 5.5)
                        .background(Capsule().fill(theme.accent.opacity(0.12)))
                }.buttonStyle(.plain)

                Spacer()

                Button {
                    RadarHaptics.medium()
                    withAnimation { store.deleteAlert(id: alert.id) }
                } label: {
                    Image(systemName: "trash")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(theme.rawRed)
                        .frame(width: 28, height: 28)
                        .background(Circle().fill(theme.rawRed.opacity(0.12)))
                }.buttonStyle(.plain)
            }
        }
        .radarCard(padding: 13, highlight: hit)
    }
}

struct CreateAlertSheet: View {
    @EnvironmentObject private var store: MarketStore
    @Environment(\.radarTheme) private var theme
    @Environment(\.dismiss) private var dismiss

    let initialAssetId: String
    var editingAlert: PriceAlert? = nil

    @State private var searchQuery: String = ""
    @State private var searchHits: [OmniSearchEntry] = []
    @State private var selectedId: String
    @State private var selectedSymbol: String
    @State private var selectedTitle: String
    @State private var selectedUnit: String
    @State private var selectedMarket: String
    @State private var currentValue: Double? = nil
    @State private var condition: AlertCondition
    @State private var thresholdStr: String
    @State private var note: String
    @State private var enabled: Bool
    @State private var didInit: Bool = false

    init(initialAssetId: String, editingAlert: PriceAlert? = nil) {
        self.initialAssetId = initialAssetId
        self.editingAlert = editingAlert
        _selectedId = State(initialValue: editingAlert?.assetId ?? initialAssetId)
        _selectedSymbol = State(initialValue: editingAlert?.symbol ?? initialAssetId)
        _selectedTitle = State(initialValue: editingAlert?.assetTitle ?? "")
        _selectedUnit = State(initialValue: editingAlert?.unit ?? "")
        _selectedMarket = State(initialValue: editingAlert?.market ?? "MACRO")
        _condition = State(initialValue: editingAlert?.condition ?? .above)
        _thresholdStr = State(initialValue: editingAlert.map { String(format: "%.2f", $0.threshold) } ?? "")
        _note = State(initialValue: editingAlert?.note ?? "")
        _enabled = State(initialValue: editingAlert?.enabled ?? true)
    }

    private var isEditing: Bool { editingAlert != nil }

    private func selectEntry(_ entry: OmniSearchEntry) {
        RadarHaptics.selection()
        selectedId = entry.symbol
        selectedSymbol = entry.symbol
        selectedTitle = entry.name
        selectedMarket = entry.market
        selectedUnit = entry.kind == .catalog ? entry.currency : entry.currency
        searchQuery = ""
        searchHits = []
        Task { await resolveLivePrice(symbol: entry.symbol, market: entry.market, fallbackPrice: entry.price) }
    }

    private func resolveLivePrice(symbol: String, market: String, fallbackPrice: Double? = nil) async {
        if let dest = store.asset(for: symbol) {
            selectedTitle = dest.title
            selectedUnit = dest.unit
            selectedMarket = "MACRO"
            let val = store.series(for: dest.id).last?.value
            currentValue = val
            if !isEditing, let v = val, !condition.isPctCondition {
                thresholdStr = String(format: "%.\(dest.digits)f", v)
            }
            return
        }
        // 异步补全股票/ETF/全球标的名称、市场与币种，绝不阻塞主线程
        let symCopy = symbol
        let dbInfo = await Task.detached(priority: .userInitiated) { () -> (title: String, market: String, unit: String, price: Double?) in
            if let u = UniverseDB.shared.queryUniverseAssets(market: "ALL", query: symCopy).first(where: { $0.symbol.caseInsensitiveCompare(symCopy) == .orderedSame }) {
                let unit = (u.market == "US" || u.market == "CRYPTO") ? "$" : (u.market == "HK" ? "HK$" : "¥")
                return (u.name, u.market, unit, u.price > 0 ? u.price : nil)
            }
            if let st = UniverseDB.shared.queryCNStocks(query: symCopy, preset: .hotAmount, sort: .amountDesc, limit: 3).first(where: { $0.symbol.caseInsensitiveCompare(symCopy) == .orderedSame || $0.code == symCopy }) {
                return (st.name, "CN", "¥", st.price > 0 ? st.price : nil)
            }
            if let fn = UniverseDB.shared.queryCNFunds(query: symCopy, limit: 3).first(where: { $0.symbol.caseInsensitiveCompare(symCopy) == .orderedSame || $0.code == symCopy }) {
                return (fn.name, "ETF", "¥", fn.price > 0 ? fn.price : nil)
            }
            let snap = UniverseDB.shared.fetchCNStockPriceSnapshot(symbolOrCode: symCopy)
            return ("", market, "¥", snap?.price)
        }.value

        if selectedTitle.isEmpty && !dbInfo.title.isEmpty { selectedTitle = dbInfo.title }
        if !dbInfo.market.isEmpty && (selectedMarket == "MACRO" || selectedMarket.isEmpty) { selectedMarket = dbInfo.market }
        if selectedUnit.isEmpty && !dbInfo.unit.isEmpty { selectedUnit = dbInfo.unit }

        let targetMarket = selectedMarket.isEmpty ? market : selectedMarket
        await store.refreshLiveBatchQuotes(symbols: [(symbol, targetMarket)], force: true)
        if let live = store.liveQuote(for: symbol) {
            currentValue = live.price
        } else if let fp = fallbackPrice, fp > 0 {
            currentValue = fp
        } else if let dp = dbInfo.price, dp > 0 {
            currentValue = dp
        }
        if !isEditing, let v = currentValue, !condition.isPctCondition {
            thresholdStr = String(format: selectedMarket == "ETF" ? "%.3f" : "%.2f", v)
        }
    }

    private func applyQuickOffset(_ pct: Double) {
        RadarHaptics.selection()
        if condition.isPctCondition {
            thresholdStr = String(format: "%.1f", abs(pct * 100.0))
            return
        }
        guard let cur = currentValue, cur.isFinite else { return }
        let nextVal = pct == 0 ? cur : cur * (1.0 + pct)
        thresholdStr = String(format: "%.2f", nextVal)
    }

    var body: some View {
        NavigationStack {
            ScrollView(.vertical, showsIndicators: true) {
                LazyVStack(alignment: .leading, spacing: 14) {
                    // 1. 全市场拼音选标器
                    VStack(alignment: .leading, spacing: 9) {
                        Text("选择监控标的（支持全市场 A股/ETF/全球/宏观）")
                            .font(.system(size: 13, weight: .bold)).foregroundStyle(theme.ink)

                        HStack(spacing: 8) {
                            Image(systemName: "magnifyingglass").font(.system(size: 13)).foregroundStyle(theme.inkMuted)
                            TextField("输入代码或拼音缩写（如 zjky、黄金、510300）", text: $searchQuery)
                                .font(.system(size: 13.5)).foregroundStyle(theme.ink)
                                .autocorrectionDisabled().textInputAutocapitalization(.never)
                            if !searchQuery.isEmpty {
                                Button { searchQuery = ""; searchHits = [] } label: {
                                    Image(systemName: "xmark.circle.fill").foregroundStyle(theme.inkMuted)
                                }
                            }
                        }
                        .padding(.horizontal, 11).padding(.vertical, 9)
                        .liquidGlassInset(cornerRadius: 11)

                        if !searchHits.isEmpty {
                            VStack(spacing: 0) {
                                ForEach(Array(searchHits.prefix(8).enumerated()), id: \.element.id) { idx, hit in
                                    Button { selectEntry(hit) } label: {
                                        HStack {
                                            Text(hit.kind.badgeText)
                                                .font(.system(size: 9.5, weight: .bold)).foregroundStyle(theme.accent)
                                                .padding(.horizontal, 5).padding(.vertical, 1.5)
                                                .background(Capsule().fill(theme.accent.opacity(0.14)))
                                            Text(hit.name).font(.system(size: 13.5, weight: .bold)).foregroundStyle(theme.ink)
                                            Text(hit.code).font(.system(size: 11, design: .monospaced)).foregroundStyle(theme.inkMuted)
                                            Spacer()
                                            if hit.price > 0 {
                                                Text("\(hit.currency)\(Fmt.num(hit.price, digits: 2))")
                                                    .font(.system(size: 12, design: .monospaced)).foregroundStyle(theme.inkSecondary)
                                            }
                                        }
                                        .padding(.vertical, 8).padding(.horizontal, 6)
                                        .contentShape(Rectangle())
                                    }.buttonStyle(.plain)
                                    if idx < min(searchHits.count, 8) - 1 { Divider().overlay(theme.hairline) }
                                }
                            }
                            .padding(.horizontal, 6)
                            .liquidGlassInset(cornerRadius: 11)
                        }

                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("已选标的：\(selectedTitle.isEmpty ? selectedId : selectedTitle)")
                                    .font(.system(size: 14, weight: .bold)).foregroundStyle(theme.accent)
                                Text("\(selectedSymbol) · \(selectedMarket)")
                                    .font(.system(size: 11, design: .monospaced)).foregroundStyle(theme.inkMuted)
                            }
                            Spacer()
                            VStack(alignment: .trailing, spacing: 2) {
                                Text("实时现值").font(.system(size: 10)).foregroundStyle(theme.inkMuted)
                                Text(Fmt.num(currentValue, digits: 2) + selectedUnit)
                                    .font(.system(size: 15, weight: .bold, design: .monospaced)).foregroundStyle(theme.ink)
                            }
                        }
                        .padding(10)
                        .liquidGlassInset(cornerRadius: 11)
                    }
                    .radarCard(padding: 13)

                    // 2. 触发条件与阈值
                    VStack(alignment: .leading, spacing: 11) {
                        Text("触发条件与阈值").font(.system(size: 13, weight: .bold)).foregroundStyle(theme.ink)

                        LazyVGrid(columns: [GridItem(.flexible(), spacing: 7), GridItem(.flexible(), spacing: 7)], spacing: 7) {
                            ForEach(AlertCondition.allCases) { c in
                                let active = condition == c
                                Button {
                                    RadarHaptics.selection()
                                    condition = c
                                    if c.isPctCondition {
                                        thresholdStr = "5.0"
                                    } else if let cur = currentValue {
                                        thresholdStr = String(format: "%.2f", cur)
                                    }
                                } label: {
                                    Text(c.label)
                                        .font(.system(size: 12.5, weight: active ? .bold : .medium))
                                        .foregroundStyle(active ? theme.onAccent : theme.inkSecondary)
                                        .frame(maxWidth: .infinity).padding(.vertical, 8.5)
                                        .background(RoundedRectangle(cornerRadius: 10).fill(active ? theme.accent : theme.cardSecondary))
                                }.buttonStyle(.plain)
                            }
                        }

                        HStack {
                            Text(condition.isPctCondition ? "日涨跌幅阈值 (%)" : "目标价格/数值 (\(selectedUnit.isEmpty ? "数值" : selectedUnit))")
                                .font(.system(size: 13)).foregroundStyle(theme.inkSecondary)
                            Spacer()
                            TextField("输入数字", text: $thresholdStr)
                                .keyboardType(.decimalPad)
                                .multilineTextAlignment(.trailing)
                                .font(.system(size: 16, weight: .bold, design: .monospaced))
                                .frame(width: 130)
                                .padding(.horizontal, 10).padding(.vertical, 7)
                                .liquidGlassInset(cornerRadius: 9)
                        }

                        // 快捷偏移按钮
                        HStack(spacing: 6) {
                            if condition.isPctCondition {
                                quickChip("3%") { applyQuickOffset(0.03) }
                                quickChip("5%") { applyQuickOffset(0.05) }
                                quickChip("7%") { applyQuickOffset(0.07) }
                                quickChip("9.5%") { applyQuickOffset(0.095) }
                            } else {
                                quickChip("-10%") { applyQuickOffset(-0.10) }
                                quickChip("-5%") { applyQuickOffset(-0.05) }
                                quickChip("-3%") { applyQuickOffset(-0.03) }
                                quickChip("现值") { applyQuickOffset(0) }
                                quickChip("+3%") { applyQuickOffset(0.03) }
                                quickChip("+5%") { applyQuickOffset(0.05) }
                                quickChip("+10%") { applyQuickOffset(0.10) }
                            }
                        }

                        TextField("备注提醒策略（如：跌破前低分批加仓）", text: $note)
                            .font(.system(size: 13.5))
                            .padding(10)
                            .liquidGlassInset(cornerRadius: 10)

                        if isEditing {
                            Toggle("启用该预警规则", isOn: $enabled).tint(theme.accent)
                        }
                    }
                    .radarCard(padding: 13)

                    Button {
                        guard let val = Double(thresholdStr.trimmingCharacters(in: .whitespacesAndNewlines)), val.isFinite else { return }
                        let titleFinal = selectedTitle.isEmpty ? (store.asset(for: selectedId)?.title ?? selectedId) : selectedTitle
                        if let existing = editingAlert {
                            let updated = PriceAlert(
                                id: existing.id, assetId: selectedId, assetTitle: titleFinal,
                                unit: selectedUnit, condition: condition, threshold: val,
                                enabled: enabled, note: note.trimmingCharacters(in: .whitespacesAndNewlines),
                                market: selectedMarket, symbol: selectedSymbol, createdAt: existing.createdAt
                            )
                            store.updateAlert(updated)
                        } else {
                            store.addAlert(PriceAlert(
                                assetId: selectedId, assetTitle: titleFinal,
                                unit: selectedUnit, condition: condition, threshold: val,
                                enabled: true, note: note.trimmingCharacters(in: .whitespacesAndNewlines),
                                market: selectedMarket, symbol: selectedSymbol, createdAt: UserDataVault.isoNow()
                            ))
                        }
                        RadarHaptics.medium()
                        dismiss()
                    } label: {
                        Text(isEditing ? "保存修改" : "添加至智能预警中心")
                            .font(.system(size: 15, weight: .bold))
                            .foregroundStyle(theme.onAccent)
                            .frame(maxWidth: .infinity).padding(.vertical, 13)
                            .background(RoundedRectangle(cornerRadius: 13).fill(theme.accent))
                    }
                    .buttonStyle(ScalePressStyle())
                    .disabled(Double(thresholdStr.trimmingCharacters(in: .whitespacesAndNewlines)) == nil)
                }
                .padding(16)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(AmbientCanvasBackground())
            .navigationTitle(isEditing ? "修改智能预警" : "新建智能预警")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) { Button("取消") { dismiss() } }
            }
            .task(id: searchQuery) {
                let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !q.isEmpty else { searchHits = []; return }
                let hits = await Task.detached(priority: .userInitiated) {
                    PinyinSearchEngine.shared.search(query: q, tradableOnly: true, limit: 12)
                }.value
                guard !Task.isCancelled else { return }
                searchHits = hits
            }
            .task {
                guard !didInit else { return }
                didInit = true
                await resolveLivePrice(symbol: selectedSymbol, market: selectedMarket)
            }
        }
    }

    private func quickChip(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 11, weight: .bold, design: .monospaced))
                .foregroundStyle(theme.accent)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 6)
                .background(RoundedRectangle(cornerRadius: 8).fill(theme.accent.opacity(0.12)))
        }
        .buttonStyle(.plain)
    }
}

// MARK: - 3. 彭博跨资产叠加对比实验室

struct CompareLabSheet: View {
    @EnvironmentObject private var store: MarketStore
    @Environment(\.radarTheme) private var theme
    @Environment(\.dismiss) private var dismiss

    @State private var lhsId: String
    @State private var rhsId: String
    @State private var range: TimeRange = .y3

    init(initialLhs: String = "gold", initialRhs: String = "realYield") {
        _lhsId = State(initialValue: initialLhs)
        _rhsId = State(initialValue: initialRhs)
    }

    private let presets: [(title: String, a: String, b: String)] = [
        ("黄金 vs 实际利率", "gold", "realYield"),
        ("沪深300 vs 股债ERP", "hs300", "hs300Erp"),
        ("黄金 vs 美元净流动", "gold", "netLiq"),
        ("白银 vs 黄金", "silver", "gold"),
        ("铜 vs 黄金", "copper", "gold"),
        ("BTC vs 纳指100", "btc", "nasdaq"),
        ("沪深300 vs 两融", "hs300", "margin"),
        ("原油 vs 美元DXY", "oil", "dxy")
    ]

    private var lhsAsset: AssetDestination { store.asset(for: lhsId) ?? MarketStore.catalog[0] }
    private var rhsAsset: AssetDestination { store.asset(for: rhsId) ?? MarketStore.catalog[15] }

    var body: some View {
        NavigationStack {
            ScrollView(.vertical, showsIndicators: true) {
                LazyVStack(alignment: .leading, spacing: 14) {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(presets, id: \.title) { p in
                                let active = (lhsId == p.a && rhsId == p.b)
                                Button {
                                    RadarHaptics.selection()
                                    lhsId = p.a; rhsId = p.b
                                } label: {
                                    Text(p.title).font(.system(size: 12, weight: .semibold))
                                        .foregroundStyle(active ? theme.onAccent : theme.inkSecondary)
                                        .padding(.horizontal, 12).padding(.vertical, 7)
                                        .background(Capsule().fill(active ? theme.accent : theme.cardSecondary))
                                }
                            }
                        }
                    }

                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("主标的 A").font(.system(size: 11, weight: .semibold)).foregroundStyle(theme.accent)
                            Picker("标的A", selection: $lhsId) {
                                ForEach(MarketStore.catalog) { item in Text(item.title).tag(item.id) }
                            }.pickerStyle(.menu).frame(maxWidth: .infinity, alignment: .leading)
                        }.padding(10).liquidGlassInset(cornerRadius: 12)

                        VStack(alignment: .leading, spacing: 4) {
                            Text("叠加标的 B").font(.system(size: 11, weight: .semibold)).foregroundStyle(theme.blue)
                            Picker("标的B", selection: $rhsId) {
                                ForEach(MarketStore.catalog) { item in Text(item.title).tag(item.id) }
                            }.pickerStyle(.menu).frame(maxWidth: .infinity, alignment: .leading)
                        }.padding(10).liquidGlassInset(cornerRadius: 12)
                    }

                    ComparisonOverlayChart(
                        lhsTitle: lhsAsset.title, lhsPoints: store.series(for: lhsId), lhsColor: theme.accent,
                        rhsTitle: rhsAsset.title, rhsPoints: store.series(for: rhsId), rhsColor: theme.blue,
                        range: $range, height: 255
                    ).radarCard()
                }
                .padding(16)
            }
            .background(AmbientCanvasBackground())
            .navigationTitle("彭博跨资产叠加对比")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .navigationBarTrailing) { Button("完成") { dismiss() }.fontWeight(.semibold) } }
        }
    }
}

// MARK: - 4. 今日机构宏观晨报

struct DailyBriefSheet: View {
    @EnvironmentObject private var store: MarketStore
    @Environment(\.radarTheme) private var theme
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Group {
                if let brief = store.buildDailyBrief() {
                    ScrollView(.vertical, showsIndicators: true) {
                        LazyVStack(alignment: .leading, spacing: 14) {
                            VStack(alignment: .leading, spacing: 8) {
                                HStack {
                                    Text("APEX INSTITUTIONAL BRIEF").font(.system(size: 10.5, weight: .bold, design: .monospaced)).foregroundStyle(theme.accent)
                                    Spacer()
                                    Text(brief.generatedDate).font(.system(size: 11, design: .monospaced)).foregroundStyle(theme.inkMuted)
                                }
                                Text(brief.regimeTag).font(.system(size: 13, weight: .bold)).foregroundStyle(theme.accent)
                                    .padding(.horizontal, 10).padding(.vertical, 4).background(Capsule().fill(theme.accent.opacity(0.15)))
                                Text(brief.headline).font(.system(size: 18.5, weight: .bold)).foregroundStyle(theme.ink)
                            }.radarCard(highlight: true)

                            VStack(alignment: .leading, spacing: 12) {
                                ForEach(Array(brief.bullets.enumerated()), id: \.offset) { idx, line in
                                    HStack(alignment: .top, spacing: 10) {
                                        Text("0\(idx + 1)").font(.system(size: 11.5, weight: .bold, design: .monospaced)).foregroundStyle(theme.accent).padding(.top, 2)
                                        Text(line).font(.system(size: 13.5)).lineSpacing(4).foregroundStyle(theme.inkSecondary)
                                    }
                                    if idx < brief.bullets.count - 1 { Divider().overlay(theme.hairline) }
                                }
                            }.radarCard()

                            ShareLink(item: brief.shareText) {
                                HStack {
                                    Image(systemName: "square.and.arrow.up")
                                    Text("分享今日机构晨报").font(.system(size: 14.5, weight: .bold))
                                }
                                .foregroundStyle(theme.onAccent)
                                .frame(maxWidth: .infinity).padding(.vertical, 13)
                                .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(theme.accent))
                            }
                        }.padding(16)
                    }
                    .background(AmbientCanvasBackground())
                    .toolbar {
                        ToolbarItem(placement: .navigationBarLeading) { ShareLink(item: brief.shareText) { Image(systemName: "square.and.arrow.up") } }
                        ToolbarItem(placement: .navigationBarTrailing) { Button("完成") { dismiss() }.fontWeight(.semibold) }
                    }
                } else { ProgressView() }
            }
            .navigationTitle("今日机构晨报")
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}

// MARK: - 5. 旗舰设置（5 大主题 + Apple Liquid Glass 透明度实时调节 + 永久数据备份导入导出 + 26 路同步诊断）

private enum SettingsSubSheet: Identifiable {
    case updateCenter
    case importBackup
    var id: String { self == .updateCenter ? "upd" : "imp" }
}

struct ProSettingsSheet: View {
    @EnvironmentObject private var store: MarketStore
    @EnvironmentObject private var router: AppRouter
    @EnvironmentObject private var updater: AppUpdateManager
    @Environment(\.radarTheme) private var theme
    @Environment(\.dismiss) private var dismiss

    @Binding var themeRaw: String
    @Binding var intlColors: Bool
    @Binding var glassOpacity: Double
    @AppStorage("lr.v5.syncPolicy") private var syncPolicyRaw: String = SyncPolicy.smart15m.rawValue
    @State private var subSheet: SettingsSubSheet? = nil
    @State private var importText: String = ""
    @State private var importError: String? = nil

    var body: some View {
        NavigationStack {
            List {
                // 1. Apple Liquid Glass 液态玻璃透明度实时调节
                Section {
                    VStack(alignment: .leading, spacing: 12) {
                        // 实时预览卡（叠在炫彩环境光底上直观感受通透折射）
                        ZStack {
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .fill(
                                    LinearGradient(
                                        colors: [theme.accent.opacity(0.65), theme.blue.opacity(0.60), theme.purple.opacity(0.55)],
                                        startPoint: .topLeading,
                                        endPoint: .bottomTrailing
                                    )
                                )
                            HStack {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text("Apple Liquid Glass 实时预览")
                                        .font(.system(size: 13.5, weight: .bold))
                                        .foregroundStyle(theme.ink)
                                    Text("不透明度 \(Int((glassOpacity * 100).rounded()))% · 菲涅尔镜面折射高光")
                                        .font(.system(size: 11, design: .monospaced))
                                        .foregroundStyle(theme.inkSecondary)
                                }
                                Spacer()
                                Text("120Hz")
                                    .font(.system(size: 11, weight: .heavy, design: .monospaced))
                                    .foregroundStyle(theme.accent)
                                    .padding(.horizontal, 8).padding(.vertical, 4)
                                    .liquidGlassBubble(highlighted: true)
                            }
                            .radarCard(padding: 13, highlight: true)
                            .padding(10)
                        }
                        .frame(height: 86)

                        HStack {
                            Text("极透水晶").font(.system(size: 11)).foregroundStyle(theme.inkMuted)
                            Slider(value: $glassOpacity, in: 0.22...0.95, step: 0.01)
                                .tint(theme.accent)
                            Text("凝脂磨砂").font(.system(size: 11)).foregroundStyle(theme.inkMuted)
                        }

                        HStack(spacing: 8) {
                            glassPresetBtn("极透 35%", 0.35)
                            glassPresetBtn("标准液态 68%", 0.68)
                            glassPresetBtn("磨砂质感 88%", 0.88)
                        }
                    }
                    .padding(.vertical, 4)
                } header: {
                    Text("Apple Liquid Glass 液态玻璃透明度")
                }
                .listRowBackground(theme.glassListRow)

                // 2. 视觉主题
                Section("视觉主题（5 套奢华金融皮肤）") {
                    ForEach(AppTheme.allCases) { item in
                        let selected = (themeRaw == item.rawValue)
                        let preview = RadarThemeTokens(mode: item, intlColors: intlColors, glassOpacity: glassOpacity)
                        Button {
                            RadarHaptics.light()
                            withAnimation(.easeInOut(duration: 0.25)) { themeRaw = item.rawValue }
                        } label: {
                            HStack(spacing: 12) {
                                ZStack {
                                    RoundedRectangle(cornerRadius: 9, style: .continuous).fill(preview.bg)
                                        .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(preview.accent.opacity(0.6), lineWidth: 1.2))
                                        .frame(width: 40, height: 28)
                                    Circle().fill(preview.accent).frame(width: 11, height: 11)
                                }
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(item.title).font(.system(size: 14.5, weight: .bold)).foregroundStyle(theme.ink)
                                    Text(item.subtitle).font(.system(size: 11.5)).foregroundStyle(theme.inkMuted)
                                }
                                Spacer()
                                if selected { Image(systemName: "checkmark.circle.fill").foregroundStyle(theme.accent) }
                            }
                        }
                    }
                }
                .listRowBackground(theme.glassListRow)

                // 3. 涨跌色习惯
                Section("行情涨跌色彩习惯") {
                    Toggle(isOn: $intlColors) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(intlColors ? "国际模式：绿涨红跌" : "国内模式：红涨绿跌").font(.system(size: 14.5, weight: .semibold))
                            HStack(spacing: 8) {
                                DeltaPill(text: "+2.35%", direction: 1)
                                DeltaPill(text: "-1.42%", direction: -1)
                            }
                        }
                    }
                }
                .listRowBackground(theme.glassListRow)

                // 4. 永久用户数据保护与备份
                Section {
                    HStack {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Documents 永久保险库已启用")
                                .font(.system(size: 14, weight: .bold)).foregroundStyle(theme.ink)
                            Text("已自动守护：自选 \(store.universalWatchlist.count) 项 · 持仓 \(PortfolioLedgerStore.shared.positions.count) 笔 · 预警 \(store.alerts.count) 条")
                                .font(.system(size: 11.5, design: .monospaced)).foregroundStyle(theme.inkMuted)
                        }
                        Spacer()
                        Image(systemName: "checkmark.shield.fill").foregroundStyle(theme.rawGreen)
                    }

                    Button {
                        let json = UserDataVault.shared.exportJSONString(
                            universalWatchlist: store.universalWatchlist,
                            watchlistIds: store.watchlistIds,
                            alerts: store.alerts,
                            positions: PortfolioLedgerStore.shared.positions
                        )
                        UIPasteboard.general.string = json
                        RadarHaptics.medium()
                        store.showToast("已复制完整备份 JSON（自选+持仓+预警+设置）")
                    } label: {
                        Label("一键复制全部数据备份 JSON", systemImage: "doc.on.doc.fill")
                            .font(.system(size: 13.5, weight: .semibold)).foregroundStyle(theme.accent)
                    }

                    Button {
                        importText = ""
                        importError = nil
                        subSheet = .importBackup
                    } label: {
                        Label("从备份 JSON 恢复全部数据", systemImage: "square.and.arrow.down.fill")
                            .font(.system(size: 13.5, weight: .semibold)).foregroundStyle(theme.blue)
                    }
                } header: {
                    Text("用户数据防丢与跨签名迁移备份")
                } footer: {
                    Text("覆盖安装新版观潮会自动保留全部数据；若在全能签更换了证书或 Bundle ID，可先复制备份再在新包中一键恢复。")
                        .font(.system(size: 11)).foregroundStyle(theme.inkMuted)
                }
                .listRowBackground(theme.glassListRow)

                // 5. 同步策略
                Section("启动速度与数据同步策略") {
                    ForEach(SyncPolicy.allCases) { p in
                        Button {
                            RadarHaptics.selection()
                            syncPolicyRaw = p.rawValue
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(p.title).font(.system(size: 14, weight: .semibold)).foregroundStyle(theme.ink)
                                    Text(p.subtitle).font(.system(size: 11.5)).foregroundStyle(theme.inkMuted)
                                }
                                Spacer()
                                if syncPolicyRaw == p.rawValue { Image(systemName: "checkmark").foregroundStyle(theme.accent).fontWeight(.bold) }
                            }
                        }
                    }
                }
                .listRowBackground(theme.glassListRow)

                // 6. 通道诊断
                Section {
                    HStack {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("双层 26 路永不停更实时同步").font(.system(size: 14.5, weight: .bold))
                            Text("状态：\(store.lastSyncText)").font(.system(size: 12, design: .monospaced)).foregroundStyle(theme.inkMuted)
                        }
                        Spacer()
                        Button {
                            RadarHaptics.medium()
                            Task { await store.refreshAll(silent: false) }
                        } label: {
                            if store.isSyncing { ProgressView() } else {
                                Text("全量刷新").font(.system(size: 12.5, weight: .bold)).foregroundStyle(theme.onAccent)
                                    .padding(.horizontal, 11).padding(.vertical, 6).background(Capsule().fill(theme.accent))
                            }
                        }
                        .buttonStyle(.borderless)
                        .disabled(store.isSyncing)
                    }

                    Button {
                        router.dismissOverlaysAndPush(.dataHealthCenter)
                    } label: {
                        HStack {
                            Label("打开数据鲜度与 26 路通道诊断中心", systemImage: "checkmark.shield.fill")
                                .font(.system(size: 13.5, weight: .bold)).foregroundStyle(theme.accent)
                            Spacer()
                            Image(systemName: "chevron.right").font(.system(size: 11)).foregroundStyle(theme.inkMuted)
                        }
                    }
                } header: {
                    Text("实时直连通道延迟 (\(store.channels.filter(\.ok).count)/\(max(store.channels.count, 20)))")
                }
                .listRowBackground(theme.glassListRow)

                // 7. 应用更新
                Section("应用更新 · 全能签软件源 & 离线库热更新") {
                    Button {
                        subSheet = .updateCenter
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: "arrow.down.app.fill")
                                .font(.system(size: 18))
                                .foregroundStyle(theme.accent)
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 6) {
                                    Text("检查新版 / 全能签软件源 / 离线库热更新")
                                        .font(.system(size: 14, weight: .bold)).foregroundStyle(theme.ink)
                                    if updater.hasNewerAppVersion {
                                        Text("NEW").font(.system(size: 9.5, weight: .bold, design: .monospaced))
                                            .foregroundStyle(.white)
                                            .padding(.horizontal, 6).padding(.vertical, 2)
                                            .background(Capsule().fill(theme.rawRed))
                                    }
                                }
                                Text(updater.lastCheckMessage)
                                    .font(.system(size: 11.5)).foregroundStyle(theme.inkMuted).lineLimit(1)
                            }
                            Spacer()
                            Image(systemName: "chevron.right").font(.system(size: 11)).foregroundStyle(theme.inkMuted)
                        }
                    }

                    Button {
                        UIPasteboard.general.string = AppUpdateManager.cdnSourceURL
                        RadarHaptics.light()
                        store.showToast("已复制全能签软件源链接，去全能签→软件源粘贴")
                    } label: {
                        Label("一键复制全能签专属软件源链接", systemImage: "doc.on.doc.fill")
                            .font(.system(size: 13.5, weight: .semibold)).foregroundStyle(theme.accent)
                    }
                }
                .listRowBackground(theme.glassListRow)

                Section("维护") {
                    Button(role: .destructive) { store.resetCacheToBundled() } label: {
                        Label("恢复内置行情基线快照（不删自选/持仓）", systemImage: "arrow.counterclockwise")
                    }
                    HStack {
                        Text("版本")
                        Spacer()
                        Text("v\(updater.currentVersion) · SwiftUI").font(.system(size: 13, design: .monospaced)).foregroundStyle(theme.inkMuted)
                    }
                }
                .listRowBackground(theme.glassListRow)
            }
            .scrollContentBackground(.hidden)
            .background(AmbientCanvasBackground())
            .navigationTitle("终端设置与外观")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .navigationBarTrailing) { Button("完成") { dismiss() }.fontWeight(.semibold) } }
            .sheet(item: $subSheet) { mode in
                switch mode {
                case .updateCenter:
                    AppUpdateCenterSheet()
                        .environmentObject(store)
                        .environmentObject(updater)
                        .environment(\.radarTheme, theme)
                        .preferredColorScheme(theme.colorScheme)
                        .liquidGlassSheetBackdrop()
                case .importBackup:
                    importBackupSheet
                        .environment(\.radarTheme, theme)
                        .preferredColorScheme(theme.colorScheme)
                        .liquidGlassSheetBackdrop()
                }
            }
        }
    }

    private func glassPresetBtn(_ title: String, _ val: Double) -> some View {
        let active = abs(glassOpacity - val) < 0.04
        return Button {
            RadarHaptics.selection()
            withAnimation(RadarMotion.micro) { glassOpacity = val }
        } label: {
            Text(title)
                .font(.system(size: 11.5, weight: active ? .bold : .medium))
                .foregroundStyle(active ? theme.onAccent : theme.inkSecondary)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 7)
                .background(RoundedRectangle(cornerRadius: 9).fill(active ? theme.accent : theme.cardSecondary))
        }
        .buttonStyle(.plain)
    }

    private var importBackupSheet: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 12) {
                Text("请先导出当前数据。恢复时，备份中的非空列表会替换对应的自选、持仓、预警或搜索记录；空列表保留本机内容。")
                    .font(.system(size: 12.5)).foregroundStyle(theme.inkSecondary)

                TextEditor(text: $importText)
                    .font(.system(size: 11.5, design: .monospaced))
                    .frame(minHeight: 180)
                    .padding(8)
                    .liquidGlassInset(cornerRadius: 12)

                if let err = importError {
                    Text(err).font(.system(size: 12, weight: .semibold)).foregroundStyle(theme.rawRed)
                }

                HStack(spacing: 10) {
                    Button("粘贴剪贴板") {
                        importText = UIPasteboard.general.string ?? ""
                    }
                    .font(.system(size: 13.5, weight: .semibold)).foregroundStyle(theme.inkSecondary)
                    .frame(maxWidth: .infinity).padding(.vertical, 12)
                    .background(RoundedRectangle(cornerRadius: 12).fill(theme.cardSecondary))

                    Button("立即恢复数据") {
                        switch UserDataVault.shared.parseImportJSON(importText) {
                        case .success(let payload):
                            store.applyBackupPayload(payload)
                            if !payload.positions.isEmpty {
                                PortfolioLedgerStore.shared.replaceAll(payload.positions)
                            }
                            if let go = payload.glassOpacity { glassOpacity = go }
                            if let th = payload.themeRaw { themeRaw = th }
                            if let ic = payload.intlColors { intlColors = ic }
                            RadarHaptics.medium()
                            store.showToast("数据恢复成功！自选 \(payload.universalWatchlist.count) · 持仓 \(payload.positions.count) · 预警 \(payload.alerts.count)")
                            subSheet = nil
                        case .failure(let err):
                            importError = err.localizedDescription
                        }
                    }
                    .font(.system(size: 13.5, weight: .bold)).foregroundStyle(theme.onAccent)
                    .frame(maxWidth: .infinity).padding(.vertical, 12)
                    .background(RoundedRectangle(cornerRadius: 12).fill(theme.accent))
                }
                Spacer()
            }
            .padding(16)
            .background(AmbientCanvasBackground())
            .navigationTitle("导入备份恢复")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) { Button("关闭") { subSheet = nil } }
            }
        }
    }
}
