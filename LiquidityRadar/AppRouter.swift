import SwiftUI
import UIKit

// MARK: - 观潮 v10.0 全局多级信息架构与强类型路由系统
// 页面容器形态严格分层：
//   1. Push 全屏右滑入栈 (NavigationStack + AppRoute)：L2 列表/工作台 → L3 个股/危机/板块/章节深度页 → L4 策略回测/对比
//   2. Bottom Sheet 底部抽屉 (.sheet + presentationDetents)：筛选面板、单因子/指标剖析、快速记账、自选管理、快讯速览
//   3. Full-Screen Modal 全屏模态 (.fullScreenCover)：全库 Omni-Search、彭博叠加实验室、机构晨报、预警中心、终端设置、全屏K线

enum RootTab: Int, CaseIterable, Identifiable {
    case overview = 0
    case watchlist = 1
    case liquidity = 2
    case capital = 3
    case markets = 4
    case macro = 5

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .overview:  return "总览"
        case .watchlist: return "自选"
        case .liquidity: return "流动"
        case .capital:   return "资金"
        case .markets:   return "市场"
        case .macro:     return "投研"
        }
    }

    var icon: String {
        switch self {
        case .overview:  return "waveform.path.ecg"
        case .watchlist: return "star.fill"
        case .liquidity: return "drop.fill"
        case .capital:   return "chart.bar.xaxis"
        case .markets:   return "chart.xyaxis.line"
        case .macro:     return "square.grid.2x2.fill"
        }
    }
}

/// 全部 28 条 L2 / L3 / L4 全屏 Push 强类型路由（0 死链 · 全链路互跳）
enum AppRoute: Hashable {
    case assetDetail(id: String, defaultRangeRaw: String = "1Y", isStep: Bool = false)
    case universeStockDetail(symbol: String, title: String, subtitle: String, market: String, currency: String, price: Double, pct: Double)
    case etfDetail(code: String)
    case valuationDetail(code: String)
    case stockScreener(initialMode: Int = 0, initialPreset: String = "成交活跃")
    case globalFlagships(initialMarket: String = "ALL")
    case globalDataHub(initialTab: Int = 0)
    case aSharePanorama(initialTab: Int = 0)
    case aShareDeepHub(initialTab: Int = 0)
    case aShareAlphaCenter(initialTab: Int = 0)
    case strategyBacktest(symbol: String, name: String)
    case portfolioLedger
    case portfolioLab
    case wallStreetCalculators(initialTab: Int = 0)
    case signalScanner(initialTag: String = "全部")
    case dcaSimulator(initialCode: String = "SH000300")
    case macroClock(initialRegime: String = "")
    case crisisMuseum(initialRegion: String = "全部")
    case crisisDetail(id: String)
    case macroCalendar(initialRegion: String = "全部")
    case playbook(initialCat: String = "全部")
    case playbookDetail(id: String)
    case newsWire(initialCat: String = "全部")
    case sectorList(isConcept: Bool = false)
    case sectorDetail(code: String, name: String, isConcept: Bool)
    case fundIndustryList
    case globalQuotesBoard(initialRegion: String = "全部")
    case dataHealthCenter
    case nationalTeam(initialTab: Int = 0)
}

/// 底部抽屉与大屏可下滑模态容器（统一单状态枚举，彻底规避 iOS 16 同视图多 .sheet 冲突，全部支持原生下滑返回 + 左滑返回）
enum AppBottomSheet: Identifiable {
    case drillDown(DrillDownTarget)
    case watchlistManager
    case createAlert(assetId: String)
    case addPosition(symbol: String?)
    case newsDetail(NewsWireItem)
    case updateCenter
    case autoUpdatePrompt
    case globalSearch
    case compareLab(lhs: String, rhs: String)
    case dailyBrief
    case alertCenter
    case proSettings

    var isFullDetentOnly: Bool {
        switch self {
        case .globalSearch, .compareLab, .dailyBrief, .alertCenter, .proSettings:
            return true
        default:
            return false
        }
    }

    var id: String {
        switch self {
        case .drillDown(let t): return "dd_\(t.id)"
        case .watchlistManager: return "watchlist_mgr"
        case .createAlert(let aid): return "create_alert_\(aid)"
        case .addPosition(let s): return "add_pos_\(s ?? "any")"
        case .newsDetail(let n): return "news_\(n.id)"
        case .updateCenter: return "update_center"
        case .autoUpdatePrompt: return "auto_update_prompt"
        case .globalSearch: return "sheet_search"
        case .compareLab(let a, let b): return "sheet_cmp_\(a)_\(b)"
        case .dailyBrief: return "sheet_brief"
        case .alertCenter: return "sheet_alerts"
        case .proSettings: return "sheet_settings"
        }
    }
}

/// 全屏模态弹窗容器（Full-Screen Modal · .fullScreenCover）
enum AppFullModal: Identifiable {
    case globalSearch
    case compareLab(lhs: String, rhs: String)
    case dailyBrief
    case alertCenter
    case proSettings
    case fullscreenChart(assetId: String)

    var id: String {
        switch self {
        case .globalSearch: return "modal_search"
        case .compareLab(let a, let b): return "modal_cmp_\(a)_\(b)"
        case .dailyBrief: return "modal_brief"
        case .alertCenter: return "modal_alerts"
        case .proSettings: return "modal_settings"
        case .fullscreenChart(let a): return "modal_fschart_\(a)"
        }
    }
}

@MainActor
final class RouterTabState: ObservableObject {
    @Published var selectedTab: RootTab = .overview
}

@MainActor
final class RouterSheetState: ObservableObject {
    @Published var activeSheet: AppBottomSheet? = nil
    @Published var activeModal: AppFullModal? = nil
}

@MainActor
final class RouterNavPathStore: ObservableObject {
    @Published var path = NavigationPath()
}

@MainActor
final class RouterDockState: ObservableObject {
    @Published var shouldHideDock: Bool = false
}

@MainActor
final class AppRouter: ObservableObject {
    // 细粒度状态分区：AppRouter 本身不持有 @Published，切 Tab / Push / 弹窗绝不触发全部 6 个挂载 Tab 同步重绘
    let tabState = RouterTabState()
    let sheetState = RouterSheetState()
    let dockState = RouterDockState()

    // 6 个主 Tab 各自维护独立 NavigationPath 容器，单个 Tab 入栈/出栈仅刷新自身 NavigationStack
    let pathOverviewStore = RouterNavPathStore()
    let pathWatchlistStore = RouterNavPathStore()
    let pathLiquidityStore = RouterNavPathStore()
    let pathCapitalStore = RouterNavPathStore()
    let pathMarketsStore = RouterNavPathStore()
    let pathMacroStore = RouterNavPathStore()

    private var pendingRouteAfterDismiss: AppRoute? = nil
    private var pendingDismissToken: Int = 0

    var selectedTab: RootTab {
        get { tabState.selectedTab }
        set {
            cancelPendingNavigation()
            if tabState.selectedTab != newValue {
                tabState.selectedTab = newValue
            }
            syncDockHidden()
        }
    }

    var pathOverview: NavigationPath {
        get { pathOverviewStore.path }
        set { pathOverviewStore.path = newValue; syncDockHidden() }
    }
    var pathWatchlist: NavigationPath {
        get { pathWatchlistStore.path }
        set { pathWatchlistStore.path = newValue; syncDockHidden() }
    }
    var pathLiquidity: NavigationPath {
        get { pathLiquidityStore.path }
        set { pathLiquidityStore.path = newValue; syncDockHidden() }
    }
    var pathCapital: NavigationPath {
        get { pathCapitalStore.path }
        set { pathCapitalStore.path = newValue; syncDockHidden() }
    }
    var pathMarkets: NavigationPath {
        get { pathMarketsStore.path }
        set { pathMarketsStore.path = newValue; syncDockHidden() }
    }
    var pathMacro: NavigationPath {
        get { pathMacroStore.path }
        set { pathMacroStore.path = newValue; syncDockHidden() }
    }

    var activeSheet: AppBottomSheet? {
        get { sheetState.activeSheet }
        set {
            if newValue != nil { cancelPendingNavigation() }
            sheetState.activeSheet = newValue
        }
    }
    var activeModal: AppFullModal? {
        get { sheetState.activeModal }
        set {
            if newValue != nil { cancelPendingNavigation() }
            sheetState.activeModal = newValue
        }
    }

    func pathStore(for tab: RootTab) -> RouterNavPathStore {
        switch tab {
        case .overview:  return pathOverviewStore
        case .watchlist: return pathWatchlistStore
        case .liquidity: return pathLiquidityStore
        case .capital:   return pathCapitalStore
        case .markets:   return pathMarketsStore
        case .macro:     return pathMacroStore
        }
    }

    var currentDepth: Int {
        pathStore(for: selectedTab).path.count
    }

    var shouldHideDock: Bool { currentDepth > 0 }

    func syncDockHidden() {
        let hide = currentDepth > 0
        if dockState.shouldHideDock != hide {
            dockState.shouldHideDock = hide
        }
    }

    func bindingForTab(_ tab: RootTab) -> Binding<NavigationPath> {
        let store = pathStore(for: tab)
        return Binding(
            get: { store.path },
            set: { newVal in
                store.path = newVal
                self.syncDockHidden()
            }
        )
    }

    private func cancelPendingNavigation() {
        pendingRouteAfterDismiss = nil
        pendingDismissToken &+= 1
    }

    func push(_ route: AppRoute) {
        cancelPendingNavigation()
        RadarHaptics.light()
        pathStore(for: selectedTab).path.append(route)
        syncDockHidden()
    }

    func flushPendingRouteAfterDismiss() {
        guard activeSheet == nil && activeModal == nil, let route = pendingRouteAfterDismiss else { return }
        pendingRouteAfterDismiss = nil
        pendingDismissToken &+= 1
        push(route)
    }

    /// 跨 Tab 直达多级页面（自动关闭当前弹窗/抽屉，切 Tab 后流畅推入目标页）
    func switchTabAndPush(_ tab: RootTab, _ route: AppRoute? = nil) {
        let hadOverlay = (activeSheet != nil || activeModal != nil)
        RadarHaptics.selection()
        selectedTab = tab
        if let route = route {
            if hadOverlay {
                dismissOverlaysAndPush(route)
            } else {
                let token = pendingDismissToken
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in
                    guard let self, self.pendingDismissToken == token, self.selectedTab == tab,
                          self.activeSheet == nil, self.activeModal == nil else { return }
                    self.push(route)
                }
            }
        } else {
            pendingRouteAfterDismiss = nil
            pendingDismissToken &+= 1
            activeSheet = nil
            activeModal = nil
        }
    }

    /// 关闭全屏弹窗或底部抽屉，待系统 onDismiss 完成后在当前 Tab 栈顶推入目标页面
    func dismissOverlaysAndPush(_ route: AppRoute) {
        let hadOverlay = (activeSheet != nil || activeModal != nil)
        guard hadOverlay else {
            pendingRouteAfterDismiss = nil
            pendingDismissToken &+= 1
            push(route)
            return
        }
        pendingRouteAfterDismiss = route
        pendingDismissToken &+= 1
        let token = pendingDismissToken
        activeSheet = nil
        activeModal = nil
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { [weak self] in
            guard let self, self.pendingDismissToken == token else { return }
            self.flushPendingRouteAfterDismiss()
        }
    }

    func popToRoot(tab: RootTab? = nil) {
        let target = tab ?? selectedTab
        if target == selectedTab { cancelPendingNavigation() }
        let store = pathStore(for: target)
        if !store.path.isEmpty {
            store.path = NavigationPath()
        }
        syncDockHidden()
    }

    func presentSheet(_ sheet: AppBottomSheet) {
        RadarHaptics.light()
        activeSheet = sheet
    }

    func presentModal(_ modal: AppFullModal) {
        RadarHaptics.light()
        switch modal {
        case .globalSearch:
            activeSheet = .globalSearch
        case .compareLab(let lhs, let rhs):
            activeSheet = .compareLab(lhs: lhs, rhs: rhs)
        case .dailyBrief:
            activeSheet = .dailyBrief
        case .alertCenter:
            activeSheet = .alertCenter
        case .proSettings:
            activeSheet = .proSettings
        case .fullscreenChart:
            activeModal = modal
        }
    }

    /// 根据资产 ID 智能路由（优先匹配 61 宏观/宽基，其次异步匹配 SQLite 全球旗舰/A股/场内ETF，绝不阻塞主线程）
    func openSmartAsset(id: String) {
        if MarketStore.catalogById[id] != nil {
            dismissOverlaysAndPush(.assetDetail(id: id))
            return
        }
        let targetId = id
        Task {
            let route: AppRoute = await Task.detached(priority: .userInitiated) {
                if let u = UniverseDB.shared.queryUniverseAssets(market: "ALL", query: targetId).first(where: { $0.symbol.caseInsensitiveCompare(targetId) == .orderedSame }) {
                    let cur: String = {
                        switch u.market {
                        case "US", "CRYPTO": return "$"
                        case "HK": return "HK$"
                        case "FUT": return u.symbol.hasSuffix("0") ? "¥" : ""
                        default: return "¥"
                        }
                    }()
                    return .universeStockDetail(symbol: u.symbol, title: u.name, subtitle: "\(u.market) · \(u.sector) · \(u.barsCount)日K", market: u.market, currency: cur, price: u.price, pct: u.pct1d)
                }
                if let st = UniverseDB.shared.queryCNStocks(query: targetId, preset: .hotAmount, sort: .amountDesc, limit: 3).first(where: { $0.symbol.caseInsensitiveCompare(targetId) == .orderedSame || $0.code == targetId }) {
                    return .universeStockDetail(symbol: st.symbol, title: st.name, subtitle: "A股 \(st.code) · 市值 \(Fmt.num(st.mktcapYi, digits: 0))亿", market: "CN", currency: "¥", price: st.price, pct: st.pct)
                }
                if let fn = UniverseDB.shared.queryCNFunds(query: targetId, limit: 3).first(where: { $0.symbol.caseInsensitiveCompare(targetId) == .orderedSame || $0.code == targetId }) {
                    return .universeStockDetail(symbol: fn.symbol, title: fn.name, subtitle: "\(fn.fundType) \(fn.code) · 成交 \(Fmt.num(fn.amountYi, digits: 2))亿", market: "ETF", currency: "¥", price: fn.price, pct: fn.pct)
                }
                return .stockScreener(initialMode: 0, initialPreset: "成交活跃")
            }.value
            self.dismissOverlaysAndPush(route)
        }
    }
}

// MARK: - 全局 Push 路由目标解析器（100% 实页渲染，0 死链）

struct AppRouteDestinationView: View {
    @EnvironmentObject private var store: MarketStore
    @EnvironmentObject private var router: AppRouter
    let route: AppRoute

    var body: some View {
        destinationContent
            .refreshable { await store.refreshAll() }
            .enableUniversalBackGestures()
    }

    @ViewBuilder
    private var destinationContent: some View {
        switch route {
        case .assetDetail(let id, let rngRaw, let isStep):
            if let dest = store.asset(for: id) {
                AssetDetailView(dest: dest, defaultRange: TimeRange(rawValue: rngRaw) ?? .y1, isStep: isStep, hidesDock: false)
            } else {
                RadarEmptyStateView(icon: "exclamationmark.triangle", title: "未找到该资产", message: "标的 ID (\(id)) 不在当前目录中，请返回或使用全库秒搜。", primaryTitle: "打开全库秒搜") {
                    router.presentModal(.globalSearch)
                }
            }

        case .universeStockDetail(let sym, let title, let sub, let market, let cur, let px, let pct):
            UniverseStockDetailView(
                symbol: sym, title: title, subtitle: sub, market: market, currency: cur,
                price: px, pct: pct, extraMeta: []
            )

        case .etfDetail(let code):
            if let fund = store.data?.capital.etf.funds.first(where: { $0.code == code }) {
                EtfDetailView(fund: fund, hidesDock: false)
            } else {
                RadarEmptyStateView(icon: "chart.bar.doc.horizontal", title: "未找到该 ETF", message: "代码 \(code) 暂未同步，可下拉刷新或前往 2,100+ 场内基金库查询。", primaryTitle: "前往场内基金库") {
                    router.push(.stockScreener(initialMode: 1, initialPreset: "成交活跃"))
                }
            }

        case .valuationDetail(let code):
            if let item = store.data?.eva.items.first(where: { $0.code == code }) {
                ValuationDetailView(item: item, hidesDock: false)
            } else {
                RadarEmptyStateView(icon: "gauge.medium", title: "未找到该估值指数", message: "指数代码 \(code) 不存在，请从估值矩阵中选择。", primaryTitle: "返回估值矩阵") {
                    router.popToRoot()
                }
            }

        case .stockScreener(let mode, let presetName):
            StockScreenerView(initialMode: mode, initialPresetRaw: presetName, hidesDock: false)

        case .globalFlagships(let market):
            GlobalFlagshipsView(initialMarket: market, hidesDock: false)

        case .globalDataHub(let tab):
            GlobalFinancialDataHubView(initialTab: tab, hidesDock: false)

        case .aSharePanorama(let tab):
            ASharePanoramaView(initialTab: tab, hidesDock: false)

        case .aShareDeepHub(let tab):
            AShareDeepHubView(initialTab: tab, hidesDock: false)

        case .aShareAlphaCenter(let tab):
            AShareAlphaCenterView(initialTab: tab, hidesDock: false)

        case .strategyBacktest(let sym, let name):
            StrategyBacktestView(initialSymbol: sym, initialName: name, hidesDock: false)

        case .portfolioLedger:
            PortfolioLedgerView(hidesDock: false)

        case .portfolioLab:
            PortfolioLabView(hidesDock: false)

        case .wallStreetCalculators(let tab):
            WallStreetCalculatorsView(initialTab: tab, hidesDock: false)

        case .signalScanner(let tag):
            SignalScannerView(initialTag: tag, hidesDock: false)

        case .dcaSimulator(let code):
            DCASimulatorView(initialCode: code, hidesDock: false)

        case .macroClock(let reg):
            MacroClockView(initialRegime: reg, hidesDock: false)

        case .crisisMuseum(let reg):
            CrisisMuseumView(initialRegion: reg, hidesDock: false)

        case .crisisDetail(let id):
            CrisisDetailView(crisisId: id)

        case .macroCalendar(let reg):
            MacroCalendarView(initialRegion: reg, hidesDock: false)

        case .playbook(let cat):
            PlaybookView(initialCat: cat, hidesDock: false)

        case .playbookDetail(let id):
            PlaybookDetailView(chapterId: id)

        case .newsWire(let cat):
            NewsWireView(initialCat: cat)

        case .sectorList(let isConcept):
            SectorBoardView(initialIsConcept: isConcept)

        case .sectorDetail(let code, let name, let isConcept):
            SectorDetailView(sectorCode: code, sectorName: name, isConcept: isConcept)

        case .fundIndustryList:
            FundIndustryBoardView()

        case .globalQuotesBoard(let reg):
            GlobalQuotesBoardView(initialRegion: reg)

        case .dataHealthCenter:
            DataHealthCenterView()

        case .nationalTeam(let tab):
            NationalTeamView(initialTab: tab, hidesDock: false)
        }
    }
}
