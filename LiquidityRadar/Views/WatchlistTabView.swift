import SwiftUI
import UIKit

// MARK: - 全局可复用一键加自选星标按钮（覆盖全 App 8,000+ 标的/宏观/估值/板块）

struct UniversalWatchStarButton: View {
    @EnvironmentObject private var store: MarketStore
    @Environment(\.radarTheme) private var theme
    let item: UniversalWatchItem

    private var watched: Bool {
        store.isUniversalWatched(kind: item.kind, key: item.key)
    }

    var body: some View {
        Button {
            RadarHaptics.light()
            store.toggleUniversalWatch(item)
        } label: {
            Image(systemName: watched ? "star.fill" : "star")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(watched ? theme.accent : theme.inkMuted)
        }
        .accessibilityLabel(watched ? "移出自选" : "加入自选")
    }
}

// MARK: - 底部导航栏「自选」全宇宙自选中心 Tab（A股 / ETF / 估值指数 / 宏观跨资产 / 全球 / 行业概念全打通）

struct WatchlistTabView: View {
    @EnvironmentObject private var store: MarketStore
    @EnvironmentObject private var router: AppRouter
    @EnvironmentObject private var updater: AppUpdateManager
    @Environment(\.radarTheme) private var theme
    @Binding var activeSheet: ActiveProSheet?

    @State private var selectedFilter: String = "全部"
    @State private var watchQuery = ""
    @AppStorage("watchlist.sort") private var sortMode: Int = 0 // 0=自定义顺序, 1=涨幅↓, 2=跌幅↑, 3=按类别
    @State private var showAddSheet: Bool = false
    @State private var isEditingOrder: Bool = false
    @State private var quantScores: [String: (score: Int, riskFlags: Int, industry: String, riskSummary: String)] = [:]

    private let filterTabs: [String] = ["全部", "A股", "ETF", "估值", "宏观", "全球", "板块"]

    private var keyword: String { watchQuery.trimmingCharacters(in: .whitespacesAndNewlines) }

    private var filteredItems: [UniversalWatchItem] {
        let term = keyword
        let base = store.universalWatchlist.filter { item in
            guard selectedFilter == "全部" || item.kind.shortLabel == selectedFilter else { return false }
            return term.isEmpty || [item.title, item.key, item.extraCode, item.subtitle].contains {
                $0.localizedCaseInsensitiveContains(term)
            }
        }
        switch sortMode {
        case 1, 2:
            // 每只标的只解析一次涨跌幅。无数据项始终置后，相同涨幅沿用自选顺序。
            let descending = sortMode == 1
            let ranked = base.map { (item: $0, change: changePct(for: $0)) }
            return ranked.sorted { a, b in
                guard let left = a.change, left.isFinite else { return false }
                guard let right = b.change, right.isFinite else { return true }
                return descending ? left > right : left < right
            }.map { $0.item }
        case 3: return base.sorted { $0.kind.rawValue < $1.kind.rawValue }
        default: return base
        }
    }

    private func sectorRow(for item: UniversalWatchItem) -> TitanSectorRow? {
        guard let tf = store.data?.capital.titanFlow else { return nil }
        let list = item.isConcept ? tf.concepts : tf.industriesAll
        if !item.extraCode.isEmpty, let exact = list.first(where: { $0.code == item.extraCode }) {
            return exact
        }
        return list.first(where: { $0.name == item.title })
    }

    private func changePct(for item: UniversalWatchItem) -> Double? {
        switch item.kind {
        case .catalog:
            return store.series(for: item.key).dayPct
        case .stock, .etf, .global:
            if let live = store.liveQuote(for: item.key) { return live.pct }
            return dbPctCache[item.id]
        case .sector:
            return sectorRow(for: item)?.pct ?? dbPctCache[item.id]
        case .valuation:
            return nil
        }
    }

    private func openWatchItem(_ item: UniversalWatchItem) {
        switch item.kind {
        case .catalog:
            router.push(.assetDetail(id: item.key))
        case .valuation:
            router.push(.valuationDetail(code: item.key))
        case .sector:
            router.push(.sectorDetail(code: item.extraCode, name: item.title, isConcept: item.isConcept))
        case .stock, .etf, .global:
            let live = store.liveQuote(for: item.key)
            let px = live?.price ?? dbPriceCache[item.id] ?? 0
            let pct = live?.pct ?? dbPctCache[item.id] ?? 0
            router.push(.universeStockDetail(
                symbol: item.key, title: item.title,
                subtitle: item.subtitle.isEmpty ? item.kind.rawValue : item.subtitle,
                market: item.market, currency: item.currency, price: px, pct: pct
            ))
        }
    }

    private func refreshWatchQuotes() async {
        let targets: [(String, String)] = store.universalWatchlist.compactMap { it in
            switch it.kind {
            case .stock:  return (it.key, "CN")
            case .etf:    return (it.key, "ETF")
            case .global: return (it.key, it.market)
            default:      return nil
            }
        }
        if !targets.isEmpty {
            await store.refreshLiveBatchQuotes(symbols: targets)
        }
    }

    @State private var dbPctCache: [String: Double] = [:]
    @State private var dbPriceCache: [String: Double] = [:]
    @State private var industryStatCache: [String: AShareIndustryStatItem] = [:]

    private struct MetaRequest: Equatable {
        let revision: Int
        let database: String?
    }

    private func reloadQuantMeta() async {
        let items = store.universalWatchlist
        let worker = Task.detached(priority: .userInitiated) {
            var qMap: [String: (Int, Int, String, String)] = [:]
            var pMap: [String: Double] = [:]
            var pxMap: [String: Double] = [:]
            var indMap: [String: AShareIndustryStatItem] = [:]
            for it in items {
                if Task.isCancelled { break }
                switch it.kind {
                case .stock:
                    let raw = it.extraCode.isEmpty ? it.key : it.extraCode
                    let c = raw.lowercased().replacingOccurrences(of: "sh", with: "").replacingOccurrences(of: "sz", with: "").replacingOccurrences(of: "bj", with: "")
                    if let qf = UniverseDB.shared.fetchQuantFactor(code: c) {
                        qMap[c] = (qf.compositeScore, qf.riskFlags, qf.industry, qf.riskSummary)
                    }
                    if let snap = UniverseDB.shared.fetchCNStockPriceSnapshot(symbolOrCode: raw) {
                        pxMap[it.id] = snap.price
                        pMap[it.id] = snap.pct
                    }
                case .etf:
                    let code = String((it.extraCode.isEmpty ? it.key : it.extraCode).suffix(6))
                    if let fn = UniverseDB.shared.queryCNFunds(query: code, limit: 16).first(where: { $0.code == code }) {
                        pxMap[it.id] = fn.price
                        pMap[it.id] = fn.pct
                    }
                case .global:
                    if let u = UniverseDB.shared.queryUniverseAssets(market: "ALL", query: it.key).first(where: { $0.symbol.caseInsensitiveCompare(it.key) == .orderedSame }) {
                        pxMap[it.id] = u.price
                        pMap[it.id] = u.pct1d
                    }
                case .sector:
                    if !it.isConcept, let st = UniverseDB.shared.fetchIndustryStat(industry: it.title) {
                        indMap[it.title] = st
                        pMap[it.id] = st.avgPct
                    }
                default:
                    break
                }
            }
            return (qMap, pMap, pxMap, indMap)
        }
        let snapshot = await withTaskCancellationHandler(operation: {
            await worker.value
        }, onCancel: {
            worker.cancel()
        })
        guard !Task.isCancelled else { return }
        quantScores = snapshot.0
        dbPctCache = snapshot.1
        dbPriceCache = snapshot.2
        industryStatCache = snapshot.3
    }

    var body: some View {
        ScrollView(.vertical, showsIndicators: true) {
            VStack(alignment: .leading, spacing: 13) {
                let counts = store.watchCounts
                summaryHeroCard(counts)

                // 类型分组筛选条
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(filterTabs, id: \.self) { tab in
                            let active = selectedFilter == tab
                            let cnt = tab == "全部" ? store.universalWatchlist.count : (counts[tab] ?? 0)
                            Button {
                                RadarHaptics.selection()
                                selectedFilter = tab
                            } label: {
                                Text(cnt > 0 ? "\(tab) \(cnt)" : tab)
                                    .font(.system(size: 11.5, weight: active ? .bold : .medium))
                                    .foregroundStyle(active ? theme.onAccent : theme.inkSecondary)
                                    .padding(.horizontal, 11).padding(.vertical, 6.5)
                                    .background(Capsule().fill(active ? theme.accent : theme.cardSecondary))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                // 排序与快捷管理栏
                HStack(spacing: 8) {
                    Menu {
                        Button("默认自定义顺序") { sortMode = 0 }
                        Button("今日涨幅（高→低）") { sortMode = 1 }
                        Button("今日跌幅（低→高）") { sortMode = 2 }
                        Button("按资产类别分组") { sortMode = 3 }
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "arrow.up.arrow.down")
                            Text(["默认排序", "涨幅优先", "跌幅优先", "分类排序"][(0...3).contains(sortMode) ? sortMode : 0])
                        }
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(theme.inkSecondary)
                        .padding(.horizontal, 10).padding(.vertical, 6.5)
                        .background(Capsule().fill(theme.cardSecondary))
                    }

                    Button {
                        RadarHaptics.light()
                        isEditingOrder.toggle()
                    } label: {
                        Text(isEditingOrder ? "完成管理" : "管理自选")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(isEditingOrder ? theme.onAccent : theme.inkSecondary)
                            .padding(.horizontal, 10).padding(.vertical, 6.5)
                            .background(Capsule().fill(isEditingOrder ? theme.accent : theme.cardSecondary))
                    }.buttonStyle(.plain)

                    Spacer()

                    Button {
                        RadarHaptics.light()
                        showAddSheet = true
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "plus.circle.fill")
                            Text("添加任意指标")
                        }
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(theme.onAccent)
                        .padding(.horizontal, 11).padding(.vertical, 6.5)
                        .background(Capsule().fill(theme.accent))
                    }
                    .buttonStyle(ScalePressStyle())
                }

                let rows = filteredItems
                if !store.universalWatchlist.isEmpty {
                    HStack(spacing: 8) {
                        Image(systemName: "magnifyingglass")
                        TextField("筛选自选名称或代码", text: $watchQuery)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        Text("\(rows.count) 项").monospacedDigit()
                        if !watchQuery.isEmpty {
                            Button { watchQuery = "" } label: {
                                Image(systemName: "xmark.circle.fill").frame(width: 36, height: 40)
                            }.accessibilityLabel("清空筛选")
                        }
                    }
                    .font(.subheadline)
                    .foregroundStyle(theme.inkSecondary)
                    .padding(.horizontal, 12).frame(minHeight: 44)
                    .background(RoundedRectangle(cornerRadius: 14).fill(theme.cardSecondary))
                }
                if rows.isEmpty {
                    RadarEmptyStateView(
                        icon: "star.slash",
                        title: !keyword.isEmpty ? "未找到匹配的自选" : (selectedFilter == "全部" ? "自选池暂无标的" : "该分类下暂无自选"),
                        message: "按名称、拼音或代码搜索 A 股、ETF、估值指数、宏观指标、全球资产与行业。",
                        primaryTitle: "搜索添加自选标的",
                        primaryAction: { showAddSheet = true },
                        secondaryTitle: !keyword.isEmpty ? "清空筛选" : (selectedFilter == "全部" ? "恢复 12 项旗舰推荐" : nil),
                        secondaryAction: (!keyword.isEmpty || selectedFilter == "全部") ? {
                            if !keyword.isEmpty { watchQuery = "" } else { store.restoreDefaultWatchlist() }
                        } : nil
                    )
                } else {
                    LazyVStack(spacing: 0) {
                        ForEach(rows) { item in
                            VStack(spacing: 0) {
                                watchRow(item)
                                if item.id != rows.last?.id {
                                    Divider().overlay(theme.hairline).padding(.leading, 14)
                                }
                            }
                        }
                    }
                    .radarCard(padding: 0)
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 118)
        }
        .background(AmbientCanvasBackground())
        .navigationTitle("全市场自选")
        .navigationBarTitleDisplayMode(.large)
        .toolbar {
            RadarToolbarControls()
        }
        .refreshable {
            await store.refreshAll(silent: false)
        }
        .marketTask(id: MetaRequest(revision: store.watchMetadataRevision, database: updater.hotDBSuccessMessage)) {
            await reloadQuantMeta()
            guard !Task.isCancelled else { return }
            await refreshWatchQuotes()
        }
        .sheet(isPresented: $showAddSheet) {
            UniversalAddWatchSheet()
                .environmentObject(store)
                .environmentObject(updater)
                .environment(\.radarTheme, theme)
                .preferredColorScheme(theme.colorScheme)
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
                .liquidGlassSheetBackdrop()
        }
    }

    private func summaryHeroCard(_ counts: [String: Int]) -> some View {
        let all = store.universalWatchlist
        let moves = all.reduce(into: (up: 0, down: 0)) { tally, item in
            guard let change = changePct(for: item) else { return }
            if change > 0.001 { tally.up += 1 }
            if change < -0.001 { tally.down += 1 }
        }
        let upCnt = moves.up, dnCnt = moves.down
        let stockCnt = (counts["A股"] ?? 0) + (counts["ETF"] ?? 0)
        let macroCnt = (counts["宏观"] ?? 0) + (counts["估值"] ?? 0)
        let hits = store.triggeredAlertCount

        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("我的自选").font(.system(size: 15, weight: .bold)).foregroundStyle(theme.ink)
                    Text("A股/ETF \(stockCnt) · 宏观/估值 \(macroCnt) · 共 \(all.count) 项")
                        .font(.system(size: 11, design: .monospaced)).foregroundStyle(theme.inkMuted)
                }
                Spacer()
                Button {
                    router.presentModal(.alertCenter)
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: hits > 0 ? "bell.badge.fill" : "bell")
                        Text(hits > 0 ? "触发 \(hits)" : "预警")
                    }
                    .font(.system(size: 11.5, weight: .bold))
                    .foregroundStyle(hits > 0 ? theme.rawRed : theme.accent)
                    .padding(.horizontal, 9).padding(.vertical, 5)
                    .background(Capsule().fill((hits > 0 ? theme.rawRed : theme.accent).opacity(0.14)))
                }.buttonStyle(.plain)
            }

            HStack(spacing: 7) {
                statMini("上涨", "\(upCnt) 项", theme.upRed)
                statMini("下跌", "\(dnCnt) 项", theme.downGreen)
                statMini("A股量化均分", quantScores.isEmpty ? "—" : "\(quantScores.values.reduce(0) { $0 + $1.score } / max(1, quantScores.count))分", theme.accent)
                Button {
                    router.push(.aShareAlphaCenter(initialTab: 0))
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("A股阿尔法").font(.system(size: 9.5)).foregroundStyle(theme.inkMuted)
                        Text("选股雷达 →").font(.system(size: 11, weight: .bold)).foregroundStyle(theme.blue)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 8).padding(.vertical, 7)
                    .liquidGlassInset(cornerRadius: 9)
                }.buttonStyle(.plain)
            }
        }
        .radarCard(padding: 13, highlight: true)
    }

    @ViewBuilder
    private func watchRow(_ item: UniversalWatchItem) -> some View {
        let code6 = (item.extraCode.isEmpty ? item.key : item.extraCode)
            .lowercased().replacingOccurrences(of: "sh", with: "").replacingOccurrences(of: "sz", with: "").replacingOccurrences(of: "bj", with: "")
        HStack(spacing: 10) {
            if isEditingOrder {
                HStack(spacing: 6) {
                    Button {
                        RadarHaptics.light()
                        sortMode = 0
                        store.pinUniversalWatchToTop(id: item.id)
                    } label: {
                        Image(systemName: "arrow.up.to.line.circle.fill")
                            .font(.system(size: 18)).foregroundStyle(theme.accent)
                            .frame(width: 36, height: 44).contentShape(Rectangle())
                    }.buttonStyle(.plain)
                    .accessibilityLabel("置顶\(item.title)")
                    Button {
                        RadarHaptics.medium()
                        store.removeUniversalWatch(id: item.id)
                    } label: {
                        Image(systemName: "minus.circle.fill")
                            .font(.system(size: 18)).foregroundStyle(theme.rawRed)
                            .frame(width: 36, height: 44).contentShape(Rectangle())
                    }.buttonStyle(.plain)
                    .accessibilityLabel("移除\(item.title)")
                }
                .padding(.leading, 10)
            }

            Button {
                openWatchItem(item)
            } label: {
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 5) {
                            Text(item.kind.shortLabel)
                                .font(.system(size: 9.5, weight: .bold))
                                .foregroundStyle(badgeColor(for: item.kind))
                                .padding(.horizontal, 5.5).padding(.vertical, 1.5)
                                .background(Capsule().fill(badgeColor(for: item.kind).opacity(0.14)))
                            Text(item.title)
                                .font(.system(size: 14.5, weight: .bold))
                                .foregroundStyle(theme.ink)
                                .lineLimit(1)
                            if item.kind == .stock, let qm = quantScores[code6] {
                                Text("\(qm.score)分")
                                    .font(.system(size: 9.5, weight: .heavy, design: .monospaced))
                                    .foregroundStyle(qm.score >= 70 ? theme.upRed : (qm.score <= 45 ? theme.downGreen : theme.accent))
                                    .padding(.horizontal, 5).padding(.vertical, 1.5)
                                    .background(Capsule().fill(theme.cardSecondary))
                            }
                        }
                        Text(quoteStamp(item) + rowSubtitle(item, code6: code6))
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(theme.inkMuted)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 4)
                    rowRightValue(item)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(theme.inkMuted.opacity(0.5))
                }
                .padding(.horizontal, 14).padding(.vertical, 11.5)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .contextMenu {
                Button(role: .destructive) {
                    RadarHaptics.medium()
                    store.removeUniversalWatch(id: item.id)
                } label: {
                    Label("取消自选", systemImage: "star.slash.fill")
                }
                Button {
                    RadarHaptics.light()
                    sortMode = 0
                    store.pinUniversalWatchToTop(id: item.id)
                } label: {
                    Label("置顶自选", systemImage: "arrow.up.to.line")
                }
                if item.kind != .sector {
                    Button {
                        RadarHaptics.light()
                        router.presentSheet(.createAlert(assetId: item.key))
                    } label: {
                        Label(item.kind == .valuation ? "设置估值预警" : "设置价格预警", systemImage: "bell.badge.fill")
                    }
                }
                if item.kind == .stock || item.kind == .etf || item.kind == .global {
                    Button {
                        RadarHaptics.light()
                        router.presentSheet(.addPosition(symbol: item.key))
                    } label: {
                        Label("记入持仓账本", systemImage: "briefcase.fill")
                    }
                }
                Button {
                    openWatchItem(item)
                } label: {
                    Label("查看详情", systemImage: "chart.xyaxis.line")
                }
            }
        }
    }

    private func quoteStamp(_ item: UniversalWatchItem) -> String {
        switch item.kind {
        case .stock, .etf, .global:
            if let quote = store.liveQuote(for: item.key) { return quote.shanghaiDay + " · " }
            return dbPriceCache[item.id] == nil ? "" : "离线 · "
        case .catalog:
            return store.series(for: item.key).last.map { $0.dateStr + " · " } ?? ""
        default: return ""
        }
    }

    private func rowSubtitle(_ item: UniversalWatchItem, code6: String) -> String {
        switch item.kind {
        case .valuation:
            if let eva = store.data?.eva.items.first(where: { $0.code == item.key }) {
                let rep = ValuationDCAEngine.analyze(item: eva, snapshot: store.data)
                return "PE \(rep.hasPeDistortion ? "失真" : Fmt.num(eva.pe, digits: 1)) · 息 \(Fmt.num(eva.div, digits: 2))% · \(rep.stage.title)"
            }
            return item.key
        case .stock:
            if let qm = quantScores[code6] {
                let rTxt = qm.riskFlags > 0 ? "\(qm.riskFlags)项风控预警" : (qm.riskSummary.isEmpty ? "样本未覆盖(待核查)" : qm.riskSummary)
                return "\(code6) · \(qm.industry) · \(rTxt)"
            }
            return item.subtitle.isEmpty ? code6 : item.subtitle
        case .catalog:
            return store.asset(for: item.key)?.subtitle ?? item.subtitle
        default:
            return item.subtitle.isEmpty ? item.key : item.subtitle
        }
    }

    @ViewBuilder
    private func rowRightValue(_ item: UniversalWatchItem) -> some View {
        switch item.kind {
        case .valuation:
            if let eva = store.data?.eva.items.first(where: { $0.code == item.key }) {
                let rep = ValuationDCAEngine.analyze(item: eva, snapshot: store.data)
                let col: Color = rep.stage.tone > 0 ? theme.rawGreen : (rep.stage.tone < 0 ? theme.rawRed : theme.accent)
                VStack(alignment: .trailing, spacing: 2) {
                    Text("\(Fmt.num(rep.temperature, digits: 1))°")
                        .font(.system(size: 14.5, weight: .heavy, design: .monospaced)).foregroundStyle(col)
                    Text(rep.baseMultiplier <= 0.01 ? "止盈" : "\(Fmt.num(rep.baseMultiplier, digits: 1))× 定投")
                        .font(.system(size: 10.5, weight: .bold, design: .monospaced)).foregroundStyle(theme.inkMuted)
                }
            } else {
                Text("—").font(.system(size: 13, design: .monospaced)).foregroundStyle(theme.inkMuted)
            }

        case .catalog:
            let s = store.series(for: item.key)
            let dest = store.asset(for: item.key)
            let pct = s.dayPct
            let dir = (pct ?? 0) > 0 ? 1 : ((pct ?? 0) < 0 ? -1 : 0)
            VStack(alignment: .trailing, spacing: 2) {
                Text(Fmt.num(s.last?.value, digits: dest?.digits ?? 2) + (dest?.unit ?? ""))
                    .font(.system(size: 14.5, weight: .bold, design: .monospaced)).foregroundStyle(theme.ink)
                if let p = pct {
                    Text(Fmt.signed(p, digits: 2, suffix: "%"))
                        .font(.system(size: 11, weight: .semibold, design: .monospaced))
                        .foregroundStyle(dir > 0 ? theme.upRed : (dir < 0 ? theme.downGreen : theme.inkMuted))
                }
            }

        case .sector:
            let stat = item.isConcept ? nil : industryStatCache[item.title]
            let liveRow = sectorRow(for: item)
            let pct = liveRow?.pct ?? stat?.avgPct
            let delta = pct ?? 0
            let flow = liveRow?.netYi ?? 0
            VStack(alignment: .trailing, spacing: 2) {
                Text(liveRow.map { Fmt.signed($0.netYi, digits: 2, suffix: "亿") } ?? stat.map { "\($0.stockCount)股" } ?? "—")
                    .font(.system(size: 13.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(flow == 0 ? theme.inkMuted : (flow > 0 ? theme.upRed : theme.downGreen))
                Text(Fmt.signed(pct, digits: 2, suffix: "%"))
                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                    .foregroundStyle(delta == 0 ? theme.inkMuted : (delta > 0 ? theme.upRed : theme.downGreen))
            }

        case .stock, .etf, .global:
            let live = store.liveQuote(for: item.key)
            let fallbackPx = live?.price ?? dbPriceCache[item.id] ?? 0
            let pct = live?.pct ?? dbPctCache[item.id]
            let delta = pct ?? 0
            let digits = item.kind == .etf ? 3 : 2
            VStack(alignment: .trailing, spacing: 2) {
                Text(fallbackPx > 0 ? "\(item.currency)\(Fmt.num(fallbackPx, digits: digits))" : "—")
                    .font(.system(size: 14.5, weight: .bold, design: .monospaced)).foregroundStyle(theme.ink)
                Text(Fmt.signed(pct, digits: 2, suffix: "%"))
                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                    .foregroundStyle(delta > 0 ? theme.upRed : (delta < 0 ? theme.downGreen : theme.inkMuted))
            }
        }
    }

    private func badgeColor(for kind: WatchAssetKind) -> Color {
        switch kind {
        case .stock:     return theme.upRed
        case .etf:       return theme.blue
        case .valuation: return theme.rawGreen
        case .catalog:   return theme.accent
        case .global:    return theme.purple
        case .sector:    return theme.teal
        }
    }

    private func statMini(_ t: String, _ v: String, _ col: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(t).font(.system(size: 9.5)).foregroundStyle(theme.inkMuted)
            Text(v).font(.system(size: 12, weight: .bold, design: .monospaced)).foregroundStyle(col).lineLimit(1).minimumScaleFactor(0.75)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 8).padding(.vertical, 7)
        .liquidGlassInset(cornerRadius: 9)
    }
}

// MARK: - 全宇宙 8,000+ 标的秒搜添加自选 Sheet（支持所有 A股/ETF/估值指数/61宏观/527全球/129行业）

struct UniversalAddWatchSheet: View {
    @EnvironmentObject private var store: MarketStore
    @Environment(\.radarTheme) private var theme
    @Environment(\.dismiss) private var dismiss

    @State private var query: String = ""
    @State private var tab: Int = 0 // 0=A股, 1=ETF, 2=估值指数, 3=61宏观, 4=全球, 5=行业概念
    @FocusState private var searchFocused: Bool
    @EnvironmentObject private var updater: AppUpdateManager
    @State private var hits: [OmniSearchEntry] = []
    @State private var stats: UniverseDBStats?
    @State private var resolvedQuery: String?
    @State private var stocks: [CNStockItem] = []
    @State private var funds: [CNFundItem] = []
    @State private var globals: [UniverseAssetItem] = []
    @State private var inds: [AShareIndustryStatItem] = []

    private var qTrim: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }

    private var categoryLabels: [(Int, String)] {
        let counts = [stats?.stocksCount ?? 0, stats?.fundsCount ?? 0, store.data?.eva.items.count ?? 0,
                      MarketStore.catalog.count, stats?.universeCount ?? 0, inds.count]
        let labels = ["A股", "ETF", "估值", "宏观", "全球", "行业"]
        return labels.enumerated().map { index, label in
            (index, counts[index] > 0 ? "\(label) \(counts[index])" : label)
        }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 10) {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass").font(.system(size: 14)).foregroundStyle(theme.accent)
                    TextField("拼音缩写/代码/简称 (如 zjky, cyb, hs300, nvda)", text: $query)
                        .font(.system(size: 14)).foregroundStyle(theme.ink)
                        .focused($searchFocused)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    if !query.isEmpty {
                        Button { query = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(theme.inkMuted) }
                    }
                }
                .padding(.horizontal, 12).padding(.vertical, 10)
                .liquidGlassInset(cornerRadius: 12)
                .padding(.horizontal, 16)

                if !qTrim.isEmpty {
                    List {
                        ForEach(hits) { h in
                            if let wi = h.watchItem {
                                addRow(wi)
                            }
                        }
                    }
                    .listStyle(.plain)
                    .scrollContentBackground(.hidden)
                    .overlay {
                        if resolvedQuery != qTrim {
                            ProgressView("正在查找…")
                        } else if hits.isEmpty {
                            VStack(spacing: 8) {
                                Image(systemName: "magnifyingglass").font(.title2)
                                Text("未找到可加入自选的标的").font(.headline)
                                Text("试试证券代码、简称或拼音首字母").font(.subheadline)
                            }
                            .foregroundStyle(theme.inkSecondary)
                        }
                    }
                } else {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(categoryLabels, id: \.0) { idx, title in
                                let active = tab == idx
                                Button {
                                    RadarHaptics.selection()
                                    tab = idx
                                } label: {
                                    Text(title)
                                        .font(.system(size: 12, weight: active ? .bold : .medium))
                                        .foregroundStyle(active ? theme.onAccent : theme.inkSecondary)
                                        .padding(.horizontal, 11).padding(.vertical, 6.5)
                                        .background(Capsule().fill(active ? theme.accent : theme.cardSecondary))
                                }.buttonStyle(.plain)
                            }
                        }
                        .padding(.horizontal, 16)
                    }

                    List {
                        switch tab {
                        case 0:
                            if (stats?.stocksCount ?? 0) > stocks.count {
                                Text("按成交额展示前 \(stocks.count) 只，可搜索全部 A 股")
                                    .font(.footnote).foregroundStyle(theme.inkSecondary)
                            }
                            ForEach(stocks) { st in
                                addRow(UniversalWatchItem(
                                    kind: .stock, key: st.symbol, title: st.name,
                                    subtitle: "A股 \(st.code) · 市值 \(Fmt.num(st.mktcapYi, digits: 0))亿 · PE \(st.pe > 0 ? Fmt.num(st.pe, digits: 1) : "亏")",
                                    market: "CN", currency: "¥", extraCode: st.code
                                ))
                            }
                        case 1:
                            if (stats?.fundsCount ?? 0) > funds.count {
                                Text("按成交额展示前 \(funds.count) 只，可搜索全部场内基金")
                                    .font(.footnote).foregroundStyle(theme.inkSecondary)
                            }
                            ForEach(funds) { fn in
                                addRow(UniversalWatchItem(
                                    kind: .etf, key: fn.symbol, title: fn.name,
                                    subtitle: "\(fn.fundType) \(fn.code) · 日额 \(Fmt.num(fn.amountYi, digits: 2))亿",
                                    market: "ETF", currency: "¥", extraCode: fn.code
                                ))
                            }
                        case 2:
                            let evas = store.data?.eva.items ?? []
                            ForEach(evas) { ev in
                                addRow(UniversalWatchItem(
                                    kind: .valuation, key: ev.code, title: ev.name,
                                    subtitle: "\(ev.code) · PE \(Fmt.num(ev.pe, digits: 1)) · 息 \(Fmt.num(ev.div, digits: 2))%",
                                    market: "EVA", currency: "", extraCode: ev.code
                                ))
                            }
                        case 3:
                            ForEach(MarketStore.catalog) { d in
                                addRow(UniversalWatchItem(
                                    kind: .catalog, key: d.id, title: d.title,
                                    subtitle: d.subtitle, market: "MACRO", currency: d.unit
                                ))
                            }
                        case 4:
                            ForEach(Array(globals)) { u in
                                let cur: String = (u.market == "US" || u.market == "CRYPTO") ? "$" : (u.market == "HK" ? "HK$" : "¥")
                                addRow(UniversalWatchItem(
                                    kind: .global, key: u.symbol, title: u.name,
                                    subtitle: "\(u.market) · \(u.sector) · \(u.signalTag)",
                                    market: u.market, currency: cur, extraCode: u.symbol
                                ))
                            }
                        default:
                            ForEach(inds) { ind in
                                addRow(UniversalWatchItem(
                                    kind: .sector, key: ind.industry, title: ind.industry,
                                    subtitle: "\(ind.stockCount)只成分股 · 中位PE \(Fmt.num(ind.medianPe, digits: 1)) · 均ROE \(Fmt.num(ind.avgRoe, digits: 1))%",
                                    market: "SECTOR", currency: "", extraCode: ind.industry, isConcept: false
                                ))
                            }
                        }
                    }
                    .listStyle(.plain)
                    .scrollContentBackground(.hidden)
                }
            }
            .padding(.top, 8)
            .background(AmbientCanvasBackground())
            .navigationTitle("添加任意指标至自选")
            .marketTask(id: updater.hotDBSuccessMessage) {
                let defaults = await Task.detached(priority: .utility) {
                    let stocks = UniverseDB.shared.queryCNStocks(query: "", preset: .hotAmount, sort: .amountDesc, limit: 60)
                    let funds = UniverseDB.shared.queryCNFunds(query: "", limit: 60)
                    let globals = UniverseDB.shared.queryUniverseAssets(market: "ALL", query: "", sortBy: "trend")
                    let inds = UniverseDB.shared.fetchIndustryStats(query: "", sortBy: "score", limit: 2000)
                    return (stocks, funds, globals, inds, UniverseDB.shared.fetchStats())
                }.value
                guard !Task.isCancelled else { return }
                stocks = defaults.0
                funds = defaults.1
                globals = defaults.2
                inds = defaults.3
                stats = defaults.4
            }
            .marketTask(id: [qTrim, updater.hotDBSuccessMessage ?? "", String(store.data?.eva.items.count ?? 0)]) {
                let requested = qTrim
                resolvedQuery = nil
                hits = []
                guard !requested.isEmpty else { return }
                let rows = await PinyinSearchEngine.shared.lookup(requested, evaItems: store.data?.eva.items ?? [])
                guard !Task.isCancelled, requested == qTrim else { return }
                hits = rows
                resolvedQuery = requested
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("完成") { dismiss() }.fontWeight(.bold)
                }
            }
            .onAppear {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                    searchFocused = true
                }
            }
        }
    }

    private func addRow(_ item: UniversalWatchItem) -> some View {
        let watched = store.isUniversalWatched(kind: item.kind, key: item.key)
        return Button {
            RadarHaptics.light()
            store.toggleUniversalWatch(item)
        } label: {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2.5) {
                    Text(item.title).font(.system(size: 14, weight: .bold)).foregroundStyle(theme.ink)
                    Text(item.subtitle).font(.system(size: 11, design: .monospaced)).foregroundStyle(theme.inkMuted).lineLimit(1)
                }
                Spacer()
                Image(systemName: watched ? "star.fill" : "star")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(watched ? theme.accent : theme.inkMuted.opacity(0.6))
            }
            .padding(.vertical, 3)
        }
        .accessibilityValue(watched ? "已在自选" : "未加入自选")
        .accessibilityHint(watched ? "轻点移出自选" : "轻点加入自选")
        .listRowBackground(theme.glassListRow)
    }
}
