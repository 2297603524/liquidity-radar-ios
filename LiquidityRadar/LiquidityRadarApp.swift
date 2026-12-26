import SwiftUI
import QuartzCore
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

/// 全局 120Hz ProMotion 高刷锁定器（前台锁定 80-120Hz，退后台自动暂停零耗电）
@MainActor
final class ProMotion120HzKeeper: NSObject {
    static let shared = ProMotion120HzKeeper()
    private var displayLink: CADisplayLink?

    private override init() {
        super.init()
    }

    func setActive(_ active: Bool) {
        if active {
            if displayLink == nil {
                let link = CADisplayLink(target: self, selector: #selector(tick))
                link.preferredFrameRateRange = CAFrameRateRange(minimum: 80, maximum: 120, preferred: 120)
                link.add(to: .main, forMode: .common)
                displayLink = link
            }
            displayLink?.isPaused = false
        } else {
            displayLink?.isPaused = true
        }
    }

    @objc private func tick() {
        // 空回调仅用于维持 ProMotion 120Hz 刷新率窗口，零额外 CPU 开销
    }
}

@main
struct LiquidityRadarApp: App {
    @StateObject private var store = MarketStore()
    @StateObject private var router = AppRouter()
    @StateObject private var updater = AppUpdateManager()
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("lr.v5.theme") private var themeRaw: String = AppTheme.obsidian.rawValue
    @AppStorage("lr.v5.intlColors") private var intlColors: Bool = false

    private var themeTokens: RadarThemeTokens {
        RadarThemeTokens(
            mode: AppTheme(rawValue: themeRaw) ?? .obsidian,
            intlColors: intlColors
        )
    }

    var body: some Scene {
        WindowGroup {
            RootTabView(themeRaw: $themeRaw, intlColors: $intlColors)
                .environmentObject(store)
                .environmentObject(router)
                .environmentObject(updater)
                .environment(\.radarTheme, themeTokens)
                .preferredColorScheme(themeTokens.colorScheme)
                .tint(themeTokens.accent)
                .onAppear {
                    configureLiquidGlassNavigationChrome()
                    ProMotion120HzKeeper.shared.setActive(true)
                }
                .onChange(of: scenePhase) { phase in
                    ProMotion120HzKeeper.shared.setActive(phase == .active)
                }
                .task {
                    async let sTask: Void = store.maybeSilentRefreshOnLaunch()
                    async let uTask: Void = updater.checkForUpdates(silent: true)
                    _ = await (sTask, uTask)
                }
        }
    }
}
