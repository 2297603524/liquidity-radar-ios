import SwiftUI
import Charts

// MARK: - AShareAlphaCenterView 因子实证 / 行业 RRG / 北向研报 / 现金杜邦扩展

extension AShareAlphaCenterView {

    // MARK: Tab 1 — 因子截面 IC 实证 + Top-30 月度调仓净值曲线 vs 沪深300（2022–2026）

    @ViewBuilder
    var factorValidationSection: some View {
        if let activeStrat = strategySummaries.first(where: { $0.strategyKey == selectedStrategyKey }) ?? strategySummaries.first {
            let stratPts = activeStrat.points.map { TimePoint(dateStr: $0.dt, value: $0.nav) }
            let benchPts = activeStrat.points.map { TimePoint(dateStr: $0.dt, value: $0.benchNav) }
            let excess = activeStrat.cagr - activeStrat.benchCagr

            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("月度模拟 · 最多 30 只 · 起始 100")
                            .font(.system(size: 14.5, weight: .bold)).foregroundStyle(theme.ink)
                        Text("\(activeStrat.points.first?.dt.prefix(7) ?? "") 至 \(activeStrat.points.last?.dt.prefix(7) ?? "") · 等权 · 扣单边万5成本 · 对比沪深300")
                            .font(.system(size: 10, design: .monospaced)).foregroundStyle(theme.inkMuted)
                    }
                    Spacer()
                    DeltaPill(text: "超额 \(Fmt.signed(excess, digits: 1, suffix: "%/年"))", direction: excess >= 0 ? 1 : -1)
                }

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(strategySummaries) { s in
                            let act = s.strategyKey == activeStrat.strategyKey
                            Button {
                                RadarHaptics.selection()
                                selectedStrategyKey = s.strategyKey
                            } label: {
                                Text(s.strategyName)
                                    .font(.system(size: 11, weight: act ? .bold : .medium))
                                    .foregroundStyle(act ? theme.onAccent : theme.inkSecondary)
                                    .padding(.horizontal, 10).padding(.vertical, 6)
                                    .background(Capsule().fill(act ? theme.accent : theme.cardSecondary))
                            }.buttonStyle(.plain)
                        }
                    }
                }

                Text(activeStrat.descText).font(.system(size: 11)).foregroundStyle(theme.inkSecondary)

                Chart {
                    RuleMark(y: .value("100", 100)).lineStyle(StrokeStyle(lineWidth: 0.7, dash: [3, 3])).foregroundStyle(theme.inkMuted.opacity(0.5))
                    ForEach(stratPts) { pt in
                        LineMark(x: .value("D", pt.date), y: .value("组合", pt.value), series: .value("S", "P"))
                            .lineStyle(StrokeStyle(lineWidth: 2.2)).foregroundStyle(theme.accent)
                    }
                    ForEach(benchPts) { pt in
                        LineMark(x: .value("D", pt.date), y: .value("沪深300", pt.value), series: .value("S", "B"))
                            .lineStyle(StrokeStyle(lineWidth: 1.4, dash: [4, 3])).foregroundStyle(theme.blue)
                    }
                }
                .chartXAxis { AxisMarks(values: .automatic(desiredCount: 4)) { _ in AxisValueLabel().font(.system(size: 9, design: .monospaced)).foregroundStyle(theme.inkMuted) } }
                .chartYAxis { AxisMarks(position: .trailing, values: .automatic(desiredCount: 4)) { _ in AxisGridLine(stroke: StrokeStyle(lineWidth: 0.4)).foregroundStyle(theme.hairline); AxisValueLabel().font(.system(size: 9, design: .monospaced)).foregroundStyle(theme.inkMuted) } }
                .frame(height: 195)

                HStack(spacing: 6) {
                    miniStat("组合年化", Fmt.signed(activeStrat.cagr, digits: 1, suffix: "%"), activeStrat.cagr >= 0 ? theme.upRed : theme.downGreen)
                    miniStat("沪深300", Fmt.signed(activeStrat.benchCagr, digits: 1, suffix: "%"), theme.blue)
                    miniStat("夏普", Fmt.num(activeStrat.sharpe, digits: 2), theme.accent)
                    miniStat("最大回撤", "\(Fmt.num(activeStrat.maxDD, digits: 1))%", theme.downGreen)
                    miniStat("月胜率", "\(Fmt.num(activeStrat.winRate, digits: 0))%", theme.rawGreen)
                }
                Text("按月末收盘模拟，单边万五，空位持现金，缺报价按持平。随包财报在公告与更新中较晚日期的次日纳入。旧库按报告期估算。结果仍受存续偏差、复权和财报修订影响。")
                    .font(.system(size: 9.5)).foregroundStyle(theme.inkMuted)
            }
            .radarCard(padding: 13, highlight: true)
        }

        // 量化因子截面 IC / ICIR / Q1→Q5 五分层单调性实证
        VStack(alignment: .leading, spacing: 9) {
            Text("\(factorICRows.count) 个因子的排名相关性与五组年化收益")
                .font(.system(size: 14, weight: .bold)).foregroundStyle(theme.ink)
            Text("IC 描述因子排名和下一月收益排名的相关性。各因子剔除缺失值，样本不同，历史相关性不代表未来表现。")
                .font(.system(size: 10.5)).foregroundStyle(theme.inkMuted)

            ForEach(factorICRows) { f in
                let icCol: Color = f.rankIC >= 0.03 ? theme.rawGreen : (f.rankIC <= -0.03 ? theme.rawRed : theme.accent)
                VStack(alignment: .leading, spacing: 7) {
                    HStack {
                        Text(f.factorName).font(.system(size: 13.5, weight: .bold)).foregroundStyle(theme.ink)
                        Text("\(f.category) · \(f.sampleMonths) 个月").font(.system(size: 9.5, weight: .semibold)).foregroundStyle(theme.blue)
                            .padding(.horizontal, 5.5).padding(.vertical, 1.5).background(Capsule().fill(theme.blue.opacity(0.12)))
                        Spacer()
                        Text(f.verdict).font(.system(size: 10, weight: .bold)).foregroundStyle(icCol)
                    }
                    HStack(spacing: 6) {
                        miniStat("Rank IC", Fmt.signed(f.rankIC, digits: 3), icCol)
                        miniStat("ICIR", Fmt.num(f.icir, digits: 2), abs(f.icir) >= 0.3 ? theme.accent : theme.inkSecondary)
                        miniStat("IC胜率", "\(Fmt.num(f.icWinRate, digits: 0))%", theme.ink)
                        miniStat("多空年化", Fmt.signed(f.lsSpread, digits: 1, suffix: "%"), f.lsSpread >= 0 ? theme.upRed : theme.downGreen)
                    }
                    // Q1..Q5 五分层年化条形图
                    let qs = [("Q1", f.q1AnnRet), ("Q2", f.q2AnnRet), ("Q3", f.q3AnnRet), ("Q4", f.q4AnnRet), ("Q5", f.q5AnnRet)]
                    let maxAbs = max(5.0, qs.map { abs($0.1) }.max() ?? 10.0)
                    HStack(spacing: 5) {
                        ForEach(qs, id: \.0) { lbl, val in
                            let col = val >= 0 ? theme.upRed : theme.downGreen
                            VStack(spacing: 2) {
                                Text(Fmt.signed(val, digits: 0, suffix: "%"))
                                    .font(.system(size: 8.5, weight: .bold, design: .monospaced)).foregroundStyle(col)
                                ZStack(alignment: .bottom) {
                                    RoundedRectangle(cornerRadius: 3).fill(theme.cardSecondary).frame(height: 22)
                                    RoundedRectangle(cornerRadius: 3).fill(col.opacity(0.75))
                                        .frame(height: max(3, CGFloat(abs(val) / maxAbs) * 22.0))
                                }
                                Text(lbl).font(.system(size: 8.5, design: .monospaced)).foregroundStyle(theme.inkMuted)
                            }.frame(maxWidth: .infinity)
                        }
                    }
                }
                .radarCard(padding: 11)
            }
        }
    }

    // MARK: Tab 2 — 129 申万二级行业 RRG 四象限相对强弱轮动雷达

    @ViewBuilder
    var sectorRRGSection: some View {
        let rows = rotationRows
        let quads = ["全部", "领涨主升", "筑底反转", "高位钝化", "弱势寻底"]

        // Canvas 2D RRG 四象限行业轮动散点图
        if !rows.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("129 申万行业 RRG 相对强弱轮动象限")
                        .font(.system(size: 14, weight: .bold)).foregroundStyle(theme.ink)
                    Spacer()
                    Text("横轴 RS60 · 纵轴动量加速")
                        .font(.system(size: 9.5, design: .monospaced)).foregroundStyle(theme.inkMuted)
                }

                Canvas { ctx, size in
                    let w = size.width, h = size.height
                    let midX = w / 2, midY = h / 2
                    ctx.fill(Path(CGRect(x: midX, y: 0, width: midX, height: midY)), with: .color(theme.upRed.opacity(0.08)))
                    ctx.fill(Path(CGRect(x: 0, y: 0, width: midX, height: midY)), with: .color(theme.rawGreen.opacity(0.08)))
                    ctx.fill(Path(CGRect(x: midX, y: midY, width: midX, height: midY)), with: .color(theme.orange.opacity(0.08)))
                    ctx.fill(Path(CGRect(x: 0, y: midY, width: midX, height: midY)), with: .color(theme.blue.opacity(0.07)))

                    var cross = Path()
                    cross.move(to: CGPoint(x: midX, y: 0)); cross.addLine(to: CGPoint(x: midX, y: h))
                    cross.move(to: CGPoint(x: 0, y: midY)); cross.addLine(to: CGPoint(x: w, y: midY))
                    ctx.stroke(cross, with: .color(theme.hairline), style: StrokeStyle(lineWidth: 1, dash: [4, 4]))

                    let maxRS = max(12.0, rows.map { abs($0.rs60d) }.max() ?? 20.0)
                    let maxMom = max(8.0, rows.map { abs($0.rsMomentum) }.max() ?? 15.0)
                    for r in rows {
                        let nx = max(-0.92, min(0.92, r.rs60d / maxRS))
                        let ny = max(-0.90, min(0.90, r.rsMomentum / maxMom))
                        let px = midX + CGFloat(nx) * (midX - 10)
                        let py = midY - CGFloat(ny) * (midY - 10)
                        let col: Color = r.quadrant == "领涨主升" ? theme.upRed : (r.quadrant == "筑底反转" ? theme.rawGreen : (r.quadrant == "高位钝化" ? theme.orange : theme.blue))
                        let rad: CGFloat = r.quadrant == "领涨主升" ? 4.2 : 3.0
                        ctx.fill(Path(ellipseIn: CGRect(x: px - rad, y: py - rad, width: rad * 2, height: rad * 2)), with: .color(col.opacity(0.85)))
                    }
                }
                .frame(height: 165)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(
                    ZStack {
                        VStack {
                            HStack {
                                Text("筑底反转").foregroundStyle(theme.rawGreen)
                                Spacer()
                                Text("领涨主升").foregroundStyle(theme.upRed)
                            }
                            Spacer()
                            HStack {
                                Text("弱势寻底").foregroundStyle(theme.blue)
                                Spacer()
                                Text("高位钝化").foregroundStyle(theme.orange)
                            }
                        }
                        .font(.system(size: 10, weight: .bold))
                        .padding(8)
                    }
                )
            }
            .radarCard(padding: 12, highlight: true)
        }

        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(quads, id: \.self) { q in
                    let active = rrgQuadrant == q
                    Button {
                        RadarHaptics.selection()
                        rrgQuadrant = q
                    } label: {
                        Text(q)
                            .font(.system(size: 11.5, weight: active ? .bold : .medium))
                            .foregroundStyle(active ? theme.onAccent : theme.inkSecondary)
                            .padding(.horizontal, 10.5).padding(.vertical, 6)
                            .background(Capsule().fill(active ? theme.accent : theme.cardSecondary))
                    }.buttonStyle(.plain)
                }
            }
        }

        HStack {
            Text("命中 \(rows.count) 个行业 · 点击直达成分股")
                .font(.system(size: 10.5, design: .monospaced)).foregroundStyle(theme.inkMuted)
            Spacer()
            Menu {
                Button("60日相对强度 RS↓") { rrgSort = "rs60" }
                Button("动量加速↓") { rrgSort = "mom" }
                Button("行业宽度 MA20↓") { rrgSort = "breadth" }
                Button("平均 Alpha↓") { rrgSort = "alpha" }
                Button("低估中位 PE↑") { rrgSort = "peAsc" }
                Button("低拥挤换手↑") { rrgSort = "crowd" }
            } label: {
                Label("排序", systemImage: "arrow.up.arrow.down")
                    .font(.system(size: 11.5, weight: .bold)).foregroundStyle(theme.accent)
            }
        }

        LazyVStack(spacing: 9) {
            ForEach(rows) { ind in
                let qCol: Color = ind.quadrant == "领涨主升" ? theme.upRed : (ind.quadrant == "筑底反转" ? theme.rawGreen : (ind.quadrant == "高位钝化" ? theme.orange : theme.blue))
                let watchItem = UniversalWatchItem(
                    kind: .sector, key: ind.industry, title: ind.industry,
                    subtitle: "\(ind.stockCount)股 · \(ind.quadrant) · PE \(Fmt.num(ind.medianPe, digits: 1))",
                    market: "SECTOR", currency: "", extraCode: ind.industry, isConcept: false
                )
                VStack(alignment: .leading, spacing: 7) {
                    HStack(spacing: 8) {
                        Button {
                            router.push(.sectorDetail(code: ind.industry, name: ind.industry, isConcept: false))
                        } label: {
                            HStack(spacing: 8) {
                                VStack(alignment: .leading, spacing: 2) {
                                    HStack(spacing: 6) {
                                        Text(ind.industry).font(.system(size: 15, weight: .bold)).foregroundStyle(theme.ink)
                                        Text("\(ind.stockCount)股").font(.system(size: 10, design: .monospaced)).foregroundStyle(theme.inkMuted)
                                        Text(ind.quadrant)
                                            .font(.system(size: 9.5, weight: .bold))
                                            .foregroundStyle(qCol)
                                            .padding(.horizontal, 6).padding(.vertical, 1.5)
                                            .background(Capsule().fill(qCol.opacity(0.14)))
                                    }
                                    Text("龙头 \(ind.leadName) · 20日 \(Fmt.signed(ind.ret20d, digits: 1, suffix: "%")) · 拥挤分位 \(Int(ind.turnoverPctRank))%")
                                        .font(.system(size: 10.5, design: .monospaced)).foregroundStyle(theme.inkMuted).lineLimit(1)
                                }
                                Spacer(minLength: 4)
                                DeltaPill(text: "RS60 \(Fmt.signed(ind.rs60d, digits: 1, suffix: "%"))", direction: ind.rs60d > 0 ? 1 : (ind.rs60d < 0 ? -1 : 0))
                            }
                            .contentShape(Rectangle())
                        }.buttonStyle(.plain)

                        UniversalWatchStarButton(item: watchItem)
                    }

                    HStack(spacing: 6) {
                        miniStat("站上MA20", "\(Int(ind.pctAboveMa20))%", ind.pctAboveMa20 >= 60 ? theme.upRed : (ind.pctAboveMa20 <= 25 ? theme.rawGreen : theme.ink))
                        miniStat("动量加速", Fmt.signed(ind.rsMomentum, digits: 1, suffix: "%"), ind.rsMomentum >= 0 ? theme.upRed : theme.downGreen)
                        miniStat("中位PE", ind.medianPe > 0 ? "\(Fmt.num(ind.medianPe, digits: 1))x" : "—", theme.ink)
                        miniStat("均ROE", "\(Fmt.num(ind.avgRoe, digits: 1))%", ind.avgRoe >= 10 ? theme.upRed : theme.inkSecondary)
                        miniStat("均Alpha", Fmt.num(ind.avgAlpha, digits: 1), theme.accent)
                    }
                    ProgressBarSlim(ratio: ind.pctAboveMa20 / 100.0, color: qCol).frame(height: 4.5)
                }
                .radarCard(padding: 12)
            }
        }
    }

    // MARK: Tab 2 — 北向真实重仓与券商研报覆盖（分口径透明披露，严禁市值比例估算填充）

    @ViewBuilder
    var instHoldingsSection: some View {
        let rows = instRows
        Text("真实披露口径：北向沪深股通持仓 × 券商一致预期覆盖 Top \(rows.count)（不含估算数据）")
            .font(.system(size: 10.5, design: .monospaced)).foregroundStyle(theme.inkMuted)

        LazyVStack(spacing: 9) {
            ForEach(rows) { r in
                let watchItem = UniversalWatchItem(
                    kind: .stock, key: r.symbol, title: r.name,
                    subtitle: "北向重仓 \(r.code) · 研报覆盖 \(r.orgCount) 家",
                    market: "CN", currency: "¥", extraCode: r.code
                )
                HStack(spacing: 8) {
                    Button {
                        router.push(.universeStockDetail(
                            symbol: r.symbol, title: r.name,
                            subtitle: "北向重仓 \(r.code) · 持仓 \(Fmt.num(r.holdMvYi, digits: 1))亿",
                            market: "CN", currency: "¥", price: 0, pct: 0
                        ))
                    } label: {
                        HStack(spacing: 10) {
                            VStack(alignment: .leading, spacing: 3) {
                                HStack(spacing: 5) {
                                    Text(r.name).font(.system(size: 14.5, weight: .bold)).foregroundStyle(theme.ink)
                                    Text(r.code).font(.system(size: 10.5, design: .monospaced)).foregroundStyle(theme.inkMuted)
                                    if r.orgCount > 0 {
                                        Text("\(r.orgCount)家研报")
                                            .font(.system(size: 10, weight: .bold))
                                            .foregroundStyle(theme.purple)
                                            .padding(.horizontal, 6).padding(.vertical, 1.5)
                                            .background(Capsule().fill(theme.purple.opacity(0.14)))
                                    }
                                }
                                Text("北向占流通 \(Fmt.num(r.floatRatioPct, digits: 2))% · 买入评级 \(r.fundCount) 家 · 日期 \(r.reportDate.isEmpty ? "待披露" : r.reportDate)")
                                    .font(.system(size: 10.5, design: .monospaced)).foregroundStyle(theme.inkMuted)
                            }
                            Spacer()
                            VStack(alignment: .trailing, spacing: 2) {
                                Text("\(Fmt.num(r.holdMvYi, digits: 1))亿")
                                    .font(.system(size: 14, weight: .bold, design: .monospaced)).foregroundStyle(theme.accent)
                                Text("北向持仓").font(.system(size: 10)).foregroundStyle(theme.inkMuted)
                            }
                        }
                        .contentShape(Rectangle())
                    }.buttonStyle(.plain)

                    UniversalWatchStarButton(item: watchItem)
                }
                .radarCard(padding: 12)
            }
        }
    }

    // MARK: Tab 3 — 全 A 股现金流含金量 & 杜邦财务三拆解排雷榜

    @ViewBuilder
    var cashflowDupontSection: some View {
        let rows = cashflowRows

        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(cfGrades, id: \.self) { g in
                    let active = cfGrade == g
                    let col: Color = g == "纸面利润预警" || g == "盈利承压亏损" ? theme.rawRed : theme.rawGreen
                    Button {
                        RadarHaptics.selection()
                        cfGrade = g
                    } label: {
                        Text(g)
                            .font(.system(size: 11.5, weight: active ? .bold : .medium))
                            .foregroundStyle(active ? theme.onAccent : theme.inkSecondary)
                            .padding(.horizontal, 10.5).padding(.vertical, 6)
                            .background(Capsule().fill(active ? col : theme.cardSecondary))
                    }.buttonStyle(.plain)
                }
            }
        }

        Text("杜邦恒等式：ROE = 净利率 × 资产周转率 × 权益乘数 · OCF/净利 ≥ 100% 为真金白银盈利")
            .font(.system(size: 10.5)).foregroundStyle(theme.inkMuted)

        LazyVStack(spacing: 9) {
            ForEach(rows) { r in
                let isWarn = r.qualityGrade.contains("预警") || r.qualityGrade.contains("亏损")
                let badgeCol = isWarn ? theme.rawRed : theme.rawGreen
                let watchItem = UniversalWatchItem(
                    kind: .stock, key: r.symbol, title: r.name,
                    subtitle: "\(r.code) · \(r.qualityGrade)",
                    market: "CN", currency: "¥", extraCode: r.code
                )
                VStack(alignment: .leading, spacing: 7) {
                    HStack(spacing: 8) {
                        Button {
                            router.push(.universeStockDetail(
                                symbol: r.symbol, title: r.name,
                                subtitle: "\(r.code) · \(r.qualityGrade) · ROE \(Fmt.num(r.roe, digits: 1))%",
                                market: "CN", currency: "¥", price: 0, pct: 0
                            ))
                        } label: {
                            HStack(spacing: 6) {
                                Text(r.name).font(.system(size: 14.5, weight: .bold)).foregroundStyle(theme.ink)
                                Text(r.code).font(.system(size: 10.5, design: .monospaced)).foregroundStyle(theme.inkMuted)
                                Text(r.qualityGrade)
                                    .font(.system(size: 9.5, weight: .bold)).foregroundStyle(badgeCol)
                                    .padding(.horizontal, 6).padding(.vertical, 2)
                                    .background(Capsule().fill(badgeCol.opacity(0.14)))
                                Spacer()
                                Text("ROE \(Fmt.num(r.roe, digits: 1))%")
                                    .font(.system(size: 13, weight: .heavy, design: .monospaced))
                                    .foregroundStyle(r.roe >= 12 ? theme.upRed : theme.ink)
                            }
                            .contentShape(Rectangle())
                        }.buttonStyle(.plain)

                        UniversalWatchStarButton(item: watchItem)
                    }

                    HStack(spacing: 6) {
                        let ocfValid = r.ocfToProfit != 0 && !r.qualityGrade.contains("亏损") && !r.qualityGrade.contains("待披露")
                        miniStat("OCF/EPS", ocfValid ? "\(Fmt.num(r.ocfToProfit, digits: 0))%" : "—", ocfValid ? (r.ocfToProfit >= 100 ? theme.rawGreen : (r.ocfToProfit < 40 ? theme.rawRed : theme.ink)) : theme.inkMuted)
                        miniStat("净利率", "\(Fmt.num(r.netMargin, digits: 1))%", theme.ink)
                        miniStat("资产周转", "\(Fmt.num(r.assetTurnover, digits: 2))x", theme.blue)
                        miniStat("权益乘数", "\(Fmt.num(r.equityMultiplier, digits: 2))x", r.equityMultiplier > 4 ? theme.orange : theme.inkSecondary)
                    }
                }
                .radarCard(padding: 12)
            }
        }
    }

    func miniStat(_ t: String, _ v: String, _ col: Color) -> some View {
        VStack(alignment: .leading, spacing: 1.5) {
            Text(t).font(.system(size: 9)).foregroundStyle(theme.inkMuted).lineLimit(1)
            Text(v).font(.system(size: 10.8, weight: .bold, design: .monospaced)).foregroundStyle(col).lineLimit(1).minimumScaleFactor(0.72)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 6).padding(.vertical, 5.5)
        .liquidGlassInset(cornerRadius: 8)
    }
}
