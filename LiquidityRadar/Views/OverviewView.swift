import SwiftUI
import UIKit

struct OverviewView: View {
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
                            regimeHeroCard(d)
                            bentoSignalsSection(d)
                            globalMarketsCard(d)
                            undervaluedSpotlightCard(d)
                        }
                        .padding(.horizontal, 16)
                        .padding(.top, 8)
                        .padding(.bottom, 24)
                    }
                    .refreshable {
                        let gen = UIImpactFeedbackGenerator(style: .light)
                        gen.impactOccurred()
                        await store.refreshAll()
                    }
                } else {
                    ProgressView("正在加载金融基线…")
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .background(theme.bg.ignoresSafeArea())
            .navigationTitle("流动性雷达")
            .navigationBarTitleDisplayMode(.large)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    RadarToolbarControls(themeRaw: $themeRaw, showHealthSheet: $showHealthSheet)
                }
            }
        }
    }

    // MARK: - 1. 宏观体制 Hero 卡片 + GLI/CLI 仪表盘

    private func regimeInfo(_ d: BaselinePayload) -> (badge: String, headline: String, note: String, color: Color) {
        let gli = d.gli.last?.value ?? 50
        let cli = d.cli.last?.value ?? 50
        let tips = d.realYield.series.last?.value ?? 2.0
        let vix = d.vix.series.last?.value ?? 18.0

        if gli < 35 && cli >= 50 {
            return (
                "外紧内稳 · 结构分化",
                "美元资金偏紧，国内杠杆与流动性具韧性",
                "美国 10Y 实际利率维持 \(Fmt.num(tips, digits: 2))% 高位压制全球估值，但国内 CLI 位于 \(Fmt.num(cli, digits: 1))，VIX \(Fmt.num(vix, digits: 1)) 情绪平稳，资金偏向低估红利与黄金避险。",
                theme.accent
            )
        } else if gli >= 55 && cli >= 55 {
            return (
                "全球共振宽松",
                "海内外流动性双扩张，风险资产顺风",
                "GLI \(Fmt.num(gli, digits: 1)) 与 CLI \(Fmt.num(cli, digits: 1)) 同步走强，风险偏好提升，成长与顺周期弹性占优。",
                theme.upRed
            )
        } else if vix >= 25 || (gli < 35 && cli < 40) {
            return (
                "避险防御区间",
                "波动率抬升叠加流动性偏紧，严控回撤",
                "VIX 报 \(Fmt.num(vix, digits: 1))，全球资金成本高企，建议重点配置黄金、现金及高股息低波方向。",
                theme.downGreen
            )
        } else {
            return (
                "震荡均衡期",
                "多空信号交织，聚焦估值性价比与结构轮动",
                "当前 GLI \(Fmt.num(gli, digits: 1))、CLI \(Fmt.num(cli, digits: 1))、10Y 实际利率 \(Fmt.num(tips, digits: 2))%，宜以低估值分位作为核心锚点。",
                theme.blue
            )
        }
    }

    @ViewBuilder
    private func regimeHeroCard(_ d: BaselinePayload) -> some View {
        let info = regimeInfo(d)
        let gliVal = d.gli.last?.value ?? 50
        let cliVal = d.cli.last?.value ?? 50

        VStack(alignment: .leading, spacing: 14) {
            HStack {
                HStack(spacing: 6) {
                    Circle().fill(info.color).frame(width: 8, height: 8)
                    Text(info.badge)
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(info.color)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(Capsule().fill(info.color.opacity(0.14)))

                Spacer()

                Text(store.lastSyncText)
                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                    .foregroundStyle(theme.inkMuted)
            }

            VStack(alignment: .leading, spacing: 5) {
                Text(info.headline)
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(theme.ink)
                Text(info.note)
                    .font(.system(size: 13))
                    .lineSpacing(3.5)
                    .foregroundStyle(theme.inkSecondary)
            }

            HStack(spacing: 10) {
                NavigationLink {
                    AssetDetailView(
                        dest: AssetDestination(
                            id: "gli",
                            title: "GLI 全球流动性",
                            subtitle: "美元实际利率 · 风险偏好 · 全球广义水龙头",
                            unit: "分",
                            digits: 1,
                            accentHex: "blue",
                            summary: "GLI 综合反映全球美元资金松紧程度（0-100 刻度）。低于 35 代表海外融资成本偏高，高于 60 代表全球风险资产迎来顺风期。",
                            refLine: 50,
                            refLabel: "中性线 50"
                        ),
                        defaultRange: .all
                    )
                } label: {
                    LiquidityGaugeBar(
                        title: "GLI 全球流动性",
                        value: gliVal,
                        tag: gliVal >= 60 ? "宽松" : (gliVal <= 35 ? "偏紧" : "中性")
                    )
                }
                .buttonStyle(.plain)

                NavigationLink {
                    AssetDetailView(
                        dest: AssetDestination(
                            id: "cli",
                            title: "CLI 中国流动性",
                            subtitle: "A股两融 · 货币增速 · 债券利率综合刻度",
                            unit: "分",
                            digits: 1,
                            accentHex: "accent",
                            summary: "CLI 衡量国内金融市场资金充裕度与杠杆活跃度。高于 55 表示市场内生资金环境稳健偏暖。",
                            refLine: 50,
                            refLabel: "中性线 50"
                        ),
                        defaultRange: .all
                    )
                } label: {
                    LiquidityGaugeBar(
                        title: "CLI 中国流动性",
                        value: cliVal,
                        tag: cliVal >= 60 ? "充裕" : (cliVal <= 35 ? "偏紧" : "稳健")
                    )
                }
                .buttonStyle(.plain)
            }
        }
        .radarCard()
    }

    // MARK: - 2. 六大核心信号 Bento 网格

    @ViewBuilder
    private func bentoSignalsSection(_ d: BaselinePayload) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeaderRow(title: "核心资金信号", trailing: "点击查看历史曲线")

            let cols = [GridItem(.flexible(), spacing: 11), GridItem(.flexible(), spacing: 11)]
            LazyVGrid(columns: cols, spacing: 11) {
                bentoTile(
                    dest: AssetDestination(
                        id: "margin", title: "A 股两融余额", subtitle: "沪深北交易所融资余额 (亿元)",
                        unit: "亿", digits: 0, accentHex: "upRed",
                        summary: "两融余额是 A 股最敏锐的杠杆风向标。余额温和抬升配合正净买入，代表高风险偏好资金正在入场。",
                        refLine: nil, refLabel: nil
                    ),
                    series: d.margin.financing,
                    valueStr: Fmt.num(d.margin.financing.last?.value, digits: 0),
                    unit: "亿",
                    deltaText: d.margin.net.last.map { "净买 \(Fmt.signed($0.value, digits: 1))亿" } ?? "—",
                    dir: (d.margin.net.last?.value ?? 0) >= 0 ? 1 : -1,
                    color: theme.upRed
                )

                bentoTile(
                    dest: AssetDestination(
                        id: "realYield", title: "10Y 实际利率", subtitle: "美国 10 年期 TIPS 收益率 (%)",
                        unit: "%", digits: 2, accentHex: "blue",
                        summary: "剔除通胀后的全球无风险真实资金成本。数值越高对高估值科技股与不生息黄金的压制越强；进入下行通道则显著利好风险资产。",
                        refLine: 0.0, refLabel: "0% 零利率线"
                    ),
                    series: d.realYield.series,
                    valueStr: Fmt.num(d.realYield.series.last?.value, digits: 2),
                    unit: "%",
                    deltaText: d.realYield.series.dayDelta.map { Fmt.signed($0, digits: 2) + " pct" } ?? "—",
                    dir: (d.realYield.series.dayDelta ?? 0) >= 0 ? 1 : -1,
                    color: theme.blue
                )

                bentoTile(
                    dest: AssetDestination(
                        id: "vix", title: "VIX 恐慌指数", subtitle: "CBOE 标普 500 隐含波动率",
                        unit: "", digits: 2, accentHex: "purple",
                        summary: "华尔街恐慌温度计：15 以下偏乐观，20-30 波动放大，突破 35 往往对应流动性踩踏后的黄金坑窗口。",
                        refLine: 20.0, refLabel: "警戒线 20"
                    ),
                    series: d.vix.series,
                    valueStr: Fmt.num(d.vix.series.last?.value, digits: 2),
                    unit: "",
                    deltaText: d.vix.series.dayPct.map { Fmt.signed($0, digits: 1, suffix: "%") } ?? "—",
                    dir: (d.vix.series.dayDelta ?? 0) >= 0 ? 1 : -1,
                    color: theme.purple
                )

                bentoTile(
                    dest: AssetDestination(
                        id: "gold", title: "COMEX 黄金", subtitle: "国际黄金主力期货 (美元/盎司)",
                        unit: "$", digits: 1, accentHex: "gold",
                        summary: "兼具避险、抗滞胀与去美元化央行购金三重逻辑。央行连续增持期间，金价回踩均线往往承接有力。",
                        refLine: nil, refLabel: nil
                    ),
                    series: d.goldPrice.series,
                    valueStr: Fmt.num(d.goldPrice.series.last?.value, digits: 0),
                    unit: "$",
                    deltaText: d.goldPrice.series.dayPct.map { Fmt.signed($0, digits: 2, suffix: "%") } ?? "—",
                    dir: (d.goldPrice.series.dayDelta ?? 0) >= 0 ? 1 : -1,
                    color: theme.accent
                )

                bentoTile(
                    dest: AssetDestination(
                        id: "copper", title: "COMEX 铜价", subtitle: "铜博士 · 全球工业景气风向标 (美元/吨)",
                        unit: "$/t", digits: 0, accentHex: "orange",
                        summary: "铜广泛用于电力电网、AI 算力中心与新能源制造业，与全球制造业 PMI 和再通胀预期高度正相关。",
                        refLine: nil, refLabel: nil
                    ),
                    series: d.copperPrice.series,
                    valueStr: Fmt.num(d.copperPrice.series.last?.value, digits: 0),
                    unit: "$/t",
                    deltaText: d.copperPrice.series.dayPct.map { Fmt.signed($0, digits: 2, suffix: "%") } ?? "—",
                    dir: (d.copperPrice.series.dayDelta ?? 0) >= 0 ? 1 : -1,
                    color: theme.orange
                )

                bentoTile(
                    dest: AssetDestination(
                        id: "btc", title: "比特币 BTC", subtitle: "7×24 全球美元流动性最敏感晴雨表 (USD)",
                        unit: "$", digits: 0, accentHex: "teal",
                        summary: "比特币无休市交易，常领先纳斯达克与全球流动性拐点 4-8 周做出反应，是观察全球风险偏好的前沿探针。",
                        refLine: nil, refLabel: nil
                    ),
                    series: d.btc.series,
                    valueStr: Fmt.num(d.btc.series.last?.value, digits: 0),
                    unit: "$",
                    deltaText: d.btc.series.dayPct.map { Fmt.signed($0, digits: 2, suffix: "%") } ?? "—",
                    dir: (d.btc.series.dayDelta ?? 0) >= 0 ? 1 : -1,
                    color: theme.teal
                )
            }
        }
    }

    private func bentoTile(
        dest: AssetDestination,
        series: [TimePoint],
        valueStr: String,
        unit: String,
        deltaText: String,
        dir: Int,
        color: Color
    ) -> some View {
        NavigationLink {
            AssetDetailView(dest: dest)
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 5) {
                    RoundedRectangle(cornerRadius: 2).fill(color).frame(width: 3, height: 12)
                    Text(dest.title)
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(theme.inkSecondary)
                        .lineLimit(1)
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(theme.inkMuted.opacity(0.65))
                }

                HStack(alignment: .firstTextBaseline, spacing: 3) {
                    Text(valueStr)
                        .font(.system(size: 20, weight: .bold, design: .monospaced))
                        .monospacedDigit()
                        .foregroundStyle(theme.ink)
                        .lineLimit(1)
                        .minimumScaleFactor(0.72)
                    if !unit.isEmpty {
                        Text(unit)
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(theme.inkMuted)
                    }
                }

                SparklineChart(points: series, color: color)
                    .frame(height: 28)

                DeltaPill(text: deltaText, direction: dir)
            }
            .radarCard(padding: 13)
        }
        .buttonStyle(.plain)
    }

    // MARK: - 3. 全球主要股指行情卡

    @ViewBuilder
    private func globalMarketsCard(_ d: BaselinePayload) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeaderRow(title: "全球股指风向", trailing: "东方财富直连")

            VStack(spacing: 0) {
                ForEach(Array(d.globalIdx.enumerated()), id: \.element.id) { idx, row in
                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(row.name)
                                .font(.system(size: 14.5, weight: .semibold))
                                .foregroundStyle(theme.ink)
                            Text("\(row.region) · \(row.code)")
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(theme.inkMuted)
                        }
                        Spacer()
                        Text(Fmt.num(row.price, digits: 2))
                            .font(.system(size: 14.5, weight: .semibold, design: .monospaced))
                            .monospacedDigit()
                            .foregroundStyle(theme.ink)
                        DeltaPill(
                            text: Fmt.signed(row.pct, digits: 2, suffix: "%"),
                            direction: row.pct > 0 ? 1 : (row.pct < 0 ? -1 : 0)
                        )
                        .frame(minWidth: 74, alignment: .trailing)
                    }
                    .padding(.vertical, 10)
                    .padding(.horizontal, 14)

                    if idx < d.globalIdx.count - 1 {
                        Divider().overlay(theme.hairline).padding(.leading, 14)
                    }
                }
            }
            .radarCard(padding: 4)
        }
    }

    // MARK: - 4. 低估机会速览（Top 6）

    @ViewBuilder
    private func undervaluedSpotlightCard(_ d: BaselinePayload) -> some View {
        let lowList = d.eva.items
            .filter { $0.pe > 0 }
            .sorted { $0.pePct < $1.pePct }
            .prefix(6)

        VStack(alignment: .leading, spacing: 10) {
            SectionHeaderRow(title: "估值洼地速览", trailing: "PE 历史分位最低 6 席")

            VStack(spacing: 0) {
                ForEach(Array(lowList.enumerated()), id: \.element.id) { idx, item in
                    NavigationLink {
                        ValuationDetailView(item: item)
                    } label: {
                        HStack(spacing: 10) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.name)
                                    .font(.system(size: 14.5, weight: .semibold))
                                    .foregroundStyle(theme.ink)
                                Text("PE \(Fmt.num(item.pe, digits: 1)) · 股息 \(Fmt.num(item.div, digits: 2))% · ROE \(Fmt.num(item.roe, digits: 1))%")
                                    .font(.system(size: 11.5, design: .monospaced))
                                    .foregroundStyle(theme.inkMuted)
                            }
                            Spacer()
                            VStack(alignment: .trailing, spacing: 3) {
                                Text("\(Fmt.num(item.pePct, digits: 1))% 分位")
                                    .font(.system(size: 12.5, weight: .bold, design: .monospaced))
                                    .foregroundStyle(theme.zoneColor(item.zone))
                                ProgressBarSlim(ratio: item.pePct / 100.0, color: theme.zoneColor(item.zone))
                                    .frame(width: 68, height: 5)
                            }
                            Image(systemName: "chevron.right")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(theme.inkMuted.opacity(0.6))
                        }
                        .padding(.vertical, 11)
                        .padding(.horizontal, 14)
                    }
                    .buttonStyle(.plain)

                    if idx < lowList.count - 1 {
                        Divider().overlay(theme.hairline).padding(.leading, 14)
                    }
                }
            }
            .radarCard(padding: 4)
        }
    }
}

struct SectionHeaderRow: View {
    @Environment(\.radarTheme) private var theme
    let title: String
    var trailing: String = ""

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title)
                .font(.system(size: 16.5, weight: .bold))
                .foregroundStyle(theme.ink)
            Spacer()
            if !trailing.isEmpty {
                Text(trailing)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(theme.inkMuted)
            }
        }
        .padding(.horizontal, 2)
    }
}

struct ProgressBarSlim: View {
    @Environment(\.radarTheme) private var theme
    let ratio: Double
    let color: Color

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(theme.hairline)
                Capsule()
                    .fill(color)
                    .frame(width: max(4, geo.size.width * min(max(ratio, 0), 1)))
            }
        }
    }
}
