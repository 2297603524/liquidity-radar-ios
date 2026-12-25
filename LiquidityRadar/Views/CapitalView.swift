import SwiftUI

struct CapitalView: View {
    @EnvironmentObject private var store: MarketStore
    @Environment(\.radarTheme) private var theme
    @Binding var activeSheet: ActiveProSheet?

    @State private var segment: Int = 0 // 0=行业概念, 1=个股港通, 2=两融杠杆, 3=ETF份额, 4=筹码公募
    @State private var sectorMode: Int = 0 // 0=全部50行业, 1=热门30概念
    @State private var stockDir: Int = 0 // 0=净流入Top20, 1=净流出Top20
    @State private var chipMode: Int = 0 // 0=最集中Top12, 1=最分散Top8
    @State private var etfCatFilter: String = "全部"
    @State private var indSort: Int = 0

    var body: some View {
        NavigationStack {
            Group {
                if let cap = store.data?.capital {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 14) {
                            FluidSegmentedBar(
                                options: [(0, "行业概念"), (1, "个股港通"), (2, "两融"), (3, "ETF"), (4, "筹码")],
                                selection: $segment
                            )

                            if segment == 0 {
                                industriesAndConceptsSection(cap)
                            } else if segment == 1 {
                                stockAndSouthboundSection(cap)
                            } else if segment == 2 {
                                marginSection(cap.margin)
                            } else if segment == 3 {
                                etfSection(cap.etf)
                            } else {
                                fundAndChipsSection(cap.chips, cap.fundInd)
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.top, 8)
                        .padding(.bottom, 98)
                    }
                    .refreshable { await store.refreshAll(silent: false) }
                } else {
                    ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .background(AmbientCanvasBackground())
            .navigationTitle("资金与筹码")
            .navigationBarTitleDisplayMode(.large)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    RadarToolbarControls(activeSheet: $activeSheet)
                }
            }
        }
    }

    // MARK: - 1. 全部 50 行业主力热力榜 + 热门 30 概念板块（含领涨龙头股）

    @ViewBuilder
    private func industriesAndConceptsSection(_ cap: CapitalPack) -> some View {
        let tf = cap.titanFlow
        let indRows = tf?.industriesAll ?? []
        let conRows = tf?.concepts ?? []
        let activeRows = sectorMode == 0 ? indRows : conRows
        let maxAbs = max(activeRows.map { abs($0.netYi) }.max() ?? 1.0, 1.0)

        FluidSegmentedBar(
            options: [(0, "全部行业 (\(indRows.count))"), (1, "热门概念 (\(conRows.count))")],
            selection: $sectorMode
        )

        if !activeRows.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(sectorMode == 0 ? "A 股全行业主力资金热力榜" : "A 股热门概念板块资金 Top 30")
                            .font(.system(size: 15.5, weight: .bold)).foregroundStyle(theme.ink)
                        Text("按主力净流入额实时降序 · 附板块领涨龙头股 (亿元)")
                            .font(.system(size: 11)).foregroundStyle(theme.inkMuted)
                    }
                    Spacer()
                    Text(tf?.updated ?? cap.sectorFlow.updated)
                        .font(.system(size: 10.5, design: .monospaced)).foregroundStyle(theme.inkMuted)
                }

                VStack(spacing: 10) {
                    ForEach(activeRows) { r in
                        let col = r.netYi >= 0 ? theme.upRed : theme.downGreen
                        VStack(alignment: .leading, spacing: 5) {
                            HStack(spacing: 6) {
                                Text(r.name).font(.system(size: 14, weight: .bold)).foregroundStyle(theme.ink)
                                DeltaPill(text: Fmt.signed(r.pct, digits: 2, suffix: "%"), direction: r.pct > 0 ? 1 : (r.pct < 0 ? -1 : 0))
                                if let lead = r.leadStock, !lead.isEmpty {
                                    Text("领 \(lead)")
                                        .font(.system(size: 10, weight: .medium)).foregroundStyle(theme.inkMuted)
                                        .padding(.horizontal, 6).padding(.vertical, 2)
                                        .background(Capsule().fill(theme.cardSecondary))
                                        .lineLimit(1)
                                }
                                Spacer(minLength: 4)
                                Text(Fmt.signed(r.netYi, digits: 2, suffix: " 亿"))
                                    .font(.system(size: 13.5, weight: .bold, design: .monospaced)).foregroundStyle(col)
                            }
                            ProgressBarSlim(ratio: abs(r.netYi) / maxAbs, color: col).frame(height: 5)
                        }
                    }
                }
            }.radarCard()
        } else {
            // Fallback to sectorFlow Top 10
            let rows = cap.sectorFlow.inflow
            VStack(spacing: 9) {
                ForEach(rows) { r in
                    HStack {
                        Text(r.name).font(.system(size: 14, weight: .bold)).foregroundStyle(theme.ink)
                        Spacer()
                        Text(Fmt.signed(r.netYi, digits: 2, suffix: " 亿")).font(.system(size: 13.5, weight: .bold, design: .monospaced)).foregroundStyle(theme.upRed)
                    }
                }
            }.radarCard()
        }
    }

    // MARK: - 2. 个股/场内主力资金流 Top 20 流入/流出 + 港股通南向 60 日 & 十大活跃股

    @ViewBuilder
    private func stockAndSouthboundSection(_ cap: CapitalPack) -> some View {
        let sb = cap.southbound
        let tf = cap.titanFlow
        let stockRows = stockDir == 0 ? (tf?.stockInflow ?? []) : (tf?.stockOutflow ?? [])

        LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
            StatTile(title: "港股通南向单日", value: Fmt.signed(sb.netYi, digits: 2), suffix: "亿元")
            StatTile(title: "港股通近20日累计", value: Fmt.signed(sb.sum20Yi, digits: 1), suffix: "亿元")
        }

        // 场内/个股实时主力资金 Top 20
        if !stockRows.isEmpty {
            VStack(alignment: .leading, spacing: 11) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("全市场主力资金龙头榜").font(.system(size: 15.5, weight: .bold)).foregroundStyle(theme.ink)
                        Text("实时追踪机构大单净流入 / 净流出前 20 名").font(.system(size: 11)).foregroundStyle(theme.inkMuted)
                    }
                    Spacer()
                    FluidSegmentedBar(options: [(0, "净流入20"), (1, "净流出20")], selection: $stockDir).frame(width: 146)
                }

                VStack(spacing: 0) {
                    ForEach(Array(stockRows.enumerated()), id: \.element.id) { idx, s in
                        let col = s.netYi >= 0 ? theme.upRed : theme.downGreen
                        HStack(spacing: 10) {
                            Text("\(idx + 1)").font(.system(size: 11, weight: .bold, design: .monospaced))
                                .foregroundStyle(idx < 3 ? theme.accent : theme.inkMuted).frame(width: 20, alignment: .leading)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(s.name).font(.system(size: 13.5, weight: .bold)).foregroundStyle(theme.ink).lineLimit(1)
                                Text("\(s.code) · 现价 \(Fmt.num(s.price, digits: 2)) · 占比 \(Fmt.num(s.mainRatio, digits: 1))%")
                                    .font(.system(size: 10.5, design: .monospaced)).foregroundStyle(theme.inkMuted)
                            }
                            Spacer()
                            VStack(alignment: .trailing, spacing: 3) {
                                Text(Fmt.signed(s.netYi, digits: 2, suffix: " 亿"))
                                    .font(.system(size: 13, weight: .bold, design: .monospaced)).foregroundStyle(col)
                                DeltaPill(text: Fmt.signed(s.pct, digits: 2, suffix: "%"), direction: s.pct > 0 ? 1 : (s.pct < 0 ? -1 : 0))
                            }
                        }
                        .padding(.vertical, 8.5)
                        if idx < stockRows.count - 1 { Divider().overlay(theme.hairline) }
                    }
                }
            }.radarCard()
        }

        // 港股通十大成交活跃股
        if let hk = tf?.hkTop10, !hk.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("港股通南向十大成交活跃股").font(.system(size: 15.5, weight: .bold)).foregroundStyle(theme.ink)
                        Text("沪深港股通合并统计（亿港元 · \(hk[0].date)）").font(.system(size: 11)).foregroundStyle(theme.inkMuted)
                    }
                    Spacer()
                }

                VStack(spacing: 0) {
                    ForEach(Array(hk.enumerated()), id: \.element.id) { idx, row in
                        let col = row.netBuyYi >= 0 ? theme.upRed : theme.downGreen
                        HStack(spacing: 10) {
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 5) {
                                    Text(row.name).font(.system(size: 14, weight: .bold)).foregroundStyle(theme.ink).lineLimit(1)
                                    Text(row.code).font(.system(size: 10.5, design: .monospaced)).foregroundStyle(theme.inkMuted)
                                }
                                Text("成交 \(Fmt.num(row.dealYi, digits: 1))亿 · 买 \(Fmt.num(row.buyYi, digits: 1)) / 卖 \(Fmt.num(row.sellYi, digits: 1))")
                                    .font(.system(size: 10.5, design: .monospaced)).foregroundStyle(theme.inkMuted)
                            }
                            Spacer()
                            VStack(alignment: .trailing, spacing: 3) {
                                Text(Fmt.signed(row.netBuyYi, digits: 2, suffix: " 亿"))
                                    .font(.system(size: 13.5, weight: .bold, design: .monospaced)).foregroundStyle(col)
                                DeltaPill(text: Fmt.signed(row.pct, digits: 2, suffix: "%"), direction: row.pct > 0 ? 1 : (row.pct < 0 ? -1 : 0))
                            }
                        }.padding(.vertical, 8.5)
                        if idx < hk.count - 1 { Divider().overlay(theme.hairline) }
                    }
                }
            }.radarCard()
        }

        // 港股通南向 60 日柱状图
        if !sb.series.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("港股通南向每日净买入 (60日)").font(.system(size: 15.5, weight: .bold)).foregroundStyle(theme.ink)
                    Spacer()
                    Text(sb.date).font(.system(size: 11, design: .monospaced)).foregroundStyle(theme.inkMuted)
                }
                DivergingBarChart(points: sb.series, unit: "亿元", digits: 2, defaultRange: .m3, height: 185)
            }.radarCard()
        }
    }

    // MARK: - 3. 两融杠杆

    @ViewBuilder
    private func marginSection(_ m: MarginPack) -> some View {
        let sum20 = m.net.suffix(20).map(\.value).reduce(0, +)
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
            StatTile(title: "融资余额", value: Fmt.num(m.financing.last?.value, digits: 0), suffix: "亿元")
            StatTile(title: "单日净买入", value: Fmt.signed(m.net.last?.value, digits: 2), suffix: "亿元")
            StatTile(title: "近20日累计净买", value: Fmt.signed(sum20, digits: 1), suffix: "亿元")
            StatTile(title: "占流通市值比", value: Fmt.num(m.ratio.last?.value, digits: 2), suffix: "%")
        }

        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("沪深北融资余额走势").font(.system(size: 15.5, weight: .bold)).foregroundStyle(theme.ink)
                Spacer()
                Text("更新 \(m.updated)").font(.system(size: 11, design: .monospaced)).foregroundStyle(theme.inkMuted)
            }
            InteractiveSeriesChart(points: m.financing, accentColor: theme.rawRed, unit: "亿元", digits: 0, defaultRange: .y1, height: 225, showIndicators: true, showPeriodStats: true, chartTitle: "沪深北融资余额")
        }.radarCard()

        VStack(alignment: .leading, spacing: 10) {
            Text("融资单日净买入柱状图（红正绿负）").font(.system(size: 15, weight: .bold)).foregroundStyle(theme.ink)
            DivergingBarChart(points: m.net, unit: "亿元", digits: 2, defaultRange: .m3, height: 185)
        }.radarCard()

        VStack(alignment: .leading, spacing: 10) {
            Text("两融余额占流通市值比例").font(.system(size: 15, weight: .bold)).foregroundStyle(theme.ink)
            InteractiveSeriesChart(points: m.ratio, accentColor: theme.accent, unit: "%", digits: 2, defaultRange: .y1, referenceLines: [ChartRefLine(value: 2.5, label: "2.5% 活跃线", color: theme.accent)], height: 185)
        }.radarCard()
    }

    // MARK: - 4. ETF 份额 & 板块 20 日净流入

    @ViewBuilder
    private func etfSection(_ pack: EtfPack) -> some View {
        if !pack.sectorFlows.isEmpty {
            VStack(alignment: .leading, spacing: 9) {
                SectionHeaderRow(title: "6 大板块 ETF 近 20 日净流入", trailing: "长线配置风向")
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 9), GridItem(.flexible(), spacing: 9)], spacing: 9) {
                    ForEach(pack.sectorFlows) { sf in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(sf.name).font(.system(size: 13, weight: .bold)).foregroundStyle(theme.ink)
                            Text(Fmt.signed(sf.net20Yi, digits: 1, suffix: " 亿"))
                                .font(.system(size: 16.5, weight: .bold, design: .monospaced))
                                .foregroundStyle(sf.net20Yi >= 0 ? theme.upRed : theme.downGreen)
                            Text("最新日 \(Fmt.signed(sf.lastYi, digits: 1)) 亿").font(.system(size: 10.5, design: .monospaced)).foregroundStyle(theme.inkMuted)
                        }.frame(maxWidth: .infinity, alignment: .leading).radarCard(padding: 12)
                    }
                }
            }
        }

        let cats = ["全部"] + Array(Set(pack.funds.map(\.cat))).sorted()
        let filtered = pack.funds.filter { etfCatFilter == "全部" || $0.cat == etfCatFilter }

        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(cats, id: \.self) { cat in
                    let active = etfCatFilter == cat
                    Button { etfCatFilter = cat } label: {
                        Text(cat).font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(active ? theme.onAccent : theme.inkSecondary)
                            .padding(.horizontal, 13).padding(.vertical, 6.5)
                            .background(Capsule().fill(active ? theme.accent : theme.cardSecondary))
                    }
                }
            }
        }

        VStack(spacing: 0) {
            ForEach(Array(filtered.enumerated()), id: \.element.id) { idx, fund in
                let latest = fund.series.last?.value
                let chg20: Double? = (fund.series.count >= 21 && latest != nil) ? (latest! - fund.series[fund.series.count - 21].value) : nil
                NavigationLink { EtfDetailView(fund: fund) } label: {
                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(fund.name).font(.system(size: 14.5, weight: .semibold)).foregroundStyle(theme.ink).lineLimit(1)
                            Text("\(fund.code) · \(fund.cat)").font(.system(size: 11, design: .monospaced)).foregroundStyle(theme.inkMuted)
                        }
                        Spacer(minLength: 6)
                        SparklineChart(points: fund.series, color: (chg20 ?? 0) >= 0 ? theme.upRed : theme.downGreen).frame(width: 56, height: 26)
                        VStack(alignment: .trailing, spacing: 3) {
                            Text("\(Fmt.num(latest, digits: 2)) 亿份").font(.system(size: 13.5, weight: .bold, design: .monospaced)).foregroundStyle(theme.ink)
                            if let c = chg20 { DeltaPill(text: "20日 \(Fmt.signed(c, digits: 1))", direction: c > 0 ? 1 : (c < 0 ? -1 : 0)) }
                        }
                    }.padding(.vertical, 11).padding(.horizontal, 14)
                }.buttonStyle(.plain)
                if idx < filtered.count - 1 { Divider().overlay(theme.hairline).padding(.leading, 14) }
            }
        }.radarCard(padding: 4)
    }

    // MARK: - 5. 5,588 股筹码 + 27 公募重仓行业

    private func formatHolders(_ n: Int) -> String {
        if n >= 10000 { return String(format: "%.1f万户", Double(n) / 10000.0) }
        return "\(n)户"
    }

    @ViewBuilder
    private func fundAndChipsSection(_ chips: ChipsPack, _ pack: FundIndPack) -> some View {
        let chipRows = (chipMode == 0) ? chips.top : (chips.weak ?? [])

        VStack(alignment: .leading, spacing: 11) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("全市场 \(chips.total) 股筹码集中度").font(.system(size: 15.5, weight: .bold)).foregroundStyle(theme.ink)
                    Text("户数降 = 筹码向主力集中 · 户数升 = 筹码派发 (\(chips.updated))").font(.system(size: 11)).foregroundStyle(theme.inkMuted)
                }
                Spacer()
                Text("\(Fmt.num(chips.ratio, digits: 1))% 集中")
                    .font(.system(size: 12, weight: .bold, design: .monospaced)).foregroundStyle(theme.accent)
                    .padding(.horizontal, 9).padding(.vertical, 4).background(Capsule().fill(theme.accent.opacity(0.16)))
            }

            if chips.trend.count >= 2 {
                InteractiveSeriesChart(points: chips.trend, accentColor: theme.accent, unit: "%", digits: 1, defaultRange: .all, height: 150)
            }

            FluidSegmentedBar(options: [(0, "最集中 Top12"), (1, "最分散 Top8")], selection: $chipMode)

            LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                ForEach(chipRows) { s in
                    let isConc = s.chg < 0
                    let col = isConc ? theme.rawGreen : theme.rawRed
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(s.name).font(.system(size: 13, weight: .bold)).foregroundStyle(theme.ink).lineLimit(1)
                            Spacer(minLength: 4)
                            Text(Fmt.signed(s.chg, digits: 1, suffix: "%"))
                                .font(.system(size: 11.5, weight: .bold, design: .monospaced)).foregroundStyle(col)
                        }
                        HStack {
                            Text("\(s.code) · \(formatHolders(s.holders))")
                                .font(.system(size: 10, design: .monospaced)).foregroundStyle(theme.inkMuted).lineLimit(1)
                            Spacer()
                            if let px = s.price, px > 0 {
                                Text("¥\(Fmt.num(px, digits: 2))")
                                    .font(.system(size: 10, weight: .semibold, design: .monospaced)).foregroundStyle(theme.inkSecondary)
                            }
                        }
                    }
                    .padding(9.5)
                    .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(theme.cardSecondary.opacity(0.8))
                        .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(col.opacity(0.24), lineWidth: 0.8)))
                }
            }
        }.radarCard()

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
                Text("公募重仓 27 行业 (\(pack.date))").font(.system(size: 15, weight: .bold)).foregroundStyle(theme.ink)
                Text("总市值 \(Fmt.num(pack.totalMv, digits: 0)) 亿元").font(.system(size: 11.5, design: .monospaced)).foregroundStyle(theme.inkMuted)
            }
            Spacer()
            Menu {
                Button("按持仓市值") { indSort = 0 }
                Button("按同比增速") { indSort = 1 }
                Button("按 PE 低分位") { indSort = 2 }
            } label: {
                Label("排序", systemImage: "arrow.up.arrow.down").font(.system(size: 12.5, weight: .semibold)).foregroundStyle(theme.accent)
                    .padding(.horizontal, 10).padding(.vertical, 6).background(Capsule().fill(theme.cardSecondary))
            }
        }.radarCard(padding: 13)

        VStack(spacing: 10) {
            ForEach(sortedRows) { row in
                VStack(alignment: .leading, spacing: 7) {
                    HStack {
                        Text(row.name).font(.system(size: 14.5, weight: .bold)).foregroundStyle(theme.ink)
                        Text("龙头 \(row.top)").font(.system(size: 10.5)).foregroundStyle(theme.inkMuted).padding(.horizontal, 7).padding(.vertical, 2).background(Capsule().fill(theme.cardSecondary))
                        Spacer()
                        Text("\(Fmt.num(row.ratio, digits: 2))%").font(.system(size: 14, weight: .bold, design: .monospaced)).foregroundStyle(theme.accent)
                    }
                    ProgressBarSlim(ratio: row.ratio / max(maxRatio, 1.0), color: theme.accent).frame(height: 5.5)
                    HStack {
                        Text("\(Fmt.num(row.mv, digits: 0)) 亿 · \(row.cnt) 股").font(.system(size: 11, design: .monospaced)).foregroundStyle(theme.inkSecondary)
                        Spacer()
                        if let yoy = row.yoy { DeltaPill(text: "同比 \(Fmt.signed(yoy, digits: 1, suffix: "%"))", direction: yoy > 0 ? 1 : (yoy < 0 ? -1 : 0)) }
                    }
                }.radarCard(padding: 13)
            }
        }
    }
}
