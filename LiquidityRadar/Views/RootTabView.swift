import SwiftUI
import UIKit

// MARK: - 1. 悬浮毛玻璃 5-Tab 底部导航 + 独立多级路由栈 + 严格区分 Bottom Sheet / Full-Screen Modal 容器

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
            compactDensity: $compactDensity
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
        self.content = content()
    }

    var body: some View {
        content
            // 容器形态 2：统一可下滑 + 左边缘滑返回 Sheet（单状态枚举，彻底兼容 iOS 16）
            .sheet(item: $sheetState.activeSheet) { sheet in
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
            .fullScreenCover(item: $sheetState.activeModal) { modal in
                Group {
                    switch modal {
                    case .fullscreenChart(let aid):
                        FullscreenChartModal(assetId: aid)
                    default:
                        EmptyView()
                    }
                }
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
            visitedTabs.insert(newTab)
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
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    private var dockHidden: Bool { routerDockState.shouldHideDock || dockState.isHidden }

    var body: some View {
        ZStack(alignment: .bottom) {
            if !dockHidden {
                LinearGradient(
                    colors: [theme.bg.opacity(0.0), theme.bg.opacity(0.86), theme.bg],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .frame(height: 108)
                .frame(maxWidth: .infinity)
                .ignoresSafeArea(edges: .bottom)
                .allowsHitTesting(false)
            }

            floatingGlassDock
                .padding(.horizontal, 14)
                .padding(.bottom, 6)
                .offset(y: dockHidden ? 118 : 0)
                .opacity(dockHidden ? 0 : 1)
                .allowsHitTesting(!dockHidden)
                .accessibilityHidden(dockHidden)
                .animation(reduceMotion ? nil : .easeOut(duration: 0.18), value: dockHidden)
        }
    }

    private var floatingGlassDock: some View {
        HStack(spacing: 4) {
            ForEach(RootTab.allCases) { tab in
                let active = tabState.selectedTab == tab
                Button {
                    if tabState.selectedTab != tab {
                        RadarHaptics.selection()
                        dockState.reset()
                        router.selectedTab = tab
                    } else {
                        RadarHaptics.light()
                        router.popToRoot(tab: tab)
                    }
                } label: {
                    VStack(spacing: 3.5) {
                        Image(systemName: tab.icon)
                            .font(.system(size: 16.5, weight: active ? .bold : .medium))
                        Text(tab.title)
                            .font(.system(size: 10, weight: active ? .bold : .medium))
                            .lineLimit(1)
                    }
                    .foregroundStyle(active ? theme.accent : theme.inkSecondary)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .contentShape(Rectangle())
                    .background {
                        if active {
                            Capsule()
                                .fill(theme.accent.opacity(theme.isDark ? 0.20 : 0.14))
                                .overlay(
                                    Capsule().strokeBorder(theme.accent.opacity(0.32), lineWidth: 0.8)
                                )
                        }
                    }
                }
                .buttonStyle(.plain)
                .accessibilityLabel(tab.title)
                .accessibilityAddTraits(active ? .isSelected : [])
            }
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 6)
        .background {
            if reduceTransparency || contrast == .increased || theme.mode == .pureBlack || theme.mode == .alpine {
                Capsule().fill(theme.card)
                    .overlay(Capsule().strokeBorder(theme.ink.opacity(contrast == .increased ? 0.45 : 0.12), lineWidth: 1))
                    .shadow(color: Color.black.opacity(0.10), radius: 8, x: 0, y: 3)
            } else {
                Capsule().fill(.regularMaterial)
                    .overlay(Capsule().fill(theme.glassTint))
                    .overlay(Capsule().strokeBorder(theme.glassRimMid, lineWidth: 1))
            }
        }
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
                        router.activeSheet = nil
                        router.activeModal = nil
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
                    .background(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .fill(theme.surfaceElevated)
                            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(theme.rawRed.opacity(0.55), lineWidth: 1.0))
                            .shadow(color: Color.black.opacity(0.28), radius: 14, x: 0, y: 6)
                    )
                    .padding(.horizontal, 14)
                }
                .buttonStyle(.plain)
                .transition(.move(edge: .top).combined(with: .opacity))
            } else if let msg = overlay.toastMessage {
                SwipeableToastPill(message: msg) {
                    withAnimation(RadarMotion.snappy) { overlay.toastMessage = nil }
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

// MARK: - 通用右上角液体玻璃气泡工具栏（全库秒搜 Modal + 预警红点 Modal + 设置/更新 Modal）

struct RadarToolbarControls: View {
    @EnvironmentObject private var store: MarketStore
    @EnvironmentObject private var router: AppRouter
    @EnvironmentObject private var updater: AppUpdateManager
    @Environment(\.radarTheme) private var theme
    @Binding var activeSheet: ActiveProSheet?

    private var alertHits: Int { store.triggeredAlertCount }
    private var okCount: Int { store.channels.filter(\.ok).count }

    var body: some View {
        HStack(spacing: 0) {
            Button {
                router.presentModal(.globalSearch)
            } label: {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(theme.inkSecondary)
                    .frame(width: 32, height: 32)
                    .liquidGlassBubble()
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("全局搜索")

            Button {
                router.presentModal(.alertCenter)
            } label: {
                ZStack(alignment: .topTrailing) {
                    Image(systemName: alertHits > 0 ? "bell.badge.fill" : "bell")
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(alertHits > 0 ? theme.rawRed : theme.inkSecondary)
                        .frame(width: 32, height: 32)
                        .liquidGlassBubble(highlighted: alertHits > 0)
                    if alertHits > 0 {
                        Text("\(alertHits)")
                            .font(.system(size: 9, weight: .bold, design: .monospaced))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 4)
                            .padding(.vertical, 1)
                            .background(Capsule().fill(theme.rawRed))
                            .offset(x: 4, y: -3)
                    }
                }
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("预警中心，已触发 \(alertHits) 条")

            Button {
                router.presentModal(.proSettings)
            } label: {
                ZStack(alignment: .bottomTrailing) {
                    if store.isSyncing {
                        SyncSpinRing(size: 16)
                            .frame(width: 32, height: 32)
                            .liquidGlassBubble(highlighted: true)
                    } else {
                        Image(systemName: "slider.horizontal.3")
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundStyle(theme.accent)
                            .frame(width: 32, height: 32)
                            .liquidGlassBubble()
                        Circle()
                            .fill(updater.hasNewerAppVersion ? theme.rawRed : (store.channels.isEmpty ? theme.accent : (okCount > 0 ? theme.rawGreen : theme.rawRed)))
                            .frame(width: 7.5, height: 7.5)
                            .overlay(Circle().strokeBorder(theme.bg, lineWidth: 1.5))
                            .offset(x: 1, y: 1)
                    }
                }
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(updater.hasNewerAppVersion ? "设置，有版本更新" : (store.isSyncing ? "设置，数据同步中" : "设置"))
        }
    }
}
