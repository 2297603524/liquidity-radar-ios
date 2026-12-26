import SwiftUI

@main
struct LiquidityRadarApp: App {
    @StateObject private var store = MarketStore()
    @StateObject private var router = AppRouter()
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
                .environment(\.radarTheme, themeTokens)
                .preferredColorScheme(themeTokens.colorScheme)
                .tint(themeTokens.accent)
                .task {
                    await store.maybeSilentRefreshOnLaunch()
                }
        }
    }
}
