import SwiftUI

/// Tab 2: 专属 v2-Institutional 流动性引擎（13 因子 GLI + 四维归因 / 8 因子 CLI + 四维归因 / 华尔街美元净流动性 / M1-M2 与 58 次 RRR）
struct LiquidityView: View {
    @EnvironmentObject private var store: MarketStore
    @Environment(\.radarTheme) private var theme
    @Binding var activeSheet: ActiveProSheet?

    @State private var segment: Int = 0 // 0=GLI全球, 1=CLI中国, 2=净流动性, 3=货币降准

    var body: some View {
        NavigationStack {
            Group {
                if let d = store.data {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 14) {
                            FluidSegmentedBar(
                                options: [(0, "GLI 全球"), (1, "CLI 中国"), (2, "美元净流动"), (3, "货币/降准")],
                                selection: $segment
                            )

                            if segment == 0 {
                                compositeIndexSection(pack: d.liquidityV2.gli, title: "GLI 全球流动性指数", subtitle: "13 因子四维正交模型 · 750日长周期分位 + 宏观结构锚点", color: theme.purple)
                            } else if segment == 1 {
                                compositeIndexSection(pack: d.liquidityV2.cli, title: "CLI 中国流动性指数", subtitle: "8 因子四维模型 · 货币活化 + 利率斜率 + 汇率 + 两融/ETF", color: theme.accent)
                            } else if segment == 2 {
                                netLiquiditySection(d.netLiquidity)
                            } else {
                                chinaMoneySection(d.cnMacro)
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
            .navigationTitle("流动性引擎")
            .navigationBarTitleDisplayMode(.large)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    RadarToolbarControls(activeSheet: $activeSheet)
                }
            }
        }
    }

    @ViewBuilder
    private func compositeIndexSection(pack: CompositeIndexPack, title: String, subtitle: String, color: Color) -> some View {
        // 1. 走势主图 + 四维支柱归因卡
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
                Text(pack.regime)
                    .font(.system(size: 11.5, weight: .bold))
                    .foregroundStyle(rCol)
                    .padding(.horizontal, 9).padding(.vertical, 4)
                    .background(Capsule().fill(rCol.opacity(0.16)))
            }

            // 四维支柱归因网格（2×2）
            if let pillars = pack.pillars, !pillars.isEmpty {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                    ForEach(pillars) { p in
                        let pCol = p.avgEase >= 55 ? theme.rawGreen : (p.avgEase <= 35 ? theme.rawRed : theme.accent)
                        VStack(alignment: .leading, spacing: 5) {
                            HStack {
                                Text(p.pillar).font(.system(size: 11.5, weight: .semibold)).foregroundStyle(theme.inkSecondary)
                                Spacer()
                                Text("\(Fmt.num(p.weight, digits: 0))%").font(.system(size: 10.5, weight: .medium, design: .monospaced)).foregroundStyle(theme.inkMuted)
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

        // 2. 透明因子权重拆解列表（点击对应资产直达 K 线大屏）
        SectionHeaderRow(title: "透明因子权重拆解（\(pack.factorCount)/\(pack.totalFactors) · 覆盖 \(Fmt.num(pack.coverage, digits: 0))%）", trailing: "点入看单因子K线")

        VStack(spacing: 9) {
            ForEach(pack.factors) { f in
                if let aid = assetIdForFactor(f.key), let dest = store.asset(for: aid) {
                    NavigationLink { AssetDetailView(dest: dest) } label: {
                        factorCardBody(f, linked: true)
                    }.buttonStyle(ScalePressStyle())
                } else {
                    factorCardBody(f, linked: false)
                }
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
            StatTile(title: "美元净流动性", value: "$\(Fmt.num(nl.latest, digits: 2))", suffix: "万亿")
            StatTile(title: "Fed SOMA 资产表", value: "$\(Fmt.num(nl.latestFed, digits: 2))", suffix: "万亿")
            StatTile(title: "财政部 TGA 账户", value: "$\(Fmt.num(nl.latestTga, digits: 2))", suffix: "万亿")
            StatTile(title: "隔夜逆回购 RRP", value: "$\(Fmt.num(nl.latestRrp, digits: 3))", suffix: "万亿")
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
    private func chinaMoneySection(_ cn: CNMacroPack) -> some View {
        let m1 = cn.m1yoy.last?.value, m2 = cn.m2yoy.last?.value
        let scVal: Double? = (m1 != nil && m2 != nil) ? (m1! - m2!) : nil
        let scSeries = computeScissor(cn.m1yoy, cn.m2yoy)

        LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
            StatTile(title: "中国 M1 同比", value: Fmt.num(m1, digits: 1), suffix: "%")
            StatTile(title: "中国 M2 同比", value: Fmt.num(m2, digits: 1), suffix: "%")
            StatTile(title: "M1 − M2 剪刀差", value: Fmt.signed(scVal, digits: 1), suffix: "pct")
            StatTile(title: "法定准备金率 RRR", value: Fmt.num(cn.rrr.last?.value, digits: 2), suffix: "%")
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
