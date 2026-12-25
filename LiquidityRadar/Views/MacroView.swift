import SwiftUI
import UIKit

/// Tab 5: 63 指数估值与定投 + 中国实体经济(CPI/PPI/PMI/LPR/ERP) + 美债与美联储35年 + 周期时钟与24章投研手册
struct MacroView: View {
    @EnvironmentObject private var store: MarketStore
    @Environment(\.radarTheme) private var theme
    @Binding var activeSheet: ActiveProSheet?

    @State private var segment: Int = 0 // 0=63估值, 1=中国经济, 2=美债联储, 3=周期手册
    @State private var evaViewMode: Int = 0
    @State private var evaZone: String = "all"
    @State private var evaSort: Int = 0
    @State private var query: String = ""
    @State private var drillTarget: DrillDownTarget? = nil

    var body: some View {
        NavigationStack {
            Group {
                if let d = store.data {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 14) {
                            FluidSegmentedBar(
                                options: [(0, "63 估值"), (1, "中国经济"), (2, "美债联储"), (3, "周期手册")],
                                selection: $segment
                            )

                            if segment == 0 {
                                valuationSection(d.eva)
                            } else if segment == 1 {
                                chinaEconomySection(d.cnEconomy, d.cnMacro)
                            } else if segment == 2 {
                                usRatesAndFedSection(d.usMacro, d.fed)
                            } else {
                                quantHubSection(d.quant)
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
            .navigationTitle("宏观与工坊")
            .navigationBarTitleDisplayMode(.large)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    RadarToolbarControls(activeSheet: $activeSheet)
                }
            }
            .sheet(item: $drillTarget) { target in
                DrillDownSheetView(target: target)
                    .environmentObject(store)
                    .environment(\.radarTheme, theme)
                    .preferredColorScheme(theme.colorScheme)
                    .presentationDragIndicator(.visible)
            }
        }
    }

    // MARK: - 1. 63 指数估值热力矩阵 + 智能定投入口

    private func filteredEva(_ items: [EvaItem]) -> [EvaItem] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let base = items.filter { it in
            (evaZone == "all" || it.zone == evaZone) &&
            (q.isEmpty || it.name.lowercased().contains(q) || it.code.lowercased().contains(q))
        }
        switch evaSort {
        case 1: return base.sorted { $0.pbPct < $1.pbPct }
        case 2: return base.sorted { $0.div > $1.div }
        case 3: return base.sorted { $0.roe > $1.roe }
        default: return base.sorted { $0.pePct < $1.pePct }
        }
    }

    @ViewBuilder
    private func valuationSection(_ eva: EvaPack) -> some View {
        let list = filteredEva(eva.items)
        let lowCnt = eva.items.filter { $0.zone == "low" }.count
        let midCnt = eva.items.filter { $0.zone == "mid" }.count
        let highCnt = eva.items.filter { $0.zone == "high" }.count

        // 一键直达 10 年估值智能定投模拟器
        NavigationLink { DCASimulatorView() } label: {
            HStack(spacing: 11) {
                ZStack {
                    RoundedRectangle(cornerRadius: 11, style: .continuous).fill(theme.rawGreen.opacity(0.16)).frame(width: 40, height: 40)
                    Image(systemName: "calendar.badge.clock").font(.system(size: 17, weight: .bold)).foregroundStyle(theme.rawGreen)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text("10 年指数估值智能定投模拟器").font(.system(size: 14, weight: .bold)).foregroundStyle(theme.ink)
                    Text("对比普通定投 vs 低估加倍/高估减仓真实超额收益").font(.system(size: 11)).foregroundStyle(theme.inkMuted)
                }
                Spacer()
                Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold)).foregroundStyle(theme.inkMuted)
            }.radarCard(padding: 12)
        }.buttonStyle(ScalePressStyle())

        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").font(.system(size: 13.5, weight: .semibold)).foregroundStyle(theme.inkMuted)
            TextField("搜索 63 只指数名称或代码（如 沪深300、红利）", text: $query)
                .font(.system(size: 13.5)).foregroundStyle(theme.ink).autocorrectionDisabled()
            if !query.isEmpty { Button { query = "" } label: { Image(systemName: "xmark.circle.fill").font(.system(size: 14)).foregroundStyle(theme.inkMuted) } }
        }
        .padding(.horizontal, 12).padding(.vertical, 10)
        .background(RoundedRectangle(cornerRadius: 13, style: .continuous).fill(theme.card).overlay(RoundedRectangle(cornerRadius: 13, style: .continuous).strokeBorder(theme.hairline, lineWidth: 1)))

        HStack(spacing: 8) {
            FluidSegmentedBar(options: [(0, "热力矩阵"), (1, "详细列表")], selection: $evaViewMode)
            Menu {
                Button("PE分位（低→高）") { evaSort = 0 }
                Button("PB分位（低→高）") { evaSort = 1 }
                Button("股息率（高→低）") { evaSort = 2 }
                Button("ROE（高→低）") { evaSort = 3 }
            } label: {
                Image(systemName: "arrow.up.arrow.down").font(.system(size: 13.5, weight: .bold)).foregroundStyle(theme.accent)
                    .frame(width: 42, height: 40).background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(theme.cardSecondary))
            }
        }

        HStack(spacing: 7) {
            zoneChip("all", "全部 \(eva.items.count)", theme.accent)
            zoneChip("low", "低估 \(lowCnt)", theme.rawGreen)
            zoneChip("mid", "适中 \(midCnt)", theme.accent)
            zoneChip("high", "高估 \(highCnt)", theme.rawRed)
        }

        if evaViewMode == 0 {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    legendDot("<15% 极低", theme.rawGreen.opacity(0.85))
                    legendDot("15-30% 低估", theme.rawGreen.opacity(0.45))
                    legendDot("30-70% 适中", theme.accent.opacity(0.65))
                    legendDot("70-85% 偏高", theme.rawRed.opacity(0.55))
                    legendDot(">85% 极高", theme.rawRed.opacity(0.9))
                }
            }
        }

        Text("共 \(list.count) 只 · 日期 \(eva.date) · 含折线图标支持 10 年 PE/PB 分位通道")
            .font(.system(size: 11, design: .monospaced)).foregroundStyle(theme.inkMuted)

        if evaViewMode == 0 {
            let cols = [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)]
            LazyVGrid(columns: cols, spacing: 8) {
                ForEach(list) { item in
                    NavigationLink { ValuationDetailView(item: item) } label: {
                        let zc = theme.zoneColor(item.zone)
                        VStack(alignment: .leading, spacing: 5) {
                            HStack(spacing: 3) {
                                Text(item.name).font(.system(size: 12, weight: .bold)).foregroundStyle(theme.ink).lineLimit(1).minimumScaleFactor(0.75)
                                Spacer(minLength: 0)
                                if eva.peHist[item.code] != nil { Image(systemName: "chart.xyaxis.line").font(.system(size: 8.5, weight: .bold)).foregroundStyle(zc) }
                            }
                            Text("\(Fmt.num(item.pePct, digits: 1))%").font(.system(size: 17, weight: .bold, design: .monospaced)).monospacedDigit().foregroundStyle(zc)
                            HStack { Text("PE \(Fmt.num(item.pe, digits: 1))"); Spacer(); Text("息\(Fmt.num(item.div, digits: 1))%") }
                                .font(.system(size: 9.5, design: .monospaced)).foregroundStyle(theme.inkSecondary).lineLimit(1)
                        }
                        .padding(9).frame(maxWidth: .infinity, alignment: .leading)
                        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(theme.heatmapFill(pePct: item.pePct))
                            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(zc.opacity(0.32), lineWidth: 0.9)))
                    }.buttonStyle(ScalePressStyle())
                }
            }
        } else {
            LazyVStack(spacing: 9) {
                ForEach(list) { item in
                    NavigationLink { ValuationDetailView(item: item) } label: {
                        let zc = theme.zoneColor(item.zone)
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                HStack(spacing: 5) {
                                    Text(item.name).font(.system(size: 15, weight: .bold)).foregroundStyle(theme.ink).lineLimit(1)
                                    if eva.peHist[item.code] != nil { Image(systemName: "chart.xyaxis.line").font(.system(size: 10)).foregroundStyle(theme.accent) }
                                }
                                Spacer()
                                Text(theme.zoneTitle(item.zone)).font(.system(size: 11, weight: .bold)).foregroundStyle(zc)
                                    .padding(.horizontal, 8).padding(.vertical, 3).background(Capsule().fill(zc.opacity(0.15)))
                            }
                            HStack(spacing: 0) {
                                evaCol("PE", Fmt.num(item.pe, digits: 2))
                                evaCol("PB", Fmt.num(item.pb, digits: 2))
                                evaCol("ROE", "\(Fmt.num(item.roe, digits: 1))%")
                                evaCol("股息", "\(Fmt.num(item.div, digits: 2))%")
                            }
                            HStack(spacing: 8) {
                                Text("PE分位").font(.system(size: 10.5)).foregroundStyle(theme.inkMuted)
                                ProgressBarSlim(ratio: item.pePct / 100.0, color: zc).frame(height: 5.5)
                                Text("\(Fmt.num(item.pePct, digits: 1))%").font(.system(size: 11.5, weight: .bold, design: .monospaced)).foregroundStyle(zc).frame(width: 46, alignment: .trailing)
                            }
                        }.radarCard(padding: 13)
                    }.buttonStyle(ScalePressStyle())
                }
            }
        }
    }

    // MARK: - 2. 中国实体经济四连图（PMI / CPI-PPI / LPR）+ 股债 ERP + 中美利差

    @ViewBuilder
    private func chinaEconomySection(_ ec: CNEconomyPack?, _ cn: CNMacroPack) -> some View {
        if let ec = ec {
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                Button {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    drillTarget = .metric(MetricDrillData(
                        title: "中国官方制造业 PMI", subtitle: "国家统计局月度采购经理指数（72 个月完整序列）",
                        series: ec.pmiMfg, unit: "", digits: 1, colorKey: "gold", isStep: false,
                        refLines: [ChartRefLine(value: 50.0, label: "50 荣枯线", color: theme.rawRed)],
                        formula: "新订单(30%) + 生产(25%) + 从业(20%) + 配送(15%) + 库存(10%)",
                        insight: "50.0 为景气荣枯线，连续站上 50 代表工业主动补库存与企业盈利预期修复。",
                        linkedAssetId: "hs300"
                    ))
                } label: { StatTile(title: "制造业 PMI", value: Fmt.num(ec.pmiMfg.last?.value, digits: 1), suffix: ((ec.pmiMfg.last?.value ?? 50) >= 50 ? "扩张" : "收缩"), showChevron: true) }.buttonStyle(ScalePressStyle())

                Button {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    drillTarget = .metric(MetricDrillData(
                        title: "中国 CPI 同比通胀", subtitle: "居民消费价格指数同比涨幅（% · 72 个月）",
                        series: ec.cpiYoy, unit: "%", digits: 1, colorKey: "upRed", isStep: false,
                        refLines: [ChartRefLine(value: 0.0, label: "0% 零线", color: theme.inkMuted)],
                        formula: "国家统计局月度 CPI 同比增速",
                        insight: "温和通胀（1%–3%）最利于消费与核心资产盈利扩张；低通胀环境则给央行降息降准留足空间。",
                        linkedAssetId: nil
                    ))
                } label: { StatTile(title: "中国 CPI 同比", value: Fmt.signed(ec.cpiYoy.last?.value, digits: 1), suffix: "%", showChevron: true) }.buttonStyle(ScalePressStyle())

                Button {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    drillTarget = .metric(MetricDrillData(
                        title: "中国 PPI 同比通胀", subtitle: "工业生产者出厂价格同比（% · 72 个月）",
                        series: ec.ppiYoy, unit: "%", digits: 1, colorKey: "teal", isStep: false,
                        refLines: [ChartRefLine(value: 0.0, label: "0% 零线", color: theme.inkMuted)],
                        formula: "国家统计局月度 PPI 同比增速",
                        insight: "PPI 拐头向上通常领先周期股、铜油大宗商品及工业企业利润增速修复。",
                        linkedAssetId: "copper"
                    ))
                } label: { StatTile(title: "中国 PPI 同比", value: Fmt.signed(ec.ppiYoy.last?.value, digits: 1), suffix: "%", showChevron: true) }.buttonStyle(ScalePressStyle())

                Button {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    drillTarget = .metric(MetricDrillData(
                        title: "中国 5 年期以上 LPR 报价", subtitle: "房贷与中长期企业贷款定价基准（% · 90 期）",
                        series: ec.lpr5y, unit: "%", digits: 2, colorKey: "purple", isStep: true, refLines: [],
                        formula: "全国银行间同业拆借中心每月 20 日公布 LPR",
                        insight: "5Y LPR 下调直接降低居民房贷与企业中长期融资成本，利好地产链、红利与权益估值。",
                        linkedAssetId: "bondCn10"
                    ))
                } label: { StatTile(title: "1Y / 5Y LPR", value: "\(Fmt.num(ec.lpr1y.last?.value, digits: 2))/\(Fmt.num(ec.lpr5y.last?.value, digits: 2))", suffix: "%", showChevron: true) }.buttonStyle(ScalePressStyle())
            }

            if ec.pmiMfg.count >= 4 {
                VStack(alignment: .leading, spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("中国官方制造业 & 非制造业 PMI").font(.system(size: 15.5, weight: .bold)).foregroundStyle(theme.ink)
                        Text("50.0 荣枯分界线以上代表经济景气扩张").font(.system(size: 11)).foregroundStyle(theme.inkMuted)
                    }
                    DualSeriesChart(nameA: "制造业PMI", seriesA: ec.pmiMfg, colorA: theme.accent, nameB: "非制造业", seriesB: ec.pmiNonMfg, colorB: theme.blue, unit: "", digits: 1, defaultRange: .y5, height: 195)
                }.radarCard()
            }

            if ec.cpiYoy.count >= 4 && ec.ppiYoy.count >= 4 {
                VStack(alignment: .leading, spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("中国 CPI vs PPI 同比通胀剪刀差").font(.system(size: 15.5, weight: .bold)).foregroundStyle(theme.ink)
                        Text("CPI−PPI 决定中下游制造业与消费行业盈利弹性").font(.system(size: 11)).foregroundStyle(theme.inkMuted)
                    }
                    DualSeriesChart(nameA: "CPI同比", seriesA: ec.cpiYoy, colorA: theme.rawRed, nameB: "PPI同比", seriesB: ec.ppiYoy, colorB: theme.teal, unit: "%", digits: 1, defaultRange: .y5, height: 195)
                }.radarCard()
            }

            if ec.lpr1y.count >= 4 {
                VStack(alignment: .leading, spacing: 10) {
                    Text("中国 1年期 / 5年期 LPR 报价利率周期").font(.system(size: 15, weight: .bold)).foregroundStyle(theme.ink)
                    DualSeriesChart(nameA: "5Y LPR", seriesA: ec.lpr5y, colorA: theme.purple, nameB: "1Y LPR", seriesB: ec.lpr1y, colorB: theme.blue, unit: "%", digits: 2, defaultRange: .all, height: 185)
                }.radarCard()
            }
        }

        if let erp = cn.hs300Erp, erp.series.count >= 10 {
            let vals = erp.series.map(\.value)
            let avg = vals.reduce(0, +) / Double(vals.count)
            let sd = sqrt(vals.reduce(0) { $0 + ($1 - avg) * ($1 - avg) } / Double(vals.count))
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("沪深 300 股债性价比 ERP").font(.system(size: 15.5, weight: .bold)).foregroundStyle(theme.ink)
                        Text("盈利收益率 (100/PE) − 中债 10Y · 越高代表权益越便宜").font(.system(size: 11)).foregroundStyle(theme.inkMuted)
                    }
                    Spacer()
                    Text("中枢 \(Fmt.num(avg, digits: 2))%").font(.system(size: 11, weight: .bold, design: .monospaced)).foregroundStyle(theme.rawGreen)
                        .padding(.horizontal, 8).padding(.vertical, 3).background(Capsule().fill(theme.rawGreen.opacity(0.15)))
                }
                InteractiveSeriesChart(
                    points: erp.series, accentColor: theme.rawGreen, unit: "%", digits: 2, defaultRange: .y5,
                    referenceLines: [
                        ChartRefLine(value: avg + sd, label: "+1σ \(Fmt.num(avg + sd, digits: 2))%", color: theme.rawGreen),
                        ChartRefLine(value: avg, label: "均值 \(Fmt.num(avg, digits: 2))%", color: theme.accent)
                    ],
                    height: 210, showIndicators: true, showPeriodStats: true, chartTitle: "沪深300 股债ERP"
                )
            }.radarCard(highlight: true)
        }

        if let sp = cn.usCnSpread, sp.series.count >= 10 {
            VStack(alignment: .leading, spacing: 10) {
                Text("中美 10Y 国债利差 (CN − US)").font(.system(size: 15.5, weight: .bold)).foregroundStyle(theme.ink)
                InteractiveSeriesChart(
                    points: sp.series, accentColor: theme.teal, unit: "%", digits: 2, defaultRange: .y5,
                    referenceLines: [ChartRefLine(value: 0.0, label: "0% 倒挂分界", color: theme.rawRed)],
                    height: 195, showIndicators: true, chartTitle: "中美 10Y 利差"
                )
            }.radarCard()
        }

        VStack(alignment: .leading, spacing: 10) {
            Text("中国 10Y 国债收益率 & 10Y-2Y 利差").font(.system(size: 15, weight: .bold)).foregroundStyle(theme.ink)
            DualSeriesChart(nameA: "中债10Y", seriesA: cn.bondCn10.series, colorA: theme.blue, nameB: "10Y-2Y利差", seriesB: cn.bondSpread.series, colorB: theme.teal, unit: "%", digits: 2, defaultRange: .y3, height: 190)
        }.radarCard()
    }

    // MARK: - 3. 美债收益率全结构 + TIPS + 美国国债 + 美联储 35 年周期

    @ViewBuilder
    private func usRatesAndFedSection(_ us: USMacroPack, _ fed: FedPack) -> some View {
        if !us.tipsCurve.isEmpty {
            VStack(alignment: .leading, spacing: 9) {
                SectionHeaderRow(title: "美国 TIPS 实际收益率期限结构", trailing: "点任意期限看曲线分析")
                HStack(spacing: 7) {
                    ForEach(us.tipsCurve) { node in
                        Button {
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                            drillTarget = .tipsCurve(selectedTerm: node.term)
                        } label: {
                            VStack(spacing: 4) {
                                Text(node.term).font(.system(size: 10.5, weight: .semibold, design: .monospaced)).foregroundStyle(theme.inkMuted)
                                Text("\(Fmt.num(node.yield, digits: 2))%").font(.system(size: 13.5, weight: .bold, design: .monospaced)).foregroundStyle(theme.accent)
                            }.frame(maxWidth: .infinity).padding(.vertical, 9)
                            .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(theme.cardSecondary.opacity(0.85)))
                        }.buttonStyle(ScalePressStyle())
                    }
                }.radarCard(padding: 12)
            }
        }

        VStack(alignment: .leading, spacing: 10) {
            Text("美国 10Y 实际利率 (TIPS)").font(.system(size: 15.5, weight: .bold)).foregroundStyle(theme.ink)
            InteractiveSeriesChart(
                points: us.realYield.series, accentColor: theme.rawRed, unit: "%", digits: 2, defaultRange: .y5,
                referenceLines: [ChartRefLine(value: 0.0, label: "0% 零利率", color: theme.inkMuted), ChartRefLine(value: 2.0, label: "2.0% 高压线", color: theme.accent)],
                height: 210, showIndicators: true, chartTitle: "美国 10Y TIPS"
            )
        }.radarCard()

        VStack(alignment: .leading, spacing: 10) {
            Text("美债 10Y vs 2Y 名义收益率曲线").font(.system(size: 15.5, weight: .bold)).foregroundStyle(theme.ink)
            DualSeriesChart(nameA: "美债10Y", seriesA: us.us10.series, colorA: theme.rawRed, nameB: "美债2Y", seriesB: us.us2.series, colorB: theme.blue, unit: "%", digits: 2, defaultRange: .y3, height: 195)
        }.radarCard()

        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("美国联邦总国债规模").font(.system(size: 15, weight: .bold)).foregroundStyle(theme.ink)
                Spacer()
                Button {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    drillTarget = .metric(MetricDrillData(
                        title: "美国联邦国债年化利息支出", subtitle: "高利率下财政付息压力演进（十亿美元/年）",
                        series: us.interest.series, unit: "B$", digits: 0, colorKey: "upRed", isStep: false, refLines: [],
                        formula: "FRED: A091RC1Q027SBEA 联邦利息支出年化值",
                        insight: "利息支出突破万亿美元大关会形成「财政主导」约束，倒逼长期实际利率上限与美元信用重估（利好黄金）。",
                        linkedAssetId: "gold"
                    ))
                } label: {
                    HStack(spacing: 3) {
                        Text("年化利息 $\(Fmt.num(us.interest.series.last?.value, digits: 0))B")
                        Image(systemName: "arrow.up.right").font(.system(size: 9.5, weight: .bold))
                    }.font(.system(size: 11.5, weight: .bold, design: .monospaced)).foregroundStyle(theme.rawRed)
                }
            }
            InteractiveSeriesChart(points: us.debt.series, accentColor: theme.accent, unit: "T$", digits: 2, defaultRange: .y5, height: 185)
        }.radarCard()

        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("美联储基金目标利率上限 (35年周期)").font(.system(size: 12.5, weight: .medium)).foregroundStyle(theme.inkMuted)
                    Text("\(Fmt.num(fed.series.last?.value, digits: 2))%").font(.system(size: 30, weight: .bold, design: .monospaced)).foregroundStyle(theme.ink)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 4) {
                    Label("上次 \(fed.lastMeeting)", systemImage: "calendar").font(.system(size: 11, design: .monospaced)).foregroundStyle(theme.inkSecondary)
                    Label("下次 \(fed.nextMeeting)", systemImage: "clock.badge.exclamationmark").font(.system(size: 11, weight: .semibold, design: .monospaced)).foregroundStyle(theme.accent)
                }
            }
            InteractiveSeriesChart(points: fed.series, accentColor: theme.accent, unit: "%", digits: 2, defaultRange: .all, isStep: true, height: 210)
        }.radarCard(highlight: true)

        SectionHeaderRow(title: "美联储历史政策拐点档案", trailing: "点任意拐点看历史档案")

        VStack(spacing: 9) {
            ForEach(fed.turns.reversed()) { turn in
                let isCut = turn.change < 0
                Button {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    drillTarget = .fedTurn(turn: turn, allTurns: fed.turns)
                } label: {
                    HStack(alignment: .top, spacing: 12) {
                        Circle().fill(isCut ? theme.rawGreen : theme.rawRed).frame(width: 10, height: 10).padding(.top, 5)
                        VStack(alignment: .leading, spacing: 5) {
                            HStack {
                                Text(turn.date).font(.system(size: 13, weight: .bold, design: .monospaced)).foregroundStyle(theme.ink)
                                DeltaPill(text: "\(turn.change > 0 ? "加息 +" : "降息 ")\(Int(turn.change))bp", direction: isCut ? -1 : 1)
                                Spacer()
                                Text("至 \(turn.level)%").font(.system(size: 12.5, weight: .semibold, design: .monospaced)).foregroundStyle(theme.inkSecondary)
                                Image(systemName: "chevron.right").font(.system(size: 9.5, weight: .semibold)).foregroundStyle(theme.inkMuted.opacity(0.6))
                            }
                            Text(turn.reason).font(.system(size: 13)).lineSpacing(3).foregroundStyle(theme.inkSecondary).multilineTextAlignment(.leading)
                        }
                    }.radarCard(padding: 13)
                }.buttonStyle(ScalePressStyle())
            }
        }
    }

    // MARK: - 4. 量化投研工坊总控台（周期时钟 + 组合回测 + 定投 + 信号雷达 + 24章投研手册）

    @ViewBuilder
    private func quantHubSection(_ q: QuantPack?) -> some View {
        if let rs = q?.regimeStats {
            NavigationLink { MacroClockView() } label: {
                VStack(alignment: .leading, spacing: 9) {
                    HStack {
                        Text("当前宏观象限：\(rs.currentRegime)").font(.system(size: 16, weight: .bold)).foregroundStyle(theme.accent)
                        Spacer()
                        Label("看60日胜率表", systemImage: "chevron.right").font(.system(size: 11.5, weight: .semibold)).foregroundStyle(theme.inkMuted)
                    }
                    Text(rs.advice).font(.system(size: 13)).lineSpacing(3.5).foregroundStyle(theme.inkSecondary)
                }.radarCard(highlight: true)
            }.buttonStyle(ScalePressStyle())
        }

        VStack(spacing: 11) {
            NavigationLink { StockScreenerView() } label: {
                hubRow(icon: "line.3.horizontal.decrease.circle.fill", title: "全市场 5,500+ A股与 2,100 基金选股器", desc: "离线 SQLite 毫秒直查：7 大师价值/成长策略筛选，全量支持日 K 线与基本面解剖", color: theme.upRed)
            }.buttonStyle(ScalePressStyle())

            NavigationLink { GlobalFlagshipsView() } label: {
                hubRow(icon: "globe.asia.australia.fill", title: "全球 400+ 旗舰龙头 10–16 年 K 线库", desc: "A股160龙头 + 美股130巨头 + 港股50旗舰 + 60ETF + 18商品外汇离线百万根真K线", color: theme.blue)
            }.buttonStyle(ScalePressStyle())

            NavigationLink { StrategyBacktestView() } label: {
                hubRow(icon: "waveform.path.ecg", title: "单标的量化交易策略回测工坊", desc: "双均线 / RSI均值回归 / MACD金叉 / 海龟20-10突破逐日撮合 + 逐笔历史交割单", color: theme.accent)
            }.buttonStyle(ScalePressStyle())

            NavigationLink { PortfolioLedgerView() } label: {
                hubRow(icon: "briefcase.fill", title: "多币种实盘持仓与盈亏记账本", desc: "自由录入中美港 ETF 与个股持仓，按实时离岸汇率自动汇总总市值与盈亏分布", color: theme.rawGreen)
            }.buttonStyle(ScalePressStyle())

            NavigationLink { WallStreetCalculatorsView() } label: {
                hubRow(icon: "function", title: "华尔街 6 合 1 机构金融计算器套件", desc: "DCF 现金流估值敏感性矩阵 · 期权 Black-Scholes 五大 Greeks · 凯利公式 · 债券久期 · FIRE", color: theme.purple)
            }.buttonStyle(ScalePressStyle())

            NavigationLink { CrisisMuseumView() } label: {
                hubRow(icon: "building.columns.fill", title: "全球 30 大历史金融危机博物馆 (1929–2026)", desc: "复盘大萧条、70s滞胀、08次贷、15股灾、20熔断、22加息与924反转的股债金汇规律", color: theme.rawRed)
            }.buttonStyle(ScalePressStyle())

            NavigationLink { MacroCalendarView() } label: {
                hubRow(icon: "calendar.day.timeline.left", title: "全球央行与宏观经济重大事件日历", desc: "28 项中美欧日核心宏观催化剂（FOMC/非农/CPI/LPR/PMI/BOJ）解读与资产直连", color: theme.teal)
            }.buttonStyle(ScalePressStyle())

            NavigationLink { PortfolioLabView() } label: {
                hubRow(icon: "chart.pie.fill", title: "华尔街组合回测与宏观压力测试", desc: "桥水全天候 / 60-40 / 杠铃策略真实历史净值、水下回撤与 5 大极端宏观冲击测试", color: theme.accent)
            }.buttonStyle(ScalePressStyle())

            NavigationLink { SignalScannerView() } label: {
                hubRow(icon: "dot.radiowaves.left.and.right", title: "全市场 39 资产量化信号扫描雷达", desc: "自动识别多头突破、MACD金叉、RSI超卖黄金坑，实时排序 20日动量与夏普比率", color: theme.orange)
            }.buttonStyle(ScalePressStyle())

            NavigationLink { DCASimulatorView() } label: {
                hubRow(icon: "calendar.badge.clock", title: "10 年指数估值智能定投模拟器", desc: "基于无未来函数历史 PE 分位，实测低估倍投 vs 普通等额定投的超额复利", color: theme.rawGreen)
            }.buttonStyle(ScalePressStyle())

            NavigationLink { MacroClockView() } label: {
                hubRow(icon: "dial.high.fill", title: "GLI × CLI 流动性四象限周期时钟", desc: "2021–2026 真实历史同象限大类资产未来 60 日平均收益与胜率统计", color: theme.blue)
            }.buttonStyle(ScalePressStyle())

            NavigationLink { PlaybookView() } label: {
                hubRow(icon: "book.closed.fill", title: "机构宏观与量化投研百科书库（60 章）", desc: "覆盖流动性、股票估值DCF/PB-ROE、市场微观、债券久期、量化策略与行为金融全体系", color: theme.purple)
            }.buttonStyle(ScalePressStyle())
        }
    }

    private func hubRow(icon: String, title: String, desc: String, color: Color) -> some View {
        HStack(spacing: 13) {
            ZStack {
                RoundedRectangle(cornerRadius: 13, style: .continuous).fill(color.opacity(0.16)).frame(width: 46, height: 46)
                Image(systemName: icon).font(.system(size: 19, weight: .bold)).foregroundStyle(color)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.system(size: 14.5, weight: .bold)).foregroundStyle(theme.ink)
                Text(desc).font(.system(size: 11.5)).lineSpacing(2.5).foregroundStyle(theme.inkMuted)
            }
            Spacer(minLength: 4)
            Image(systemName: "chevron.right").font(.system(size: 12, weight: .semibold)).foregroundStyle(theme.inkMuted)
        }.radarCard(padding: 14)
    }

    private func legendDot(_ label: String, _ col: Color) -> some View {
        HStack(spacing: 4) {
            RoundedRectangle(cornerRadius: 3).fill(col).frame(width: 10, height: 10)
            Text(label).font(.system(size: 10.5, weight: .medium)).foregroundStyle(theme.inkMuted)
        }
    }

    private func zoneChip(_ key: String, _ title: String, _ col: Color) -> some View {
        let active = evaZone == key
        return Button {
            UISelectionFeedbackGenerator().selectionChanged()
            withAnimation(.spring(response: 0.28, dampingFraction: 0.8)) { evaZone = key }
        } label: {
            Text(title).font(.system(size: 11.5, weight: .bold))
                .foregroundStyle(active ? theme.onAccent : theme.inkSecondary)
                .frame(maxWidth: .infinity).padding(.vertical, 7)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(active ? col : theme.cardSecondary))
        }
    }

    private func evaCol(_ l: String, _ v: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(l).font(.system(size: 10)).foregroundStyle(theme.inkMuted)
            Text(v).font(.system(size: 12.5, weight: .bold, design: .monospaced)).foregroundStyle(theme.ink)
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
}
