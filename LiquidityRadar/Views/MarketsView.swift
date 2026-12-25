import SwiftUI

struct MarketsView: View {
    @EnvironmentObject private var store: MarketStore
    @Environment(\.radarTheme) private var theme
    @Binding var themeRaw: String
    @Binding var showHealthSheet: Bool

    var body: some View {
        NavigationStack {
            Group {
                if let d = store.data {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 16) {
                            // 央行黄金储备高亮横幅
                            goldReserveBanner(d.goldReserve)

                            // 分组 1：贵金属与工业金属
                            watchlistGroup(
                                title: "贵金属与大宗商品",
                                items: [
                                    makeItem(
                                        id: "gold", title: "COMEX 黄金", subtitle: "国际金价主力 (美元/盎司)",
                                        unit: "$", digits: 1, colorKey: "gold", series: d.goldPrice.series,
                                        summary: "黄金兼具避险与抗通胀属性，在全球央行购金潮与美债财政赤字扩张背景下，成为核心压舱石。"
                                    ),
                                    makeItem(
                                        id: "copper", title: "COMEX 铜价", subtitle: "铜博士 · 工业周期 (美元/吨)",
                                        unit: "$/t", digits: 0, colorKey: "orange", series: d.copperPrice.series,
                                        summary: "铜价对全球制造业补库、电网投资与 AI 算力资本开支极其敏感。"
                                    ),
                                    makeItem(
                                        id: "copperLme", title: "LME 铜库存", subtitle: "伦敦金属交易所显性库存 (吨)",
                                        unit: "吨", digits: 0, colorKey: "blue", series: d.copperLme.series,
                                        summary: "海外显性库存持续去化往往意味着供需格局紧张，容易诱发逼仓行情。"
                                    ),
                                    makeItem(
                                        id: "copperShfe", title: "上期所铜库存", subtitle: "SHFE 国内显性铜库存 (吨)",
                                        unit: "吨", digits: 0, colorKey: "teal", series: d.copperShfe.series,
                                        summary: "国内季节性累库与旺季去库速度，直接折射制造业与地产竣工需求。"
                                    )
                                ]
                            )

                            // 分组 2：海外权益与风险情绪
                            watchlistGroup(
                                title: "美股与风险温度计",
                                items: [
                                    makeItem(
                                        id: "nasdaq", title: "纳斯达克 100", subtitle: "全球科技成长资产总龙头",
                                        unit: "", digits: 1, colorKey: "blue", series: d.nasdaq.series,
                                        summary: "高度锚定 AI 资本周期与美元长端利率，是全球成长股估值的锚。"
                                    ),
                                    makeItem(
                                        id: "vix", title: "VIX 恐慌指数", subtitle: "CBOE 标普 500 波动率",
                                        unit: "", digits: 2, colorKey: "purple", series: d.vix.series,
                                        summary: "VIX 飙升至 30 以上往往是情绪极度悲观的逆向买点，低于 14 则需防范低波后的均值回归。",
                                        refLine: 20.0, refLabel: "警戒线 20"
                                    )
                                ]
                            )

                            // 分组 3：加密与 A 股核心
                            watchlistGroup(
                                title: "加密与 A 股核心",
                                items: [
                                    makeItem(
                                        id: "btc", title: "比特币 BTC", subtitle: "7×24 全球美元流动性晴雨表",
                                        unit: "$", digits: 0, colorKey: "teal", series: d.btc.series,
                                        summary: "高弹性全球流动性资产，对美联储资产负债表与 ETF 资金流变化反应最为迅捷。"
                                    ),
                                    makeItem(
                                        id: "hs300", title: "沪深 300 指数", subtitle: "A 股核心大盘蓝筹基准",
                                        unit: "", digits: 1, colorKey: "upRed", series: d.hs300.series,
                                        summary: "代表中国最具竞争力的 300 家头部上市公司，与国内信用周期和公募/外资流向紧密挂钩。"
                                    )
                                ]
                            )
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
                    RadarToolbarControls(themeRaw: $themeRaw, showHealthSheet: $showHealthSheet)
                }
            }
        }
    }

    private struct WatchItem: Identifiable {
        let dest: AssetDestination
        let series: [TimePoint]
        var id: String { dest.id }
    }

    private func makeItem(
        id: String,
        title: String,
        subtitle: String,
        unit: String,
        digits: Int,
        colorKey: String,
        series: [TimePoint],
        summary: String,
        refLine: Double? = nil,
        refLabel: String? = nil
    ) -> WatchItem {
        WatchItem(
            dest: AssetDestination(
                id: id, title: title, subtitle: subtitle, unit: unit,
                digits: digits, accentHex: colorKey, summary: summary,
                refLine: refLine, refLabel: refLabel
            ),
            series: series
        )
    }

    @ViewBuilder
    private func goldReserveBanner(_ gr: GoldReservePack) -> some View {
        let diff = gr.ounces - gr.ouncesPrev
        NavigationLink {
            AssetDetailView(
                dest: AssetDestination(
                    id: "goldReserve",
                    title: "央行黄金储备",
                    subtitle: "中国央行黄金储备市值 (亿美元)",
                    unit: "亿美元",
                    digits: 1,
                    accentHex: "gold",
                    summary: "中国央行已连续 \(gr.streak) 个月增持黄金储备，最新持仓达 \(Fmt.num(gr.ounces, digits: 0)) 万盎司（环比 \(Fmt.signed(diff, digits: 0)) 万盎司），构成长期战略底仓支撑。",
                    refLine: nil,
                    refLabel: nil
                ),
                defaultRange: .y5
            )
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
                            .foregroundStyle(theme.upRed)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(theme.upRed.opacity(0.14)))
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

    @ViewBuilder
    private func watchlistGroup(title: String, items: [WatchItem]) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            SectionHeaderRow(title: title, trailing: "点击进入交互图")

            VStack(spacing: 0) {
                ForEach(Array(items.enumerated()), id: \.element.id) { idx, item in
                    let pct = item.series.dayPct
                    let dir = (pct ?? 0) > 0 ? 1 : ((pct ?? 0) < 0 ? -1 : 0)
                    let lineCol = theme.semanticColor(item.dest.accentHex)

                    NavigationLink {
                        AssetDetailView(dest: item.dest)
                    } label: {
                        HStack(spacing: 10) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(item.dest.title)
                                    .font(.system(size: 15, weight: .bold))
                                    .foregroundStyle(theme.ink)
                                Text(item.series.last?.dateStr ?? "—")
                                    .font(.system(size: 11, design: .monospaced))
                                    .foregroundStyle(theme.inkMuted)
                            }
                            .frame(minWidth: 94, alignment: .leading)

                            Spacer(minLength: 4)

                            SparklineChart(points: item.series, color: lineCol)
                                .frame(width: 68, height: 30)

                            VStack(alignment: .trailing, spacing: 4) {
                                Text(Fmt.num(item.series.last?.value, digits: item.dest.digits) + (item.dest.unit.isEmpty ? "" : " \(item.dest.unit)"))
                                    .font(.system(size: 14, weight: .bold, design: .monospaced))
                                    .monospacedDigit()
                                    .foregroundStyle(theme.ink)
                                    .lineLimit(1)
                                DeltaPill(
                                    text: pct.map { Fmt.signed($0, digits: 2, suffix: "%") } ?? "—",
                                    direction: dir
                                )
                            }
                            .frame(minWidth: 92, alignment: .trailing)
                        }
                        .padding(.vertical, 12)
                        .padding(.horizontal, 14)
                    }
                    .buttonStyle(.plain)

                    if idx < items.count - 1 {
                        Divider().overlay(theme.hairline).padding(.leading, 14)
                    }
                }
            }
            .radarCard(padding: 4)
        }
    }
}
