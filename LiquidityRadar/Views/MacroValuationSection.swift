import SwiftUI
import UIKit

// MARK: - MacroView 核心指数估值矩阵与高级筛选扩展

extension MacroView {

    // MARK: - 1. 核心主流指数估值分类矩阵（宽基 / 行业主题 / 红利策略 / 港股海外）+ 全市场温度计与四象限组合

    func filteredEvaReports(_ eva: EvaPack) -> [ComprehensiveValuationReport] {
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

    func stageTint(_ stage: DCATempStage) -> Color {
        switch stage.tone {
        case 2:  return theme.rawGreen
        case 1:  return theme.teal
        case 0:  return theme.accent
        case -1: return theme.orange
        default: return theme.rawRed
        }
    }

    @ViewBuilder
    func valuationSection(_ eva: EvaPack) -> some View {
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

        Text("命中 \(list.count) / \(eva.items.count) 只 · 批次最新日期 \(eva.date) · 点入查看 6 档定投纪律与实盘 ETF")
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

    func evaMatrixTile(rep: ComprehensiveValuationReport, hasChart: Bool) -> some View {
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

    func evaDetailedRow(rep: ComprehensiveValuationReport, hasChart: Bool) -> some View {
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

    var evaFilterSheet: some View {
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


    func legendDot(_ label: String, _ col: Color) -> some View {
        HStack(spacing: 4) {
            RoundedRectangle(cornerRadius: 3).fill(col).frame(width: 10, height: 10)
            Text(label).font(.system(size: 10.5, weight: .medium)).foregroundStyle(theme.inkMuted)
        }
    }

    func zoneChip(_ key: String, _ title: String, _ col: Color) -> some View {
        let active = evaZone == key
        return Button {
            RadarHaptics.selection()
            evaZone = key
        } label: {
            Text(title).font(.system(size: 11.5, weight: .bold))
                .foregroundStyle(active ? theme.onAccent : theme.inkSecondary)
                .frame(maxWidth: .infinity).padding(.vertical, 7)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(active ? col : theme.cardSecondary))
        }
    }

    func evaCol(_ l: String, _ v: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(l).font(.system(size: 10)).foregroundStyle(theme.inkMuted)
            Text(v).font(.system(size: 12.5, weight: .bold, design: .monospaced)).foregroundStyle(theme.ink)
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
}
