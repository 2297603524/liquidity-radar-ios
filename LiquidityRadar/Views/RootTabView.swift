import SwiftUI
import UIKit

// MARK: - 1. 悬浮玻璃 6-Tab 底部导航 + 独立多级路由栈 + 严格区分 Bottom Sheet / Full-Screen Modal 容器

enum ActiveProSheet: String, Identifiable {
    case search, alerts, brief, compare, settings
    var id: String { rawValue }
}

struct RootTabView: View {
    @EnvironmentObject private var router: AppRouter
    @Binding var themeRaw: String
    @Binding var intlColors: Bool
    @Binding var glassOpacity: Double
    @Binding var followSystem: Bool
    @Binding var preferredLightRaw: String
    @Binding var preferredDarkRaw: String
    @Binding var compactDensity: Bool

    var body: some View {
        RootSheetHost(
            sheetState: router.sheetState,
            themeRaw: $themeRaw,
            intlColors: $intlColors,
            glassOpacity: $glassOpacity,
            followSystem: $followSystem,
            preferredLightRaw: $preferredLightRaw,
            preferredDarkRaw: $preferredDarkRaw,
            compactDensity: $compactDensity,
            onOverlayDismiss: { router.flushPendingRouteAfterDismiss() }
        ) {
            ZStack(alignment: .bottom) {
                // 6 个主 Tab 各自隔离观察自己的 RouterNavPathStore，
                // 切 Tab / Push / 弹窗 / Toast / 行情刷新绝不触发无关 Tab 重绘
                RootTabContentHost(tabState: router.tabState)

                // 独立隔离的底部悬浮 Dock 层（仅自身订阅 tabState / router.dockState / dockState）
                RootFloatingDockOverlay(
                    tabState: router.tabState,
                    routerDockState: router.dockState
                )
            }
            .overlay(alignment: .top) {
                // 独立隔离的顶部 Toast / 预警横幅层（仅订阅 MarketOverlayStore，零 MarketStore 订阅）
                RootAlertToastOverlay()
            }
            .background(RootAutoUpdateObserver())
        }
    }
}

// Subscribe to the market only for a presented sheet, outside the tab hierarchy.
private struct MarketSheetRefresh: ViewModifier {
    @EnvironmentObject private var store: MarketStore

    func body(content: Content) -> some View {
        content.refreshable { await store.refreshAll() }
    }
}

/// 隔离监听 activeSheet / activeModal 的弹窗宿主，避免开合抽屉重绘 6 个 Tab 内容树
private struct RootSheetHost<Content: View>: View {
    @ObservedObject var sheetState: RouterSheetState
    @Environment(\.radarTheme) private var theme
    @Binding var themeRaw: String
    @Binding var intlColors: Bool
    @Binding var glassOpacity: Double
    @Binding var followSystem: Bool
    @Binding var preferredLightRaw: String
    @Binding var preferredDarkRaw: String
    @Binding var compactDensity: Bool
    let onOverlayDismiss: () -> Void
    let content: Content

    init(
        sheetState: RouterSheetState,
        themeRaw: Binding<String>,
        intlColors: Binding<Bool>,
        glassOpacity: Binding<Double>,
        followSystem: Binding<Bool>,
        preferredLightRaw: Binding<String>,
        preferredDarkRaw: Binding<String>,
        compactDensity: Binding<Bool>,
        onOverlayDismiss: @escaping () -> Void,
        @ViewBuilder content: () -> Content
    ) {
        self.sheetState = sheetState
        self._themeRaw = themeRaw
        self._intlColors = intlColors
        self._glassOpacity = glassOpacity
        self._followSystem = followSystem
        self._preferredLightRaw = preferredLightRaw
        self._preferredDarkRaw = preferredDarkRaw
        self._compactDensity = compactDensity
        self.onOverlayDismiss = onOverlayDismiss
        self.content = content()
    }

    var body: some View {
        content
            // 容器形态 2：统一可下滑 + 左边缘滑返回 Sheet（单状态枚举，彻底兼容 iOS 16）
            .sheet(item: $sheetState.activeSheet, onDismiss: onOverlayDismiss) { sheet in
                Group {
                    switch sheet {
                    case .drillDown(let target):
                        DrillDownSheetView(target: target)
                    case .watchlistManager:
                        WatchlistManagerSheet()
                    case .createAlert(let aid):
                        CreateAlertSheet(initialAssetId: aid)
                    case .addPosition(let sym):
                        AddPositionSheet(initialSymbol: sym)
                    case .newsDetail(let item):
                        NewsDetailBottomSheet(item: item)
                    case .updateCenter:
                        AppUpdateCenterSheet()
                    case .autoUpdatePrompt:
                        AppAutoUpdatePromptSheet()
                    case .globalSearch:
                        GlobalSearchSheet()
                    case .compareLab(let lhs, let rhs):
                        CompareLabSheet(initialLhs: lhs, initialRhs: rhs)
                    case .dailyBrief:
                        DailyBriefSheet()
                    case .alertCenter:
                        AlertCenterSheet()
                    case .proSettings:
                        ProSettingsSheet(
                            themeRaw: $themeRaw,
                            intlColors: $intlColors,
                            glassOpacity: $glassOpacity,
                            followSystem: $followSystem,
                            preferredLightRaw: $preferredLightRaw,
                            preferredDarkRaw: $preferredDarkRaw,
                            compactDensity: $compactDensity
                        )
                    }
                }
                .modifier(MarketSheetRefresh())
                .environment(\.radarTheme, theme)
                .preferredColorScheme(followSystem ? nil : theme.colorScheme)
                .presentationDetents(sheet.isFullDetentOnly ? [.large] : [.medium, .large])
                .presentationDragIndicator(.visible)
                .liquidGlassSheetBackdrop()
                .modalSwipeBackDismiss(allowPullDown: false) {
                    sheetState.activeSheet = nil
                }
            }
            // 容器形态 3：沉浸式全屏 K 线看盘（支持左滑返回 + 顶部下拉关闭）
            .fullScreenCover(item: $sheetState.activeModal, onDismiss: onOverlayDismiss) { modal in
                Group {
                    switch modal {
                    case .fullscreenChart(let aid):
                        FullscreenChartModal(assetId: aid)
                    default:
                        EmptyView()
                    }
                }
                .modifier(MarketSheetRefresh())
                .environment(\.radarTheme, theme)
                .preferredColorScheme(followSystem ? nil : theme.colorScheme)
                .modalSwipeBackDismiss(allowPullDown: true) {
                    sheetState.activeModal = nil
                }
            }
    }
}

/// 隔离监听 Tab 切换的内容容器：切 Tab 仅瞬时切换可见性与命中，0ms 原生手感
private struct RootTabContentHost: View {
    @EnvironmentObject private var router: AppRouter
    @ObservedObject var tabState: RouterTabState
    @State private var visitedTabs: Set<RootTab> = [.overview]

    private var legacySheetBinding: Binding<ActiveProSheet?> {
        Binding(
            get: { nil },
            set: { val in
                guard let val = val else { return }
                switch val {
                case .search:   router.presentModal(.globalSearch)
                case .alerts:   router.presentModal(.alertCenter)
                case .brief:    router.presentModal(.dailyBrief)
                case .compare:  router.presentModal(.compareLab(lhs: "gold", rhs: "realYield"))
                case .settings: router.presentModal(.proSettings)
                }
            }
        )
    }

    private var legacyTabBinding: Binding<Int> {
        Binding(
            get: { tabState.selectedTab.rawValue },
            set: { idx in
                if let tab = RootTab(rawValue: idx) {
                    router.selectedTab = tab
                }
            }
        )
    }

    var body: some View {
        ZStack {
            tabShell(.overview) {
                OverviewView(activeSheet: legacySheetBinding, selectedTab: legacyTabBinding)
            }
            tabShell(.watchlist) {
                WatchlistTabView(activeSheet: legacySheetBinding)
            }
            tabShell(.liquidity) {
                LiquidityView(activeSheet: legacySheetBinding)
            }
            tabShell(.capital) {
                CapitalView(activeSheet: legacySheetBinding)
            }
            tabShell(.markets) {
                MarketsView(activeSheet: legacySheetBinding)
            }
            tabShell(.macro) {
                MacroView(activeSheet: legacySheetBinding)
            }
        }
        .onChange(of: tabState.selectedTab) { newTab in
            if !visitedTabs.contains(newTab) { visitedTabs.insert(newTab) }
        }
    }

    @ViewBuilder
    private func tabShell<Content: View>(_ tab: RootTab, @ViewBuilder content: () -> Content) -> some View {
        let isActive = (tabState.selectedTab == tab)
        if visitedTabs.contains(tab) || isActive {
            IsolatedTabNavStack(
                pathStore: router.pathStore(for: tab),
                onPathCountChange: { router.syncDockHidden() },
                rootContent: content()
            )
            .environment(\.activeMarketTab, isActive)
            .opacity(isActive ? 1 : 0)
            .accessibilityHidden(!isActive)
            .allowsHitTesting(isActive)
            .zIndex(isActive ? 1 : 0)
        }
    }
}

/// 每个 Tab 独立持有的 NavigationStack，入栈/出栈绝不扩散至其他 5 个 Tab
private struct IsolatedTabNavStack<RootContent: View>: View {
    @ObservedObject var pathStore: RouterNavPathStore
    let onPathCountChange: () -> Void
    let rootContent: RootContent

    var body: some View {
        NavigationStack(path: $pathStore.path) {
            rootContent
                .navigationDestination(for: AppRoute.self) { route in
                    AppRouteDestinationView(route: route)
                }
        }
        .onChange(of: pathStore.path.count) { _ in
            onPathCountChange()
        }
    }
}

/// 隔离订阅 tabState / routerDockState / dockState 的底部悬浮 Dock，防止进出详情页触发根容器重绘
private struct RootFloatingDockOverlay: View {
    @EnvironmentObject private var router: AppRouter
    @ObservedObject var tabState: RouterTabState
    @ObservedObject var routerDockState: RouterDockState
    @EnvironmentObject private var dockState: DockVisibilityState
    @Environment(\.radarTheme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast
    @Namespace private var dockSelection

    private var dockHidden: Bool { routerDockState.shouldHideDock || dockState.isHidden }

    var body: some View {
        HStack(spacing: 0) {
            ForEach(RootTab.allCases) { tab in
                let active = tabState.selectedTab == tab
                Button {
                    if active {
                        RadarHaptics.light()
                        router.popToRoot(tab: tab)
                    } else {
                        RadarHaptics.selection()
                        dockState.reset()
                        router.selectedTab = tab
                    }
                } label: {
                    VStack(spacing: 3) {
                        Image(systemName: tab.icon)
                            .font(.system(size: 19, weight: active ? .semibold : .medium))
                            .frame(height: 22)
                        Text(tab.title)
                            .font(.caption2.weight(active ? .semibold : .medium))
                            .dynamicTypeSize(...DynamicTypeSize.xxLarge)
                            .lineLimit(1)
                    }
                    .foregroundStyle(active && contrast != .increased ? theme.accent : theme.ink)
                    .frame(maxWidth: .infinity, minHeight: 50)
                    .contentShape(Rectangle())
                    .background {
                        if active {
                            Capsule()
                                .fill(theme.ink.opacity(theme.isDark ? 0.13 : 0.075))
                                .overlay {
                                    if contrast == .increased {
                                        Capsule().strokeBorder(theme.ink, lineWidth: 1)
                                    }
                                }
                                .matchedGeometryEffect(id: "selection", in: dockSelection)
                        }
                    }
                }
                .buttonStyle(ScalePressStyle())
                .accessibilityLabel(tab.title)
                .accessibilityAddTraits(active ? .isSelected : [])
            }
        }
        // 只让底栏内部的选中标记移动，切换页面不参与动画。
        .animation(reduceMotion ? nil : .easeOut(duration: 0.19), value: tabState.selectedTab)
        .padding(5)
        .radarFloatingGlass(in: Capsule())
        .frame(maxWidth: 540)
        .padding(.horizontal, 14)
        .padding(.bottom, 6)
        .offset(y: dockHidden ? 118 : 0)
        .opacity(dockHidden ? 0 : 1)
        .allowsHitTesting(!dockHidden)
        .accessibilityHidden(dockHidden)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.18), value: dockHidden)
    }
}

/// 隔离订阅 MarketOverlayStore 顶部提示条（零 MarketStore 订阅），Toast 显隐零全 App 重绘
private struct RootAlertToastOverlay: View {
    @EnvironmentObject private var overlay: MarketOverlayStore
    @EnvironmentObject private var router: AppRouter
    @Environment(\.radarTheme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 8) {
            if let hit = overlay.activeAlertBanner {
                Button {
                    let mkt = hit.market
                    let aid = hit.assetId
                    let target = hit.symbol.isEmpty ? aid : hit.symbol
                    withAnimation(RadarMotion.snappy) {
                        overlay.activeAlertBanner = nil
                    }
                    if mkt == "EVA" && !aid.isEmpty {
                        router.dismissOverlaysAndPush(.valuationDetail(code: aid))
                    } else {
                        router.openSmartAsset(id: target)
                    }
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "bell.badge.fill")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 30, height: 30)
                            .background(Circle().fill(theme.rawRed))
                        VStack(alignment: .leading, spacing: 2) {
                            Text("预警触发 · \(hit.assetTitle)")
                                .font(.system(size: 13, weight: .bold))
                                .foregroundStyle(theme.ink)
                                .lineLimit(1)
                            Text("\(hit.actualText) (\(hit.conditionText)) · 点此直达")
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(theme.inkSecondary)
                                .lineLimit(1)
                        }
                        Spacer(minLength: 4)
                        Image(systemName: "chevron.right")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(theme.inkMuted)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                    .radarFloatingGlass(in: RoundedRectangle(cornerRadius: 24, style: .continuous), interactive: true)
                    .padding(.horizontal, 14)
                }
                .buttonStyle(.plain)
                .transition(.move(edge: .top).combined(with: .opacity))
            } else if let msg = overlay.toastMessage {
                SwipeableToastPill(message: msg) {
                    withAnimation(reduceMotion ? nil : RadarMotion.snappy) { overlay.toastMessage = nil }
                }
                .transition(.move(edge: .top).combined(with: .opacity).combined(with: .scale(scale: 0.92)))
            }
        }
        .padding(.top, 8)
        .animation(reduceMotion ? nil : RadarMotion.snappy, value: overlay.toastMessage)
        .animation(reduceMotion ? nil : RadarMotion.snappy, value: overlay.activeAlertBanner?.id)
    }
}

/// 隔离订阅 AppUpdateManager 的版本自动弹窗观察者（零视图绘制开销）
private struct RootAutoUpdateObserver: View {
    @EnvironmentObject private var updater: AppUpdateManager
    @EnvironmentObject private var router: AppRouter

    var body: some View {
        Color.clear
            .frame(width: 0, height: 0)
            .allowsHitTesting(false)
            .onChange(of: updater.pendingAutoPromptVersion) { newVer in
                guard !newVer.isEmpty, router.activeSheet == nil, router.activeModal == nil else { return }
                updater.markAutoPromptShown(version: newVer)
                router.activeSheet = .autoUpdatePrompt
            }
            .onAppear {
                let ver = updater.pendingAutoPromptVersion
                if !ver.isEmpty, router.activeSheet == nil, router.activeModal == nil {
                    updater.markAutoPromptShown(version: ver)
                    router.activeSheet = .autoUpdatePrompt
                }
            }
    }
}

// MARK: - 让系统管理主页面工具栏的材质、间距与按压反馈

struct RadarToolbarControls: ToolbarContent {
    var body: some ToolbarContent {
        ToolbarItemGroup(placement: .navigationBarTrailing) {
            RadarSearchControl()
            RadarAlertsControl()
            RadarSettingsControl()
        }
    }
}

private struct RadarSearchControl: View {
    @EnvironmentObject private var router: AppRouter

    var body: some View {
        Button {
            router.presentModal(.globalSearch)
        } label: {
            Label("全局搜索", systemImage: "magnifyingglass")
        }
    }
}

private struct RadarAlertsControl: View {
    @EnvironmentObject private var store: MarketStore
    @EnvironmentObject private var router: AppRouter
    @Environment(\.radarTheme) private var theme

    var body: some View {
        let count = store.triggeredAlertCount
        Button {
            router.presentModal(.alertCenter)
        } label: {
            Image(systemName: count > 0 ? "bell.fill" : "bell")
                .frame(width: 24, height: 24)
                .overlay(alignment: .topTrailing) {
                    if count > 0 {
                        Text(count > 99 ? "99+" : String(count))
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 3)
                            .frame(minWidth: 14, minHeight: 14)
                            .background(theme.rawRed, in: Capsule())
                            .fixedSize()
                            .offset(x: 5, y: -4)
                    }
                }
        }
        .accessibilityLabel("预警中心，已触发 \(count) 条")
    }
}

private struct RadarSettingsControl: View {
    @EnvironmentObject private var store: MarketStore
    @EnvironmentObject private var router: AppRouter
    @EnvironmentObject private var updater: AppUpdateManager
    @Environment(\.radarTheme) private var theme

    private var statusColor: Color {
        if updater.hasNewerAppVersion { return theme.rawRed }
        if store.channels.isEmpty { return theme.accent }
        return store.channels.contains(where: \.ok) ? theme.rawGreen : theme.rawRed
    }

    var body: some View {
        Button {
            router.presentModal(.proSettings)
        } label: {
            if store.isSyncing {
                ProgressView().controlSize(.small).frame(width: 24, height: 24)
            } else {
                Image(systemName: "slider.horizontal.3")
                    .frame(width: 24, height: 24)
                    .overlay(alignment: .bottomTrailing) {
                        Circle().fill(statusColor)
                            .frame(width: 7, height: 7)
                            .offset(x: 3, y: 1)
                    }
            }
        }
        .accessibilityLabel(updater.hasNewerAppVersion ? "设置，有版本更新" : (store.isSyncing ? "设置，数据同步中" : "设置"))
    }
}
