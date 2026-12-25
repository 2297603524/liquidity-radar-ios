import SwiftUI

struct MacroView: View {
    @EnvironmentObject private var store: MarketStore
    @Environment(\.radarTheme) private var theme
    @Binding var themeRaw: String
    @Binding var showHealthSheet: Bool

    @State private var segment: Int = 0 // 0=利率国债, 1=美联储, 2=流动性货币

    var body: some View {
        NavigationStack {
            Group {
                if let d = store.data {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 14) {
                            Picker("宏观维度", selection: $segment) {
                                Text("利率与国债").tag(0)
                                Text("美联储周期").tag(1)
                                Text("流动性货币").tag(2)
                            }
                            .pickerStyle(.segmented)

                            if segment == 0 {
                                ratesSection(d)
                            } else if segment == 1 {
                                fedSection(d.fed)
                            } else {
                                liquiditySection(d)
                            }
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
            .navigationTitle("宏观周期")
            .navigationBarTitleDisplayMode(.large)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    RadarToolbarControls(themeRaw: $themeRaw, showHealthSheet: $showHealthSheet)
                }
            }
        }
    }

    // MARK: - 1. 美债实际利率 + 中国国债

    @ViewBuilder
    private func ratesSection(_ d: BaselinePayload) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("美国 10 年期实际利率 (TIPS)")
                        .font(.system(size: 15.5, weight: .bold))
                        .foregroundStyle(theme.ink)
                    Text("全球风险资产定价之锚 · 剔除通胀后的真实资金成本")
                        .font(.system(size: 11.5))
                        .foregroundStyle(theme.inkMuted)
                }
                Spacer()
            }

            InteractiveSeriesChart(
                points: d.realYield.series,
                accentColor: theme.upRed,
                unit: "%",
                digits: 2,
                defaultRange: .y5,
                referenceLines: [
                    ChartRefLine(value: 0.0, label: "0.0% 零利率分界", color: theme.inkMuted),
                    ChartRefLine(value: 2.0, label: "2.0% 高压线", color: theme.accent)
                ],
                height: 235
            )

            Text("为正说明持有美元现金的真实购买力增加，会压制黄金与高估值科技股；2020-2021 年的负实际利率正是当年全球资产大牛市的底层根源。")
                .font(.system(size: 12.5))
                .lineSpacing(3.5)
                .foregroundStyle(theme.inkSecondary)
        }
        .radarCard()

        VStack(alignment: .leading, spacing: 10) {
            Text("中国 10 年期国债收益率")
                .font(.system(size: 15.5, weight: .bold))
                .foregroundStyle(theme.ink)
            InteractiveSeriesChart(
                points: d.bondCn10.series,
                accentColor: theme.blue,
                unit: "%",
                digits: 2,
                defaultRange: .y3,
                height: 205
            )
        }
        .radarCard()

        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text("中国国债 10Y-2Y 期限利差")
                    .font(.system(size: 15.5, weight: .bold))
                    .foregroundStyle(theme.ink)
                Text("曲线陡峭化反映宽货币向宽信用传导的复苏预期")
                    .font(.system(size: 11.5))
                    .foregroundStyle(theme.inkMuted)
            }
            InteractiveSeriesChart(
                points: d.bondSpread.series,
                accentColor: theme.teal,
                unit: "%",
                digits: 2,
                defaultRange: .y3,
                referenceLines: [ChartRefLine(value: 0.0, label: "倒挂线 0%", color: theme.upRed)],
                height: 195
            )
        }
        .radarCard()
    }

    // MARK: - 2. 美联储利率周期与拐点时间轴

    @ViewBuilder
    private func fedSection(_ fed: FedPack) -> some View {
        let curRate = fed.series.last?.value ?? 0

        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("联邦基金目标利率上限")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(theme.inkMuted)
                    Text("\(Fmt.num(curRate, digits: 2))%")
                        .font(.system(size: 32, weight: .bold, design: .monospaced))
                        .foregroundStyle(theme.ink)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 5) {
                    Label("上次 \(fed.lastMeeting)", systemImage: "calendar")
                        .font(.system(size: 11.5, design: .monospaced))
                        .foregroundStyle(theme.inkSecondary)
                    Label("下次 \(fed.nextMeeting)", systemImage: "clock.badge.exclamationmark")
                        .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                        .foregroundStyle(theme.accent)
                }
            }

            InteractiveSeriesChart(
                points: fed.series,
                accentColor: theme.accent,
                unit: "%",
                digits: 2,
                defaultRange: .all,
                isStep: true,
                height: 220
            )
        }
        .radarCard()

        SectionHeaderRow(title: "历史政策拐点档案", trailing: "近 35 年关键转折")

        VStack(spacing: 10) {
            ForEach(fed.turns.reversed()) { turn in
                let isCut = turn.change < 0
                HStack(alignment: .top, spacing: 12) {
                    VStack(spacing: 4) {
                        Circle()
                            .fill(isCut ? theme.downGreen : theme.upRed)
                            .frame(width: 10, height: 10)
                            .padding(.top, 5)
                    }
                    VStack(alignment: .leading, spacing: 5) {
                        HStack {
                            Text(turn.date)
                                .font(.system(size: 13, weight: .bold, design: .monospaced))
                                .foregroundStyle(theme.ink)
                            DeltaPill(
                                text: "\(turn.change > 0 ? "加息 +" : "降息 ")\(Int(turn.change))bp",
                                direction: isCut ? -1 : 1
                            )
                            Spacer()
                            Text("至 \(turn.level)%")
                                .font(.system(size: 12.5, weight: .semibold, design: .monospaced))
                                .foregroundStyle(theme.inkSecondary)
                        }
                        Text(turn.reason)
                            .font(.system(size: 13))
                            .lineSpacing(3)
                            .foregroundStyle(theme.inkSecondary)
                    }
                }
                .radarCard(padding: 13)
            }
        }
    }

    // MARK: - 3. 流动性指数与货币增速

    @ViewBuilder
    private func liquiditySection(_ d: BaselinePayload) -> some View {
        let m1 = d.m1yoy.last?.value
        let m2 = d.m2yoy.last?.value
        let scissor: Double? = (m1 != nil && m2 != nil) ? (m1! - m2!) : nil

        LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
            StatTile(title: "中国 M1 同比", value: Fmt.num(m1, digits: 1), suffix: "%")
            StatTile(title: "中国 M2 同比", value: Fmt.num(m2, digits: 1), suffix: "%")
            StatTile(title: "M1-M2 剪刀差", value: Fmt.signed(scissor, digits: 1), suffix: "pct")
            StatTile(title: "最新月份", value: d.m1yoy.last?.dateStr ?? "—", suffix: "")
        }

        VStack(alignment: .leading, spacing: 10) {
            Text("中国 M1 货币供应同比增速")
                .font(.system(size: 15.5, weight: .bold))
                .foregroundStyle(theme.ink)
            InteractiveSeriesChart(
                points: d.m1yoy,
                accentColor: theme.upRed,
                unit: "%",
                digits: 1,
                defaultRange: .y5,
                referenceLines: [ChartRefLine(value: 0.0, label: "0% 收缩线", color: theme.inkMuted)],
                height: 205
            )
            Text("M1 反映企业活期存款与实体投资交易意愿，是 A 股盈利周期的领先指标。")
                .font(.system(size: 12.5))
                .foregroundStyle(theme.inkSecondary)
        }
        .radarCard()

        VStack(alignment: .leading, spacing: 10) {
            Text("中国 M2 广义货币同比增速")
                .font(.system(size: 15.5, weight: .bold))
                .foregroundStyle(theme.ink)
            InteractiveSeriesChart(
                points: d.m2yoy,
                accentColor: theme.blue,
                unit: "%",
                digits: 1,
                defaultRange: .y5,
                height: 195
            )
        }
        .radarCard()

        if !d.rrr.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Text("央行大型机构法定存款准备金率 (RRR)")
                    .font(.system(size: 15.5, weight: .bold))
                    .foregroundStyle(theme.ink)
                InteractiveSeriesChart(
                    points: d.rrr,
                    accentColor: theme.teal,
                    unit: "%",
                    digits: 2,
                    defaultRange: .all,
                    isStep: true,
                    height: 185
                )
            }
            .radarCard()
        }
    }
}
