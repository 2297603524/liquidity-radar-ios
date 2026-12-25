import SwiftUI
import UIKit

// MARK: - 1. 悬浮毛玻璃 5-Tab 底部导航 Dock + 自动隐藏 + 顶部同步提示 + 全局弹窗协调器

enum ActiveProSheet: String, Identifiable {
    case search, alerts, brief, compare, settings
    var id: String { rawValue }
}

struct RootTabView: View {
    @EnvironmentObject private var store: MarketStore
    @Environment(\.radarTheme) private var theme
    @Binding var themeRaw: String
    @Binding var intlColors: Bool

    @StateObject private var dockState = DockVisibilityState()
    @State private var selectedTab: Int = 0
    @State private var activeSheet: ActiveProSheet? = nil
    @Namespace private var dockNS

    private let tabs: [(idx: Int, title: String, icon: String)] = [
        (0, "总览", "waveform.path.ecg"),
        (1, "流动性", "drop.fill"),
        (2, "资金面", "chart.bar.xaxis"),
        (3, "跨资产", "chart.xyaxis.line"),
        (4, "宏观估值", "square.grid.2x2.fill")
    ]

    var body: some View {
        ZStack(alignment: .bottom) {
            // 保留每个 Tab 独立的 NavigationStack 状态与滚动位置
            ZStack {
                OverviewView(activeSheet: $activeSheet, selectedTab: $selectedTab)
                    .opacity(selectedTab == 0 ? 1 : 0)
                    .allowsHitTesting(selectedTab == 0)

                LiquidityView(activeSheet: $activeSheet)
                    .opacity(selectedTab == 1 ? 1 : 0)
                    .allowsHitTesting(selectedTab == 1)

                CapitalView(activeSheet: $activeSheet)
                    .opacity(selectedTab == 2 ? 1 : 0)
                    .allowsHitTesting(selectedTab == 2)

                MarketsView(activeSheet: $activeSheet)
                    .opacity(selectedTab == 3 ? 1 : 0)
                    .allowsHitTesting(selectedTab == 3)

                MacroView(activeSheet: $activeSheet)
                    .opacity(selectedTab == 4 ? 1 : 0)
                    .allowsHitTesting(selectedTab == 4)
            }
            .environmentObject(dockState)
            .animation(.easeOut(duration: 0.18), value: selectedTab)

            // 奢华悬浮毛玻璃底部 Dock（进入详情页自动流畅滑出，返回平滑回归）
            floatingGlassDock
                .padding(.horizontal, 14)
                .padding(.bottom, 6)
                .offset(y: dockState.isHidden ? 130 : 0)
                .opacity(dockState.isHidden ? 0 : 1)
                .allowsHitTesting(!dockState.isHidden)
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
                        .overlay(Capsule().fill(theme.card.opacity(0.82)))
                        .overlay(Capsule().strokeBorder(theme.accent.opacity(0.55), lineWidth: 1))
                        .shadow(color: Color.black.opacity(0.28), radius: 14, x: 0, y: 6)
                )
                .padding(.top, 8)
                .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .sheet(item: $activeSheet, onDismiss: { dockState.reset() }) { sheet in
            Group {
                switch sheet {
                case .search:   GlobalSearchSheet()
                case .alerts:   AlertCenterSheet()
                case .brief:    DailyBriefSheet()
                case .compare:  CompareLabSheet()
                case .settings: ProSettingsSheet(themeRaw: $themeRaw, intlColors: $intlColors)
                }
            }
            .environmentObject(store)
            .environmentObject(dockState)
            .environment(\.radarTheme, theme)
            .preferredColorScheme(theme.colorScheme)
            .presentationDragIndicator(.visible)
        }
    }

    private var floatingGlassDock: some View {
        HStack(spacing: 4) {
            ForEach(tabs, id: \.idx) { t in
                let active = selectedTab == t.idx
                Button {
                    if selectedTab != t.idx {
                        UISelectionFeedbackGenerator().selectionChanged()
                        dockState.reset()
                        withAnimation(.spring(response: 0.34, dampingFraction: 0.76)) {
                            selectedTab = t.idx
                        }
                    }
                } label: {
                    VStack(spacing: 3.5) {
                        Image(systemName: t.icon)
                            .font(.system(size: 16.5, weight: active ? .bold : .medium))
                            .scaleEffect(active ? 1.08 : 1.0)
                        Text(t.title)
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

// MARK: - 通用右上角工具栏（全库秒搜 + 预警红点 + 设置中心）

struct RadarToolbarControls: View {
    @EnvironmentObject private var store: MarketStore
    @Environment(\.radarTheme) private var theme
    @Binding var activeSheet: ActiveProSheet?

    private var alertHits: Int { store.triggeredAlerts.count }
    private var okCount: Int { store.channels.filter(\.ok).count }

    var body: some View {
        HStack(spacing: 8) {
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

            Button {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                activeSheet = .settings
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
