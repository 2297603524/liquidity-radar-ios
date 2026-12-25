import SwiftUI
import UIKit

enum ActiveProSheet: String, Identifiable {
    case search
    case alerts
    case brief
    case compare
    case settings
    var id: String { rawValue }
}

struct RootTabView: View {
    @EnvironmentObject private var store: MarketStore
    @Environment(\.radarTheme) private var theme
    @Binding var themeRaw: String
    @Binding var intlColors: Bool

    @State private var selectedTab: Int = 0
    @State private var activeSheet: ActiveProSheet? = nil

    var body: some View {
        TabView(selection: $selectedTab) {
            OverviewView(activeSheet: $activeSheet)
                .tabItem {
                    Label("总览", systemImage: "waveform.path.ecg")
                }
                .tag(0)

            CapitalView(activeSheet: $activeSheet)
                .tabItem {
                    Label("资金面", systemImage: "arrow.left.arrow.right.circle.fill")
                }
                .tag(1)

            MarketsView(activeSheet: $activeSheet)
                .tabItem {
                    Label("行情", systemImage: "chart.xyaxis.line")
                }
                .tag(2)

            MacroView(activeSheet: $activeSheet)
                .tabItem {
                    Label("宏观", systemImage: "globe.asia.australia.fill")
                }
                .tag(3)

            ValuationView(activeSheet: $activeSheet)
                .tabItem {
                    Label("估值", systemImage: "square.grid.2x2.fill")
                }
                .tag(4)
        }
        .sheet(item: $activeSheet) { sheet in
            Group {
                switch sheet {
                case .search:
                    GlobalSearchSheet()
                case .alerts:
                    AlertCenterSheet()
                case .brief:
                    DailyBriefSheet()
                case .compare:
                    CompareLabSheet()
                case .settings:
                    ProSettingsSheet(themeRaw: $themeRaw, intlColors: $intlColors)
                }
            }
            .environmentObject(store)
            .environment(\.radarTheme, theme)
            .preferredColorScheme(theme.colorScheme)
            .presentationDragIndicator(.visible)
        }
    }
}

// MARK: - 顶级金融 App 通用右上角工具条（全库秒搜 + 智能预警铃铛红点 + 设置/数据源）

struct RadarToolbarControls: View {
    @EnvironmentObject private var store: MarketStore
    @Environment(\.radarTheme) private var theme
    @Binding var activeSheet: ActiveProSheet?

    private var alertHits: Int { store.triggeredAlerts.count }
    private var okCount: Int { store.channels.filter(\.ok).count }

    var body: some View {
        HStack(spacing: 8) {
            // 1. 全库秒搜按钮
            Button {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                activeSheet = .search
            } label: {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(theme.inkSecondary)
                    .frame(width: 31, height: 31)
                    .background(Circle().fill(theme.cardSecondary))
            }

            // 2. 智能预警中心（带触发红点角标）
            Button {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                activeSheet = .alerts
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

            // 3. 终端设置 & 10 通道状态
            Button {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                activeSheet = .settings
            } label: {
                ZStack(alignment: .bottomTrailing) {
                    if store.isSyncing {
                        ProgressView()
                            .scaleEffect(0.7)
                            .frame(width: 31, height: 31)
                            .background(Circle().fill(theme.cardSecondary))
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
