import SwiftUI

/// Tab 2: 专属 v2-Institutional 流动性引擎（13 因子 GLI / 8 因子 CLI / 美元净流动性 / M1-M2、58次RRR 与 SHIBOR 隔夜利率）
struct LiquidityView: View {
    @EnvironmentObject private var store: MarketStore
    @EnvironmentObject private var router: AppRouter
    @Environment(\.radarTheme) private var theme
    @Binding var activeSheet: ActiveProSheet?

    @State private var segment: Int = 0 // 0=GLI全球, 1=CLI中国, 2=净流动性, 3=货币/SHIBOR

    var body: some View {
        Group {
            if let d = store.data {
                ScrollView(.vertical, showsIndicators: true) {
                    LazyVStack(alignment: .leading, spacing: 14) {
                        FluidSegmentedBar(
                            options: [(0, "GLI 全球"), (1, "CLI 中国"), (2, "美元净流动"), (3, "货币/SHIBOR")],
                            selection: $segment
                        )

                        Group {
                            if segment == 0 {
                                compositeIndexSection(pack: d.liquidityV2.gli, title: "GLI 全球流动性指数", subtitle: "13 因子四维正交模型 · 750日长周期分位 + 宏观结构锚点", color: theme.purple)
                            } else if segment == 1 {
                                compositeIndexSection(pack: d.liquidityV2.cli, title: "CLI 中国流动性指数", subtitle: "8 因子四维模型 · 货币活化 + 利率斜率 + 汇率 + 两融/ETF", color: theme.accent)
                            } else if segment == 2 {
                                netLiquiditySection(d.netLiquidity)
                            } else {
                                chinaMoneySection(d.cnMacro, ec: d.cnEconomy)
                            }
                        }
                        .id(segment)
                        .transition(.opacity.combined(with: .scale(scale: 0.99, anchor: .top)))
                        .animation(RadarMotion.fluid, value: segment)
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                    .padding(.bottom, 98)
                }
                .refreshable { await store.refreshAll(silent: false) }
            } else {
                RadarLoadingSkeletonView(rows: 5, message: "加载流动性四维模型…").padding(16)
            }
        }
        .background(AmbientCanvasBackground())
        .navigationTitle("流动性引擎")
        .navigationBarTitleDisplayMode(.large)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                RadarToolbarControls(activeSheet: $activeSheet)
            }
        }
    }

    @ViewBuilder
    private func compositeIndexSection(pack: CompositeIndexPack, title: String, subtitle: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(title).font(.system(size: 16, weight: .bold)).foregroundStyle(theme.ink)
                        Text("v2-Inst").font(.system(size: 10, weight: .bold, design: .monospaced)).foregroundStyle(theme.accent)
                            .padding(.horizontal, 6).padding(.vertical, 2).background(Capsule().fill(theme.accent.opacity(0.16)))
                    }
                    Text(subtitle).font(.system(size: 11.5)).foregroundStyle(theme.inkMuted)
                }
                Spacer()
                let rCol = pack.score >= 55 ? theme.rawGreen : (pack.score < 35 ? theme.rawRed : theme.accent)
                Button {
                    router.push(.macroClock(initialRegime: ""))
                } label: {
                    Text(pack.regime)
                        .font(.system(size: 11.5, weight: .bold))
                        .foregroundStyle(rCol)
                        .padding(.horizontal, 9).padding(.vertical, 4)
                        .background(Capsule().fill(rCol.opacity(0.16)))
                }.buttonStyle(.plain)
            }

            if let pillars = pack.pillars, !pillars.isEmpty {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                    ForEach(pillars) { p in
                        let pCol = p.avgEase >= 55 ? theme.rawGreen : (p.avgEase <= 35 ? theme.rawRed : theme.accent)
                        Button {
                            router.presentSheet(.drillDown(.pillar(indexTitle: title, pillar: p, allFactors: pack.factors)))
                        } label: {
                            VStack(alignment: .leading, spacing: 5) {
                                HStack(spacing: 4) {
                                    Text(p.pillar).font(.system(size: 11.5, weight: .semibold)).foregroundStyle(theme.inkSecondary).lineLimit(1)
                                    Spacer()
                                    Text("\(Fmt.num(p.weight, digits: 0))%").font(.system(size: 10.5, weight: .medium, design: .monospaced)).foregroundStyle(theme.inkMuted)
                                    Image(systemName: "arrow.up.right").font(.system(size: 9, weight: .bold)).foregroundStyle(theme.accent.opacity(0.75))
                                }
                                HStack(alignment: .firstTextBaseline, spacing: 5) {
                                    Text(Fmt.num(p.avgEase, digits: 1))
                                        .font(.system(size: 16.5, weight: .bold, design: .monospaced)).monospacedDigit()
                                        .foregroundStyle(pCol)
                                    Text("+\(Fmt.num(p.contribution, digits: 1))")
                                        .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                                        .foregroundStyle(theme.inkMuted)
                                }
                                ProgressBarSlim(ratio: p.avgEase / 100.0, color: pCol).frame(height: 4.5)
                            }
                            .padding(10)
                            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(theme.cardSecondary.opacity(0.8))
                                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(theme.hairline, lineWidth: 0.8)))
                        }.buttonStyle(ScalePressStyle())
                    }
                }
            }

            InteractiveSeriesChart(
                points: pack.series,
                accentColor: color,
                unit: "分",
                digits: 1,
                defaultRange: .y1,
                referenceLines: [
                    ChartRefLine(value: 70, label: "70 宽松线", color: theme.rawGreen),
                    ChartRefLine(value: 30, label: "30 收紧线", color: theme.rawRed)
                ],
                height: 225,
                chartTitle: title
            )
        }
        .radarCard(highlight: true)

        SectionHeaderRow(title: "透明因子权重拆解（\(pack.factorCount)/\(pack.totalFactors) · 覆盖 \(Fmt.num(pack.coverage, digits: 0))%）", trailing: "全因子可点入详情")

        VStack(spacing: 9) {
            ForEach(pack.factors) { f in
                Button {
                    if let aid = assetIdForFactor(f.key) {
                        router.push(.assetDetail(id: aid))
                    } else {
                        router.presentSheet(.drillDown(.factor(factor: f, indexName: title)))
                    }
                } label: {
                    factorCardBody(f, linked: true)
                }.buttonStyle(ScalePressStyle())
            }
        }
    }

    private func assetIdForFactor(_ key: String) -> String? {
        switch key {
        case "netliq":    return "netLiq"
        case "realyield": return "realYield"
        case "us_spread": return "usSpread"
        case "tlt":       return "tlt"
        case "vix":       return "vix"
        case "hyg":       return "hyg"
        case "uup":       return "dxy"
        case "jpy":       return "jpy"
        case "qqq":       return "nasdaq"
        case "btc":       return "btc"
        case "gold":      return "gold"
        case "copper":    return "copper"
        case "cn10":      return "bondCn10"
        case "cnh":       return "usdcnh"
        case "margin":    return "margin"
        default:          return nil
        }
    }

    private func factorCardBody(_ f: LiquidityFactorItem, linked: Bool) -> some View {
        let ease = f.ease ?? 50
        let barCol = ease >= 60 ? theme.rawGreen : (ease <= 35 ? theme.rawRed : theme.accent)
        return VStack(alignment: .leading, spacing: 7) {
            HStack {
                Text(f.name).font(.system(size: 14.5, weight: .bold)).foregroundStyle(theme.ink)
                Text(f.pillar).font(.system(size: 10, weight: .semibold)).foregroundStyle(theme.inkSecondary)
                    .padding(.horizontal, 6).padding(.vertical, 2).background(Capsule().fill(theme.cardSecondary))
                Text(f.direction > 0 ? "正向" : "反向").font(.system(size: 10, weight: .bold))
                    .foregroundStyle(f.direction > 0 ? theme.rawGreen : theme.rawRed)
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background(Capsule().fill((f.direction > 0 ? theme.rawGreen : theme.rawRed).opacity(0.14)))
                Spacer()
                Text("权重 \(Fmt.num(f.weight, digits: 0))%").font(.system(size: 12, weight: .bold, design: .monospaced)).foregroundStyle(theme.accent)
                if linked {
                    Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold)).foregroundStyle(theme.inkMuted.opacity(0.65))
                }
            }

            HStack(spacing: 8) {
                Text("现值 \(f.value.map { Fmt.num($0, digits: 2) + f.unit } ?? "—")")
                    .font(.system(size: 11.5, design: .monospaced)).foregroundStyle(theme.inkSecondary)
                ProgressBarSlim(ratio: ease / 100.0, color: barCol).frame(height: 6)
                Text("\(Fmt.num(ease, digits: 1))分 · +\(Fmt.num(f.contribution, digits: 1))")
                    .font(.system(size: 11.5, weight: .bold, design: .monospaced)).foregroundStyle(barCol)
            }

            Text(f.why).font(.system(size: 11.5)).foregroundStyle(theme.inkMuted).lineSpacing(2.5)
        }
        .radarCard(padding: 13)
    }

    @ViewBuilder
    private func netLiquiditySection(_ nl: NetLiquidityPack) -> some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
            Button {
                router.presentSheet(.drillDown(.metric(MetricDrillData(
                    title: "华尔街美元净流动性", subtitle: "真正流入全球银行体系与风险资产的美元净储备（万亿美元）",
                    series: nl.net, unit: "T$", digits: 2, colorKey: "gold", isStep: false, refLines: [],
                    formula: "Net Liquidity = Fed SOMA 总资产 − 财政部 TGA − 隔夜逆回购 ON RRP",
                    insight: "美元净流动性扩张往往直接推升纳指、黄金与加密资产估值；TGA 抽水或 Fed 缩表则会收紧美元水龙头。",
                    linkedAssetId: "netLiq"
                ))))
            } label: { StatTile(title: "美元净流动性", value: "$\(Fmt.num(nl.latest, digits: 2))", suffix: "万亿", showChevron: true) }.buttonStyle(ScalePressStyle())

            Button {
                router.presentSheet(.drillDown(.metric(MetricDrillData(
                    title: "美联储 SOMA 资产表规模", subtitle: "美联储每周公布总资产余额 WALCL（万亿美元）",
                    series: nl.fed, unit: "T$", digits: 2, colorKey: "blue", isStep: false, refLines: [],
                    formula: "Fed Total Assets (FRED: WALCL)",
                    insight: "QE 扩表直接向金融体系注入基础美元储备；QT 缩表则持续回收存量流动性。",
                    linkedAssetId: "netLiq"
                ))))
            } label: { StatTile(title: "Fed SOMA 资产表", value: "$\(Fmt.num(nl.latestFed, digits: 2))", suffix: "万亿", showChevron: true) }.buttonStyle(ScalePressStyle())

            Button {
                router.presentSheet(.drillDown(.metric(MetricDrillData(
                    title: "美国财政部 TGA 一般账户", subtitle: "财政部在美联储的现金存款余额 WTREGEN（万亿美元）",
                    series: nl.tga, unit: "T$", digits: 2, colorKey: "upRed", isStep: false, refLines: [],
                    formula: "Treasury General Account (FRED: WTREGEN)",
                    insight: "TGA 余额上升（发债收税）等于从市场抽走美元流动性；财政部花钱释放 TGA 等于向市场注入活水。",
                    linkedAssetId: "netLiq"
                ))))
            } label: { StatTile(title: "财政部 TGA 账户", value: "$\(Fmt.num(nl.latestTga, digits: 2))", suffix: "万亿", showChevron: true) }.buttonStyle(ScalePressStyle())

            Button {
                router.presentSheet(.drillDown(.metric(MetricDrillData(
                    title: "美联储隔夜逆回购 ON RRP", subtitle: "货币市场基金停泊在美联储的冗余现金（万亿美元）",
                    series: nl.rrp, unit: "T$", digits: 3, colorKey: "teal", isStep: false, refLines: [],
                    formula: "Overnight Reverse Repo (FRED: RRPONTSYD)",
                    insight: "ON RRP 下降代表货币基金资金回流至国债与风险市场（隐性放水）；耗尽后财政发债将更直接冲击银行准备金。",
                    linkedAssetId: "netLiq"
                ))))
            } label: { StatTile(title: "隔夜逆回购 RRP", value: "$\(Fmt.num(nl.latestRrp, digits: 3))", suffix: "万亿", showChevron: true) }.buttonStyle(ScalePressStyle())
        }

        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text("华尔街美元净流动性（Fed − TGA − RRP）").font(.system(size: 15.5, weight: .bold)).foregroundStyle(theme.ink)
                Text("真正流入银行体系与全球风险资产的净美元储备（万亿美元）").font(.system(size: 11.5)).foregroundStyle(theme.inkMuted)
            }
            InteractiveSeriesChart(
                points: nl.net, accentColor: theme.accent, unit: "T$", digits: 2,
                defaultRange: .y3, height: 240, showIndicators: true, showPeriodStats: true, chartTitle: "美元净流动性"
            )
        }.radarCard()

        VStack(alignment: .leading, spacing: 10) {
            Text("美联储 SOMA 总资产 vs 财政部 TGA 余额").font(.system(size: 15, weight: .bold)).foregroundStyle(theme.ink)
            DualSeriesChart(nameA: "Fed SOMA", seriesA: nl.fed, colorA: theme.blue, nameB: "TGA 账户", seriesB: nl.tga, colorB: theme.rawRed, unit: "T$", digits: 2, defaultRange: .y3, height: 205)
        }.radarCard()
    }

    private func computeScissor(_ m1: [TimePoint], _ m2: [TimePoint]) -> [TimePoint] {
        var map2: [String: Double] = [:]
        for p in m2 { map2[p.dateStr] = p.value }
        return m1.compactMap { p1 in
            guard let v2 = map2[p1.dateStr] else { return nil }
            return TimePoint(dateStr: p1.dateStr, value: ((p1.value - v2) * 100).rounded() / 100)
        }
    }

    @ViewBuilder
    private func chinaMoneySection(_ cn: CNMacroPack, ec: CNEconomyPack?) -> some View {
        let m1 = cn.m1yoy.last?.value, m2 = cn.m2yoy.last?.value
        let scVal: Double? = (m1 != nil && m2 != nil) ? (m1! - m2!) : nil
        let scSeries = computeScissor(cn.m1yoy, cn.m2yoy)
        let shibor = ec?.shiborOn ?? []
        let loans = ec?.newLoans ?? []

        LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
            Button {
                router.presentSheet(.drillDown(.metric(MetricDrillData(
                    title: "中国狭义货币 M1 同比", subtitle: "流通中现金 + 活期存款同比增速（% · 月度）",
                    series: cn.m1yoy, unit: "%", digits: 1, colorKey: "upRed", isStep: false, refLines: [],
                    formula: "人民银行月度 M1 同比增速",
                    insight: "M1 反映企业活期经营与投资意愿，是 A 股盈利周期和顺周期资产最领先的货币活化指标。",
                    linkedAssetId: nil
                ))))
            } label: { StatTile(title: "中国 M1 同比", value: Fmt.num(m1, digits: 1), suffix: "%", showChevron: true) }.buttonStyle(ScalePressStyle())

            Button {
                router.presentSheet(.drillDown(.metric(MetricDrillData(
                    title: "中国广义货币 M2 同比", subtitle: "全社会货币供应总量同比增速（% · 月度）",
                    series: cn.m2yoy, unit: "%", digits: 1, colorKey: "blue", isStep: false, refLines: [],
                    formula: "人民银行月度 M2 同比增速",
                    insight: "M2 衡量宏观货币投放总闸门，稳健增长为股债资产提供基础信用底座。",
                    linkedAssetId: nil
                ))))
            } label: { StatTile(title: "中国 M2 同比", value: Fmt.num(m2, digits: 1), suffix: "%", showChevron: true) }.buttonStyle(ScalePressStyle())

            Button {
                router.presentSheet(.drillDown(.metric(MetricDrillData(
                    title: "M1 − M2 货币剪刀差", subtitle: "资金活化度指标（百分点）",
                    series: scSeries, unit: "pct", digits: 1, colorKey: "gold", isStep: false,
                    refLines: [ChartRefLine(value: 0, label: "0 零轴", color: theme.inkMuted)],
                    formula: "剪刀差 = M1 同比(%) − M2 同比(%)",
                    insight: "剪刀差自底部回升往往领先 A 股核心蓝筹与大宗商品拐点 3–6 个月，是 CLI 模型核心权重因子。",
                    linkedAssetId: nil
                ))))
            } label: { StatTile(title: "M1 − M2 剪刀差", value: Fmt.signed(scVal, digits: 1), suffix: "pct", showChevron: true) }.buttonStyle(ScalePressStyle())

            Button {
                router.presentSheet(.drillDown(.metric(MetricDrillData(
                    title: "大型机构存款准备金率 RRR", subtitle: "人民银行历次降准阶梯轨迹（% · 共 \(cn.rrr.count) 次调整）",
                    series: cn.rrr, unit: "%", digits: 2, colorKey: "teal", isStep: true, refLines: [],
                    formula: "中国人民银行大型存款类金融机构法定 RRR",
                    insight: "每次下调准备金率 25bp 约释放 5,000 亿元长期低成本银行资金，直接缓释流动性压力。",
                    linkedAssetId: nil
                ))))
            } label: { StatTile(title: "法定准备金率 RRR", value: Fmt.num(cn.rrr.last?.value, digits: 2), suffix: "%", showChevron: true) }.buttonStyle(ScalePressStyle())

            if !shibor.isEmpty {
                Button {
                    router.presentSheet(.drillDown(.metric(MetricDrillData(
                        title: "SHIBOR 隔夜拆借利率", subtitle: "中国银行间同业资金即时松紧温度计（% · 日频）",
                        series: shibor, unit: "%", digits: 3, colorKey: "purple", isStep: false,
                        refLines: [ChartRefLine(value: 1.5, label: "1.5% 宽松锚", color: theme.rawGreen)],
                        formula: "全国银行间同业拆借中心 SHIBOR O/N",
                        insight: "隔夜利率长期运行在 1.3%-1.6% 代表银行间流动性充裕，跨季飙升则提示短端资金收敛。",
                        linkedAssetId: "bondCn10"
                    ))))
                } label: { StatTile(title: "SHIBOR 隔夜利率", value: Fmt.num(shibor.last?.value, digits: 3), suffix: "%", showChevron: true) }.buttonStyle(ScalePressStyle())
            }

            if !loans.isEmpty {
                Button {
                    router.presentSheet(.drillDown(.metric(MetricDrillData(
                        title: "中国月度新增人民币贷款", subtitle: "实体经济信用扩张与信贷脉冲（亿元 · 72 个月）",
                        series: loans, unit: "亿", digits: 0, colorKey: "orange", isStep: false, refLines: [],
                        formula: "中国人民银行月度金融统计数据",
                        insight: "信贷脉冲与社融总量决定宽货币向宽信用传导的实际成效。",
                        linkedAssetId: "hs300"
                    ))))
                } label: { StatTile(title: "月度新增贷款", value: Fmt.num(loans.last?.value, digits: 0), suffix: "亿", showChevron: true) }.buttonStyle(ScalePressStyle())
            }
        }

        if !shibor.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Text("中国银行间 SHIBOR 隔夜利率走势 (日频)").font(.system(size: 15, weight: .bold)).foregroundStyle(theme.ink)
                InteractiveSeriesChart(points: shibor, accentColor: theme.purple, unit: "%", digits: 3, defaultRange: .y1, referenceLines: [ChartRefLine(value: 1.5, label: "1.5%", color: theme.rawGreen)], height: 185, chartTitle: "SHIBOR O/N")
            }.radarCard()
        }

        VStack(alignment: .leading, spacing: 10) {
            Text("中国 M1 / M2 同比双线叠加").font(.system(size: 15.5, weight: .bold)).foregroundStyle(theme.ink)
            DualSeriesChart(nameA: "M1同比", seriesA: cn.m1yoy, colorA: theme.rawRed, nameB: "M2同比", seriesB: cn.m2yoy, colorB: theme.blue, unit: "%", digits: 1, defaultRange: .y5, height: 215)
        }.radarCard()

        if scSeries.count >= 4 {
            VStack(alignment: .leading, spacing: 10) {
                Text("M1 − M2 剪刀差柱状图（资金活化度）").font(.system(size: 15, weight: .bold)).foregroundStyle(theme.ink)
                DivergingBarChart(points: scSeries, unit: "pct", digits: 1, defaultRange: .y3, height: 175)
            }.radarCard()
        }

        if !cn.rrr.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Text("央行大型机构存款准备金率 (RRR · \(cn.rrr.count)次调整)").font(.system(size: 15, weight: .bold)).foregroundStyle(theme.ink)
                InteractiveSeriesChart(points: cn.rrr, accentColor: theme.teal, unit: "%", digits: 2, defaultRange: .all, isStep: true, height: 195)
            }.radarCard()
        }
    }
}
