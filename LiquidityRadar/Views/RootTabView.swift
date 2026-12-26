import SwiftUI
import UIKit

// MARK: - 1. 悬浮毛玻璃 5-Tab 底部导航 + 独立多级路由栈 + 严格区分 Bottom Sheet / Full-Screen Modal 容器

enum ActiveProSheet: String, Identifiable {
    case search, alerts, brief, compare, settings
    var id: String { rawValue }
}

struct RootTabView: View {
    @EnvironmentObject private var store: MarketStore
    @EnvironmentObject private var router: AppRouter
    @EnvironmentObject private var updater: AppUpdateManager
    @Environment(\.radarTheme) private var theme
    @Binding var themeRaw: String
    @Binding var intlColors: Bool

    @StateObject private var dockState = DockVisibilityState()
    @State private var visitedTabs: Set<RootTab> = [.overview]
    @State private var tabDirection: CGFloat = 1
    @State private var lastTabRaw: Int = 0
    @Namespace private var dockNS

    /// 兼容旧子视图传递的 Binding，统一转发至 AppRouter 的 Full-Screen Modal 容器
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
            get: { router.selectedTab.rawValue },
            set: { idx in
                if let tab = RootTab(rawValue: idx) {
                    withAnimation(.spring(response: 0.34, dampingFraction: 0.78)) {
                        router.selectedTab = tab
                    }
                }
            }
        )
    }

    private var dockHidden: Bool { router.shouldHideDock || dockState.isHidden }

    var body: some View {
        ZStack(alignment: .bottom) {
            // 5 个主 Tab 各自保有独立 NavigationStack(path:) 多级下钻栈与滚动位置
            ZStack {
                tabShell(.overview) {
                    OverviewView(activeSheet: legacySheetBinding, selectedTab: legacyTabBinding)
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
            .environmentObject(dockState)
            .onChange(of: router.selectedTab) { newTab in
                tabDirection = newTab.rawValue >= lastTabRaw ? 1 : -1
                lastTabRaw = newTab.rawValue
                visitedTabs.insert(newTab)
            }

            // 奢华悬浮毛玻璃底部 Dock（Push 二级/三级页时丝滑缩放下沉退场，返回 L1 弹性回归）
            floatingGlassDock
                .padding(.horizontal, 14)
                .padding(.bottom, 6)
                .scaleEffect(dockHidden ? 0.90 : 1.0)
                .offset(y: dockHidden ? 118 : 0)
                .opacity(dockHidden ? 0 : 1)
                .allowsHitTesting(!dockHidden)
                .animation(RadarMotion.fluid, value: dockHidden)
        }
        .overlay(alignment: .top) {
            if let msg = store.toastMessage {
                SwipeableToastPill(message: msg) {
                    withAnimation(RadarMotion.snappy) { store.toastMessage = nil }
                }
                .padding(.top, 8)
                .transition(.move(edge: .top).combined(with: .opacity).combined(with: .scale(scale: 0.92)))
            }
        }
        .animation(RadarMotion.elastic, value: store.toastMessage)
        // 容器形态 2：Bottom Sheet 底部抽屉（半屏/全屏两段拖拽，用于剖析/速览/筛选/快捷表单）
        .sheet(item: $router.activeSheet) { sheet in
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
                }
            }
            .environmentObject(store)
            .environmentObject(router)
            .environmentObject(updater)
            .environmentObject(dockState)
            .environment(\.radarTheme, theme)
            .preferredColorScheme(theme.colorScheme)
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
            .liquidGlassSheetBackdrop()
        }
        // 容器形态 3：Full-Screen Modal 全屏模态弹窗（沉浸式全库搜索 / 对比实验室 / 机构晨报 / 预警中心 / 终端设置 / 全屏K线）
        .fullScreenCover(item: $router.activeModal) { modal in
            Group {
                switch modal {
                case .globalSearch:
                    GlobalSearchSheet()
                case .compareLab(let lhs, let rhs):
                    CompareLabSheet(initialLhs: lhs, initialRhs: rhs)
                case .dailyBrief:
                    DailyBriefSheet()
                case .alertCenter:
                    AlertCenterSheet()
                case .proSettings:
                    ProSettingsSheet(themeRaw: $themeRaw, intlColors: $intlColors)
                case .fullscreenChart(let aid):
                    FullscreenChartModal(assetId: aid)
                }
            }
            .environmentObject(store)
            .environmentObject(router)
            .environmentObject(updater)
            .environmentObject(dockState)
            .environment(\.radarTheme, theme)
            .preferredColorScheme(theme.colorScheme)
        }
    }

    @ViewBuilder
    private func tabShell<Content: View>(_ tab: RootTab, @ViewBuilder content: () -> Content) -> some View {
        let isActive = (router.selectedTab == tab)
        if visitedTabs.contains(tab) || isActive {
            NavigationStack(path: router.bindingForTab(tab)) {
                content()
                    .navigationDestination(for: AppRoute.self) { route in
                        AppRouteDestinationView(route: route)
                    }
            }
            .opacity(isActive ? 1 : 0)
            .scaleEffect(isActive ? 1.0 : 0.992)
            .offset(x: isActive ? 0 : (-tabDirection * 10))
            .allowsHitTesting(isActive)
            .zIndex(isActive ? 1 : 0)
            .animation(RadarMotion.snappy, value: router.selectedTab)
        }
    }

    private var floatingGlassDock: some View {
        HStack(spacing: 4) {
            ForEach(RootTab.allCases) { tab in
                let active = router.selectedTab == tab
                Button {
                    if router.selectedTab != tab {
                        UISelectionFeedbackGenerator().selectionChanged()
                        dockState.reset()
                        withAnimation(.spring(response: 0.34, dampingFraction: 0.76)) {
                            router.selectedTab = tab
                        }
                    } else {
                        // 再次点击当前 Tab：一键返回该 Tab 根目录（顶级金融 App 标准交互）
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        router.popToRoot(tab: tab)
                    }
                } label: {
                    VStack(spacing: 3.5) {
                        Image(systemName: tab.icon)
                            .font(.system(size: 16.5, weight: active ? .bold : .medium))
                            .scaleEffect(active ? 1.14 : 1.0)
                            .offset(y: active ? -1.5 : 0)
                        Text(tab.title)
                            .font(.system(size: 10, weight: active ? .bold : .medium))
                            .lineLimit(1)
                    }
                    .foregroundStyle(active ? theme.accent : theme.inkMuted)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .background {
                        if active {
                            Capsule()
                                .fill(.ultraThinMaterial)
                                .overlay(
                                    Capsule()
                                        .fill(
                                            LinearGradient(
                                                colors: [
                                                    theme.accent.opacity(theme.isDark ? 0.30 : 0.22),
                                                    theme.accent.opacity(theme.isDark ? 0.14 : 0.10)
                                                ],
                                                startPoint: .top,
                                                endPoint: .bottom
                                            )
                                        )
                                )
                                .overlay(
                                    Capsule()
                                        .fill(
                                            LinearGradient(
                                                colors: [Color.white.opacity(theme.isDark ? 0.24 : 0.65), Color.clear],
                                                startPoint: .top,
                                                endPoint: .center
                                            )
                                        )
                                )
                                .overlay(
                                    Capsule()
                                        .strokeBorder(
                                            LinearGradient(
                                                colors: [theme.accent.opacity(0.70), theme.glassRimMid, theme.accent.opacity(0.30)],
                                                startPoint: .topLeading,
                                                endPoint: .bottomTrailing
                                            ),
                                            lineWidth: 1.0
                                        )
                                )
                                .shadow(color: theme.accent.opacity(0.28), radius: 8, x: 0, y: 2)
                                .matchedGeometryEffect(id: "dockPill", in: dockNS)
                        }
                    }
                    .animation(RadarMotion.elastic, value: active)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 6)
        .background(
            ZStack {
                Capsule().fill(.ultraThinMaterial)
                Capsule().fill(theme.glassTint.opacity(0.85))
                Capsule().fill(
                    LinearGradient(
                        colors: [theme.glassSheenTop.opacity(0.85), Color.clear, theme.ambientPrimary.opacity(0.22)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                Capsule().strokeBorder(
                    LinearGradient(
                        colors: [theme.glassRimHighlight, theme.glassRimMid, theme.glassRimBottom],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 1.25
                )
            }
            .shadow(color: Color.black.opacity(theme.isDark ? 0.45 : 0.16), radius: 22, x: 0, y: 10)
        )
    }
}

// MARK: - 通用右上角液体玻璃气泡工具栏（全库秒搜 Modal + 预警红点 Modal + 设置/更新 Modal）

struct RadarToolbarControls: View {
    @EnvironmentObject private var store: MarketStore
    @EnvironmentObject private var router: AppRouter
    @EnvironmentObject private var updater: AppUpdateManager
    @Environment(\.radarTheme) private var theme
    @Binding var activeSheet: ActiveProSheet?

    private var alertHits: Int { store.triggeredAlerts.count }
    private var okCount: Int { store.channels.filter(\.ok).count }

    var body: some View {
        HStack(spacing: 8) {
            Button {
                router.presentModal(.globalSearch)
            } label: {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(theme.inkSecondary)
                    .frame(width: 32, height: 32)
                    .liquidGlassBubble()
            }
            .buttonStyle(ScalePressStyle())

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
                            .contentTransition(.numericText())
                            .foregroundStyle(.white)
                            .padding(.horizontal, 4)
                            .padding(.vertical, 1)
                            .background(Capsule().fill(theme.rawRed))
                            .shadow(color: theme.rawRed.opacity(0.55), radius: 5)
                            .offset(x: 4, y: -3)
                            .transition(.scale.combined(with: .opacity))
                    }
                }
                .animation(RadarMotion.elastic, value: alertHits)
            }
            .buttonStyle(ScalePressStyle())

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
            }
            .buttonStyle(ScalePressStyle())
        }
    }
}
