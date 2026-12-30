import SwiftUI
import UIKit

// MARK: - L2 全屏 Push：金十数据风格 7×24 高信噪比财经电报（去噪过滤 + 重要红字开关 + 经济数据今值/预期/前值 + 关联资产 K 线直达）

struct NewsWireView: View {
    @EnvironmentObject private var store: MarketStore
    @EnvironmentObject private var newsStore: MarketNewsStore
    @EnvironmentObject private var router: AppRouter
    @Environment(\.radarTheme) private var theme

    var initialCat: String = "全部"

    @State private var selectedCat: String = "全部"
    @State private var importantOnly: Bool = false
    @State private var query: String = ""
    @State private var didInit: Bool = false

    private let categories = ["全部", "宏观央行", "大宗外汇", "A股港股", "美股全球", "异动政策"]

    private var filtered: [NewsWireItem] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return newsStore.newsItems.filter { it in
            (selectedCat == "全部" || it.category == selectedCat) &&
            (!importantOnly || it.important) &&
            (q.isEmpty || it.title.lowercased().contains(q) || it.body.lowercased().contains(q))
        }
    }

    var body: some View {
        ScrollView(.vertical, showsIndicators: true) {
            VStack(alignment: .leading, spacing: 12) {
                // 顶部搜索 + 金十「只看重要(红字)」快捷切换
                HStack(spacing: 8) {
                    HStack(spacing: 7) {
                        Image(systemName: "magnifyingglass").font(.system(size: 13)).foregroundStyle(theme.inkMuted)
                        TextField("搜美联储、降息、黄金、汇金、非农…", text: $query)
                            .font(.system(size: 13)).foregroundStyle(theme.ink).autocorrectionDisabled()
                        if !query.isEmpty {
                            Button { query = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(theme.inkMuted) }
                        }
                    }
                    .padding(.horizontal, 11).padding(.vertical, 9)
                    .liquidGlassInset(cornerRadius: 12)

                    Button {
                        RadarHaptics.selection()
                        importantOnly.toggle()
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: importantOnly ? "star.fill" : "star")
                                .font(.system(size: 11.5, weight: .bold))
                            Text("重要")
                                .font(.system(size: 12, weight: .bold))
                        }
                        .foregroundStyle(importantOnly ? .white : theme.rawRed)
                        .padding(.horizontal, 11).padding(.vertical, 9)
                        .background(Capsule().fill(importantOnly ? theme.rawRed : theme.rawRed.opacity(0.13)))
                    }
                    .buttonStyle(.plain)
                }

                // 快捷分类胶囊
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 7) {
                        ForEach(categories, id: \.self) { cat in
                            let active = selectedCat == cat
                            Button {
                                RadarHaptics.selection()
                                selectedCat = cat
                            } label: {
                                Text(cat).font(.system(size: 12, weight: .bold))
                                    .foregroundStyle(active ? theme.onAccent : theme.inkSecondary)
                                    .padding(.horizontal, 12).padding(.vertical, 6.5)
                                    .background(Capsule().fill(active ? theme.accent : theme.cardSecondary))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                HStack {
                    FreshnessPill(text: "金十/见闻高信噪比流 · 共 \(filtered.count) 条", isLive: !newsStore.newsItems.isEmpty)
                    Spacer()
                    Button {
                        RadarHaptics.light()
                        Task { await store.refreshNewsWire(force: true) }
                    } label: {
                        Label(newsStore.isLoadingNews ? "同步中…" : "刷新电报", systemImage: "arrow.clockwise")
                            .font(.system(size: 11.5, weight: .bold)).foregroundStyle(theme.accent)
                    }.disabled(newsStore.isLoadingNews)
                }

                if let err = newsStore.newsError, newsStore.newsItems.isEmpty {
                    RadarErrorBanner(title: "7×24 财经电报通道暂时波动", message: err) {
                        Task { await store.refreshNewsWire(force: true) }
                    }
                }

                if newsStore.isLoadingNews && newsStore.newsItems.isEmpty {
                    RadarLoadingSkeletonView(rows: 6, message: "正在直连金十数据 / 华尔街见闻 7×24 电报…")
                } else if filtered.isEmpty {
                    RadarEmptyStateView(
                        icon: "newspaper",
                        title: newsStore.newsItems.isEmpty ? "暂无快讯数据" : "没有匹配的电报",
                        message: "已自动过滤广告、互动易与杂讯；可关闭「只看重要」或重置分类查看全部高价值电报。",
                        primaryTitle: "查看全部电报",
                        primaryAction: {
                            selectedCat = "全部"; importantOnly = false; query = ""
                            if newsStore.newsItems.isEmpty {
                                Task { await store.refreshNewsWire(force: true) }
                            }
                        }
                    )
                } else {
                    // 金十风格时间轴电报流
                    LazyVStack(spacing: 10) {
                        ForEach(filtered) { item in
                            Button {
                                router.presentSheet(.newsDetail(item))
                            } label: {
                                jin10TimelineCard(item)
                            }
                            .buttonStyle(ScalePressStyle())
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
        .navigationTitle("7×24 金十风格电报")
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
    }

    private func jin10TimelineCard(_ item: NewsWireItem) -> some View {
        let isImp = item.important
        let timeShort = String(item.time.suffix(8))
        return HStack(alignment: .top, spacing: 10) {
            // 左侧金十风格竖向时间轴圆点与导轨
            VStack(spacing: 4) {
                Circle()
                    .fill(isImp ? theme.rawRed : theme.accent.opacity(0.8))
                    .frame(width: isImp ? 9 : 7, height: isImp ? 9 : 7)
                    .padding(.top, 5)
                Rectangle()
                    .fill(theme.hairline)
                    .frame(width: 1.2)
                    .frame(maxHeight: .infinity)
            }
            .frame(width: 12)

            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Text(timeShort)
                        .font(.system(size: 11.5, weight: .heavy, design: .monospaced))
                        .foregroundStyle(isImp ? theme.rawRed : theme.accent)
                    if isImp {
                        Text("重要")
                            .font(.system(size: 9.5, weight: .heavy))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 5.5).padding(.vertical, 1.5)
                            .background(Capsule().fill(theme.rawRed))
                    }
                    Text(item.category)
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(theme.inkSecondary)
                        .padding(.horizontal, 6.5).padding(.vertical, 1.5)
                        .background(Capsule().fill(theme.cardSecondary))
                    if let src = item.source, !src.isEmpty {
                        Text(src)
                            .font(.system(size: 9.5, weight: .medium))
                            .foregroundStyle(theme.inkMuted)
                    }
                    Spacer()
                    if !item.linkedAsset.isEmpty, let dest = store.asset(for: item.linkedAsset) {
                        Text("→ \(dest.title)")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(theme.blue)
                            .lineLimit(1)
                    }
                }

                Text(item.title)
                    .font(.system(size: 14.5, weight: isImp ? .heavy : .bold))
                    .foregroundStyle(isImp ? theme.rawRed : theme.ink)
                    .multilineTextAlignment(.leading)

                if let metric = item.dataMetricTag, !metric.isEmpty {
                    Text(metric)
                        .font(.system(size: 11.5, weight: .bold, design: .monospaced))
                        .foregroundStyle(theme.accent)
                        .padding(.horizontal, 9).padding(.vertical, 5)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .liquidGlassInset(cornerRadius: 8)
                } else if item.body != item.title {
                    Text(item.body)
                        .font(.system(size: 12.5))
                        .lineSpacing(3.2)
                        .foregroundStyle(theme.inkSecondary)
                        .multilineTextAlignment(.leading)
                        .lineLimit(3)
                }
            }
        }
        .radarCard(padding: 13, highlight: isImp)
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
                VStack(alignment: .leading, spacing: 14) {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 8) {
                            Text(item.category).font(.system(size: 11.5, weight: .bold)).foregroundStyle(theme.accent)
                                .padding(.horizontal, 8).padding(.vertical, 3).background(Capsule().fill(theme.accent.opacity(0.16)))
                            if item.important {
                                Text("重磅催化").font(.system(size: 11, weight: .bold)).foregroundStyle(.white)
                                    .padding(.horizontal, 8).padding(.vertical, 3).background(Capsule().fill(theme.rawRed))
                            }
                            if let src = item.source, !src.isEmpty {
                                Text(src).font(.system(size: 11)).foregroundStyle(theme.inkMuted)
                            }
                            Spacer()
                            Text(item.time).font(.system(size: 11, design: .monospaced)).foregroundStyle(theme.inkMuted)
                        }
                        Text(item.title)
                            .font(.system(size: 18, weight: .bold))
                            .foregroundStyle(item.important ? theme.rawRed : theme.ink)
                        if let metric = item.dataMetricTag, !metric.isEmpty {
                            Text(metric)
                                .font(.system(size: 12.5, weight: .bold, design: .monospaced))
                                .foregroundStyle(theme.accent)
                                .padding(10)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .liquidGlassInset(cornerRadius: 10)
                        }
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
                                    Text("现值 \(Fmt.num(s.last?.value, digits: dest.digits))\(dest.unit) · 点击进入上市以来全历史 K 线")
                                        .font(.system(size: 11.5, design: .monospaced)).foregroundStyle(theme.inkMuted)
                                }
                                Spacer()
                                Image(systemName: "chevron.right").font(.system(size: 11)).foregroundStyle(theme.inkMuted)
                            }.radarCard(padding: 13)
                        }.buttonStyle(ScalePressStyle())
                    }

                    ShareLink(item: "【观潮 7×24 电报】\(item.time)\n\(item.title)\n\(item.body)") {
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
