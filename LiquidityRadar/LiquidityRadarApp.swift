import SwiftUI

@main
struct LiquidityRadarApp: App {
    @StateObject private var store = MarketStore()
    @AppStorage("lr.native.theme") private var themeRaw: String = AppTheme.obsidian.rawValue

    private var theme: AppTheme {
        AppTheme(rawValue: themeRaw) ?? .obsidian
    }

    var body: some Scene {
        WindowGroup {
            RootTabView(themeRaw: $themeRaw)
                .environmentObject(store)
                .environment(\.radarTheme, theme)
                .preferredColorScheme(theme.colorScheme)
                .tint(theme.accent)
                .task {
                    await store.refreshAllIfNeeded()
                }
        }
    }
}
