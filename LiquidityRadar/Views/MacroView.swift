import SwiftUI
import UIKit

/// Tab 5: 核心指数估值与高级筛选 + 中国实体经济(PMI/CPI/PPI/LPR/SHIBOR/GDP/社融贷款/ERP) + 美债与美联储35年 + 量化投研工作台
struct MacroView: View {
    @EnvironmentObject private var store: MarketStore
    @EnvironmentObject private var router: AppRouter
    @Environment(\.radarTheme) private var theme
    @Binding var activeSheet: ActiveProSheet?

    @State private var segment: Int = 0 // 0=63估值, 1=中国经济, 2=美债联储, 3=量化投研
    @State private var evaViewMode: Int = 0
    @State private var evaZone: String = "all"
    @State private var evaTopGroup: IndexTopGroup = .all
    @State private var evaCategory: IndexAssetCategory = .all
    @State private var evaSort: Int = 0
    @State private var query: String = ""
    // 高级估值筛选面板状态
    @State private var showEvaFilter: Bool = false
    @State private var evaMaxPePct: Double = 100
    @State private var evaMinDiv: Double = 0
    @State private var evaMinRoe: Double = 0
    @State private var evaOnlyWithChart: Bool = false
    @State private var fedTurnFilter: Int = 0 // 0=全部, 1=加息, 2=降息

    private var activeEvaFilterCount: Int {
        (evaZone != "all" ? 1 : 0) + (evaTopGroup != .all ? 1 : 0) + (evaCategory != .all ? 1 : 0) + (evaMaxPePct < 99.5 ? 1 : 0) + (evaMinDiv > 0.1 ? 1 : 0) + (evaMinRoe > 0.1 ? 1 : 0) + (evaOnlyWithChart ? 1 : 0)
    }

    var body: some View {
        Group {
            if let d = store.data {
                ScrollView(.vertical, showsIndicators: true) {
                    VStack(alignment: .leading, spacing: 14) {
                        FluidSegmentedBar(
                            options: [(0, "\(d.eva.items.count) 估值"), (1, "中国经济"), (2, "美债联储"), (3, "投研工坊")],
                            selection: $segment
                        )

                        if segment == 0 {
                            valuationSection(d.eva)
                        } else if segment == 1 {
                            chinaEconomySection(d.cnEconomy, d.cnMacro)
                        } else if segment == 2 {
                            usRatesAndFedSection(d.usMacro, d.fed, d.netLiquidity)
                        } else {
                            quantHubSection(d.quant)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                    .padding(.bottom, 118)
                }
                .scrollDismissesKeyboard(.interactively)
                .refreshable { await store.refreshAll(silent: false) }
            } else {
                RadarLoadingSkeletonView(rows: 5, message: "加载宏观估值与机构工作台…").padding(16)
            }
        }
        .background(AmbientCanvasBackground())
        .navigationTitle("宏观与投研")
        .navigationBarTitleDisplayMode(.large)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                RadarToolbarControls(activeSheet: $activeSheet)
            }
        }
        .sheet(isPresented: $showEvaFilter) {
            evaFilterSheet
                .environment(\.radarTheme, theme)
                .preferredColorScheme(theme.colorScheme)
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
                .liquidGlassSheetBackdrop()
        }
    }

    private func resetEvaFilters() {
        evaZone = "all"; evaTopGroup = .all; evaCategory = .all; evaMaxPePct = 100; evaMinDiv = 0; evaMinRoe = 0; evaOnlyWithChart = false; query = ""
    }

    // MARK: - 1. 核心主流指数估值分类矩阵（宽基 / 行业主题 / 红利策略 / 港股海外）+ 全市场温度计与四象限组合

    private func filteredEvaReports(_ eva: EvaPack) -> [ComprehensiveValuationReport] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let allReports = ValuationDCAEngine.analyzeAll(eva: eva, snapshot: store.data)
        let base = allReports.filter { rep in
            let it = rep.item
            let prof = rep.profile
            return (evaZone == "all" || it.zone == evaZone) &&
                  (evaTopGroup == .all || prof.category.topGroup == evaTopGroup) &&
                  (evaCategory == .all || prof.category == evaCategory) &&
                  it.pePct <= evaMaxPePct &&
                  it.div >= evaMinDiv &&
                  it.roe >= evaMinRoe &&
                  (!evaOnlyWithChart || eva.peHist[it.code] != nil) &&
                  (q.isEmpty || PinyinHelper.matches(query: q, name: it.name, code: it.code) || prof.category.rawValue.lowercased().contains(q) || prof.category.topGroup.rawValue.lowercased().contains(q))
        }
        switch evaSort {
        case 1: return base.sorted { $0.totalScore > $1.totalScore }
        case 2: return base.sorted { $0.bogle.totalExpectedPct > $1.bogle.totalExpectedPct }
        case 3: return base.sorted { ($0.hasPeDistortion ? 101.0 : $0.item.pePct) < ($1.hasPeDistortion ? 101.0 : $1.item.pePct) }
        case 4: return base.sorted { $0.item.pbPct < $1.item.pbPct }
        case 5: return base.sorted { $0.item.div > $1.item.div }
        case 6: return base.sorted { $0.item.roe > $1.item.roe }
        default: return base.sorted { $0.temperature < $1.temperature }
        }
    }

    private func stageTint(_ stage: DCATempStage) -> Color {
        switch stage.tone {
        case 2:  return theme.rawGreen
        case 1:  return theme.teal
        case 0:  return theme.accent
        case -1: return theme.orange
        default: return theme.rawRed
        }
    }

    @ViewBuilder
    private func valuationSection(_ eva: EvaPack) -> some View {
        let list = filteredEvaReports(eva)
        let lowCnt = eva.items.filter { $0.zone == "low" }.count
        let midCnt = eva.items.filter { $0.zone == "mid" }.count
        let highCnt = eva.items.filter { $0.zone == "high" }.count

        // 1) 全市场指数估值温度计 + 四象限黄金定投组合生成器
        MarketValuationPulseAndComboCard(
            eva: eva,
            snapshot: store.data,
            onOpenIndex: { code in router.push(.valuationDetail(code: code)) },
            onOpenPortfolioDCA: { router.push(.dcaSimulator(initialCode: "PORTFOLIO")) }
        )

        // 1.5) 我的持久化定投作战计划与每期打卡账本
        MyDCAExecutionPlanCard(eva: eva, snapshot: store.data) { code in
            router.push(.valuationDetail(code: code))
        }

        // 2) 10 年智能定投回测实验室入口
        Button { router.push(.dcaSimulator(initialCode: "SH000300")) } label: {
            HStack(spacing: 11) {
                ZStack {
                    RoundedRectangle(cornerRadius: 11, style: .continuous).fill(theme.rawGreen.opacity(0.16)).frame(width: 40, height: 40)
                    Image(systemName: "calendar.badge.clock").font(.system(size: 17, weight: .bold)).foregroundStyle(theme.rawGreen)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text("指数估值智能定投实验室 · 微笑曲线与组合回测").font(.system(size: 14, weight: .bold)).foregroundStyle(theme.ink)
                    Text("7 大机构定投策略 · 四象限组合再平衡 · 微笑曲线与滚动胜率").font(.system(size: 11)).foregroundStyle(theme.inkMuted)
                }
                Spacer()
                Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold)).foregroundStyle(theme.inkMuted)
            }.radarCard(padding: 12)
        }.buttonStyle(ScalePressStyle())

        // 3) 搜索与高级筛选栏
        HStack(spacing: 8) {
            HStack(spacing: 7) {
                Image(systemName: "magnifyingglass").font(.system(size: 13)).foregroundStyle(theme.inkMuted)
                TextField("搜核心指数/类别（如 沪深300、北证50、中证A500）", text: $query)
                    .font(.system(size: 13)).foregroundStyle(theme.ink).autocorrectionDisabled()
                if !query.isEmpty { Button { query = "" } label: { Image(systemName: "xmark.circle.fill").font(.system(size: 14)).foregroundStyle(theme.inkMuted) } }
            }
            .padding(.horizontal, 11).padding(.vertical, 9.5)
            .liquidGlassInset(cornerRadius: 12)

            FilterTriggerButton(title: "筛选", activeCount: activeEvaFilterCount) { showEvaFilter = true }
        }

        ActiveFilterChipsBar(
            chips: [
                evaCategory != .all ? ActiveFilterChip(id: "cat", label: evaCategory.rawValue) { evaCategory = .all } : nil,
                evaMaxPePct < 99.5 ? ActiveFilterChip(id: "pe", label: "PE分位≤\(Int(evaMaxPePct))%") { evaMaxPePct = 100 } : nil,
                evaMinDiv > 0.1 ? ActiveFilterChip(id: "div", label: "股息≥\(Fmt.num(evaMinDiv, digits: 1))%") { evaMinDiv = 0 } : nil,
                evaMinRoe > 0.1 ? ActiveFilterChip(id: "roe", label: "ROE≥\(Int(evaMinRoe))%") { evaMinRoe = 0 } : nil,
                evaOnlyWithChart ? ActiveFilterChip(id: "ch", label: "仅含10年PE曲线") { evaOnlyWithChart = false } : nil
            ].compactMap { $0 }
        ) { resetEvaFilters() }

        // 4) 一级大类规范分组（宽基指数 / 行业主题 / 红利策略 / 港股海外）+ 二级细分标签
        FluidSegmentedBar(
            options: IndexTopGroup.allCases.map { ($0, $0.rawValue) },
            selection: $evaTopGroup
        )

        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                let subCats = IndexAssetCategory.allCases.filter { cat in
                    cat == .all || evaTopGroup == .all || cat.topGroup == evaTopGroup
                }
                ForEach(subCats) { cat in
                    let active = evaCategory == cat
                    Button {
                        RadarHaptics.selection()
                        evaCategory = cat
                    } label: {
                        Text(cat.rawValue)
                            .font(.system(size: 11.5, weight: active ? .bold : .medium))
                            .foregroundStyle(active ? theme.onAccent : theme.inkSecondary)
                            .padding(.horizontal, 11).padding(.vertical, 6)
                            .background(Capsule().fill(active ? theme.blue : theme.cardSecondary))
                    }.buttonStyle(.plain)
                }
            }
        }

        HStack(spacing: 8) {
            FluidSegmentedBar(options: [(0, "温度矩阵"), (1, "定投详表")], selection: $evaViewMode)
            Menu {
                Button("综合温度（低→高 · 推荐）") { evaSort = 0 }
                Button("定投吸引力（高→低）") { evaSort = 1 }
                Button("博格隐含年化（高→低）") { evaSort = 2 }
                Button("PE 分位（低→高）") { evaSort = 3 }
                Button("PB 分位（低→高）") { evaSort = 4 }
                Button("股息率（高→低）") { evaSort = 5 }
                Button("ROE 盈利能力（高→低）") { evaSort = 6 }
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
                    legendDot("<15° 冰点", theme.rawGreen.opacity(0.85))
                    legendDot("15-30° 低估", theme.teal.opacity(0.75))
                    legendDot("30-65° 适中", theme.accent.opacity(0.65))
                    legendDot("65-80° 偏高", theme.orange.opacity(0.75))
                    legendDot(">80° 过热", theme.rawRed.opacity(0.9))
                }
            }
        }

        Text("命中 \(list.count) / \(eva.items.count) 只 · 日期 \(eva.date) · 点入查看 6 档定投纪律与实盘 ETF")
            .font(.system(size: 11, design: .monospaced)).foregroundStyle(theme.inkMuted)

        if list.isEmpty {
            RadarEmptyStateView(
                icon: "gauge.with.dots.needle.0percent",
                title: "没有符合条件的估值指数",
                message: "当前估值筛选条件较为严格，可放宽资产大类、PE 分位、股息率或 ROE 阈值。",
                primaryTitle: "重置全部估值筛选",
                primaryAction: { resetEvaFilters() }
            )
        } else if evaTopGroup == .all && evaCategory == .all && query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            // 按「宽基指数 / 行业主题 / 红利策略 / 港股海外」四大类分组展示，结构一目了然
            let groups: [IndexTopGroup] = [.broad, .sector, .strategy, .overseas]
            ForEach(groups) { grp in
                let sub = list.filter { $0.profile.category.topGroup == grp }
                if !sub.isEmpty {
                    SectionHeaderRow(title: "\(grp.rawValue) (\(sub.count))", trailing: evaViewMode == 0 ? "温度矩阵" : "定投详表")
                    if evaViewMode == 0 {
                        let cols = [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)]
                        LazyVGrid(columns: cols, spacing: 8) {
                            ForEach(sub, id: \.item.code) { rep in
                                evaMatrixTile(rep: rep, hasChart: eva.peHist[rep.item.code] != nil)
                            }
                        }
                    } else {
                        LazyVStack(spacing: 9) {
                            ForEach(sub, id: \.item.code) { rep in
                                evaDetailedRow(rep: rep, hasChart: eva.peHist[rep.item.code] != nil)
                            }
                        }
                    }
                }
            }
        } else if evaViewMode == 0 {
            let cols = [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)]
            LazyVGrid(columns: cols, spacing: 8) {
                ForEach(list, id: \.item.code) { rep in
                    evaMatrixTile(rep: rep, hasChart: eva.peHist[rep.item.code] != nil)
                }
            }
        } else {
            LazyVStack(spacing: 9) {
                ForEach(list, id: \.item.code) { rep in
                    evaDetailedRow(rep: rep, hasChart: eva.peHist[rep.item.code] != nil)
                }
            }
        }
    }

    private func evaMatrixTile(rep: ComprehensiveValuationReport, hasChart: Bool) -> some View {
        let item = rep.item
        let zc = stageTint(rep.stage)
        let badgeTxt = rep.hasPeDistortion ? "失真" : (rep.baseMultiplier <= 0.01 ? "止盈" : "\(Fmt.num(rep.baseMultiplier, digits: 1))×")
        return Button { router.push(.valuationDetail(code: item.code)) } label: {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 3) {
                    Text(item.name).font(.system(size: 11.8, weight: .bold)).foregroundStyle(theme.ink).lineLimit(1).minimumScaleFactor(0.75)
                    Spacer(minLength: 0)
                    if hasChart { Image(systemName: "chart.xyaxis.line").font(.system(size: 8.5, weight: .bold)).foregroundStyle(zc) }
                }
                HStack(alignment: .firstTextBaseline, spacing: 3) {
                    Text("\(Fmt.num(rep.temperature, digits: 0))°")
                        .font(.system(size: 17.5, weight: .heavy, design: .monospaced)).monospacedDigit().foregroundStyle(zc)
                    Spacer(minLength: 0)
                    Text(badgeTxt)
                        .font(.system(size: 9.5, weight: .heavy, design: .monospaced))
                        .foregroundStyle(rep.hasPeDistortion ? theme.orange : zc)
                        .padding(.horizontal, 5).padding(.vertical, 1.5)
                        .background(Capsule().fill((rep.hasPeDistortion ? theme.orange : zc).opacity(0.16)))
                }
                HStack {
                    Text(rep.hasPeDistortion ? "PB \(Fmt.num(item.pb, digits: 2))" : "PE \(Fmt.num(item.pe, digits: 1))")
                    Spacer()
                    Text("息\(Fmt.num(item.div, digits: 1))%")
                }
                .font(.system(size: 9.3, design: .monospaced)).foregroundStyle(theme.inkSecondary).lineLimit(1)
            }
            .padding(9).frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(theme.heatmapFill(pePct: rep.temperature))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(zc.opacity(0.32), lineWidth: 0.9)))
        }.buttonStyle(ScalePressStyle())
    }

    private func evaDetailedRow(rep: ComprehensiveValuationReport, hasChart: Bool) -> some View {
        let item = rep.item
        let zc = stageTint(rep.stage)
        return Button { router.push(.valuationDetail(code: item.code)) } label: {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    Text(item.name).font(.system(size: 15, weight: .bold)).foregroundStyle(theme.ink).lineLimit(1)
                    if hasChart { Image(systemName: "chart.xyaxis.line").font(.system(size: 10)).foregroundStyle(theme.accent) }
                    Text(rep.profile.category.rawValue)
                        .font(.system(size: 9.5, weight: .semibold)).foregroundStyle(theme.inkMuted)
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(Capsule().fill(theme.cardSecondary))
                    Spacer()
                    Text("\(Fmt.num(rep.temperature, digits: 1))° · \(rep.stage.title)")
                        .font(.system(size: 10.5, weight: .bold)).foregroundStyle(zc)
                        .padding(.horizontal, 7).padding(.vertical, 3)
                        .background(Capsule().fill(zc.opacity(0.14)))
                    Text(rep.hasPeDistortion ? "PE失真" : (rep.baseMultiplier <= 0.01 ? "止盈" : "\(Fmt.num(rep.baseMultiplier, digits: 1))×投"))
                        .font(.system(size: 10.5, weight: .heavy, design: .monospaced))
                        .foregroundStyle(theme.onAccent)
                        .padding(.horizontal, 7).padding(.vertical, 3)
                        .background(Capsule().fill(rep.hasPeDistortion ? theme.orange : zc))
                }
                HStack(spacing: 0) {
                    evaCol("PE", rep.hasPeDistortion ? "失真" : Fmt.num(item.pe, digits: 1))
                    evaCol("PB", Fmt.num(item.pb, digits: 2))
                    evaCol("ROE", "\(Fmt.num(item.roe, digits: 1))%")
                    evaCol("股息", "\(Fmt.num(item.div, digits: 2))%")
                    evaCol("隐含年化", "\(Fmt.num(rep.bogle.totalExpectedPct, digits: 1))%")
                }
                HStack(spacing: 10) {
                    HStack(spacing: 5) {
                        Text("PE分位").font(.system(size: 10)).foregroundStyle(theme.inkMuted)
                        ProgressBarSlim(ratio: (rep.hasPeDistortion ? 0 : item.pePct) / 100.0, color: zc).frame(height: 5)
                        Text(rep.hasPeDistortion ? "—" : "\(Int(item.pePct))%").font(.system(size: 10.5, weight: .bold, design: .monospaced)).foregroundStyle(zc).frame(width: 32, alignment: .trailing)
                    }
                    HStack(spacing: 5) {
                        Text("PB分位").font(.system(size: 10)).foregroundStyle(theme.inkMuted)
                        ProgressBarSlim(ratio: item.pbPct / 100.0, color: theme.blue).frame(height: 5)
                        Text("\(Int(item.pbPct))%").font(.system(size: 10.5, weight: .bold, design: .monospaced)).foregroundStyle(theme.blue).frame(width: 32, alignment: .trailing)
                    }
                }
            }.radarCard(padding: 13)
        }.buttonStyle(ScalePressStyle())
    }

    private var evaFilterSheet: some View {
        NavigationStack {
            ScrollView(.vertical, showsIndicators: true) {
                VStack(alignment: .leading, spacing: 14) {
                    VStack(alignment: .leading, spacing: 11) {
                        VStack(spacing: 3) {
                            HStack { Text("PE 历史分位上限").font(.system(size: 13, weight: .bold)); Spacer(); Text("≤ \(Int(evaMaxPePct))%").font(.system(size: 13, weight: .bold, design: .monospaced)).foregroundStyle(theme.accent) }
                            Slider(value: $evaMaxPePct, in: 10...100, step: 5).tint(theme.accent)
                        }
                        VStack(spacing: 3) {
                            HStack { Text("最低股息率要求").font(.system(size: 13, weight: .bold)); Spacer(); Text("≥ \(Fmt.num(evaMinDiv, digits: 1))%").font(.system(size: 13, weight: .bold, design: .monospaced)).foregroundStyle(theme.rawGreen) }
                            Slider(value: $evaMinDiv, in: 0...6, step: 0.5).tint(theme.rawGreen)
                        }
                        VStack(spacing: 3) {
                            HStack { Text("最低 ROE 盈利能力").font(.system(size: 13, weight: .bold)); Spacer(); Text("≥ \(Int(evaMinRoe))%").font(.system(size: 13, weight: .bold, design: .monospaced)).foregroundStyle(theme.blue) }
                            Slider(value: $evaMinRoe, in: 0...20, step: 2).tint(theme.blue)
                        }
                        Toggle("仅显示含 10 年 PE/PB 历史通道曲线的指数", isOn: $evaOnlyWithChart).font(.system(size: 13, weight: .semibold)).tint(theme.accent)
                    }.radarCard()

                    HStack(spacing: 10) {
                        Button("重置全部") { resetEvaFilters() }
                            .font(.system(size: 14, weight: .bold)).foregroundStyle(theme.inkSecondary)
                            .frame(maxWidth: .infinity).padding(.vertical, 12).background(RoundedRectangle(cornerRadius: 12).fill(theme.cardSecondary))
                        Button("应用筛选") { showEvaFilter = false }
                            .font(.system(size: 14, weight: .bold)).foregroundStyle(theme.onAccent)
                            .frame(maxWidth: .infinity).padding(.vertical, 12).background(RoundedRectangle(cornerRadius: 12).fill(theme.accent))
                    }
                }.padding(16)
            }
            .background(AmbientCanvasBackground())
            .navigationTitle("核心指数估值高级筛选")
            .navigationBarTitleDisplayMode(.inline)
        }
    }

    // MARK: - 2. 中国实体经济（PMI / CPI-PPI / LPR / GDP / SHIBOR / 新增贷款 / 股债ERP / 中美利差）

    @ViewBuilder
    private func chinaEconomySection(_ ec: CNEconomyPack?, _ cn: CNMacroPack) -> some View {
        if let ec = ec {
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                Button {
                    router.presentSheet(.drillDown(.metric(MetricDrillData(
                        title: "中国官方制造业 PMI", subtitle: "国家统计局月度采购经理指数（72 个月完整序列）",
                        series: ec.pmiMfg, unit: "", digits: 1, colorKey: "gold", isStep: false,
                        refLines: [ChartRefLine(value: 50.0, label: "50 荣枯线", color: theme.rawRed)],
                        formula: "新订单(30%) + 生产(25%) + 从业(20%) + 配送(15%) + 库存(10%)",
                        insight: "50.0 为景气荣枯线，连续站上 50 代表工业主动补库存与企业盈利预期修复。",
                        linkedAssetId: "hs300"
                    ))))
                } label: { StatTile(title: "制造业 PMI", value: Fmt.num(ec.pmiMfg.last?.value, digits: 1), suffix: ((ec.pmiMfg.last?.value ?? 50) >= 50 ? "扩张" : "收缩"), showChevron: true) }.buttonStyle(ScalePressStyle())

                Button {
                    router.presentSheet(.drillDown(.metric(MetricDrillData(
                        title: "中国 CPI 同比通胀", subtitle: "居民消费价格指数同比涨幅（% · 72 个月）",
                        series: ec.cpiYoy, unit: "%", digits: 1, colorKey: "upRed", isStep: false,
                        refLines: [ChartRefLine(value: 0.0, label: "0% 零线", color: theme.inkMuted)],
                        formula: "国家统计局月度 CPI 同比增速",
                        insight: "温和通胀（1%–3%）最利于消费与核心资产盈利扩张；低通胀环境给央行留足降息空间。",
                        linkedAssetId: nil
                    ))))
                } label: { StatTile(title: "中国 CPI 同比", value: Fmt.signed(ec.cpiYoy.last?.value, digits: 1), suffix: "%", showChevron: true) }.buttonStyle(ScalePressStyle())

                Button {
                    router.presentSheet(.drillDown(.metric(MetricDrillData(
                        title: "中国 PPI 同比通胀", subtitle: "工业生产者出厂价格同比（% · 72 个月）",
                        series: ec.ppiYoy, unit: "%", digits: 1, colorKey: "teal", isStep: false,
                        refLines: [ChartRefLine(value: 0.0, label: "0% 零线", color: theme.inkMuted)],
                        formula: "国家统计局月度 PPI 同比增速",
                        insight: "PPI 拐头向上通常领先周期股、铜油大宗商品及工业企业利润增速修复。",
                        linkedAssetId: "copper"
                    ))))
                } label: { StatTile(title: "中国 PPI 同比", value: Fmt.signed(ec.ppiYoy.last?.value, digits: 1), suffix: "%", showChevron: true) }.buttonStyle(ScalePressStyle())

                Button {
                    router.presentSheet(.drillDown(.metric(MetricDrillData(
                        title: "中国 5 年期以上 LPR 报价", subtitle: "房贷与中长期企业贷款定价基准（% · 90 期）",
                        series: ec.lpr5y, unit: "%", digits: 2, colorKey: "purple", isStep: true, refLines: [],
                        formula: "全国银行间同业拆借中心每月 20 日公布 LPR",
                        insight: "5Y LPR 下调直接降低居民房贷与企业中长期融资成本，利好地产链、红利与权益估值。",
                        linkedAssetId: "bondCn10"
                    ))))
                } label: { StatTile(title: "1Y / 5Y LPR", value: "\(Fmt.num(ec.lpr1y.last?.value, digits: 2))/\(Fmt.num(ec.lpr5y.last?.value, digits: 2))", suffix: "%", showChevron: true) }.buttonStyle(ScalePressStyle())

                if let gdp = ec.gdpYoy, !gdp.isEmpty {
                    Button {
                        router.presentSheet(.drillDown(.metric(MetricDrillData(
                            title: "中国 GDP 累计同比增速", subtitle: "国家统计局季度实际 GDP 同比（% · 48 季）",
                            series: gdp, unit: "%", digits: 1, colorKey: "blue", isStep: false,
                            refLines: [ChartRefLine(value: 5.0, label: "5.0% 目标锚", color: theme.accent)],
                            formula: "国家统计局季度 GDP 同比",
                            insight: "GDP 增速决定名义盈利中枢与财政货币政策逆周期发力节奏。",
                            linkedAssetId: "hs300"
                        ))))
                    } label: { StatTile(title: "中国 GDP 同比", value: Fmt.num(gdp.last?.value, digits: 1), suffix: "%", showChevron: true) }.buttonStyle(ScalePressStyle())
                }

                if let shib = ec.shiborOn, !shib.isEmpty {
                    Button {
                        router.presentSheet(.drillDown(.metric(MetricDrillData(
                            title: "SHIBOR 隔夜拆借利率", subtitle: "中国银行间同业隔夜拆借利率（% · 200 日）",
                            series: shib, unit: "%", digits: 3, colorKey: "purple", isStep: false,
                            refLines: [ChartRefLine(value: 1.5, label: "1.5% 锚", color: theme.rawGreen)],
                            formula: "全国银行间同业拆借中心 SHIBOR O/N",
                            insight: "银行间即时资金成本，走低代表央行公开市场呵护充裕。",
                            linkedAssetId: "bondCn10"
                        ))))
                    } label: { StatTile(title: "SHIBOR 隔夜", value: Fmt.num(shib.last?.value, digits: 3), suffix: "%", showChevron: true) }.buttonStyle(ScalePressStyle())
                }

                if let fx = ec.forexReserve, !fx.isEmpty {
                    Button {
                        router.presentSheet(.drillDown(.metric(MetricDrillData(
                            title: "中国官方外汇储备规模", subtitle: "国家外汇管理局月度储备（亿美元 · 10年完整序列）",
                            series: fx, unit: "亿美元", digits: 0, colorKey: "gold", isStep: false,
                            refLines: [ChartRefLine(value: 30000, label: "3万亿美元锚", color: theme.accent)],
                            formula: "国家外汇管理局月度外汇储备余额",
                            insight: "3万亿美元以上构成人民币汇率与跨境资本流动的坚实安全垫，储备回升常伴随外部压力缓释。",
                            linkedAssetId: "usdcnh"
                        ))))
                    } label: { StatTile(title: "中国外汇储备", value: Fmt.num((fx.last?.value ?? 0) / 10000.0, digits: 2), suffix: "万亿$", showChevron: true) }.buttonStyle(ScalePressStyle())
                }

                if let ex = ec.exportYoy, !ex.isEmpty {
                    Button {
                        router.presentSheet(.drillDown(.metric(MetricDrillData(
                            title: "中国美元计价出口同比增速", subtitle: "海关总署月度出口同比（% · 反映外需景气度）",
                            series: ex, unit: "%", digits: 1, colorKey: "teal", isStep: false,
                            refLines: [ChartRefLine(value: 0.0, label: "0% 荣枯线", color: theme.inkMuted)],
                            formula: "海关总署月度美元计价出口同比增速",
                            insight: "出口是出海链、航运、机电与制造业盈利的核心引擎，正增速走强往往驱动工业品与汇率韧性。",
                            linkedAssetId: "hs300"
                        ))))
                    } label: { StatTile(title: "出口同比", value: Fmt.signed(ex.last?.value, digits: 1), suffix: "%", showChevron: true) }.buttonStyle(ScalePressStyle())
                }

                if let ret = ec.retailYoy, !ret.isEmpty {
                    Button {
                        router.presentSheet(.drillDown(.metric(MetricDrillData(
                            title: "社会消费品零售总额同比", subtitle: "国家统计局月度社零同比（% · 内需消费晴雨表）",
                            series: ret, unit: "%", digits: 1, colorKey: "upRed", isStep: false,
                            refLines: [ChartRefLine(value: 5.0, label: "5% 温和扩张", color: theme.rawGreen)],
                            formula: "国家统计局月度社零同比增速",
                            insight: "社零回升直接映射居民消费意愿修复，决定白酒、家电、零售与港股互联网盈利弹性。",
                            linkedAssetId: "hkHSI"
                        ))))
                    } label: { StatTile(title: "社零消费同比", value: Fmt.signed(ret.last?.value, digits: 1), suffix: "%", showChevron: true) }.buttonStyle(ScalePressStyle())
                }

                if let fai = ec.faiYoy, !fai.isEmpty {
                    Button {
                        router.presentSheet(.drillDown(.metric(MetricDrillData(
                            title: "全国固定资产投资累计同比", subtitle: "国家统计局月度固投累计同比（% · 基建/制造/地产三驾马车）",
                            series: fai, unit: "%", digits: 1, colorKey: "blue", isStep: false,
                            refLines: [ChartRefLine(value: 3.0, label: "3% 中枢", color: theme.accent)],
                            formula: "国家统计局固定资产投资（不含农户）累计同比",
                            insight: "固定资产投资映射财政基建托底与制造业资本开支强度，领先黑色系（螺纹/铁矿）与机械景气度。",
                            linkedAssetId: "copper"
                        ))))
                    } label: { StatTile(title: "固投累计同比", value: Fmt.signed(fai.last?.value, digits: 1), suffix: "%", showChevron: true) }.buttonStyle(ScalePressStyle())
                }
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

            if let ex = ec.exportYoy, let im = ec.importYoy, ex.count >= 4, im.count >= 4 {
                VStack(alignment: .leading, spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("中国进出口贸易同比双线（外需 vs 内需）").font(.system(size: 15.5, weight: .bold)).foregroundStyle(theme.ink)
                        Text("海关总署月度美元计价 · 出口看全球制造业，进口看国内补库").font(.system(size: 11)).foregroundStyle(theme.inkMuted)
                    }
                    DualSeriesChart(nameA: "出口同比", seriesA: ex, colorA: theme.teal, nameB: "进口同比", seriesB: im, colorB: theme.orange, unit: "%", digits: 1, defaultRange: .y5, height: 195)
                }.radarCard()
            }

            if let ret = ec.retailYoy, let fai = ec.faiYoy, ret.count >= 4, fai.count >= 4 {
                VStack(alignment: .leading, spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("社会消费品零售 vs 固定资产投资同比").font(.system(size: 15.5, weight: .bold)).foregroundStyle(theme.ink)
                        Text("中国内需双引擎：居民消费弹性与基建/制造业资本开支").font(.system(size: 11)).foregroundStyle(theme.inkMuted)
                    }
                    DualSeriesChart(nameA: "社零消费", seriesA: ret, colorA: theme.rawRed, nameB: "固投累计", seriesB: fai, colorB: theme.blue, unit: "%", digits: 1, defaultRange: .y5, height: 195)
                }.radarCard()
            }

            if let fx = ec.forexReserve, fx.count >= 6 {
                VStack(alignment: .leading, spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("中国官方外汇储备余额（亿美元）").font(.system(size: 15.5, weight: .bold)).foregroundStyle(theme.ink)
                        Text("国际收支与人民币汇率宏观安全垫 · 长期 3 万亿美元锚").font(.system(size: 11)).foregroundStyle(theme.inkMuted)
                    }
                    InteractiveSeriesChart(
                        points: fx, accentColor: theme.accent, unit: "亿$", digits: 0, defaultRange: .y5,
                        referenceLines: [ChartRefLine(value: 30000, label: "3万亿$", color: theme.accent)],
                        height: 185, showIndicators: false, chartTitle: "中国外汇储备"
                    )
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

    // MARK: - 3. 美联储深度研判总控台 + 缩表 QT + 费雪分解 + 美债收益率全结构 + 35 年周期档案

    @ViewBuilder
    private func usRatesAndFedSection(_ us: USMacroPack, _ fed: FedPack, _ netLiq: NetLiquidityPack) -> some View {
        let fedSnap = FedAnalysisEngine.buildSnapshot(us: us, fed: fed, netLiq: netLiq)
        let fedImpacts = FedAnalysisEngine.buildAssetImpacts(snap: fedSnap)

        // 1) 美联储货币政策总控台（目标区间 + FOMC 倒计时 + 实际政策利率 + 2Y隐含定价 + 四维压力计 + 35年阶梯图）
        FedPolicyDashboardCard(fed: fed, snap: fedSnap)

        // 2) 美联储资产负债表 & QT 缩表三驾马车（Fed SOMA / TGA / ON RRP 耗尽监测 / 净流动性双线图）
        FedBalanceSheetQTCard(netLiq: netLiq, snap: fedSnap) {
            router.push(.assetDetail(id: "netLiq"))
        }

        // 3) 美联储政策 → 六大核心资产实时传导矩阵（一键跳转行情）
        FedAssetImpactMatrixCard(impacts: fedImpacts) { assetId in
            router.push(.assetDetail(id: assetId))
        }

        // 4) 美债 10Y 费雪分解（名义 = TIPS 实际利率 + 通胀预期）
        FedFisherDecompositionCard(snap: fedSnap)

        // 5) 美国 TIPS 实际收益率期限结构 + 10Y TIPS + 10Y vs 2Y 名义曲线 + 联邦国债
        if !us.tipsCurve.isEmpty {
            VStack(alignment: .leading, spacing: 9) {
                SectionHeaderRow(title: "美国 TIPS 实际收益率期限结构", trailing: "点任意期限看曲线分析")
                HStack(spacing: 7) {
                    ForEach(us.tipsCurve) { node in
                        Button {
                            router.presentSheet(.drillDown(.tipsCurve(selectedTerm: node.term)))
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
                height: 205, showIndicators: true, chartTitle: "美国 10Y TIPS"
            )
        }.radarCard()

        VStack(alignment: .leading, spacing: 10) {
            Text("美债 10Y vs 2Y 名义收益率曲线").font(.system(size: 15.5, weight: .bold)).foregroundStyle(theme.ink)
            DualSeriesChart(nameA: "美债10Y", seriesA: us.us10.series, colorA: theme.rawRed, nameB: "美债2Y", seriesB: us.us2.series, colorB: theme.blue, unit: "%", digits: 2, defaultRange: .y3, height: 190)
        }.radarCard()

        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("美国联邦总国债规模").font(.system(size: 15, weight: .bold)).foregroundStyle(theme.ink)
                Spacer()
                Button {
                    router.presentSheet(.drillDown(.metric(MetricDrillData(
                        title: "美国联邦国债年化利息支出", subtitle: "高利率下财政付息压力演进（十亿美元/年）",
                        series: us.interest.series, unit: "B$", digits: 0, colorKey: "upRed", isStep: false, refLines: [],
                        formula: "FRED: A091RC1Q027SBEA 联邦利息支出年化值",
                        insight: "利息支出突破万亿美元大关会形成「财政主导」约束，倒逼长期实际利率上限与美元信用重估（利好黄金）。",
                        linkedAssetId: "gold"
                    ))))
                } label: {
                    HStack(spacing: 3) {
                        Text("年化利息 $\(Fmt.num(us.interest.series.last?.value, digits: 0))B")
                        Image(systemName: "arrow.up.right").font(.system(size: 9.5, weight: .bold))
                    }.font(.system(size: 11.5, weight: .bold, design: .monospaced)).foregroundStyle(theme.rawRed)
                }
            }
            InteractiveSeriesChart(points: us.debt.series, accentColor: theme.accent, unit: "T$", digits: 2, defaultRange: .y5, height: 180)
        }.radarCard()

        // 6) 1990–2026 美联储 8 大完整周期复盘
        FedHistoricalCyclesCard()

        // 7) 美联储 vs 全球主要央行利差 + FOMC 决策 5 大看盘风向标
        FedGlobalSpreadAndFOMCCard(
            fedRate: fedSnap.rateUpper,
            onOpenCalendar: { router.push(.macroCalendar(initialRegion: "美国")) },
            onOpenCentralBanks: { router.push(.globalDataHub(initialTab: 0)) }
        )

        // 8) 美联储历史政策拐点档案（支持全部/加息/降息快捷筛选）
        SectionHeaderRow(title: "美联储历史政策拐点档案 (\(fed.turns.count))", trailing: "点任意拐点看复盘")
        FluidSegmentedBar(options: [(0, "全部拐点"), (1, "仅看加息"), (2, "仅看降息")], selection: $fedTurnFilter)

        let reversedTurns: [FedTurn] = {
            let rev = Array(fed.turns.reversed())
            if fedTurnFilter == 1 { return rev.filter { $0.change > 0 } }
            if fedTurnFilter == 2 { return rev.filter { $0.change < 0 } }
            return rev
        }()
        VStack(spacing: 0) {
            ForEach(Array(reversedTurns.enumerated()), id: \.element.id) { idx, turn in
                let isCut = turn.change < 0
                Button {
                    router.presentSheet(.drillDown(.fedTurn(turn: turn, allTurns: fed.turns)))
                } label: {
                    HStack(alignment: .top, spacing: 11) {
                        Circle().fill(isCut ? theme.rawGreen : theme.rawRed).frame(width: 8.5, height: 8.5).padding(.top, 5)
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(spacing: 6) {
                                Text(turn.date).font(.system(size: 13, weight: .bold, design: .monospaced)).foregroundStyle(theme.ink)
                                DeltaPill(text: "\(turn.change > 0 ? "加息 +" : "降息 ")\(Int(turn.change))bp", direction: isCut ? -1 : 1)
                                Spacer()
                                Text("至 \(turn.level)%").font(.system(size: 12, weight: .semibold, design: .monospaced)).foregroundStyle(theme.inkSecondary)
                                Image(systemName: "chevron.right").font(.system(size: 9.5, weight: .semibold)).foregroundStyle(theme.inkMuted.opacity(0.5))
                            }
                            Text(turn.reason).font(.system(size: 12.5)).lineSpacing(2.5).foregroundStyle(theme.inkSecondary).multilineTextAlignment(.leading)
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 12)
                    .contentShape(Rectangle())
                }.buttonStyle(.plain)
                if idx < reversedTurns.count - 1 {
                    Divider().overlay(theme.hairline).padding(.leading, 34)
                }
            }
        }.radarCard(padding: 0)
    }

    // MARK: - 4. 量化投研工坊总控台（iOS 分组玻璃列表 · 全量 Router 路由直达）

    @ViewBuilder
    private func quantHubSection(_ q: QuantPack?) -> some View {
        if let rs = q?.regimeStats {
            Button { router.push(.macroClock(initialRegime: "")) } label: {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("当前宏观象限 · \(rs.currentRegime)").font(.system(size: 15.5, weight: .bold)).foregroundStyle(theme.accent)
                        Spacer()
                        Label("60日胜率", systemImage: "chevron.right").font(.system(size: 11, weight: .semibold)).foregroundStyle(theme.inkMuted)
                    }
                    Text(rs.advice).font(.system(size: 12.5)).lineSpacing(3).foregroundStyle(theme.inkSecondary).multilineTextAlignment(.leading)
                }.radarCard(padding: 14, highlight: true)
            }.buttonStyle(ScalePressStyle())
        }

        SectionHeaderRow(title: "全市场数据终端", trailing: "34表真库 · 实时直连")
        VStack(spacing: 0) {
            groupedHubRow("sparkles.rectangle.stack.fill", "A 股量化阿尔法中心", "5,504股 32 维量化选股 · 129 申万行业 · 机构重仓 · 杜邦现金流", theme.accent) { router.push(.aShareAlphaCenter(initialTab: 0)) }
            hubDivider
            groupedHubRow("flame.circle.fill", "A 股全市场全景", "涨停梯队 · 800两融 · 505业绩预告 · 500筹码 · 1000解禁", theme.upRed) { router.push(.aSharePanorama(initialTab: 0)) }
            hubDivider
            groupedHubRow("binoculars.circle.fill", "A 股机构深水区", "304转债 · 800回购 · 1000北向 · 1000质押/商誉排雷", theme.purple) { router.push(.aShareDeepHub(initialTab: 0)) }
            hubDivider
            groupedHubRow("building.columns.circle.fill", "全球央行与主权债", "12 大央行利率政策 · 全球 10Y 国债收益率", theme.accent) { router.push(.globalDataHub(initialTab: 0)) }
            hubDivider
            groupedHubRow("flame.fill", "境内外 46 期货 & Top 16 加密", "中债 · 股指 · 商品 · 外汇 · 7×24 加密实时 K 线", theme.orange) { router.push(.globalDataHub(initialTab: 1)) }
            hubDivider
            groupedHubRow("bolt.shield.fill", "龙虎榜 & 大宗交易", "机构席位净买与大宗折溢价实时榜", theme.upRed) { router.push(.globalDataHub(initialTab: 3)) }
            hubDivider
            groupedHubRow("line.3.horizontal.decrease.circle.fill", "5,504 A股 & 2,041 基金选股器", "10 大量化策略 · PE/PB/市值/换手多维筛选", theme.upRed) { router.push(.stockScreener(initialMode: 0, initialPreset: "成交活跃")) }
            hubDivider
            groupedHubRow("globe.asia.australia.fill", "527 全球旗舰标的池", "美股 169 · 港股 80 · A 股核心 157 · 期货加密", theme.blue) { router.push(.globalFlagships(initialMarket: "ALL")) }
        }.radarCard(padding: 0)

        SectionHeaderRow(title: "量化工具与组合实验室", trailing: "专业模型引擎")
        VStack(spacing: 0) {
            groupedHubRow("waveform.path.ecg", "策略回测工坊", "双均线 / RSI / MACD / 海龟通道多周期验证", theme.accent) { router.push(.strategyBacktest(symbol: "NVDA", name: "英伟达 NVDA")) }
            hubDivider
            groupedHubRow("briefcase.fill", "实盘持仓账本", "中美港多币种净值折算与盈亏归因", theme.rawGreen) { router.push(.portfolioLedger) }
            hubDivider
            groupedHubRow("chart.pie.fill", "全天候组合压测", "历史水下回撤曲线与 5 大极端情景冲击测试", theme.teal) { router.push(.portfolioLab) }
            hubDivider
            groupedHubRow("function", "华尔街 6 合 1 计算器", "DCF 估值 / 期权 Greeks / 凯利仓位 / 债券久期", theme.purple) { router.push(.wallStreetCalculators(initialTab: 0)) }
            hubDivider
            groupedHubRow("dot.radiowaves.left.and.right", "39 核心资产信号雷达", "多头突破 / RSI 超卖 / 趋势拐点自动扫描", theme.orange) { router.push(.signalScanner(initialTag: "全部")) }
            hubDivider
            groupedHubRow("calendar.badge.clock", "10 年估值智能定投", "历史 PE 分位低估加倍 · 高估止盈实证回测", theme.rawGreen) { router.push(.dcaSimulator(initialCode: "SH000300")) }
        }.radarCard(padding: 0)

        SectionHeaderRow(title: "机构投研百科与系统诊断", trailing: "离线书库 · 实时快讯")
        VStack(spacing: 0) {
            groupedHubRow("newspaper.fill", "7×24 财经电报", "宏观政策与全球金融市场突发快讯流", theme.rawRed) { router.push(.newsWire(initialCat: "全部")) }
            hubDivider
            groupedHubRow("dial.high.fill", "GLI × CLI 宏观四象限", "历史同象限下大类资产 60 日胜率统计", theme.blue) { router.push(.macroClock(initialRegime: "")) }
            hubDivider
            groupedHubRow("building.columns.fill", "百年 30 大金融危机馆", "1929–2026 危机演化脉络与资产复盘", theme.rawRed) { router.push(.crisisMuseum(initialRegion: "全部")) }
            hubDivider
            groupedHubRow("calendar.day.timeline.left", "全球央行议息日历", "28 项关键宏观催化剂与议息节点追踪", theme.teal) { router.push(.macroCalendar(initialRegion: "全部")) }
            hubDivider
            groupedHubRow("book.closed.fill", "60 章机构投研百科", "宏观流动性 / 估值框架 / 量化实战离线书库", theme.purple) { router.push(.playbook(initialCat: "全部")) }
            hubDivider
            groupedHubRow("checkmark.shield.fill", "数据鲜度与通道诊断", "22 路并发实时数据源健康审计与一键刷新", theme.teal) { router.push(.dataHealthCenter) }
        }.radarCard(padding: 0)
    }

    private var hubDivider: some View {
        Divider().overlay(theme.hairline).padding(.leading, 56)
    }

    private func groupedHubRow(_ icon: String, _ title: String, _ sub: String, _ color: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: icon)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(color)
                    .frame(width: 32, height: 32)
                    .background(RoundedRectangle(cornerRadius: 8.5, style: .continuous).fill(color.opacity(0.14)))
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.system(size: 14, weight: .semibold)).foregroundStyle(theme.ink).lineLimit(1)
                    Text(sub).font(.system(size: 11)).foregroundStyle(theme.inkMuted).lineLimit(1)
                }
                Spacer(minLength: 4)
                Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold)).foregroundStyle(theme.inkMuted.opacity(0.5))
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 11)
            .contentShape(Rectangle())
        }.buttonStyle(.plain)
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
            RadarHaptics.selection()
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
