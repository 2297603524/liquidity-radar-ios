import SwiftUI

struct CapitalView: View {
    @EnvironmentObject private var store: MarketStore
    @EnvironmentObject private var router: AppRouter
    @Environment(\.radarTheme) private var theme
    @Binding var activeSheet: ActiveProSheet?

    @State private var segment: Int = 0 // 0=行业概念, 1=个股港通, 2=两融杠杆, 3=ETF份额, 4=筹码公募
    @State private var sectorMode: Int = 0
    @State private var stockDir: Int = 0
    @State private var chipMode: Int = 0
    @State private var etfCatFilter: String = "全部"
    @State private var indSort: Int = 0

    var body: some View {
        Group {
            if let cap = store.data?.capital {
                ScrollView(.vertical, showsIndicators: true) {
                    LazyVStack(alignment: .leading, spacing: 14) {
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
                    .padding(.bottom, 118)
                }
                .refreshable { await store.refreshAll(silent: false) }
            } else {
                RadarLoadingSkeletonView(rows: 5, message: "加载全市场主力资金与筹码…").padding(16)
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

    // MARK: - 1. 全部 50 行业主力热力榜 + 热门 30 概念板块（L1 → L2全屏筛选板 / L3单板块详情 → L4个股K线）

    @ViewBuilder
    private func industriesAndConceptsSection(_ cap: CapitalPack) -> some View {
        let tf = cap.titanFlow
        let indRows = tf?.industriesAll ?? []
        let conRows = tf?.concepts ?? []
        let activeRows = sectorMode == 0 ? indRows : conRows
        let maxAbs = max(activeRows.map { abs($0.netYi) }.max() ?? 1.0, 1.0)

        Button { router.push(.nationalTeam(initialTab: 0)) } label: {
            HStack(spacing: 11) {
                ZStack {
                    RoundedRectangle(cornerRadius: 11, style: .continuous).fill(theme.rawRed.opacity(0.16)).frame(width: 40, height: 40)
                    Image(systemName: "shield.lefthalf.filled").font(.system(size: 17, weight: .bold)).foregroundStyle(theme.rawRed)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text("国家队持仓 & 宽基 ETF 护盘追踪").font(.system(size: 14, weight: .bold)).foregroundStyle(theme.ink)
                    Text("中央汇金 · 证金公司 · 国新投资 · 诚通 · 梧桐树 实时十大股东与增持").font(.system(size: 11)).foregroundStyle(theme.inkMuted).lineLimit(1)
                }
                Spacer()
                Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold)).foregroundStyle(theme.inkMuted)
            }.radarCard(padding: 12, highlight: true)
        }.buttonStyle(ScalePressStyle())

        Button { router.push(.aShareAlphaCenter(initialTab: 0)) } label: {
            HStack(spacing: 11) {
                ZStack {
                    RoundedRectangle(cornerRadius: 11, style: .continuous).fill(theme.accent.opacity(0.16)).frame(width: 40, height: 40)
                    Image(systemName: "sparkles.rectangle.stack.fill").font(.system(size: 17, weight: .bold)).foregroundStyle(theme.accent)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text("A 股量化阿尔法 & 129 申万行业中心").font(.system(size: 14, weight: .bold)).foregroundStyle(theme.ink)
                    Text("5,504 股 32 维量化打分 · 机构重仓 · 现金流杜邦排雷").font(.system(size: 11)).foregroundStyle(theme.inkMuted)
                }
                Spacer()
                Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold)).foregroundStyle(theme.inkMuted)
            }.radarCard(padding: 12, highlight: true)
        }.buttonStyle(ScalePressStyle())

        HStack(spacing: 8) {
            Button { sectorMode = 0 } label: {
                Text("全部行业 (\(indRows.count))").font(.system(size: 12, weight: .bold))
                    .foregroundStyle(sectorMode == 0 ? theme.onAccent : theme.inkSecondary)
                    .padding(.horizontal, 12).padding(.vertical, 6.5)
                    .background(Capsule().fill(sectorMode == 0 ? theme.accent : theme.cardSecondary))
            }.buttonStyle(.plain)
            Button { sectorMode = 1 } label: {
                Text("热门概念 (\(conRows.count))").font(.system(size: 12, weight: .bold))
                    .foregroundStyle(sectorMode == 1 ? theme.onAccent : theme.inkSecondary)
                    .padding(.horizontal, 12).padding(.vertical, 6.5)
                    .background(Capsule().fill(sectorMode == 1 ? theme.accent : theme.cardSecondary))
            }.buttonStyle(.plain)
            Spacer()
            Button { router.push(.aSharePanorama(initialTab: 0)) } label: {
                Label("涨停梯队", systemImage: "flame.fill")
                    .font(.system(size: 11.5, weight: .bold)).foregroundStyle(theme.upRed)
                    .padding(.horizontal, 10).padding(.vertical, 6.5)
                    .background(Capsule().fill(theme.upRed.opacity(0.12)))
            }.buttonStyle(.plain)
        }

        if !activeRows.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(sectorMode == 0 ? "A 股全行业主力资金热力榜" : "A 股热门概念板块资金 Top 30")
                            .font(.system(size: 15.5, weight: .bold)).foregroundStyle(theme.ink)
                        Text("点任意板块进入 L3 全景与龙头成分股 K 线")
                            .font(.system(size: 11)).foregroundStyle(theme.inkMuted)
                    }
                    Spacer()
                    Button {
                        router.push(.sectorList(isConcept: sectorMode == 1))
                    } label: {
                        Text("筛选全榜 ›").font(.system(size: 11.5, weight: .bold)).foregroundStyle(theme.accent)
                    }
                }

                LazyVStack(spacing: 10) {
                    ForEach(Array(activeRows.enumerated()), id: \.element.id) { _, r in
                        let col = r.netYi >= 0 ? theme.upRed : theme.downGreen
                        Button {
                            router.push(.sectorDetail(code: r.code, name: r.name, isConcept: sectorMode == 1))
                        } label: {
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
                                    Image(systemName: "chevron.right").font(.system(size: 9.5, weight: .semibold)).foregroundStyle(theme.inkMuted.opacity(0.6))
                                }
                                ProgressBarSlim(ratio: abs(r.netYi) / maxAbs, color: col).frame(height: 5)
                            }
                            .contentShape(Rectangle())
                        }.buttonStyle(.plain)
                    }
                }
            }.radarCard()
        } else {
            RadarEmptyStateView(icon: "chart.bar.xaxis", title: "行业资金流待同步", message: "下拉刷新或点击立即直连新浪全行业主力资金。", primaryTitle: "立即刷新资金流") {
                Task { await store.refreshAll(silent: false) }
            }
        }
    }

    // MARK: - 2. 个股主力资金流 Top 20 + 港股通南向 60 日 & 十大活跃股

    @ViewBuilder
    private func stockAndSouthboundSection(_ cap: CapitalPack) -> some View {
        let sb = cap.southbound
        let tf = cap.titanFlow
        let stockRows = stockDir == 0 ? (tf?.stockInflow ?? []) : (tf?.stockOutflow ?? [])

        LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
            Button {
                router.presentSheet(.drillDown(.metric(MetricDrillData(
                    title: "港股通南向资金每日净买", subtitle: "沪深港股通合并每日净流入流出历史流水（亿元）",
                    series: sb.series, unit: "亿", digits: 2, colorKey: "upRed", isStep: false,
                    refLines: [ChartRefLine(value: 0, label: "0轴", color: theme.inkMuted)],
                    formula: "沪港通南向净买 + 深港通南向净买",
                    insight: "南向资金持续净买入代表内地公募/险资/个人资金系统性增配高股息及科技龙头港股。",
                    linkedAssetId: "hkHSI"
                ))))
            } label: { StatTile(title: "港股通南向单日", value: Fmt.signed(sb.netYi, digits: 2), suffix: "亿元", showChevron: true) }.buttonStyle(ScalePressStyle())

            Button {
                router.presentSheet(.drillDown(.breadthAndSouthbound))
            } label: { StatTile(title: "港股通近20日累计", value: Fmt.signed(sb.sum20Yi, digits: 1), suffix: "亿元", showChevron: true) }.buttonStyle(ScalePressStyle())
        }

        if !stockRows.isEmpty {
            VStack(alignment: .leading, spacing: 11) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("全市场主力资金龙头榜").font(.system(size: 15.5, weight: .bold)).foregroundStyle(theme.ink)
                        Text("点任意标的看主力占比拆解 · 支持一键入 K 线").font(.system(size: 11)).foregroundStyle(theme.inkMuted)
                    }
                    Spacer()
                    FluidSegmentedBar(options: [(0, "净流入20"), (1, "净流出20")], selection: $stockDir).frame(width: 146)
                }

                LazyVStack(spacing: 0) {
                    ForEach(Array(stockRows.enumerated()), id: \.element.id) { idx, s in
                        let col = s.netYi >= 0 ? theme.upRed : theme.downGreen
                        Button {
                            router.presentSheet(.drillDown(.stockFlow(row: s, isOutflow: stockDir == 1, rank: idx + 1, peers: stockRows)))
                        } label: {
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
                                Image(systemName: "chevron.right").font(.system(size: 9.5)).foregroundStyle(theme.inkMuted.opacity(0.6))
                            }
                            .padding(.vertical, 8.5)
                            .contentShape(Rectangle())
                        }.buttonStyle(.plain)
                        if idx < stockRows.count - 1 { Divider().overlay(theme.hairline) }
                    }
                }
            }.radarCard()
        }

        if let hk = tf?.hkTop10, !hk.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("港股通南向十大成交活跃股").font(.system(size: 15.5, weight: .bold)).foregroundStyle(theme.ink)
                        Text("点击看买入/卖出多空博弈强度（亿港元 · \(hk.first?.date ?? "")）").font(.system(size: 11)).foregroundStyle(theme.inkMuted)
                    }
                    Spacer()
                }

                VStack(spacing: 0) {
                    ForEach(Array(hk.enumerated()), id: \.element.id) { idx, row in
                        let col = row.netBuyYi >= 0 ? theme.upRed : theme.downGreen
                        Button {
                            router.presentSheet(.drillDown(.hkActive(row: row, rank: idx + 1, allRows: hk)))
                        } label: {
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
                                Image(systemName: "chevron.right").font(.system(size: 9.5)).foregroundStyle(theme.inkMuted.opacity(0.6))
                            }
                            .padding(.vertical, 8.5)
                            .contentShape(Rectangle())
                        }.buttonStyle(.plain)
                        if idx < hk.count - 1 { Divider().overlay(theme.hairline) }
                    }
                }
            }.radarCard()
        }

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
            Button {
                router.presentSheet(.drillDown(.metric(MetricDrillData(
                    title: "沪深北融资余额", subtitle: "全市场杠杆资金存量（亿元）",
                    series: m.financing, unit: "亿", digits: 0, colorKey: "upRed", isStep: false, refLines: [],
                    formula: "沪市 + 深市 + 北交所融资余额合计",
                    insight: "融资余额趋势上行体现高风险偏好资金积极入场，是中小盘与科技成长行情的重要杠杆推力。",
                    linkedAssetId: "margin"
                ))))
            } label: { StatTile(title: "融资余额", value: Fmt.num(m.financing.last?.value, digits: 0), suffix: "亿元", showChevron: true) }.buttonStyle(ScalePressStyle())

            Button {
                router.presentSheet(.drillDown(.metric(MetricDrillData(
                    title: "两融单日净买入", subtitle: "每日融资买入额 − 偿还额（亿元）",
                    series: m.net, unit: "亿", digits: 2, colorKey: "gold", isStep: false,
                    refLines: [ChartRefLine(value: 0, label: "0轴", color: theme.inkMuted)],
                    formula: "当日融资余额 − 前一日融资余额",
                    insight: "连续正净买体现杠杆情绪加速升温；大幅单日净流出常见于市场急跌去杠杆阶段。",
                    linkedAssetId: "margin"
                ))))
            } label: { StatTile(title: "单日净买入", value: Fmt.signed(m.net.last?.value, digits: 2), suffix: "亿元", showChevron: true) }.buttonStyle(ScalePressStyle())

            Button {
                router.presentSheet(.drillDown(.metric(MetricDrillData(
                    title: "近 20 日两融净买入追踪", subtitle: "近一月累计净买入 \(Fmt.signed(sum20, digits: 1, suffix: "亿元"))",
                    series: Array(m.net.suffix(60)), unit: "亿", digits: 2, colorKey: "upRed", isStep: false,
                    refLines: [ChartRefLine(value: 0, label: "0轴", color: theme.inkMuted)],
                    formula: "近 20 个交易日两融日净买入之和",
                    insight: "20 日维度过滤了单日噪声，更准确地刻画杠杆资金的中期扩张或收缩趋势。",
                    linkedAssetId: "margin"
                ))))
            } label: { StatTile(title: "近20日累计净买", value: Fmt.signed(sum20, digits: 1), suffix: "亿元", showChevron: true) }.buttonStyle(ScalePressStyle())

            Button {
                router.presentSheet(.drillDown(.metric(MetricDrillData(
                    title: "两融占流通市值比例", subtitle: "全市场杠杆拥挤度温度计（%）",
                    series: m.ratio, unit: "%", digits: 2, colorKey: "gold", isStep: false,
                    refLines: [ChartRefLine(value: 2.5, label: "2.5% 活跃线", color: theme.accent)],
                    formula: "两融总余额 ÷ A 股总流通市值 × 100%",
                    insight: "高于 2.5% 反映市场进入高活跃博弈区；处于历史低位往往对应悲观情绪出清。",
                    linkedAssetId: "margin"
                ))))
            } label: { StatTile(title: "占流通市值比", value: Fmt.num(m.ratio.last?.value, digits: 2), suffix: "%", showChevron: true) }.buttonStyle(ScalePressStyle())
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
                HStack {
                    Text("6 大板块 ETF 近 20 日净流入").font(.system(size: 16.5, weight: .bold)).foregroundStyle(theme.ink)
                    Spacer()
                    Button { router.push(.stockScreener(initialMode: 1, initialPreset: "成交活跃")) } label: {
                        Text("2,041 基金库 ›").font(.system(size: 11.5, weight: .bold)).foregroundStyle(theme.accent)
                    }
                }.padding(.horizontal, 2)

                LazyVGrid(columns: [GridItem(.flexible(), spacing: 9), GridItem(.flexible(), spacing: 9)], spacing: 9) {
                    ForEach(pack.sectorFlows) { sf in
                        Button {
                            router.presentSheet(.drillDown(.etfSector(flow: sf, funds: pack.funds)))
                        } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                HStack {
                                    Text(sf.name).font(.system(size: 13, weight: .bold)).foregroundStyle(theme.ink)
                                    Spacer()
                                    Image(systemName: "arrow.up.right").font(.system(size: 9.5, weight: .bold)).foregroundStyle(theme.accent.opacity(0.75))
                                }
                                Text(Fmt.signed(sf.net20Yi, digits: 1, suffix: " 亿"))
                                    .font(.system(size: 16.5, weight: .bold, design: .monospaced))
                                    .foregroundStyle(sf.net20Yi >= 0 ? theme.upRed : theme.downGreen)
                                Text("最新日 \(Fmt.signed(sf.lastYi, digits: 1)) 亿").font(.system(size: 10.5, design: .monospaced)).foregroundStyle(theme.inkMuted)
                            }.frame(maxWidth: .infinity, alignment: .leading).radarCard(padding: 12)
                        }.buttonStyle(ScalePressStyle())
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

        LazyVStack(spacing: 0) {
            ForEach(Array(filtered.enumerated()), id: \.element.id) { idx, fund in
                let latest = fund.series.last?.value
                let chg20: Double? = (fund.series.count >= 21 ? latest.map { $0 - fund.series[fund.series.count - 21].value } : nil)
                Button {
                    router.push(.etfDetail(code: fund.code))
                } label: {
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
                        Image(systemName: "chevron.right").font(.system(size: 9.5)).foregroundStyle(theme.inkMuted.opacity(0.6))
                    }.padding(.vertical, 11).padding(.horizontal, 14).contentShape(Rectangle())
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
                    Button {
                        router.presentSheet(.drillDown(.chipStock(row: s, median: chips.median, marketRatio: chips.ratio, totalStocks: chips.total, trend: chips.trend)))
                    } label: {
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
                                Image(systemName: "arrow.up.right").font(.system(size: 8.5, weight: .bold)).foregroundStyle(col.opacity(0.75))
                            }
                        }
                        .padding(9.5)
                        .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(theme.cardSecondary.opacity(0.8))
                            .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(col.opacity(0.24), lineWidth: 0.8)))
                    }.buttonStyle(ScalePressStyle())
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
            Button { router.push(.fundIndustryList) } label: {
                Text("全屏搜索 ›").font(.system(size: 11.5, weight: .bold)).foregroundStyle(theme.accent)
            }
            Menu {
                Button("按持仓市值") { indSort = 0 }
                Button("按同比增速") { indSort = 1 }
                Button("按 PE 低分位") { indSort = 2 }
            } label: {
                Label("排序", systemImage: "arrow.up.arrow.down").font(.system(size: 12, weight: .semibold)).foregroundStyle(theme.accent)
                    .padding(.horizontal, 9).padding(.vertical, 5.5).background(Capsule().fill(theme.cardSecondary))
            }
        }.radarCard(padding: 13)

        LazyVStack(spacing: 10) {
            ForEach(sortedRows) { row in
                Button {
                    router.presentSheet(.drillDown(.fundIndustry(row: row, totalMv: pack.totalMv, reportDate: pack.date, allRows: pack.rows)))
                } label: {
                    VStack(alignment: .leading, spacing: 7) {
                        HStack {
                            Text(row.name).font(.system(size: 14.5, weight: .bold)).foregroundStyle(theme.ink)
                            Text("龙头 \(row.top)").font(.system(size: 10.5)).foregroundStyle(theme.inkMuted).padding(.horizontal, 7).padding(.vertical, 2).background(Capsule().fill(theme.cardSecondary))
                            Spacer()
                            Text("\(Fmt.num(row.ratio, digits: 2))%").font(.system(size: 14, weight: .bold, design: .monospaced)).foregroundStyle(theme.accent)
                            Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold)).foregroundStyle(theme.inkMuted.opacity(0.65))
                        }
                        ProgressBarSlim(ratio: row.ratio / max(maxRatio, 1.0), color: theme.accent).frame(height: 5.5)
                        HStack {
                            Text("\(Fmt.num(row.mv, digits: 0)) 亿 · \(row.cnt) 股").font(.system(size: 11, design: .monospaced)).foregroundStyle(theme.inkSecondary)
                            Spacer()
                            if let yoy = row.yoy { DeltaPill(text: "同比 \(Fmt.signed(yoy, digits: 1, suffix: "%"))", direction: yoy > 0 ? 1 : (yoy < 0 ? -1 : 0)) }
                        }
                    }.radarCard(padding: 13)
                }.buttonStyle(ScalePressStyle())
            }
        }
    }
}
