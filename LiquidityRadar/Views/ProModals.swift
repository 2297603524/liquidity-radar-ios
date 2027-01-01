import SwiftUI
import UIKit

// MARK: - 1.5 自选观察快捷管理器

struct WatchlistManagerSheet: View {
    @EnvironmentObject private var store: MarketStore
    @Environment(\.radarTheme) private var theme
    @Environment(\.dismiss) private var dismiss

    @State private var query: String = ""

    private var filtered: [AssetDestination] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return MarketStore.catalog }
        return MarketStore.catalog.filter {
            PinyinHelper.matches(query: q, name: $0.title, code: $0.id, extra: $0.subtitle)
        }
    }

    var body: some View {
        NavigationStack {
            List {
                Section("点击星标添加或移出自选（已选 \(store.universalWatchlist.count) 项）") {
                    if filtered.isEmpty {
                        RadarEmptyStateView(
                            icon: "magnifyingglass",
                            title: "未找到「\(query)」",
                            message: "没有匹配的跨资产或宏观指标，点击下方恢复查看全部目录。",
                            primaryTitle: "清空搜索"
                        ) { query = "" }
                    } else {
                        ForEach(filtered) { asset in
                            let starred = store.isWatched(asset.id)
                            Button {
                                RadarHaptics.light()
                                store.toggleWatchlist(asset.id)
                            } label: {
                                HStack(spacing: 12) {
                                    Image(systemName: starred ? "star.fill" : "star")
                                        .font(.system(size: 16, weight: .semibold))
                                        .foregroundStyle(starred ? theme.accent : theme.inkMuted)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(asset.title).font(.system(size: 14.5, weight: .bold)).foregroundStyle(theme.ink)
                                        Text(asset.subtitle).font(.system(size: 11.5)).foregroundStyle(theme.inkMuted).lineLimit(1)
                                    }
                                    Spacer()
                                    let s = store.series(for: asset.id)
                                    Text(Fmt.num(s.last?.value, digits: asset.digits) + asset.unit)
                                        .font(.system(size: 12.5, weight: .semibold, design: .monospaced))
                                        .foregroundStyle(theme.inkSecondary)
                                }
                            }
                        }
                    }
                }
                .listRowBackground(theme.glassListRow)
            }
            .scrollContentBackground(.hidden)
            .scrollDismissesKeyboard(.interactively)
            .background(AmbientCanvasBackground())
            .navigationTitle("管理自选观察")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "筛选宏观与宽基（支持拼音首字母）")
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("恢复推荐") { store.restoreDefaultWatchlist() }
                        .font(.system(size: 13.5, weight: .medium))
                }
                ToolbarItem(placement: .navigationBarTrailing) { Button("完成") { dismiss() }.fontWeight(.bold) }
            }
        }
    }
}


// MARK: - 3. 彭博跨资产叠加对比实验室

struct CompareLabSheet: View {
    @EnvironmentObject private var store: MarketStore
    @Environment(\.radarTheme) private var theme
    @Environment(\.dismiss) private var dismiss

    @State private var lhsId: String
    @State private var rhsId: String
    @State private var range: TimeRange = .y3

    init(initialLhs: String = "gold", initialRhs: String = "realYield") {
        _lhsId = State(initialValue: initialLhs)
        _rhsId = State(initialValue: initialRhs)
    }

    private let presets: [(title: String, a: String, b: String)] = [
        ("黄金 vs 实际利率", "gold", "realYield"),
        ("沪深300 vs 股债ERP", "hs300", "hs300Erp"),
        ("黄金 vs 美元净流动", "gold", "netLiq"),
        ("白银 vs 黄金", "silver", "gold"),
        ("铜 vs 黄金", "copper", "gold"),
        ("BTC vs 纳指100", "btc", "nasdaq"),
        ("沪深300 vs 两融", "hs300", "margin"),
        ("原油 vs 美元DXY", "oil", "dxy")
    ]

    private var lhsAsset: AssetDestination { store.asset(for: lhsId) ?? MarketStore.catalog[0] }
    private var rhsAsset: AssetDestination { store.asset(for: rhsId) ?? MarketStore.catalog[15] }

    var body: some View {
        NavigationStack {
            ScrollView(.vertical, showsIndicators: true) {
                VStack(alignment: .leading, spacing: 14) {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(presets, id: \.title) { p in
                                let active = (lhsId == p.a && rhsId == p.b)
                                Button {
                                    RadarHaptics.selection()
                                    lhsId = p.a; rhsId = p.b
                                } label: {
                                    Text(p.title).font(.system(size: 12, weight: .semibold))
                                        .foregroundStyle(active ? theme.onAccent : theme.inkSecondary)
                                        .padding(.horizontal, 12).padding(.vertical, 7)
                                        .background(Capsule().fill(active ? theme.accent : theme.cardSecondary))
                                }
                            }
                        }
                    }

                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("主标的 A").font(.system(size: 11, weight: .semibold)).foregroundStyle(theme.accent)
                            Picker("标的A", selection: $lhsId) {
                                ForEach(MarketStore.catalog) { item in Text(item.title).tag(item.id) }
                            }.pickerStyle(.menu).frame(maxWidth: .infinity, alignment: .leading)
                        }.padding(10).liquidGlassInset(cornerRadius: 12)

                        VStack(alignment: .leading, spacing: 4) {
                            Text("叠加标的 B").font(.system(size: 11, weight: .semibold)).foregroundStyle(theme.blue)
                            Picker("标的B", selection: $rhsId) {
                                ForEach(MarketStore.catalog) { item in Text(item.title).tag(item.id) }
                            }.pickerStyle(.menu).frame(maxWidth: .infinity, alignment: .leading)
                        }.padding(10).liquidGlassInset(cornerRadius: 12)
                    }

                    ComparisonOverlayChart(
                        lhsTitle: lhsAsset.title, lhsPoints: store.series(for: lhsId), lhsColor: theme.accent,
                        rhsTitle: rhsAsset.title, rhsPoints: store.series(for: rhsId), rhsColor: theme.blue,
                        range: $range, height: 255
                    )
                    .id([lhsId, rhsId])
                    .radarCard()
                }
                .padding(16)
            }
            .background(AmbientCanvasBackground())
            .navigationTitle("彭博跨资产叠加对比")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .navigationBarTrailing) { Button("完成") { dismiss() }.fontWeight(.semibold) } }
        }
    }
}

// MARK: - 4. 今日机构宏观晨报

struct DailyBriefSheet: View {
    @EnvironmentObject private var store: MarketStore
    @Environment(\.radarTheme) private var theme
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Group {
                if let brief = store.buildDailyBrief() {
                    ScrollView(.vertical, showsIndicators: true) {
                        VStack(alignment: .leading, spacing: 14) {
                            VStack(alignment: .leading, spacing: 8) {
                                HStack {
                                    Text("APEX INSTITUTIONAL BRIEF").font(.system(size: 10.5, weight: .bold, design: .monospaced)).foregroundStyle(theme.accent)
                                    Spacer()
                                    Text(brief.generatedDate).font(.system(size: 11, design: .monospaced)).foregroundStyle(theme.inkMuted)
                                }
                                Text(brief.regimeTag).font(.system(size: 13, weight: .bold)).foregroundStyle(theme.accent)
                                    .padding(.horizontal, 10).padding(.vertical, 4).background(Capsule().fill(theme.accent.opacity(0.15)))
                                Text(brief.headline).font(.system(size: 18.5, weight: .bold)).foregroundStyle(theme.ink)
                            }.radarCard(highlight: true)

                            VStack(alignment: .leading, spacing: 12) {
                                ForEach(Array(brief.bullets.enumerated()), id: \.offset) { idx, line in
                                    HStack(alignment: .top, spacing: 10) {
                                        Text("0\(idx + 1)").font(.system(size: 11.5, weight: .bold, design: .monospaced)).foregroundStyle(theme.accent).padding(.top, 2)
                                        Text(line).font(.system(size: 13.5)).lineSpacing(4).foregroundStyle(theme.inkSecondary)
                                    }
                                    if idx < brief.bullets.count - 1 { Divider().overlay(theme.hairline) }
                                }
                            }.radarCard()

                            ShareLink(item: brief.shareText) {
                                HStack {
                                    Image(systemName: "square.and.arrow.up")
                                    Text("分享今日机构晨报").font(.system(size: 14.5, weight: .bold))
                                }
                                .foregroundStyle(theme.onAccent)
                                .frame(maxWidth: .infinity).padding(.vertical, 13)
                                .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(theme.accent))
                            }
                        }.padding(16)
                    }
                    .background(AmbientCanvasBackground())
                    .toolbar {
                        ToolbarItem(placement: .navigationBarLeading) { ShareLink(item: brief.shareText) { Image(systemName: "square.and.arrow.up") } }
                        ToolbarItem(placement: .navigationBarTrailing) { Button("完成") { dismiss() }.fontWeight(.semibold) }
                    }
                } else { ProgressView() }
            }
            .navigationTitle("今日机构晨报")
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}

