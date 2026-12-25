import SwiftUI

struct CapitalView: View {
    @EnvironmentObject private var store: MarketStore
    @Environment(\.radarTheme) private var theme
    @Binding var activeSheet: ActiveProSheet?

    @State private var segment: Int = 0 // 0=两融, 1=ETF份额, 2=基金持仓
    @State private var etfCatFilter: String = "全部"
    @State private var indSort: Int = 0

    var body: some View {
        NavigationStack {
            Group {
                if let d = store.data {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 14) {
                            Picker("资金面维度", selection: $segment) {
                                Text("两融余额").tag(0)
                                Text("ETF 份额").tag(1)
                                Text("基金持仓").tag(2)
                            }
                            .pickerStyle(.segmented)

                            if segment == 0 {
                                marginSection(d.margin)
                            } else if segment == 1 {
                                etfSection(d.etf)
                            } else {
                                fundIndustrySection(d.fundInd)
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
            .navigationTitle("资金面")
            .navigationBarTitleDisplayMode(.large)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    RadarToolbarControls(activeSheet: $activeSheet)
                }
            }
        }
    }

    // MARK: - 两融余额 + 红绿零轴日净买入柱状图

    @ViewBuilder
    private func marginSection(_ m: MarginPack) -> some View {
        let sum20 = m.net.suffix(20).map(\.value).reduce(0, +)
        let latestFin = m.financing.last?.value
        let latestNet = m.net.last?.value
        let latestRatio = m.ratio.last?.value

        LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
            StatTile(title: "融资余额", value: Fmt.num(latestFin, digits: 0), suffix: "亿元")
            StatTile(title: "单日净买入", value: Fmt.signed(latestNet, digits: 2), suffix: "亿元")
            StatTile(title: "近20日累计净买", value: Fmt.signed(sum20, digits: 1), suffix: "亿元")
            StatTile(title: "占流通市值比", value: Fmt.num(latestRatio, digits: 2), suffix: "%")
        }

        // 1. 融资余额主曲线（含均线/布林/全屏/回撤统计）
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("沪深北融资余额走势")
                    .font(.system(size: 15.5, weight: .bold))
                    .foregroundStyle(theme.ink)
                Spacer()
                Text("更新 \(m.updated)")
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(theme.inkMuted)
            }
            InteractiveSeriesChart(
                points: m.financing,
                accentColor: theme.rawRed,
                unit: "亿元",
                digits: 0,
                defaultRange: .y1,
                height: 225,
                showIndicators: true,
                showPeriodStats: true,
                chartTitle: "沪深北融资余额"
            )
        }
        .radarCard()

        // 2. 富途风格单日净买入红绿柱状图
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("融资单日净买入柱状图")
                        .font(.system(size: 15.5, weight: .bold))
                        .foregroundStyle(theme.ink)
                    Text("按日追踪杠杆资金流入/撤出动能 · 手指滑动逐日读数")
                        .font(.system(size: 11.5))
                        .foregroundStyle(theme.inkMuted)
                }
                Spacer()
            }
            DivergingBarChart(
                points: m.net,
                unit: "亿元",
                digits: 2,
                defaultRange: .m3,
                height: 185
            )
        }
        .radarCard()

        // 3. 两融占比
        VStack(alignment: .leading, spacing: 10) {
            Text("两融余额占流通市值比例")
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(theme.ink)
            InteractiveSeriesChart(
                points: m.ratio,
                accentColor: theme.accent,
                unit: "%",
                digits: 2,
                defaultRange: .y1,
                referenceLines: [ChartRefLine(value: 2.5, label: "2.5% 活跃线", color: theme.accent)],
                height: 185
            )
        }
        .radarCard()
    }

    // MARK: - 宽基 ETF 份额

    @ViewBuilder
    private func etfSection(_ pack: EtfPack) -> some View {
        let cats = ["全部"] + Array(Set(pack.funds.map(\.cat))).sorted()
        let filtered = pack.funds.filter { etfCatFilter == "全部" || $0.cat == etfCatFilter }

        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(cats, id: \.self) { cat in
                    let active = etfCatFilter == cat
                    Button {
                        etfCatFilter = cat
                    } label: {
                        Text(cat)
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(active ? .white : theme.inkSecondary)
                            .padding(.horizontal, 13)
                            .padding(.vertical, 6.5)
                            .background(Capsule().fill(active ? theme.accent : theme.cardSecondary))
                    }
                }
            }
        }

        VStack(spacing: 0) {
            ForEach(Array(filtered.enumerated()), id: \.element.id) { idx, fund in
                let latest = fund.series.last?.value
                let chg20: Double? = (fund.series.count >= 21 && latest != nil)
                    ? (latest! - fund.series[fund.series.count - 21].value)
                    : nil

                NavigationLink {
                    EtfDetailView(fund: fund)
                } label: {
                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(fund.name)
                                .font(.system(size: 14.5, weight: .semibold))
                                .foregroundStyle(theme.ink)
                                .lineLimit(1)
                            Text("\(fund.code) · \(fund.cat)")
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(theme.inkMuted)
                        }
                        Spacer(minLength: 6)

                        SparklineChart(points: fund.series, color: (chg20 ?? 0) >= 0 ? theme.upRed : theme.downGreen)
                            .frame(width: 58, height: 26)

                        VStack(alignment: .trailing, spacing: 3) {
                            Text("\(Fmt.num(latest, digits: 2)) 亿份")
                                .font(.system(size: 13.5, weight: .bold, design: .monospaced))
                                .monospacedDigit()
                                .foregroundStyle(theme.ink)
                            if let c = chg20 {
                                DeltaPill(
                                    text: "20日 \(Fmt.signed(c, digits: 1))",
                                    direction: c > 0 ? 1 : (c < 0 ? -1 : 0)
                                )
                            }
                        }
                    }
                    .padding(.vertical, 11)
                    .padding(.horizontal, 14)
                }
                .buttonStyle(.plain)

                if idx < filtered.count - 1 {
                    Divider().overlay(theme.hairline).padding(.leading, 14)
                }
            }
        }
        .radarCard(padding: 4)
    }

    // MARK: - 公募基金行业重仓

    @ViewBuilder
    private func fundIndustrySection(_ pack: FundIndPack) -> some View {
        let sortedRows: [FundIndRow] = {
            switch indSort {
            case 1: return pack.rows.sorted { ($0.yoy ?? -999) > ($1.yoy ?? -999) }
            case 2: return pack.rows.sorted { ($0.pePct ?? 999) < ($1.pePct ?? 999) }
            default: return pack.rows.sorted { $0.mv > $1.mv }
            }
        }()
        let maxRatio = pack.rows.map(\.ratio).max() ?? 35.0

        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("公募重仓行业分布 (\(pack.date))")
                    .font(.system(size: 14.5, weight: .bold))
                    .foregroundStyle(theme.ink)
                Text("合计重仓市值 \(Fmt.num(pack.totalMv, digits: 0)) 亿元 · 共 \(pack.rows.count) 个行业")
                    .font(.system(size: 11.5, design: .monospaced))
                    .foregroundStyle(theme.inkMuted)
            }
            Spacer()
            Menu {
                Button("按持仓市值") { indSort = 0 }
                Button("按同比增速") { indSort = 1 }
                Button("按 PE 低分位") { indSort = 2 }
            } label: {
                Label("排序", systemImage: "arrow.up.arrow.down")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(theme.accent)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(Capsule().fill(theme.cardSecondary))
            }
        }
        .radarCard(padding: 13)

        VStack(spacing: 10) {
            ForEach(sortedRows) { row in
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text(row.name)
                            .font(.system(size: 15, weight: .bold))
                            .foregroundStyle(theme.ink)
                        Text("龙头 \(row.top)")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(theme.inkMuted)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(theme.cardSecondary))
                        Spacer()
                        Text("\(Fmt.num(row.ratio, digits: 2))%")
                            .font(.system(size: 14.5, weight: .bold, design: .monospaced))
                            .foregroundStyle(theme.accent)
                    }

                    ProgressBarSlim(ratio: row.ratio / max(maxRatio, 1.0), color: theme.accent)
                        .frame(height: 6)

                    HStack {
                        Text("\(Fmt.num(row.mv, digits: 0)) 亿 · \(row.cnt) 股")
                            .font(.system(size: 11.5, design: .monospaced))
                            .foregroundStyle(theme.inkSecondary)
                        Spacer()
                        if let pe = row.pe, let pct = row.pePct {
                            Text("PE \(Fmt.num(pe, digits: 1)) (\(Fmt.num(pct, digits: 0))%分位)")
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(theme.inkMuted)
                        }
                        if let yoy = row.yoy {
                            DeltaPill(
                                text: "同比 \(Fmt.signed(yoy, digits: 1, suffix: "%"))",
                                direction: yoy > 0 ? 1 : (yoy < 0 ? -1 : 0)
                            )
                        }
                    }
                }
                .radarCard(padding: 13)
            }
        }
    }
}
