import SwiftUI
import UIKit

/// Tab 5: 63 指数估值热力矩阵（内嵌清爽搜索栏 + 色阶图例）+ 股债性价比 ERP / 中美利差 / 美债与中债 + 美联储 35 年周期
struct MacroView: View {
    @EnvironmentObject private var store: MarketStore
    @Environment(\.radarTheme) private var theme
    @Binding var activeSheet: ActiveProSheet?

    @State private var segment: Int = 0 // 0=63指数估值, 1=股债与利率, 2=美联储周期
    @State private var evaViewMode: Int = 0 // 0=热力矩阵, 1=详细列表
    @State private var evaZone: String = "all"
    @State private var evaSort: Int = 0
    @State private var query: String = ""

    var body: some View {
        NavigationStack {
            Group {
                if let d = store.data {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 14) {
                            FluidSegmentedBar(
                                options: [(0, "63 指数估值"), (1, "ERP与利率"), (2, "美联储周期")],
                                selection: $segment
                            )

                            if segment == 0 {
                                valuationSection(d.eva)
                            } else if segment == 1 {
                                ratesAndDebtSection(d.usMacro, d.cnMacro)
                            } else {
                                fedSection(d.fed)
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
            .navigationTitle("宏观与估值")
            .navigationBarTitleDisplayMode(.large)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    RadarToolbarControls(activeSheet: $activeSheet)
                }
            }
        }
    }

    // MARK: - 1. 63 指数估值热力矩阵 & 详细列表（内嵌玻璃搜索栏 + 色阶图例）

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

        // 专属内嵌玻璃搜索框（不干扰另外两个宏观子页）
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 13.5, weight: .semibold))
                .foregroundStyle(theme.inkMuted)
            TextField("搜索 63 只指数名称或代码（如 沪深300、红利）", text: $query)
                .font(.system(size: 13.5))
                .foregroundStyle(theme.ink)
                .autocorrectionDisabled()
            if !query.isEmpty {
                Button { query = "" } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 14))
                        .foregroundStyle(theme.inkMuted)
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .fill(theme.card)
                .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous).strokeBorder(theme.hairline, lineWidth: 1))
        )

        HStack(spacing: 8) {
            FluidSegmentedBar(options: [(0, "热力矩阵"), (1, "详细列表")], selection: $evaViewMode)
            Menu {
                Button("PE分位（低→高）") { evaSort = 0 }
                Button("PB分位（低→高）") { evaSort = 1 }
                Button("股息率（高→低）") { evaSort = 2 }
                Button("ROE（高→低）") { evaSort = 3 }
            } label: {
                Image(systemName: "arrow.up.arrow.down")
                    .font(.system(size: 13.5, weight: .bold)).foregroundStyle(theme.accent)
                    .frame(width: 42, height: 40)
                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(theme.cardSecondary))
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
                                if eva.peHist[item.code] != nil {
                                    Image(systemName: "chart.xyaxis.line").font(.system(size: 8.5, weight: .bold)).foregroundStyle(zc)
                                }
                            }
                            Text("\(Fmt.num(item.pePct, digits: 1))%").font(.system(size: 17, weight: .bold, design: .monospaced)).monospacedDigit().foregroundStyle(zc)
                            HStack {
                                Text("PE \(Fmt.num(item.pe, digits: 1))")
                                Spacer()
                                Text("息\(Fmt.num(item.div, digits: 1))%")
                            }.font(.system(size: 9.5, design: .monospaced)).foregroundStyle(theme.inkSecondary).lineLimit(1)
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

    // MARK: - 2. 沪深300 ERP + 中美利差 + 美债 TIPS + 美国国债 + 中债

    @ViewBuilder
    private func ratesAndDebtSection(_ us: USMacroPack, _ cn: CNMacroPack) -> some View {
        // 1) 沪深300 股债性价比 ERP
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
                    height: 215, showIndicators: true, showPeriodStats: true, chartTitle: "沪深300 股债ERP"
                )
            }.radarCard(highlight: true)
        }

        // 2) 中美 10Y 国债利差
        if let sp = cn.usCnSpread, sp.series.count >= 10 {
            VStack(alignment: .leading, spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("中美 10Y 国债利差 (CN − US)").font(.system(size: 15.5, weight: .bold)).foregroundStyle(theme.ink)
                    Text("负值倒挂收窄有利于人民币汇率与外资风险偏好回升").font(.system(size: 11)).foregroundStyle(theme.inkMuted)
                }
                InteractiveSeriesChart(
                    points: sp.series, accentColor: theme.teal, unit: "%", digits: 2, defaultRange: .y5,
                    referenceLines: [ChartRefLine(value: 0.0, label: "0% 倒挂分界", color: theme.rawRed)],
                    height: 200, showIndicators: true, chartTitle: "中美 10Y 利差"
                )
            }.radarCard()
        }

        // 3) TIPS 5Y-30Y 期限结构
        if !us.tipsCurve.isEmpty {
            VStack(alignment: .leading, spacing: 9) {
                SectionHeaderRow(title: "美国 TIPS 实际收益率期限结构", trailing: "5Y → 30Y")
                HStack(spacing: 7) {
                    ForEach(us.tipsCurve) { node in
                        VStack(spacing: 4) {
                            Text(node.term).font(.system(size: 10.5, weight: .semibold, design: .monospaced)).foregroundStyle(theme.inkMuted)
                            Text("\(Fmt.num(node.yield, digits: 2))%").font(.system(size: 13.5, weight: .bold, design: .monospaced)).foregroundStyle(theme.accent)
                        }.frame(maxWidth: .infinity).padding(.vertical, 9)
                        .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(theme.cardSecondary.opacity(0.85)))
                    }
                }.radarCard(padding: 12)
            }
        }

        VStack(alignment: .leading, spacing: 10) {
            Text("美国 10Y 实际利率 (TIPS)").font(.system(size: 15.5, weight: .bold)).foregroundStyle(theme.ink)
            InteractiveSeriesChart(
                points: us.realYield.series, accentColor: theme.rawRed, unit: "%", digits: 2, defaultRange: .y5,
                referenceLines: [ChartRefLine(value: 0.0, label: "0% 零利率", color: theme.inkMuted), ChartRefLine(value: 2.0, label: "2.0% 高压线", color: theme.accent)],
                height: 215, showIndicators: true, chartTitle: "美国 10Y TIPS"
            )
        }.radarCard()

        VStack(alignment: .leading, spacing: 10) {
            Text("美债 10Y vs 2Y 名义收益率曲线").font(.system(size: 15.5, weight: .bold)).foregroundStyle(theme.ink)
            DualSeriesChart(nameA: "美债10Y", seriesA: us.us10.series, colorA: theme.rawRed, nameB: "美债2Y", seriesB: us.us2.series, colorB: theme.blue, unit: "%", digits: 2, defaultRange: .y3, height: 205)
        }.radarCard()

        VStack(alignment: .leading, spacing: 10) {
            Text("美国 10Y 通胀预期 (Breakeven)").font(.system(size: 15, weight: .bold)).foregroundStyle(theme.ink)
            InteractiveSeriesChart(points: us.breakeven.series, accentColor: theme.orange, unit: "%", digits: 2, defaultRange: .y3, referenceLines: [ChartRefLine(value: 2.0, label: "2.0% 目标", color: theme.inkMuted)], height: 185)
        }.radarCard()

        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("美国联邦总国债规模").font(.system(size: 15, weight: .bold)).foregroundStyle(theme.ink)
                Spacer()
                Text("年化利息 $\(Fmt.num(us.interest.series.last?.value, digits: 0))B").font(.system(size: 11.5, weight: .bold, design: .monospaced)).foregroundStyle(theme.rawRed)
            }
            InteractiveSeriesChart(points: us.debt.series, accentColor: theme.accent, unit: "T$", digits: 2, defaultRange: .y5, height: 195)
        }.radarCard()

        VStack(alignment: .leading, spacing: 10) {
            Text("中国 10Y 国债收益率 & 10Y-2Y 利差").font(.system(size: 15, weight: .bold)).foregroundStyle(theme.ink)
            DualSeriesChart(nameA: "中债10Y", seriesA: cn.bondCn10.series, colorA: theme.blue, nameB: "10Y-2Y利差", seriesB: cn.bondSpread.series, colorB: theme.teal, unit: "%", digits: 2, defaultRange: .y3, height: 195)
        }.radarCard()
    }

    // MARK: - 3. 美联储利率周期与 35 年拐点档案

    @ViewBuilder
    private func fedSection(_ fed: FedPack) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("联邦基金目标利率上限").font(.system(size: 12.5, weight: .medium)).foregroundStyle(theme.inkMuted)
                    Text("\(Fmt.num(fed.series.last?.value, digits: 2))%").font(.system(size: 32, weight: .bold, design: .monospaced)).foregroundStyle(theme.ink)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 5) {
                    Label("上次 \(fed.lastMeeting)", systemImage: "calendar").font(.system(size: 11.5, design: .monospaced)).foregroundStyle(theme.inkSecondary)
                    Label("下次 \(fed.nextMeeting)", systemImage: "clock.badge.exclamationmark").font(.system(size: 11.5, weight: .semibold, design: .monospaced)).foregroundStyle(theme.accent)
                }
            }
            InteractiveSeriesChart(points: fed.series, accentColor: theme.accent, unit: "%", digits: 2, defaultRange: .all, isStep: true, height: 220)
        }.radarCard(highlight: true)

        SectionHeaderRow(title: "历史政策拐点档案", trailing: "近 35 年 14 次转折")

        VStack(spacing: 10) {
            ForEach(fed.turns.reversed()) { turn in
                let isCut = turn.change < 0
                HStack(alignment: .top, spacing: 12) {
                    Circle().fill(isCut ? theme.rawGreen : theme.rawRed).frame(width: 10, height: 10).padding(.top, 5)
                    VStack(alignment: .leading, spacing: 5) {
                        HStack {
                            Text(turn.date).font(.system(size: 13, weight: .bold, design: .monospaced)).foregroundStyle(theme.ink)
                            DeltaPill(text: "\(turn.change > 0 ? "加息 +" : "降息 ")\(Int(turn.change))bp", direction: isCut ? -1 : 1)
                            Spacer()
                            Text("至 \(turn.level)%").font(.system(size: 12.5, weight: .semibold, design: .monospaced)).foregroundStyle(theme.inkSecondary)
                        }
                        Text(turn.reason).font(.system(size: 13)).lineSpacing(3).foregroundStyle(theme.inkSecondary)
                    }
                }.radarCard(padding: 13)
            }
        }
    }
}
