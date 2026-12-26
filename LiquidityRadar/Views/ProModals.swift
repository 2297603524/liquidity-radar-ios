import SwiftUI
import UIKit

// MARK: - 1. Spotlight 全库秒搜

struct GlobalSearchSheet: View {
    @EnvironmentObject private var store: MarketStore
    @EnvironmentObject private var router: AppRouter
    @Environment(\.radarTheme) private var theme
    @Environment(\.dismiss) private var dismiss

    @State private var query: String = ""
    // GC-025: 后台异步执行 Omni-Search SQLite 6表检索，彻底消除输入法每打一字的主线程卡顿
    @State private var matchedFlagships: [UniverseAssetItem] = []
    @State private var matchedCNStocks: [CNStockItem] = []
    @State private var matchedCNFunds: [CNFundItem] = []
    @State private var matchedChapters: [PlaybookChapter] = []
    @State private var matchedCrises: [CrisisCaseItem] = []
    @State private var matchedCBonds: [AShareCBondItem] = []
    private let hotTags = ["NVDA", "腾讯", "茅台", "黄金", "股债ERP", "中美利差", "净流动性", "两融", "恒生科技", "次贷"]

    private var q: String { query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }

    private var matchedAssets: [AssetDestination] {
        guard !q.isEmpty else { return Array(MarketStore.catalog.prefix(8)) }
        return MarketStore.catalog.filter {
            $0.title.lowercased().contains(q) || $0.subtitle.lowercased().contains(q) || $0.id.lowercased().contains(q)
        }
    }

    private var matchedEva: [EvaItem] {
        let all = store.data?.eva.items ?? []
        guard !q.isEmpty else { return [] }
        return all.filter { $0.name.lowercased().contains(q) || $0.code.lowercased().contains(q) }
    }

    private var totalHits: Int {
        matchedAssets.count + matchedFlagships.count + matchedCNStocks.count + matchedCNFunds.count + matchedCBonds.count + matchedEva.count + matchedChapters.count + matchedCrises.count
    }

    var body: some View {
        NavigationStack {
            List {
                if q.isEmpty {
                    Section("热门秒搜（覆盖 8,000+ 全市场标的与研报）") {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(hotTags, id: \.self) { tag in
                                    Button { query = tag } label: {
                                        Text(tag).font(.system(size: 12.5, weight: .semibold)).foregroundStyle(theme.accent)
                                            .padding(.horizontal, 12).padding(.vertical, 6).background(Capsule().fill(theme.accent.opacity(0.14)))
                                    }.buttonStyle(.plain)
                                }
                            }.padding(.vertical, 4)
                        }
                    }
                    .listRowBackground(theme.glassListRow)
                }

                if !q.isEmpty && totalHits == 0 {
                    Section {
                        RadarEmptyStateView(
                            icon: "magnifyingglass",
                            title: "全库未找到「\(query)」",
                            message: "已检索 61 项宏观宽基、5,504 只 A股、2,041 只基金、527 只全球旗舰、304 只可转债、核心估值指数、60 章书库及 30 场危机。",
                            primaryTitle: "清空搜索词",
                            primaryAction: { query = "" }
                        )
                    }
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
                }

                if !matchedAssets.isEmpty {
                    Section(q.isEmpty ? "核心宏观与跨资产" : "宏观与跨资产 (\(matchedAssets.count))") {
                        ForEach(matchedAssets) { asset in
                            let s = store.series(for: asset.id)
                            Button {
                                router.dismissOverlaysAndPush(.assetDetail(id: asset.id))
                            } label: {
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(asset.title).font(.system(size: 14.5, weight: .bold)).foregroundStyle(theme.ink)
                                        Text(asset.subtitle).font(.system(size: 11.5)).foregroundStyle(theme.inkMuted).lineLimit(1)
                                    }
                                    Spacer()
                                    Text(Fmt.num(s.last?.value, digits: asset.digits) + asset.unit)
                                        .font(.system(size: 13.5, weight: .semibold, design: .monospaced)).foregroundStyle(theme.ink)
                                    Image(systemName: "chevron.right").font(.system(size: 10)).foregroundStyle(theme.inkMuted)
                                }
                            }
                        }
                    }
                    .listRowBackground(theme.glassListRow)
                }

                if !matchedFlagships.isEmpty {
                    Section("全球 527 旗舰池 (\(matchedFlagships.count))") {
                        ForEach(matchedFlagships) { u in
                            let cur: String = {
                                switch u.market {
                                case "US", "CRYPTO": return "$"
                                case "HK": return "HK$"
                                case "FUT": return u.symbol.hasSuffix("0") ? "¥" : ""
                                default: return "¥"
                                }
                            }()
                            Button {
                                router.dismissOverlaysAndPush(.universeStockDetail(symbol: u.symbol, title: u.name, subtitle: "\(u.market) · \(u.sector) · \(u.barsCount)日K", market: u.market, currency: cur, price: u.price, pct: u.pct1d))
                            } label: {
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(u.name).font(.system(size: 14.5, weight: .bold)).foregroundStyle(theme.ink)
                                        Text("\(u.symbol) · \(u.market) · \(u.sector)").font(.system(size: 11, design: .monospaced)).foregroundStyle(theme.inkMuted)
                                    }
                                    Spacer()
                                    Text("\(cur)\(Fmt.num(u.price, digits: 2))").font(.system(size: 13, weight: .bold, design: .monospaced)).foregroundStyle(theme.ink)
                                    Image(systemName: "chevron.right").font(.system(size: 10)).foregroundStyle(theme.inkMuted)
                                }
                            }
                        }
                    }
                    .listRowBackground(theme.glassListRow)
                }

                if !matchedCNStocks.isEmpty {
                    Section("A 股全市场 5,504 股 (\(matchedCNStocks.count))") {
                        ForEach(matchedCNStocks) { st in
                            Button {
                                router.dismissOverlaysAndPush(.universeStockDetail(symbol: st.symbol, title: st.name, subtitle: "A股 \(st.code) · 市值 \(Fmt.num(st.mktcapYi, digits: 0))亿", market: "CN", currency: "¥", price: st.price, pct: st.pct))
                            } label: {
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(st.name).font(.system(size: 14.5, weight: .bold)).foregroundStyle(theme.ink)
                                        Text("\(st.code) · PE \(st.pe > 0 ? Fmt.num(st.pe, digits: 1) : "亏") · 市值 \(Fmt.num(st.mktcapYi, digits: 0))亿").font(.system(size: 11, design: .monospaced)).foregroundStyle(theme.inkMuted)
                                    }
                                    Spacer()
                                    Text("¥\(Fmt.num(st.price, digits: 2))").font(.system(size: 13, weight: .bold, design: .monospaced)).foregroundStyle(theme.ink)
                                    Image(systemName: "chevron.right").font(.system(size: 10)).foregroundStyle(theme.inkMuted)
                                }
                            }
                        }
                    }
                    .listRowBackground(theme.glassListRow)
                }

                if !matchedCBonds.isEmpty {
                    Section("可转债双低 (\(matchedCBonds.count))") {
                        ForEach(matchedCBonds) { cb in
                            Button {
                                let targetSym = cb.stockSymbol.isEmpty ? cb.symbol : cb.stockSymbol
                                let targetTitle = cb.stockName.isEmpty ? cb.name : cb.stockName
                                router.dismissOverlaysAndPush(.universeStockDetail(symbol: targetSym, title: targetTitle, subtitle: "可转债 \(cb.name) (\(cb.code)) · 双低 \(Fmt.num(cb.doubleLow, digits: 1))", market: "CN", currency: "¥", price: cb.price, pct: cb.chgPct))
                            } label: {
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(cb.name).font(.system(size: 14.5, weight: .bold)).foregroundStyle(theme.ink)
                                        Text("\(cb.code) · 双低 \(Fmt.num(cb.doubleLow, digits: 1)) · 溢价 \(Fmt.signed(cb.premiumPct, digits: 1, suffix: "%"))").font(.system(size: 11, design: .monospaced)).foregroundStyle(theme.inkMuted)
                                    }
                                    Spacer()
                                    Text("¥\(Fmt.num(cb.price, digits: 2))").font(.system(size: 13.5, weight: .bold, design: .monospaced)).foregroundStyle(theme.ink)
                                    DeltaPill(text: Fmt.signed(cb.chgPct, digits: 2, suffix: "%"), direction: cb.chgPct >= 0 ? 1 : -1)
                                }
                            }
                        }
                    }
                    .listRowBackground(theme.glassListRow)
                }

                if !matchedCNFunds.isEmpty {
                    Section("场内 ETF / LOF (\(matchedCNFunds.count))") {
                        ForEach(matchedCNFunds) { f in
                            Button {
                                router.dismissOverlaysAndPush(.universeStockDetail(symbol: f.symbol, title: f.name, subtitle: "\(f.fundType) \(f.code)", market: "ETF", currency: "¥", price: f.price, pct: f.pct))
                            } label: {
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(f.name).font(.system(size: 14.5, weight: .semibold)).foregroundStyle(theme.ink)
                                        Text("\(f.code) · \(f.fundType)").font(.system(size: 11, design: .monospaced)).foregroundStyle(theme.inkMuted)
                                    }
                                    Spacer()
                                    Text("¥\(Fmt.num(f.price, digits: 3))").font(.system(size: 13, design: .monospaced)).foregroundStyle(theme.ink)
                                    Image(systemName: "chevron.right").font(.system(size: 10)).foregroundStyle(theme.inkMuted)
                                }
                            }
                        }
                    }
                    .listRowBackground(theme.glassListRow)
                }

                if !matchedEva.isEmpty {
                    Section("指数估值 (\(matchedEva.count))") {
                        ForEach(matchedEva) { item in
                            Button {
                                router.dismissOverlaysAndPush(.valuationDetail(code: item.code))
                            } label: {
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(item.name).font(.system(size: 14.5, weight: .semibold)).foregroundStyle(theme.ink)
                                        Text("\(item.code) · PE \(Fmt.num(item.pe, digits: 1)) · 息 \(Fmt.num(item.div, digits: 2))%").font(.system(size: 11.5, design: .monospaced)).foregroundStyle(theme.inkMuted)
                                    }
                                    Spacer()
                                    Text("\(Fmt.num(item.pePct, digits: 1))% 分位").font(.system(size: 12.5, weight: .bold, design: .monospaced)).foregroundStyle(theme.zoneColor(item.zone))
                                }
                            }
                        }
                    }
                    .listRowBackground(theme.glassListRow)
                }

                if !matchedChapters.isEmpty {
                    Section("60 章投研书库 (\(matchedChapters.count))") {
                        ForEach(matchedChapters) { ch in
                            Button {
                                router.dismissOverlaysAndPush(.playbookDetail(id: ch.id))
                            } label: {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(ch.title).font(.system(size: 14, weight: .bold)).foregroundStyle(theme.ink)
                                    Text("\(ch.cat) · \(ch.keyRule)").font(.system(size: 11)).foregroundStyle(theme.inkMuted).lineLimit(1)
                                }
                            }
                        }
                    }
                    .listRowBackground(theme.glassListRow)
                }

                if !matchedCrises.isEmpty {
                    Section("30 场百年危机档案 (\(matchedCrises.count))") {
                        ForEach(matchedCrises) { c in
                            Button {
                                router.dismissOverlaysAndPush(.crisisDetail(id: c.id))
                            } label: {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("\(c.period) · \(c.title)").font(.system(size: 14, weight: .bold)).foregroundStyle(theme.ink)
                                    Text(c.peakStats).font(.system(size: 11, design: .monospaced)).foregroundStyle(theme.rawRed).lineLimit(1)
                                }
                            }
                        }
                    }
                    .listRowBackground(theme.glassListRow)
                }
            }
            .scrollContentBackground(.hidden)
            .background(AmbientCanvasBackground())
            .navigationTitle("全库 Omni-Search 秒搜")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "搜 5,504 A股 / 2,041 基金 / 527 全球旗舰 / 宏观 / 书库 / 危机")
            .toolbar { ToolbarItem(placement: .navigationBarTrailing) { Button("关闭") { dismiss() }.fontWeight(.semibold) } }
            .task(id: query) {
                let rawQ = query.trimmingCharacters(in: .whitespacesAndNewlines)
                let lowQ = rawQ.lowercased()
                guard !lowQ.isEmpty else {
                    matchedFlagships = []; matchedCNStocks = []; matchedCNFunds = []
                    matchedChapters = []; matchedCrises = []; matchedCBonds = []
                    return
                }
                try? await Task.sleep(nanoseconds: 100_000_000)
                guard !Task.isCancelled else { return }
                let res = await Task.detached(priority: .userInitiated) {
                    let fl = Array(UniverseDB.shared.queryUniverseAssets(market: "ALL", query: rawQ, sortBy: "trend").prefix(12))
                    let st = UniverseDB.shared.queryCNStocks(query: rawQ, preset: .hotAmount, sort: .amountDesc, limit: 12)
                    let fn = UniverseDB.shared.queryCNFunds(query: rawQ, limit: 10)
                    let ch = Array(UniverseDB.shared.fetchResearchChapters().filter {
                        $0.title.lowercased().contains(lowQ) || $0.summary.lowercased().contains(lowQ) || $0.cat.lowercased().contains(lowQ)
                    }.prefix(8))
                    let cr = Array(UniverseDB.shared.fetchCrises().filter {
                        $0.title.lowercased().contains(lowQ) || $0.period.contains(lowQ) || $0.triggerCause.lowercased().contains(lowQ)
                    }.prefix(6))
                    let cb = Array(UniverseDB.shared.fetchAShareCBonds(sortBy: "doubleLow").filter {
                        $0.name.lowercased().contains(lowQ) || $0.code.contains(lowQ) || $0.stockName.lowercased().contains(lowQ)
                    }.prefix(8))
                    return (fl, st, fn, ch, cr, cb)
                }.value
                guard !Task.isCancelled else { return }
                matchedFlagships = res.0; matchedCNStocks = res.1; matchedCNFunds = res.2
                matchedChapters = res.3; matchedCrises = res.4; matchedCBonds = res.5
            }
        }
    }
}

// MARK: - 1.5 自选观察快捷管理器（30 项资产一键勾选）

struct WatchlistManagerSheet: View {
    @EnvironmentObject private var store: MarketStore
    @Environment(\.radarTheme) private var theme
    @Environment(\.dismiss) private var dismiss

    @State private var query: String = ""

    private var filtered: [AssetDestination] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return MarketStore.catalog }
        return MarketStore.catalog.filter {
            $0.title.lowercased().contains(q) || $0.subtitle.lowercased().contains(q)
        }
    }

    var body: some View {
        NavigationStack {
            List {
                Section("点击星标添加或移出首页自选条（已选 \(store.watchlistIds.count) 项）") {
                    if filtered.isEmpty {
                        RadarEmptyStateView(
                            icon: "magnifyingglass",
                            title: "未找到「\(query)」",
                            message: "没有匹配的跨资产或宏观指标，点击下方恢复查看全部 45 项目录。",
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
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "筛选 45 项跨资产与宏观指标")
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

// MARK: - 2. 智能阈值预警中心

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

    var body: some View {
        NavigationStack {
            List {
                let hits = store.triggeredAlerts
                if !hits.isEmpty {
                    Section("已触发预警 (\(hits.count)) · 点按可调阈值") {
                        ForEach(hits) { alert in
                            let cur = store.series(for: alert.assetId).last?.value
                            HStack(spacing: 10) {
                                Button {
                                    RadarHaptics.light()
                                    activeSheet = .edit(alert)
                                } label: {
                                    HStack(spacing: 10) {
                                        Image(systemName: "bell.badge.fill").font(.system(size: 17)).foregroundStyle(theme.rawRed)
                                        VStack(alignment: .leading, spacing: 3) {
                                            Text("\(alert.assetTitle) \(alert.condition.symbol) \(Fmt.num(alert.threshold, digits: 2))\(alert.unit)")
                                                .font(.system(size: 14, weight: .bold)).foregroundStyle(theme.ink)
                                            Text("现值：\(Fmt.num(cur, digits: 2))\(alert.unit)" + (alert.note.isEmpty ? "" : " · \(alert.note)"))
                                                .font(.system(size: 11.5)).foregroundStyle(theme.rawRed).lineLimit(1)
                                        }
                                        Spacer(minLength: 4)
                                    }
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)

                                Button {
                                    RadarHaptics.light()
                                    activeSheet = .edit(alert)
                                } label: {
                                    Image(systemName: "pencil")
                                        .font(.system(size: 13.5, weight: .semibold))
                                        .foregroundStyle(theme.accent)
                                        .frame(width: 30, height: 30)
                                        .background(Circle().fill(theme.accent.opacity(0.14)))
                                }
                                .buttonStyle(.borderless)
                                .accessibilityLabel("修改预警")

                                Button {
                                    RadarHaptics.medium()
                                    withAnimation(.easeOut(duration: 0.2)) {
                                        store.deleteAlert(id: alert.id)
                                    }
                                } label: {
                                    Image(systemName: "trash.circle.fill")
                                        .font(.system(size: 21))
                                        .foregroundStyle(theme.rawRed.opacity(0.85))
                                }
                                .buttonStyle(.borderless)
                                .accessibilityLabel("删除预警")
                            }
                            .padding(.vertical, 3)
                            .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                                Button(role: .destructive) {
                                    withAnimation { store.deleteAlert(id: alert.id) }
                                } label: { Label("删除", systemImage: "trash") }
                                Button {
                                    activeSheet = .edit(alert)
                                } label: { Label("修改", systemImage: "pencil") }
                                .tint(theme.accent)
                            }
                        }
                    }
                    .listRowBackground(theme.glassListRow)
                }

                Section {
                    HStack {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("本地系统提醒通知").font(.system(size: 14, weight: .semibold))
                            Text(store.notificationsAuthorized ? "已授权推送" : "触发阈值时自动弹出提醒").font(.system(size: 11.5)).foregroundStyle(theme.inkMuted)
                        }
                        Spacer()
                        Button(store.notificationsAuthorized ? "已开启" : "开启通知") { store.requestNotificationPermission() }
                            .font(.system(size: 12.5, weight: .semibold)).foregroundStyle(store.notificationsAuthorized ? theme.rawGreen : theme.accent)
                            .buttonStyle(.borderless)
                    }
                }
                .listRowBackground(theme.glassListRow)

                Section {
                    if store.alerts.isEmpty {
                        RadarEmptyStateView(
                            icon: "bell.slash",
                            title: "尚未设置价格与宏观预警",
                            message: "点击左上角「新建」为黄金、VIX、实际利率或沪深300 ERP 添加阈值提醒。",
                            primaryTitle: "新建第一条预警",
                            primaryAction: { activeSheet = .create },
                            secondaryTitle: "恢复推荐预警",
                            secondaryAction: { store.restoreDefaultAlerts() }
                        )
                    } else {
                        ForEach(store.alerts) { alert in
                            let cur = store.series(for: alert.assetId).last?.value
                            let hit = alert.isTriggered(currentValue: cur)
                            HStack(spacing: 8) {
                                Button {
                                    RadarHaptics.light()
                                    activeSheet = .edit(alert)
                                } label: {
                                    HStack(spacing: 9) {
                                        Circle().fill(hit ? theme.rawRed : (alert.enabled ? theme.rawGreen : theme.inkMuted.opacity(0.4))).frame(width: 8, height: 8)
                                        VStack(alignment: .leading, spacing: 3) {
                                            HStack(spacing: 6) {
                                                Text(alert.assetTitle).font(.system(size: 14.5, weight: .bold)).foregroundStyle(theme.ink).lineLimit(1)
                                                Text("\(alert.condition.symbol) \(Fmt.num(alert.threshold, digits: 2))\(alert.unit)")
                                                    .font(.system(size: 12.5, weight: .semibold, design: .monospaced)).foregroundStyle(hit ? theme.rawRed : theme.accent)
                                            }
                                            Text("现值 \(Fmt.num(cur, digits: 2))\(alert.unit)" + (alert.note.isEmpty ? "" : " · \(alert.note)"))
                                                .font(.system(size: 11.5)).foregroundStyle(theme.inkMuted).lineLimit(1)
                                        }
                                        Spacer(minLength: 2)
                                    }
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)

                                Toggle("", isOn: Binding(get: { alert.enabled }, set: { _ in RadarHaptics.light(); store.toggleAlert(id: alert.id) }))
                                    .labelsHidden()
                                    .scaleEffect(0.84)

                                Button {
                                    RadarHaptics.light()
                                    activeSheet = .edit(alert)
                                } label: {
                                    Image(systemName: "pencil")
                                        .font(.system(size: 13, weight: .semibold))
                                        .foregroundStyle(theme.accent)
                                        .frame(width: 28, height: 28)
                                        .background(Circle().fill(theme.accent.opacity(0.14)))
                                }
                                .buttonStyle(.borderless)
                                .accessibilityLabel("修改预警")

                                Button {
                                    RadarHaptics.medium()
                                    withAnimation(.easeOut(duration: 0.2)) {
                                        store.deleteAlert(id: alert.id)
                                    }
                                } label: {
                                    Image(systemName: "trash")
                                        .font(.system(size: 13, weight: .semibold))
                                        .foregroundStyle(theme.rawRed)
                                        .frame(width: 28, height: 28)
                                        .background(Circle().fill(theme.rawRed.opacity(0.12)))
                                }
                                .buttonStyle(.borderless)
                                .accessibilityLabel("删除预警")
                            }
                            .padding(.vertical, 2)
                            .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                                Button(role: .destructive) {
                                    withAnimation { store.deleteAlert(id: alert.id) }
                                } label: { Label("删除", systemImage: "trash") }
                                Button {
                                    activeSheet = .edit(alert)
                                } label: { Label("修改", systemImage: "pencil") }
                                .tint(theme.accent)
                            }
                        }
                        .onDelete { offsets in
                            let ids = offsets.compactMap { store.alerts.indices.contains($0) ? store.alerts[$0].id : nil }
                            withAnimation {
                                for id in ids { store.deleteAlert(id: id) }
                            }
                        }
                    }
                } header: {
                    HStack {
                        Text("全部预警规则 (\(store.alerts.count))")
                        Spacer()
                        if !store.alerts.isEmpty {
                            Button("清空全部") {
                                showClearConfirm = true
                            }
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(theme.rawRed)
                            .textCase(nil)
                        }
                    }
                } footer: {
                    if !store.alerts.isEmpty {
                        Text("提示：点击任意预警行、右侧铅笔图标或向左滑动均可修改标的、方向、阈值与备注；点垃圾桶或右上角「编辑」可删除。")
                            .font(.system(size: 11))
                            .foregroundStyle(theme.inkMuted)
                    }
                }
                .listRowBackground(theme.glassListRow)
            }
            .scrollContentBackground(.hidden)
            .background(AmbientCanvasBackground())
            .navigationTitle("智能预警中心")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button { activeSheet = .create } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "plus.circle.fill")
                            Text("新建")
                        }.font(.system(size: 14, weight: .semibold))
                    }
                }
                ToolbarItemGroup(placement: .navigationBarTrailing) {
                    if !store.alerts.isEmpty {
                        EditButton()
                            .font(.system(size: 14, weight: .medium))
                    }
                    Button("完成") { dismiss() }.fontWeight(.semibold)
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
        }
    }
}

struct CreateAlertSheet: View {
    @EnvironmentObject private var store: MarketStore
    @Environment(\.radarTheme) private var theme
    @Environment(\.dismiss) private var dismiss

    let initialAssetId: String
    var editingAlert: PriceAlert? = nil

    @State private var selectedId: String
    @State private var condition: AlertCondition
    @State private var thresholdStr: String
    @State private var note: String
    @State private var enabled: Bool
    @State private var didLoadInitialValue: Bool = false

    init(initialAssetId: String, editingAlert: PriceAlert? = nil) {
        self.initialAssetId = initialAssetId
        self.editingAlert = editingAlert
        _selectedId = State(initialValue: editingAlert?.assetId ?? initialAssetId)
        _condition = State(initialValue: editingAlert?.condition ?? .above)
        _thresholdStr = State(initialValue: "")
        _note = State(initialValue: editingAlert?.note ?? "")
        _enabled = State(initialValue: editingAlert?.enabled ?? true)
    }

    private var isEditing: Bool { editingAlert != nil }
    private var selectedAsset: AssetDestination { store.asset(for: selectedId) ?? MarketStore.catalog[0] }
    private var currentAssetValue: Double? { store.series(for: selectedId).last?.value }

    private func applyQuickOffset(_ pct: Double) {
        let base = Double(thresholdStr.trimmingCharacters(in: .whitespacesAndNewlines)) ?? currentAssetValue ?? 0
        guard base.isFinite else { return }
        let nextVal: Double
        if pct == 0, let cur = currentAssetValue {
            nextVal = cur
        } else {
            nextVal = base * (1.0 + pct)
        }
        thresholdStr = String(format: "%.\(selectedAsset.digits)f", nextVal)
        RadarHaptics.selection()
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("监控标的") {
                    Picker("资产 / 指标", selection: $selectedId) {
                        ForEach(MarketStore.catalog) { item in Text(item.title).tag(item.id) }
                    }
                    HStack {
                        Text("当前最新值").foregroundStyle(theme.inkSecondary)
                        Spacer()
                        Text(Fmt.num(currentAssetValue, digits: selectedAsset.digits) + selectedAsset.unit)
                            .font(.system(size: 14, weight: .bold, design: .monospaced)).foregroundStyle(theme.accent)
                    }
                }
                .listRowBackground(theme.glassListRow)

                Section("触发条件") {
                    Picker("方向", selection: $condition) {
                        ForEach(AlertCondition.allCases) { c in Text(c.label).tag(c) }
                    }.pickerStyle(.segmented)

                    HStack {
                        Text("阈值 (\(selectedAsset.unit.isEmpty ? "数值" : selectedAsset.unit))")
                        TextField("输入数字", text: $thresholdStr)
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                            .font(.system(size: 15, weight: .bold, design: .monospaced))
                    }

                    // 快捷微调行（一键 ±2% / ±5% 或恢复现值）
                    HStack(spacing: 6) {
                        quickAdjustChip("-5%") { applyQuickOffset(-0.05) }
                        quickAdjustChip("-2%") { applyQuickOffset(-0.02) }
                        quickAdjustChip("现值") { applyQuickOffset(0) }
                        quickAdjustChip("+2%") { applyQuickOffset(0.02) }
                        quickAdjustChip("+5%") { applyQuickOffset(0.05) }
                    }
                    .padding(.vertical, 2)

                    TextField("备注说明（可选）", text: $note)

                    if isEditing {
                        Toggle("启用该预警规则", isOn: $enabled)
                            .tint(theme.accent)
                    }
                }
                .listRowBackground(theme.glassListRow)

                if let existing = editingAlert {
                    Section {
                        Button(role: .destructive) {
                            RadarHaptics.medium()
                            store.deleteAlert(id: existing.id)
                            dismiss()
                        } label: {
                            HStack {
                                Spacer()
                                Label("删除该条预警规则", systemImage: "trash")
                                    .font(.system(size: 14.5, weight: .semibold))
                                Spacer()
                            }
                        }
                    }
                    .listRowBackground(theme.glassListRow)
                }
            }
            .scrollContentBackground(.hidden)
            .background(AmbientCanvasBackground())
            .navigationTitle(isEditing ? "修改智能预警" : "新建智能预警")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("保存") {
                        if let val = Double(thresholdStr.trimmingCharacters(in: .whitespacesAndNewlines)) {
                            if let existing = editingAlert {
                                let updated = PriceAlert(
                                    id: existing.id,
                                    assetId: selectedAsset.id,
                                    assetTitle: selectedAsset.title,
                                    unit: selectedAsset.unit,
                                    condition: condition,
                                    threshold: val,
                                    enabled: enabled,
                                    note: note.trimmingCharacters(in: .whitespacesAndNewlines)
                                )
                                store.updateAlert(updated)
                            } else {
                                store.addAlert(PriceAlert(
                                    assetId: selectedAsset.id,
                                    assetTitle: selectedAsset.title,
                                    unit: selectedAsset.unit,
                                    condition: condition,
                                    threshold: val,
                                    enabled: true,
                                    note: note.trimmingCharacters(in: .whitespacesAndNewlines)
                                ))
                            }
                            RadarHaptics.medium()
                            dismiss()
                        }
                    }.fontWeight(.bold).disabled(Double(thresholdStr.trimmingCharacters(in: .whitespacesAndNewlines)) == nil)
                }
            }
            .onAppear {
                guard !didLoadInitialValue else { return }
                didLoadInitialValue = true
                if let existing = editingAlert {
                    let digits = store.asset(for: existing.assetId)?.digits ?? 2
                    thresholdStr = String(format: "%.\(digits)f", existing.threshold)
                } else if let cur = store.series(for: selectedId).last?.value {
                    thresholdStr = String(format: "%.\(selectedAsset.digits)f", cur)
                }
            }
            .onChange(of: selectedId) { newId in
                if let cur = store.series(for: newId).last?.value {
                    thresholdStr = String(format: "%.\(store.asset(for: newId)?.digits ?? 2)f", cur)
                }
            }
        }
    }

    private func quickAdjustChip(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                .foregroundStyle(theme.accent)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 6)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(theme.accent.opacity(0.12)))
        }
        .buttonStyle(.borderless)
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

// MARK: - 5. 旗舰设置（5 大奢华主题 + 红绿习惯 + 启动缓存策略 + 13 路极速直连诊断）

struct ProSettingsSheet: View {
    @EnvironmentObject private var store: MarketStore
    @EnvironmentObject private var router: AppRouter
    @EnvironmentObject private var updater: AppUpdateManager
    @Environment(\.radarTheme) private var theme
    @Environment(\.dismiss) private var dismiss

    @Binding var themeRaw: String
    @Binding var intlColors: Bool
    @AppStorage("lr.v5.syncPolicy") private var syncPolicyRaw: String = SyncPolicy.smart15m.rawValue
    @State private var showUpdateCenter: Bool = false

    var body: some View {
        NavigationStack {
            List {
                Section("视觉主题（5 套奢华金融皮肤）") {
                    ForEach(AppTheme.allCases) { item in
                        let selected = (themeRaw == item.rawValue)
                        let preview = RadarThemeTokens(mode: item, intlColors: intlColors)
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

                    ForEach(store.channels) { ch in
                        HStack(spacing: 10) {
                            Image(systemName: ch.ok ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                                .foregroundStyle(ch.ok ? theme.rawGreen : theme.accent)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(ch.name).font(.system(size: 13.5, weight: .semibold))
                                Text(ch.note).font(.system(size: 11)).foregroundStyle(theme.inkMuted).lineLimit(1)
                            }
                            Spacer()
                            VStack(alignment: .trailing, spacing: 2) {
                                Text(ch.updated).font(.system(size: 11.5, design: .monospaced))
                                Text("\(ch.latencyMs) ms").font(.system(size: 10.5, design: .monospaced)).foregroundStyle(theme.inkMuted)
                            }
                        }
                    }
                } header: {
                    Text("实时直连通道延迟 (\(store.channels.filter(\.ok).count)/\(max(store.channels.count, 20)))")
                }
                .listRowBackground(theme.glassListRow)

                Section("应用更新 · 全能签软件源 & 离线库热更新") {
                    Button {
                        showUpdateCenter = true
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
                        Label("恢复内置 v11.0 基线快照", systemImage: "arrow.counterclockwise")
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
            .navigationTitle("终端设置与同步")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .navigationBarTrailing) { Button("完成") { dismiss() }.fontWeight(.semibold) } }
            .sheet(isPresented: $showUpdateCenter) {
                AppUpdateCenterSheet()
                    .environmentObject(store)
                    .environmentObject(updater)
                    .environment(\.radarTheme, theme)
                    .preferredColorScheme(theme.colorScheme)
                    .liquidGlassSheetBackdrop()
            }
        }
    }
}
