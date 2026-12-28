import SwiftUI
import UIKit

/// 全局液态玻璃导航栏外观配置（所有 1/2/3/4 级页面顶部透明融合 + 滚动毛玻璃折射）
@MainActor
private func configureLiquidGlassNavigationChrome() {
    let scrollEdge = UINavigationBarAppearance()
    scrollEdge.configureWithTransparentBackground()
    scrollEdge.shadowColor = .clear

    let standard = UINavigationBarAppearance()
    standard.configureWithDefaultBackground()
    standard.backgroundEffect = UIBlurEffect(style: .systemUltraThinMaterial)
    standard.backgroundColor = .clear
    standard.shadowColor = UIColor.white.withAlphaComponent(0.10)

    let nav = UINavigationBar.appearance()
    nav.scrollEdgeAppearance = scrollEdge
    nav.standardAppearance = standard
    nav.compactAppearance = standard
}

// GC-026: 移除常驻空转 120Hz CADisplayLink，由 Info.plist 的 CADisableMinimumFrameDurationOnPhone=true 原生支持 120Hz ProMotion，同时保留静态页面 LTPO 10–24Hz 节能降频

@main
struct LiquidityRadarApp: App {
    @StateObject private var store = MarketStore()
    @StateObject private var router = AppRouter()
    @StateObject private var updater = AppUpdateManager()
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("lr.v5.theme") private var themeRaw: String = AppTheme.obsidian.rawValue
    @AppStorage("lr.v5.intlColors") private var intlColors: Bool = false
    @AppStorage("lr.v12.glassOpacity") private var glassOpacity: Double = 0.70

    private var themeTokens: RadarThemeTokens {
        RadarThemeTokens(
            mode: AppTheme(rawValue: themeRaw) ?? .obsidian,
            intlColors: intlColors,
            glassOpacity: glassOpacity
        )
    }

    var body: some Scene {
        WindowGroup {
            RootTabView(themeRaw: $themeRaw, intlColors: $intlColors, glassOpacity: $glassOpacity)
                .environmentObject(store)
                .environmentObject(router)
                .environmentObject(updater)
                .environment(\.radarTheme, themeTokens)
                .preferredColorScheme(themeTokens.colorScheme)
                .tint(themeTokens.accent)
                .onAppear {
                    configureLiquidGlassNavigationChrome()
                }
                .onChange(of: scenePhase) { phase in
                    if phase == .active {
                        Task { await updater.checkForUpdatesOnForeground() }
                    }
                }
                .task {
                    async let sTask: Void = store.maybeSilentRefreshOnLaunch()
                    async let uTask: Void = updater.checkForUpdates(silent: true, allowAutoPrompt: true)
                    _ = await (sTask, uTask)
                }
        }
    }
}
