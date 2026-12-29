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
    @Binding var glassOpacity: Double
    @Binding var followSystem: Bool
    @Binding var preferredLightRaw: String
    @Binding var preferredDarkRaw: String
    @Binding var compactDensity: Bool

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
                    router.selectedTab = tab
                }
            }
        )
    }

    private var dockHidden: Bool { router.shouldHideDock || dockState.isHidden }

    var body: some View {
        ZStack(alignment: .bottom) {
            // 6 个主 Tab 各自保有独立 NavigationStack(path:) 多级下钻栈与滚动位置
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
            .environmentObject(dockState)
            .onChange(of: router.selectedTab) { newTab in
                tabDirection = newTab.rawValue >= lastTabRaw ? 1 : -1
                lastTabRaw = newTab.rawValue
                visitedTabs.insert(newTab)
            }

            // 底部柔和渐隐遮罩（彻底杜绝滚动内容从悬浮液体玻璃胶囊下方露字）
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

            // 奢华悬浮液体玻璃底部 Dock（唯一保留真实硬件 .ultraThinMaterial 的底部浮岛，锁满 120fps）
            floatingGlassDock
                .padding(.horizontal, 14)
                .padding(.bottom, 6)
                .offset(y: dockHidden ? 118 : 0)
                .opacity(dockHidden ? 0 : 1)
                .allowsHitTesting(!dockHidden)
                .animation(RadarMotion.snappy, value: dockHidden)
        }
        .overlay(alignment: .top) {
            VStack(spacing: 8) {
                if let hit = store.activeAlertBanner {
                    Button {
                        let mkt = hit.market
                        let aid = hit.assetId
                        let target = hit.symbol.isEmpty ? aid : hit.symbol
                        store.dismissActiveAlertBanner()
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
                } else if let msg = store.toastMessage {
                    SwipeableToastPill(message: msg) {
                        withAnimation(RadarMotion.snappy) { store.toastMessage = nil }
                    }
                    .transition(.move(edge: .top).combined(with: .opacity).combined(with: .scale(scale: 0.92)))
                }
            }
            .padding(.top, 8)
            .animation(RadarMotion.elastic, value: store.toastMessage)
            .animation(RadarMotion.elastic, value: store.activeAlertBanner?.id)
        }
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
        // 容器形态 2：统一可下滑 + 左边缘滑返回 Sheet（单状态枚举，彻底兼容 iOS 16）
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
            .environmentObject(store)
            .environmentObject(router)
            .environmentObject(updater)
            .environmentObject(dockState)
            .environment(\.radarTheme, theme)
            .preferredColorScheme(followSystem ? nil : theme.colorScheme)
            .presentationDetents(sheet.isFullDetentOnly ? [.large] : [.medium, .large])
            .presentationDragIndicator(.visible)
            .liquidGlassSheetBackdrop()
            .modalSwipeBackDismiss(allowPullDown: false) {
                router.activeSheet = nil
            }
        }
        // 容器形态 3：沉浸式全屏 K 线看盘（支持左滑返回 + 顶部下拉关闭）
        .fullScreenCover(item: $router.activeModal) { modal in
            Group {
                switch modal {
                case .fullscreenChart(let aid):
                    FullscreenChartModal(assetId: aid)
                default:
                    EmptyView()
                }
            }
            .environmentObject(store)
            .environmentObject(router)
            .environmentObject(updater)
            .environmentObject(dockState)
            .environment(\.radarTheme, theme)
            .preferredColorScheme(followSystem ? nil : theme.colorScheme)
            .modalSwipeBackDismiss(allowPullDown: true) {
                router.activeModal = nil
            }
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
            .allowsHitTesting(isActive)
            .zIndex(isActive ? 1 : 0)
        }
    }

    private var floatingGlassDock: some View {
        HStack(spacing: 4) {
            ForEach(RootTab.allCases) { tab in
                let active = router.selectedTab == tab
                Button {
                    if router.selectedTab != tab {
                        RadarHaptics.selection()
                        dockState.reset()
                        router.selectedTab = tab
                    } else {
                        // 再次点击当前 Tab：一键返回该 Tab 根目录（顶级金融 App 标准交互）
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
                    .foregroundStyle(active ? theme.accent : theme.inkMuted)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 7.5)
                    .background {
                        if active {
                            Capsule()
                                .fill(theme.accent.opacity(theme.isDark ? 0.20 : 0.14))
                                .overlay(
                                    Capsule().strokeBorder(theme.accent.opacity(0.32), lineWidth: 0.8)
                                )
                                .matchedGeometryEffect(id: "dockPill", in: dockNS)
                        }
                    }
                    .animation(RadarMotion.snappy, value: active)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 6)
        .background(
            ZStack {
                // 独立静态阴影底托，避免对含 .ultraThinMaterial 的 ZStack 施加 .shadow 触发 120Hz 逐帧离屏重绘
                Capsule()
                    .fill(theme.bg.opacity(theme.isDark ? 0.52 : 0.68))
                    .shadow(color: Color.black.opacity(theme.isDark ? 0.45 : 0.16), radius: 18, x: 0, y: 8)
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

    private var alertHits: Int { store.triggeredAlertCount }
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
            .buttonStyle(.plain)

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
            }
            .buttonStyle(.plain)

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
            .buttonStyle(.plain)
        }
    }
}
