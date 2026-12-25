import SwiftUI
import UIKit

struct MarketsView: View {
    @EnvironmentObject private var store: MarketStore
    @Environment(\.radarTheme) private var theme
    @Binding var activeSheet: ActiveProSheet?

    var body: some View {
        NavigationStack {
            Group {
                if let d = store.data {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 16) {
                            // 1. 富途/Apple Stocks 风格：我的自选置顶观察表
                            myWatchlistSection

                            // 2. 彭博跨资产叠加对比实验室入口卡
                            compareLabBanner

                            // 3. 央行黄金储备连增横幅
                            goldReserveBanner(d.goldReserve)

                            // 4. 分组行情观察列表
                            watchlistGroup(title: "贵金属与大宗商品", ids: ["gold", "copper", "copperLme", "copperShfe"])
                            watchlistGroup(title: "美股与风险温度计", ids: ["nasdaq", "vix"])
                            watchlistGroup(title: "加密与 A 股核心", ids: ["btc", "hs300"])
                        }
                        .padding(.horizontal, 16)
                        .padding(.top, 8)
                        .padding(.bottom, 24)
                    }
                    .refreshable {
                        await store.refreshAll()
                    }
                } else {
                    ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .background(theme.bg.ignoresSafeArea())
            .navigationTitle("行情观察")
            .navigationBarTitleDisplayMode(.large)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    RadarToolbarControls(activeSheet: $activeSheet)
                }
            }
        }
    }

    @ViewBuilder
    private var myWatchlistSection: some View {
        let watched = store.watchlistIds.compactMap { store.asset(for: $0) }
        if !watched.isEmpty {
            VStack(alignment: .leading, spacing: 9) {
                SectionHeaderRow(title: "★ 我的自选观察", trailing: "进入详情可取消星标")

                VStack(spacing: 0) {
                    ForEach(Array(watched.enumerated()), id: \.element.id) { idx, asset in
                        watchlistRow(asset: asset, showStar: true)
                        if idx < watched.count - 1 {
                            Divider().overlay(theme.hairline).padding(.leading, 14)
                        }
                    }
                }
                .radarCard(padding: 4)
            }
        }
    }

    private var compareLabBanner: some View {
        Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            activeSheet = .compare
        } label: {
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(theme.blue.opacity(0.16))
                        .frame(width: 44, height: 44)
                    Image(systemName: "arrow.left.arrow.right")
                        .font(.system(size: 18, weight: .bold))
                        .foregroundStyle(theme.blue)
                }
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text("跨资产叠加对比实验室")
                            .font(.system(size: 14.5, weight: .bold))
                            .foregroundStyle(theme.ink)
                        Text("彭博同款")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(theme.blue)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(theme.blue.opacity(0.14)))
                    }
                    Text("任意双标的 Base-100 归一化同图对比 + 实时皮尔逊相关系数 r")
                        .font(.system(size: 11.5))
                        .foregroundStyle(theme.inkMuted)
                        .lineLimit(1)
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(theme.inkMuted)
            }
            .radarCard(padding: 13)
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private func goldReserveBanner(_ gr: GoldReservePack) -> some View {
        let diff = gr.ounces - gr.ouncesPrev
        if let grAsset = store.asset(for: "goldReserve") {
            NavigationLink {
                AssetDetailView(dest: grAsset, defaultRange: .y5)
            } label: {
                HStack(spacing: 12) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(theme.accent.opacity(0.16))
                            .frame(width: 44, height: 44)
                        Image(systemName: "building.columns.fill")
                            .font(.system(size: 19))
                            .foregroundStyle(theme.accent)
                    }
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            Text("中国央行黄金储备")
                                .font(.system(size: 14.5, weight: .bold))
                                .foregroundStyle(theme.ink)
                            Text("连增 \(gr.streak) 月")
                                .font(.system(size: 10.5, weight: .bold))
                                .foregroundStyle(theme.rawRed)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Capsule().fill(theme.rawRed.opacity(0.14)))
                        }
                        Text("\(Fmt.num(gr.ounces, digits: 0)) 万盎司 · 环比 \(Fmt.signed(diff, digits: 0)) 万盎司 (\(gr.updated))")
                            .font(.system(size: 12, design: .monospaced))
                            .foregroundStyle(theme.inkMuted)
                    }
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(theme.inkMuted)
                }
                .radarCard(padding: 13)
            }
            .buttonStyle(.plain)
        }
    }

    @ViewBuilder
    private func watchlistGroup(title: String, ids: [String]) -> some View {
        let items = ids.compactMap { store.asset(for: $0) }
        VStack(alignment: .leading, spacing: 9) {
            SectionHeaderRow(title: title, trailing: "点击进入专业看盘")

            VStack(spacing: 0) {
                ForEach(Array(items.enumerated()), id: \.element.id) { idx, asset in
                    watchlistRow(asset: asset, showStar: store.isWatched(asset.id))
                    if idx < items.count - 1 {
                        Divider().overlay(theme.hairline).padding(.leading, 14)
                    }
                }
            }
            .radarCard(padding: 4)
        }
    }

    private func watchlistRow(asset: AssetDestination, showStar: Bool) -> some View {
        let series = store.series(for: asset.id)
        let pct = series.dayPct
        let dir = (pct ?? 0) > 0 ? 1 : ((pct ?? 0) < 0 ? -1 : 0)
        let lineCol = theme.semanticColor(asset.accentHex)

        return NavigationLink {
            AssetDetailView(dest: asset)
        } label: {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 4) {
                        Text(asset.title)
                            .font(.system(size: 15, weight: .bold))
                            .foregroundStyle(theme.ink)
                            .lineLimit(1)
                        if showStar {
                            Image(systemName: "star.fill")
                                .font(.system(size: 9.5))
                                .foregroundStyle(theme.accent)
                        }
                    }
                    Text(series.last?.dateStr ?? "—")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(theme.inkMuted)
                }
                .frame(minWidth: 100, alignment: .leading)

                Spacer(minLength: 4)

                SparklineChart(points: series, color: lineCol)
                    .frame(width: 64, height: 30)

                VStack(alignment: .trailing, spacing: 4) {
                    Text(Fmt.num(series.last?.value, digits: asset.digits) + (asset.unit.isEmpty ? "" : " \(asset.unit)"))
                        .font(.system(size: 13.5, weight: .bold, design: .monospaced))
                        .monospacedDigit()
                        .foregroundStyle(theme.ink)
                        .lineLimit(1)
                    DeltaPill(
                        text: asset.unit == "%"
                            ? Fmt.signed(series.dayDelta, digits: 2)
                            : (pct.map { Fmt.signed($0, digits: 2, suffix: "%") } ?? "—"),
                        direction: dir
                    )
                }
                .frame(minWidth: 88, alignment: .trailing)
            }
            .padding(.vertical, 12)
            .padding(.horizontal, 14)
        }
        .buttonStyle(.plain)
    }
}
