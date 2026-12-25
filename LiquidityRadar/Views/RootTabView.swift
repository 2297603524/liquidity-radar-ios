import SwiftUI
import UIKit

struct RootTabView: View {
    @EnvironmentObject private var store: MarketStore
    @Environment(\.radarTheme) private var theme
    @Binding var themeRaw: String

    @State private var selectedTab: Int = 0
    @State private var showHealthSheet: Bool = false

    var body: some View {
        TabView(selection: $selectedTab) {
            OverviewView(themeRaw: $themeRaw, showHealthSheet: $showHealthSheet)
                .tabItem {
                    Label("总览", systemImage: "waveform.path.ecg")
                }
                .tag(0)

            CapitalView(themeRaw: $themeRaw, showHealthSheet: $showHealthSheet)
                .tabItem {
                    Label("资金面", systemImage: "arrow.left.arrow.right.circle.fill")
                }
                .tag(1)

            MarketsView(themeRaw: $themeRaw, showHealthSheet: $showHealthSheet)
                .tabItem {
                    Label("行情", systemImage: "chart.xyaxis.line")
                }
                .tag(2)

            MacroView(themeRaw: $themeRaw, showHealthSheet: $showHealthSheet)
                .tabItem {
                    Label("宏观", systemImage: "globe.asia.australia.fill")
                }
                .tag(3)

            ValuationView(themeRaw: $themeRaw, showHealthSheet: $showHealthSheet)
                .tabItem {
                    Label("估值", systemImage: "gauge.with.dots.needle.67percent")
                }
                .tag(4)
        }
        .sheet(isPresented: $showHealthSheet) {
            DataHealthSheet()
                .environmentObject(store)
                .environment(\.radarTheme, theme)
                .preferredColorScheme(theme.colorScheme)
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
        }
    }
}

// MARK: - 通用导航栏工具条（数据连接状态 + 主题切换）

struct RadarToolbarControls: View {
    @EnvironmentObject private var store: MarketStore
    @Environment(\.radarTheme) private var theme
    @Binding var themeRaw: String
    @Binding var showHealthSheet: Bool

    private var okCount: Int { store.channels.filter(\.ok).count }

    var body: some View {
        HStack(spacing: 10) {
            Button {
                showHealthSheet = true
            } label: {
                HStack(spacing: 5) {
                    if store.isSyncing {
                        ProgressView()
                            .scaleEffect(0.72)
                    } else {
                        Circle()
                            .fill(store.channels.isEmpty ? theme.accent : (okCount > 0 ? theme.downGreen : theme.upRed))
                            .frame(width: 7, height: 7)
                    }
                    Text(store.isSyncing ? "同步中" : (okCount > 0 ? "\(okCount)/\(store.channels.count)" : "状态"))
                        .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                        .foregroundStyle(theme.inkSecondary)
                }
                .padding(.horizontal, 9)
                .padding(.vertical, 5)
                .background(
                    Capsule()
                        .fill(theme.cardSecondary)
                        .overlay(Capsule().strokeBorder(theme.hairline, lineWidth: 0.8))
                )
            }

            Menu {
                Section("界面主题") {
                    ForEach(AppTheme.allCases) { item in
                        Button {
                            themeRaw = item.rawValue
                        } label: {
                            HStack {
                                Text("\(item.title) · \(item.subtitle)")
                                if themeRaw == item.rawValue {
                                    Image(systemName: "checkmark")
                                }
                            }
                        }
                    }
                }
                Section("实时数据") {
                    Button {
                        Task { await store.refreshAll() }
                    } label: {
                        Label("立即全量刷新", systemImage: "arrow.clockwise")
                    }
                    Button {
                        showHealthSheet = true
                    } label: {
                        Label("数据源健康面板", systemImage: "antenna.radiowaves.left.and.right")
                    }
                }
            } label: {
                Image(systemName: "paintbrush.pointed.fill")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(theme.accent)
                    .frame(width: 32, height: 32)
                    .background(Circle().fill(theme.cardSecondary))
            }
        }
    }
}

// MARK: - 原生数据健康诊断弹窗

struct DataHealthSheet: View {
    @EnvironmentObject private var store: MarketStore
    @Environment(\.radarTheme) private var theme
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("纯原生直连引擎")
                                .font(.system(size: 15, weight: .bold))
                                .foregroundStyle(theme.ink)
                            Text("零 WebView · 启动秒开内置基线 · 后台并发直连 8 大权威数据源")
                                .font(.system(size: 12.5))
                                .foregroundStyle(theme.inkMuted)
                        }
                        Spacer()
                        Button {
                            let gen = UIImpactFeedbackGenerator(style: .medium)
                            gen.impactOccurred()
                            Task { await store.refreshAll() }
                        } label: {
                            if store.isSyncing {
                                ProgressView()
                            } else {
                                Text("刷新")
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 6)
                                    .background(Capsule().fill(theme.accent))
                            }
                        }
                        .disabled(store.isSyncing)
                    }
                    .padding(.vertical, 4)

                    HStack {
                        Text("当前同步状态")
                            .font(.system(size: 13.5))
                            .foregroundStyle(theme.inkSecondary)
                        Spacer()
                        Text(store.lastSyncText)
                            .font(.system(size: 13, weight: .semibold, design: .monospaced))
                            .foregroundStyle(theme.ink)
                    }
                }

                Section("直连通道诊断 (\(store.channels.filter(\.ok).count)/\(max(store.channels.count, 8)))") {
                    if store.channels.isEmpty {
                        HStack {
                            Text("正在使用内置最新基线，点击右上角「刷新」即可触发实时网络检测。")
                                .font(.system(size: 13))
                                .foregroundStyle(theme.inkMuted)
                        }
                    } else {
                        ForEach(store.channels) { ch in
                            HStack(spacing: 12) {
                                Image(systemName: ch.ok ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                                    .foregroundStyle(ch.ok ? theme.downGreen : theme.accent)
                                    .font(.system(size: 16))
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(ch.name)
                                        .font(.system(size: 14, weight: .semibold))
                                        .foregroundStyle(theme.ink)
                                    Text(ch.note)
                                        .font(.system(size: 11.5))
                                        .foregroundStyle(theme.inkMuted)
                                        .lineLimit(1)
                                }
                                Spacer()
                                VStack(alignment: .trailing, spacing: 2) {
                                    Text(ch.updated)
                                        .font(.system(size: 12, weight: .medium, design: .monospaced))
                                        .foregroundStyle(theme.ink)
                                    Text("\(ch.latencyMs) ms")
                                        .font(.system(size: 11, design: .monospaced))
                                        .foregroundStyle(theme.inkMuted)
                                }
                            }
                            .padding(.vertical, 2)
                        }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(theme.bg)
            .navigationTitle("数据源状态")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("完成") { dismiss() }
                        .fontWeight(.semibold)
                }
            }
        }
    }
}
