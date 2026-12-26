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
                visitedTabs.insert(newTab)
            }

            // 奢华悬浮毛玻璃底部 Dock（Push 二级/三级页时自动丝滑退场，返回 L1 顺滑回归）
            floatingGlassDock
                .padding(.horizontal, 14)
                .padding(.bottom, 6)
                .offset(y: dockHidden ? 130 : 0)
                .opacity(dockHidden ? 0 : 1)
                .allowsHitTesting(!dockHidden)
                .animation(.spring(response: 0.32, dampingFraction: 0.84), value: dockHidden)
        }
        .overlay(alignment: .top) {
            if let msg = store.toastMessage {
                HStack(spacing: 7) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(theme.rawGreen)
                    Text(msg)
                        .font(.system(size: 12.5, weight: .semibold, design: .monospaced))
                        .foregroundStyle(theme.ink)
                        .lineLimit(1)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 9)
                .background(
                    Capsule()
                        .fill(.ultraThinMaterial)
                        .overlay(Capsule().fill(theme.card.opacity(0.84)))
                        .overlay(Capsule().strokeBorder(theme.accent.opacity(0.55), lineWidth: 1))
                        .shadow(color: Color.black.opacity(0.28), radius: 14, x: 0, y: 6)
                )
                .padding(.top, 8)
                .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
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
        if visitedTabs.contains(tab) || router.selectedTab == tab {
            NavigationStack(path: router.bindingForTab(tab)) {
                content()
                    .navigationDestination(for: AppRoute.self) { route in
                        AppRouteDestinationView(route: route)
                    }
            }
            .opacity(router.selectedTab == tab ? 1 : 0)
            .allowsHitTesting(router.selectedTab == tab)
            .zIndex(router.selectedTab == tab ? 1 : 0)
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
                            .scaleEffect(active ? 1.08 : 1.0)
                        Text(tab.title)
                            .font(.system(size: 10, weight: active ? .bold : .medium))
                            .lineLimit(1)
                    }
                    .foregroundStyle(active ? theme.accent : theme.inkMuted)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .background {
                        if active {
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .fill(theme.accent.opacity(theme.isDark ? 0.18 : 0.14))
                                .matchedGeometryEffect(id: "dockPill", in: dockNS)
                        }
                    }
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 6)
        .background(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .fill(.ultraThinMaterial)
                .overlay(
                    RoundedRectangle(cornerRadius: 24, style: .continuous)
                        .fill(theme.card.opacity(theme.isDark ? 0.72 : 0.78))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 24, style: .continuous)
                        .strokeBorder(
                            LinearGradient(colors: [theme.specularTop, theme.hairline], startPoint: .top, endPoint: .bottom),
                            lineWidth: 1
                        )
                )
                .shadow(color: Color.black.opacity(theme.isDark ? 0.48 : 0.14), radius: 22, x: 0, y: 10)
        )
    }
}

// MARK: - 通用右上角工具栏（全库秒搜 Modal + 预警红点 Modal + 设置/数据健康 Modal）

struct RadarToolbarControls: View {
    @EnvironmentObject private var store: MarketStore
    @EnvironmentObject private var router: AppRouter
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
                    .frame(width: 31, height: 31)
                    .background(Circle().fill(theme.cardSecondary))
            }

            Button {
                router.presentModal(.alertCenter)
            } label: {
                ZStack(alignment: .topTrailing) {
                    Image(systemName: alertHits > 0 ? "bell.badge.fill" : "bell")
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(alertHits > 0 ? theme.rawRed : theme.inkSecondary)
                        .frame(width: 31, height: 31)
                        .background(Circle().fill(theme.cardSecondary))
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
            }

            Button {
                router.presentModal(.proSettings)
            } label: {
                ZStack(alignment: .bottomTrailing) {
                    if store.isSyncing {
                        ProgressView().scaleEffect(0.7).frame(width: 31, height: 31).background(Circle().fill(theme.cardSecondary))
                    } else {
                        Image(systemName: "slider.horizontal.3")
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundStyle(theme.accent)
                            .frame(width: 31, height: 31)
                            .background(Circle().fill(theme.cardSecondary))
                        Circle()
                            .fill(store.channels.isEmpty ? theme.accent : (okCount > 0 ? theme.rawGreen : theme.rawRed))
                            .frame(width: 7.5, height: 7.5)
                            .overlay(Circle().strokeBorder(theme.bg, lineWidth: 1.5))
                            .offset(x: 1, y: 1)
                    }
                }
            }
        }
    }
}
