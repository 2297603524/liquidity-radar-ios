import SwiftUI
import UIKit

// MARK: - L2 全屏 Push：7×24 全球实时财经快讯流 + 筛选抽屉 + 空/加载/异常态 + L3 关联资产直达

struct NewsWireView: View {
    @EnvironmentObject private var store: MarketStore
    @EnvironmentObject private var router: AppRouter
    @Environment(\.radarTheme) private var theme

    var initialCat: String = "全部"

    @State private var selectedCat: String = "全部"
    @State private var importantOnly: Bool = false
    @State private var query: String = ""
    @State private var showFilterSheet: Bool = false
    @State private var didInit: Bool = false

    private let categories = ["全部", "宏观央行", "A股港股", "美股全球", "大宗外汇", "公司公告", "全球财经"]

    private var filtered: [NewsWireItem] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return store.newsItems.filter { it in
            (selectedCat == "全部" || it.category == selectedCat) &&
            (!importantOnly || it.important) &&
            (q.isEmpty || it.title.lowercased().contains(q) || it.body.lowercased().contains(q))
        }
    }

    private var activeFilterCount: Int {
        (selectedCat != "全部" ? 1 : 0) + (importantOnly ? 1 : 0) + (!query.isEmpty ? 1 : 0)
    }

    private var activeChips: [ActiveFilterChip] {
        var out: [ActiveFilterChip] = []
        if selectedCat != "全部" {
            out.append(ActiveFilterChip(id: "cat", label: "分类: \(selectedCat)") { selectedCat = "全部" })
        }
        if importantOnly {
            out.append(ActiveFilterChip(id: "imp", label: "仅看重磅标红") { importantOnly = false })
        }
        if !query.isEmpty {
            out.append(ActiveFilterChip(id: "q", label: "关键词: \(query)") { query = "" })
        }
        return out
    }

    var body: some View {
        ScrollView(.vertical, showsIndicators: true) {
            LazyVStack(alignment: .leading, spacing: 13) {
                // 顶部搜索 + 筛选抽屉按钮 + 鲜度指示
                HStack(spacing: 8) {
                    HStack(spacing: 7) {
                        Image(systemName: "magnifyingglass").font(.system(size: 13)).foregroundStyle(theme.inkMuted)
                        TextField("搜索 7×24 实时快讯（美联储、黄金、降息、财报…）", text: $query)
                            .font(.system(size: 13)).foregroundStyle(theme.ink).autocorrectionDisabled()
                        if !query.isEmpty {
                            Button { query = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(theme.inkMuted) }
                        }
                    }
                    .padding(.horizontal, 11).padding(.vertical, 9)
                    .background(RoundedRectangle(cornerRadius: 12).fill(theme.card).overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(theme.hairline, lineWidth: 1)))

                    FilterTriggerButton(title: "筛选", activeCount: activeFilterCount) {
                        showFilterSheet = true
                    }
                }

                // 快捷分类胶囊
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 7) {
                        ForEach(categories, id: \.self) { cat in
                            let active = selectedCat == cat
                            Button {
                                UISelectionFeedbackGenerator().selectionChanged()
                                selectedCat = cat
                            } label: {
                                Text(cat).font(.system(size: 12, weight: .bold))
                                    .foregroundStyle(active ? theme.onAccent : theme.inkSecondary)
                                    .padding(.horizontal, 12).padding(.vertical, 6.5)
                                    .background(Capsule().fill(active ? theme.accent : theme.cardSecondary))
                            }
                        }
                    }
                }

                ActiveFilterChipsBar(chips: activeChips) {
                    selectedCat = "全部"; importantOnly = false; query = ""
                }

                HStack {
                    FreshnessPill(text: "实时流 · 共 \(filtered.count) 条", isLive: !store.newsItems.isEmpty)
                    Spacer()
                    Button {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        Task { await store.refreshNewsWire(force: true) }
                    } label: {
                        Label(store.isLoadingNews ? "同步中…" : "立即拉新", systemImage: "arrow.clockwise")
                            .font(.system(size: 11.5, weight: .bold)).foregroundStyle(theme.accent)
                    }.disabled(store.isLoadingNews)
                }

                if let err = store.newsError, store.newsItems.isEmpty {
                    RadarErrorBanner(title: "7×24 快讯通道暂时波动", message: err) {
                        Task { await store.refreshNewsWire(force: true) }
                    }
                }

                if store.isLoadingNews && store.newsItems.isEmpty {
                    RadarLoadingSkeletonView(rows: 5, message: "正在直连 7×24 全球财经直播流…")
                } else if filtered.isEmpty {
                    RadarEmptyStateView(
                        icon: "newspaper",
                        title: store.newsItems.isEmpty ? "暂无快讯数据" : "没有匹配的快讯",
                        message: store.newsItems.isEmpty
                            ? "下拉刷新或点击下方按钮立即直连 7×24 财经电报。"
                            : "当前筛选条件下未命中任何快讯，可重置筛选条件查看全部 \(store.newsItems.count) 条实时电报。",
                        primaryTitle: store.newsItems.isEmpty ? "立即同步快讯" : "重置全部筛选",
                        primaryAction: {
                            if store.newsItems.isEmpty {
                                Task { await store.refreshNewsWire(force: true) }
                            } else {
                                selectedCat = "全部"; importantOnly = false; query = ""
                            }
                        }
                    )
                } else {
                    LazyVStack(spacing: 10) {
                        ForEach(filtered) { item in
                            Button {
                                router.presentSheet(.newsDetail(item))
                            } label: {
                                newsRowCard(item)
                            }.buttonStyle(ScalePressStyle())
                        }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 10)
            .padding(.bottom, 36)
        }
        .refreshable { await store.refreshNewsWire(force: true) }
        .background(AmbientCanvasBackground())
        .navigationTitle("7×24 财经电报")
        .navigationBarTitleDisplayMode(.large)
        .onAppear {
            if !didInit {
                didInit = true
                selectedCat = initialCat
            }
            if store.newsItems.isEmpty {
                Task { await store.refreshNewsWire(force: false) }
            }
        }
        .sheet(isPresented: $showFilterSheet) {
            NewsFilterSheet(selectedCat: $selectedCat, importantOnly: $importantOnly, categories: categories, matchCount: filtered.count)
                .environment(\.radarTheme, theme)
                .preferredColorScheme(theme.colorScheme)
                .presentationDetents([.medium])
                .presentationDragIndicator(.visible)
        }
    }

    private func newsRowCard(_ item: NewsWireItem) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 6) {
                Circle().fill(item.important ? theme.rawRed : theme.accent).frame(width: 7, height: 7)
                Text(String(item.time.suffix(8)))
                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                    .foregroundStyle(item.important ? theme.rawRed : theme.accent)
                Text(item.category)
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(theme.inkSecondary)
                    .padding(.horizontal, 7).padding(.vertical, 2)
                    .background(Capsule().fill(theme.cardSecondary))
                if item.important {
                    Text("重磅").font(.system(size: 9.5, weight: .bold)).foregroundStyle(.white)
                        .padding(.horizontal, 6).padding(.vertical, 2).background(Capsule().fill(theme.rawRed))
                }
                Spacer()
                if !item.linkedAsset.isEmpty, let dest = store.asset(for: item.linkedAsset) {
                    Text("→ \(dest.title)")
                        .font(.system(size: 10, weight: .bold)).foregroundStyle(theme.blue)
                        .lineLimit(1)
                }
                Image(systemName: "chevron.right").font(.system(size: 9.5)).foregroundStyle(theme.inkMuted.opacity(0.6))
            }

            Text(item.title)
                .font(.system(size: 14.5, weight: .bold))
                .foregroundStyle(item.important ? theme.ink : theme.ink)
                .multilineTextAlignment(.leading)

            if item.body != item.title {
                Text(item.body)
                    .font(.system(size: 12.5))
                    .lineSpacing(3)
                    .foregroundStyle(theme.inkSecondary)
                    .multilineTextAlignment(.leading)
                    .lineLimit(3)
            }
        }
        .radarCard(padding: 13, highlight: item.important)
    }
}

/// Bottom Sheet 抽屉：单条快讯深度阅读 + 关联资产 K 线直达 + 系统分享
struct NewsDetailBottomSheet: View {
    @EnvironmentObject private var store: MarketStore
    @EnvironmentObject private var router: AppRouter
    @Environment(\.radarTheme) private var theme
    @Environment(\.dismiss) private var dismiss

    let item: NewsWireItem

    var body: some View {
        NavigationStack {
            ScrollView(.vertical, showsIndicators: true) {
                LazyVStack(alignment: .leading, spacing: 14) {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 8) {
                            Text(item.category).font(.system(size: 11.5, weight: .bold)).foregroundStyle(theme.accent)
                                .padding(.horizontal, 8).padding(.vertical, 3).background(Capsule().fill(theme.accent.opacity(0.16)))
                            if item.important {
                                Text("重磅催化").font(.system(size: 11, weight: .bold)).foregroundStyle(.white)
                                    .padding(.horizontal, 8).padding(.vertical, 3).background(Capsule().fill(theme.rawRed))
                            }
                            Spacer()
                            Text(item.time).font(.system(size: 11, design: .monospaced)).foregroundStyle(theme.inkMuted)
                        }
                        Text(item.title).font(.system(size: 18, weight: .bold)).foregroundStyle(theme.ink)
                        Divider().overlay(theme.hairline)
                        Text(item.body).font(.system(size: 14.5)).lineSpacing(5).foregroundStyle(theme.inkSecondary)
                    }.radarCard(highlight: item.important)

                    if !item.linkedAsset.isEmpty, let dest = store.asset(for: item.linkedAsset) {
                        let s = store.series(for: dest.id)
                        Button {
                            dismiss()
                            router.dismissOverlaysAndPush(.assetDetail(id: dest.id))
                        } label: {
                            HStack(spacing: 11) {
                                ZStack {
                                    RoundedRectangle(cornerRadius: 10).fill(theme.accent.opacity(0.16)).frame(width: 38, height: 38)
                                    Image(systemName: "chart.xyaxis.line").font(.system(size: 16, weight: .bold)).foregroundStyle(theme.accent)
                                }
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("关联核心资产：\(dest.title)").font(.system(size: 14, weight: .bold)).foregroundStyle(theme.ink)
                                    Text("现值 \(Fmt.num(s.last?.value, digits: dest.digits))\(dest.unit) · 点击进入全屏 K 线与技术面")
                                        .font(.system(size: 11.5, design: .monospaced)).foregroundStyle(theme.inkMuted)
                                }
                                Spacer()
                                Image(systemName: "chevron.right").font(.system(size: 11)).foregroundStyle(theme.inkMuted)
                            }.radarCard(padding: 13)
                        }.buttonStyle(ScalePressStyle())
                    }

                    ShareLink(item: "【流动性雷达 7×24 快讯】\(item.time)\n\(item.title)\n\(item.body)") {
                        HStack {
                            Image(systemName: "square.and.arrow.up")
                            Text("转发此条快讯").font(.system(size: 14, weight: .bold))
                        }
                        .foregroundStyle(theme.onAccent)
                        .frame(maxWidth: .infinity).padding(.vertical, 12)
                        .background(RoundedRectangle(cornerRadius: 13).fill(theme.accent))
                    }
                }.padding(16)
            }
            .background(AmbientCanvasBackground())
            .navigationTitle("7×24 快讯详情")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .navigationBarTrailing) { Button("完成") { dismiss() }.fontWeight(.bold) } }
        }
    }
}

private struct NewsFilterSheet: View {
    @Environment(\.radarTheme) private var theme
    @Environment(\.dismiss) private var dismiss
    @Binding var selectedCat: String
    @Binding var importantOnly: Bool
    let categories: [String]
    let matchCount: Int

    var body: some View {
        NavigationStack {
            ScrollView(.vertical, showsIndicators: true) {
                LazyVStack(alignment: .leading, spacing: 16) {
                    VStack(alignment: .leading, spacing: 9) {
                        Text("快讯频道分类").font(.system(size: 14, weight: .bold)).foregroundStyle(theme.ink)
                        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                            ForEach(categories, id: \.self) { cat in
                                let active = selectedCat == cat
                                Button { selectedCat = cat } label: {
                                    Text(cat).font(.system(size: 12.5, weight: .bold))
                                        .foregroundStyle(active ? theme.onAccent : theme.inkSecondary)
                                        .frame(maxWidth: .infinity).padding(.vertical, 9)
                                        .background(RoundedRectangle(cornerRadius: 10).fill(active ? theme.accent : theme.cardSecondary))
                                }
                            }
                        }
                    }.radarCard()

                    Toggle(isOn: $importantOnly) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("仅看重磅催化（红点标亮）").font(.system(size: 14, weight: .bold)).foregroundStyle(theme.ink)
                            Text("自动过滤常规公告，只留央行、利率、大宗异动与突发消息").font(.system(size: 11.5)).foregroundStyle(theme.inkMuted)
                        }
                    }.tint(theme.rawRed).radarCard()

                    HStack(spacing: 10) {
                        Button {
                            selectedCat = "全部"; importantOnly = false
                        } label: {
                            Text("重置条件").font(.system(size: 14, weight: .bold)).foregroundStyle(theme.inkSecondary)
                                .frame(maxWidth: .infinity).padding(.vertical, 12)
                                .background(RoundedRectangle(cornerRadius: 12).fill(theme.cardSecondary))
                        }
                        Button { dismiss() } label: {
                            Text("查看 \(matchCount) 条快讯").font(.system(size: 14, weight: .bold)).foregroundStyle(theme.onAccent)
                                .frame(maxWidth: .infinity).padding(.vertical, 12)
                                .background(RoundedRectangle(cornerRadius: 12).fill(theme.accent))
                        }
                    }
                }.padding(16)
            }
            .background(AmbientCanvasBackground())
            .navigationTitle("快讯高级筛选")
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}
