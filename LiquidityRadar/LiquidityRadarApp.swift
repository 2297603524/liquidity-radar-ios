import SwiftUI
import UIKit

// GC-026: 移除常驻空转 120Hz CADisplayLink，由 Info.plist 的 CADisableMinimumFrameDurationOnPhone=true 原生支持 120Hz ProMotion，同时保留静态页面 LTPO 10–24Hz 节能降频

@main
@MainActor
struct LiquidityRadarApp: App {
    // Keep stable references at the scene boundary. Only the consuming views subscribe to their publishers.
    @State private var store: MarketStore
    @StateObject private var router = AppRouter()
    @StateObject private var updater = AppUpdateManager()
    @State private var dockState = DockVisibilityState()
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("lr.v5.theme") private var themeRaw: String = AppTheme.obsidian.rawValue
    @AppStorage("lr.v5.intlColors") private var intlColors: Bool = false
    @AppStorage("lr.v12.glassOpacity") private var glassOpacity: Double = 0.70
    @AppStorage("lr.v13.followSystem") private var followSystem: Bool = false
    @AppStorage("lr.v13.lightTheme") private var preferredLightRaw: String = AppTheme.alpine.rawValue
    @AppStorage("lr.v13.darkTheme") private var preferredDarkRaw: String = AppTheme.pureBlack.rawValue
    @AppStorage("lr.v13.compactDensity") private var compactDensity: Bool = false

    init() {
        AlertNotificationDelegate.shared.configure()
        let market = MarketStore()
        _store = State(initialValue: market)
        AlertBackgroundScheduler.setHandler { [weak market] in
            await market?.runBackgroundAlertCheck()
        }
        AlertBackgroundScheduler.registerTask()
    }

    private func openPendingAlert() {
        guard scenePhase == .active, let destination = AlertNotificationDelegate.takeDestination() else { return }
        switch destination.target {
        case "gc_brief":
            router.activeModal = nil
            router.presentSheet(.dailyBrief)
        case "gc_dca":
            // 计划预算和打卡账本位于宏观页的估值分区。
            router.switchTabAndPush(.macro)
            router.popToRoot(tab: .macro)
        case "gc_close":
            router.dismissOverlaysAndPush(.aShareAlphaCenter(initialTab: 2))
        case "all_a_breadth":
            router.dismissOverlaysAndPush(.aShareDeepHub(initialTab: 0))
        default:
            if destination.market == "REGIME" {
                router.dismissOverlaysAndPush(.aShareDeepHub(initialTab: 0))
            } else if destination.market == "EVA" {
                router.dismissOverlaysAndPush(.valuationDetail(code: destination.assetId.isEmpty ? destination.target : destination.assetId))
            } else {
                router.activeSheet = nil
                router.activeModal = nil
                router.openSmartAsset(id: destination.target)
            }
        }
    }

    var body: some Scene {
        WindowGroup {
            LiquidityRadarSceneHost(
                themeRaw: $themeRaw,
                intlColors: $intlColors,
                glassOpacity: $glassOpacity,
                followSystem: $followSystem,
                preferredLightRaw: $preferredLightRaw,
                preferredDarkRaw: $preferredDarkRaw,
                compactDensity: $compactDensity
            )
            .environmentObject(store)
            .environmentObject(store.revisions)
            .environmentObject(store.overlayStore)
            .environmentObject(store.newsStore)
            .environmentObject(store.alertStatusStore)
            .environmentObject(router)
            .environmentObject(updater)
            .environmentObject(dockState)
            .onChange(of: updater.databaseRevision) { _ in
                Task { await store.reloadArchive() }
            }
            .onAppear {
                store.databaseUpdater = updater
                if scenePhase == .active {
                    openPendingAlert()
                    store.startAlertWatchdog()
                    Task { await store.refreshAlertQuotesIfNeeded() }
                }
            }
            .onChange(of: scenePhase) { phase in
                if phase == .active {
                    PortfolioLedgerStore.shared.refreshDay()
                    openPendingAlert()
                    store.refreshNotificationAuthorizationStatus()
                    store.startAlertWatchdog()
                    Task {
                        async let u: Void = updater.checkForUpdatesOnForeground()
                        async let a: Void = store.refreshAlertQuotesIfNeeded()
                        _ = await (u, a)
                    }
                } else if phase == .background {
                    store.stopAlertWatchdog()
                    AlertBackgroundScheduler.scheduleNextRefresh(hasEnabledAlerts: store.hasEnabledAlerts)
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: .gcOpenAlertAsset)) { _ in
                openPendingAlert()
            }
            .task {
                if scenePhase == .active { store.startAlertWatchdog() }
                async let sTask: Void = store.maybeSilentRefreshOnLaunch()
                async let uTask: Void = updater.checkForUpdates(silent: true, allowAutoPrompt: true)
                _ = await (sTask, uTask)
            }
        }
    }
}

/// 独立读取系统 ColorScheme 的外观宿主，支持「跟随 iOS 深浅色自动切换」与 6 套原生皮肤热切换
private struct LiquidityRadarSceneHost: View {
    @Environment(\.colorScheme) private var systemColorScheme
    @Binding var themeRaw: String
    @Binding var intlColors: Bool
    @Binding var glassOpacity: Double
    @Binding var followSystem: Bool
    @Binding var preferredLightRaw: String
    @Binding var preferredDarkRaw: String
    @Binding var compactDensity: Bool

    private var resolvedTheme: AppTheme {
        if followSystem {
            if systemColorScheme == .light {
                let candidate = AppTheme(rawValue: preferredLightRaw) ?? .alpine
                return candidate.isDark ? .alpine : candidate
            } else {
                let candidate = AppTheme(rawValue: preferredDarkRaw) ?? .pureBlack
                return candidate.isDark ? candidate : .pureBlack
            }
        }
        return AppTheme(rawValue: themeRaw) ?? .obsidian
    }

    private var themeTokens: RadarThemeTokens {
        RadarThemeTokens(
            mode: resolvedTheme,
            intlColors: intlColors,
            glassOpacity: glassOpacity,
            compactDensity: compactDensity
        )
    }

    var body: some View {
        RootTabView(
            themeRaw: $themeRaw,
            intlColors: $intlColors,
            glassOpacity: $glassOpacity,
            followSystem: $followSystem,
            preferredLightRaw: $preferredLightRaw,
            preferredDarkRaw: $preferredDarkRaw,
            compactDensity: $compactDensity
        )
            .background(WindowDragFeedback().frame(width: 0, height: 0))
        .environment(\.radarTheme, themeTokens)
        .preferredColorScheme(followSystem ? nil : themeTokens.colorScheme)
        .tint(themeTokens.accent)
    }
}
