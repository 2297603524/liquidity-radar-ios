import SwiftUI
import Charts

// MARK: - DrillDownSheetView 利率/组合/定投/手册钻取子视图与复用组件（模块 14–19）

extension DrillDownSheetView {

    // MARK: - 14. 美国 TIPS 实际收益率全期限结构分析

    @ViewBuilder
    func tipsCurveBody(selectedTerm: String) -> some View {
        if let us = store.data?.usMacro {
            let curve = us.tipsCurve
            let y5 = curve.first(where: { $0.term == "5Y" })?.yield
            let y10 = curve.first(where: { $0.term == "10Y" })?.yield ?? us.realYield.series.last?.value
            let y30 = curve.first(where: { $0.term == "30Y" })?.yield
            let slope: Double? = {
                guard let a = y30, let b = y5 else { return nil }
                return a - b
            }()

            VStack(alignment: .leading, spacing: 11) {
                Text("美国 TIPS 实际收益率期限结构 (5Y → 30Y)").font(.system(size: 15.5, weight: .bold)).foregroundStyle(theme.ink)
                Chart(curve) { node in
                    BarMark(x: .value("期限", node.term), y: .value("实际利率", node.yield))
                        .foregroundStyle(node.term == selectedTerm ? theme.accent : theme.blue.opacity(0.65))
                        .cornerRadius(6)
                    PointMark(x: .value("期限", node.term), y: .value("实际利率", node.yield))
                        .foregroundStyle(theme.ink)
                }
                .chartYAxis { AxisMarks(position: .trailing) { _ in AxisGridLine().foregroundStyle(theme.hairline); AxisValueLabel().font(.system(size: 10, design: .monospaced)).foregroundStyle(theme.inkMuted) } }
                .frame(height: 185)

                LazyVGrid(columns: [GridItem(.flexible(), spacing: 9), GridItem(.flexible(), spacing: 9)], spacing: 9) {
                    StatTile(title: "美债 10Y 名义利率", value: Fmt.num(us.us10.series.last?.value, digits: 2), suffix: "%")
                    StatTile(title: "10Y TIPS 实际利率", value: Fmt.num(y10, digits: 2), suffix: "%")
                    StatTile(title: "10Y 通胀预期 BE", value: Fmt.num(us.breakeven.series.last?.value, digits: 2), suffix: "%")
                    StatTile(title: "30Y−5Y 实际斜率", value: Fmt.signed(slope, digits: 2), suffix: "%")
                }
                Text("费雪分解公式：美债名义利率 ≈ TIPS 实际利率 + 市场通胀预期（Breakeven）。实际利率越高，对黄金与高久期科技股估值的折现压制越强。")
                    .font(.system(size: 12.5)).lineSpacing(3).foregroundStyle(theme.inkSecondary)
            }.radarCard(highlight: true)

            VStack(alignment: .leading, spacing: 9) {
                Text("10Y TIPS 实际利率 5 年历史曲线").font(.system(size: 14.5, weight: .bold)).foregroundStyle(theme.ink)
                InteractiveSeriesChart(points: us.realYield.series, accentColor: theme.rawRed, unit: "%", digits: 2, defaultRange: .y5, height: 205, showIndicators: true)
            }.radarCard()
        }
    }

    // MARK: - 15. 美联储历史政策拐点档案

    @ViewBuilder
    func fedTurnBody(turn: FedTurn, allTurns: [FedTurn]) -> some View {
        let isCut = turn.change < 0
        let col = isCut ? theme.rawGreen : theme.rawRed
        VStack(alignment: .leading, spacing: 11) {
            HStack {
                Text(turn.date).font(.system(size: 14, weight: .bold, design: .monospaced)).foregroundStyle(theme.ink)
                DeltaPill(text: "\(turn.change > 0 ? "加息 +" : "降息 ")\(Int(turn.change))bp", direction: isCut ? -1 : 1)
                Spacer()
                Text("目标利率 \(turn.level)%").font(.system(size: 14, weight: .bold, design: .monospaced)).foregroundStyle(col)
            }
            Text(turn.reason).font(.system(size: 14)).lineSpacing(4).foregroundStyle(theme.ink)
            Text(isCut ? "降息拐点规律：首次降息初期若伴随经济硬着陆预期，风险资产常先震荡后受益于流动性释放；黄金与长债通常率先反应。" : "加息周期规律：利率快速上行阶段会系统性压低长久期权益估值，直到通胀见顶且 10Y TIPS 回落。")
                .font(.system(size: 12)).lineSpacing(3).foregroundStyle(theme.inkMuted)
                .padding(10).background(RoundedRectangle(cornerRadius: 10).fill(theme.cardSecondary.opacity(0.8)))
        }.radarCard(highlight: true)

        if let fed = store.data?.fed {
            VStack(alignment: .leading, spacing: 9) {
                Text("美联储 35 年联邦基金利率全周期").font(.system(size: 14.5, weight: .bold)).foregroundStyle(theme.ink)
                InteractiveSeriesChart(points: fed.series, accentColor: theme.accent, unit: "%", digits: 2, defaultRange: .all, isStep: true, height: 190)
            }.radarCard()
        }

        VStack(alignment: .leading, spacing: 7) {
            Text("35 年全部 \(allTurns.count) 次关键拐点速览").font(.system(size: 14.5, weight: .bold)).foregroundStyle(theme.ink)
            ForEach(allTurns.reversed()) { t in
                let isMe = t.id == turn.id
                HStack {
                    Text(t.date).font(.system(size: 12, weight: isMe ? .bold : .medium, design: .monospaced)).foregroundStyle(isMe ? theme.accent : theme.inkSecondary).frame(width: 78, alignment: .leading)
                    Text("\(t.change > 0 ? "+" : "")\(Int(t.change))bp → \(t.level)%").font(.system(size: 12, weight: .bold, design: .monospaced)).foregroundStyle(t.change < 0 ? theme.rawGreen : theme.rawRed)
                    Spacer()
                    if isMe { Text("当前查看").font(.system(size: 10, weight: .bold)).foregroundStyle(theme.accent) }
                }.padding(.vertical, 3)
            }
        }.radarCard()
    }

    // MARK: - 16. 组合风控指标深度拆解

    @ViewBuilder
    func portfolioMetricBody(_ m: PortfolioMetricDrill) -> some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack {
                Text(m.title).font(.system(size: 16, weight: .bold)).foregroundStyle(theme.ink)
                Spacer()
                Text(m.grade).font(.system(size: 12, weight: .bold)).foregroundStyle(theme.accent)
                    .padding(.horizontal, 9).padding(.vertical, 4).background(Capsule().fill(theme.accent.opacity(0.16)))
            }
            Text(m.value).font(.system(size: 34, weight: .bold, design: .monospaced)).foregroundStyle(theme.ink)
            Label("机构算法：\(m.formula)", systemImage: "function").font(.system(size: 12, weight: .semibold, design: .monospaced)).foregroundStyle(theme.accent)
            Text(m.insight).font(.system(size: 13)).lineSpacing(3.5).foregroundStyle(theme.inkSecondary)
        }.radarCard(highlight: true)

        if !m.breakdown.isEmpty {
            VStack(alignment: .leading, spacing: 9) {
                Text("当前持仓资产权重与单资产表现拆解").font(.system(size: 14.5, weight: .bold)).foregroundStyle(theme.ink)
                ForEach(Array(m.breakdown.enumerated()), id: \.offset) { _, item in
                    HStack {
                        Text(item.name).font(.system(size: 13.5, weight: .semibold)).foregroundStyle(theme.ink)
                        Spacer()
                        Text("权重 \(Fmt.num(item.weightPct, digits: 1))%").font(.system(size: 12, design: .monospaced)).foregroundStyle(theme.inkMuted)
                        Text(item.metricText).font(.system(size: 12.5, weight: .bold, design: .monospaced)).foregroundStyle(theme.accent).frame(width: 82, alignment: .trailing)
                    }.padding(.vertical, 3)
                }
            }.radarCard()
        }
    }

    // MARK: - 17. 单资产四象限宏观胜率全对比

    @ViewBuilder
    func macroClockAssetBody(assetName: String, assetId: String?, regimes: [RegimeBucketRow]) -> some View {
        VStack(alignment: .leading, spacing: 11) {
            Text("\(assetName) · 四大流动性象限 60 日实测胜率全览").font(.system(size: 15.5, weight: .bold)).foregroundStyle(theme.ink)
            Text("统计 2021–2026 年每天所处的 GLI×CLI 象限后，持有该资产未来 60 个交易日的真实胜率与平均回报。").font(.system(size: 12)).foregroundStyle(theme.inkMuted)

            ForEach(regimes) { reg in
                if let stat = reg.assets.first(where: { $0.name == assetName }) {
                    let col = stat.avgRet60d >= 0 ? theme.upRed : theme.downGreen
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            HStack(spacing: 5) {
                                if reg.isCurrent { Circle().fill(theme.accent).frame(width: 7, height: 7) }
                                Text(reg.regime).font(.system(size: 14, weight: .bold)).foregroundStyle(reg.isCurrent ? theme.accent : theme.ink)
                                if reg.isCurrent { Text("当前").font(.system(size: 10, weight: .bold)).foregroundStyle(theme.accent) }
                            }
                            Spacer()
                            Text("样本 \(stat.samples) 日").font(.system(size: 10.5, design: .monospaced)).foregroundStyle(theme.inkMuted)
                            Text(Fmt.signed(stat.avgRet60d, digits: 1, suffix: "%")).font(.system(size: 14, weight: .bold, design: .monospaced)).foregroundStyle(col)
                        }
                        HStack(spacing: 8) {
                            ProgressBarSlim(ratio: stat.winRate / 100.0, color: stat.winRate >= 60 ? theme.rawGreen : (stat.winRate <= 40 ? theme.rawRed : theme.accent)).frame(height: 6)
                            Text("胜率 \(Fmt.num(stat.winRate, digits: 0))%").font(.system(size: 11.5, weight: .bold, design: .monospaced)).foregroundStyle(theme.inkSecondary).frame(width: 66, alignment: .trailing)
                        }
                    }
                    .padding(11)
                    .background(RoundedRectangle(cornerRadius: 12).fill(theme.cardSecondary.opacity(0.8))
                        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(reg.isCurrent ? theme.accent.opacity(0.45) : theme.hairline, lineWidth: 0.9)))
                }
            }
        }.radarCard(highlight: true)

        if let aid = assetId, let dest = store.asset(for: aid) {
            linkedAssetRow(dest)
        }
    }

    // MARK: - 18. 10年估值智能定投逐年明细表

    @ViewBuilder
    func dcaBreakdownBody(indexName: String, rows: [DCAYearRow]) -> some View {
        let hasCash = rows.contains { $0.realizedCash > 100 }
        VStack(alignment: .leading, spacing: 10) {
            Text("\(indexName) · 逐年定投本金、总资产与温度对照").font(.system(size: 15.5, weight: .bold)).foregroundStyle(theme.ink)
            Text("单位：万元 · 严格无未来函数（仅使用当月及之前历史估值分位决定扣款与止盈）\(hasCash ? " · 智能总值已含落袋现金池" : "")")
                .font(.system(size: 11)).foregroundStyle(theme.inkMuted).lineSpacing(2.5)

            HStack {
                Text("年份").frame(width: 40, alignment: .leading)
                Text("均温").frame(width: 38, alignment: .trailing)
                Text("智能本/值").frame(maxWidth: .infinity, alignment: .trailing)
                Text("普通本/值").frame(maxWidth: .infinity, alignment: .trailing)
                Text("超额").frame(width: 54, alignment: .trailing)
            }
            .font(.system(size: 10, weight: .bold)).foregroundStyle(theme.inkMuted)
            .padding(.bottom, 4)

            ForEach(rows) { r in
                let sRet = r.smartInv > 0 ? (r.smartVal / r.smartInv - 1) * 100 : 0
                let nRet = r.normInv > 0 ? (r.normVal / r.normInv - 1) * 100 : 0
                let alpha = sRet - nRet
                let tCol: Color = r.avgTempPct < 30 ? theme.rawGreen : (r.avgTempPct > 70 ? theme.rawRed : theme.accent)
                VStack(alignment: .leading, spacing: 3) {
                    HStack {
                        Text(r.year).font(.system(size: 11.5, weight: .bold, design: .monospaced)).foregroundStyle(theme.ink).frame(width: 40, alignment: .leading)
                        Text("\(Int(r.avgTempPct))°").font(.system(size: 11, weight: .bold, design: .monospaced)).foregroundStyle(tCol).frame(width: 38, alignment: .trailing)
                        Text("\(Fmt.num(r.smartInv / 10000, digits: 1))/\(Fmt.num(r.smartVal / 10000, digits: 1))").font(.system(size: 11, design: .monospaced)).foregroundStyle(theme.rawGreen).frame(maxWidth: .infinity, alignment: .trailing)
                        Text("\(Fmt.num(r.normInv / 10000, digits: 1))/\(Fmt.num(r.normVal / 10000, digits: 1))").font(.system(size: 11, design: .monospaced)).foregroundStyle(theme.inkSecondary).frame(maxWidth: .infinity, alignment: .trailing)
                        Text(Fmt.signed(alpha, digits: 1, suffix: "%")).font(.system(size: 11, weight: .bold, design: .monospaced)).foregroundStyle(alpha >= 0 ? theme.upRed : theme.downGreen).frame(width: 54, alignment: .trailing)
                    }
                    if r.realizedCash > 100 {
                        Text("截至年末止盈现金池累计：¥\(Fmt.num(r.realizedCash / 10000, digits: 2))万（现金按零收益计算）")
                            .font(.system(size: 9.5, design: .monospaced))
                            .foregroundStyle(theme.teal)
                    }
                }
                .padding(.vertical, 5)
                Divider().overlay(theme.hairline)
            }
        }.radarCard()
    }

    // MARK: - 19. 24 章机构投研手册沉浸式精读 + 关联实时读数

    @ViewBuilder
    func playbookBody(_ ch: PlaybookChapter) -> some View {
        let relatedIds = relatedAssetsForPlaybook(ch)
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(ch.cat).font(.system(size: 11.5, weight: .bold)).foregroundStyle(theme.accent)
                    .padding(.horizontal, 9).padding(.vertical, 3.5).background(Capsule().fill(theme.accent.opacity(0.16)))
                Spacer()
                Text(ch.id.uppercased()).font(.system(size: 11, design: .monospaced)).foregroundStyle(theme.inkMuted)
            }
            Text(ch.title).font(.system(size: 19, weight: .bold)).foregroundStyle(theme.ink)
            Text(ch.summary).font(.system(size: 14)).lineSpacing(5).foregroundStyle(theme.inkSecondary)

            VStack(alignment: .leading, spacing: 6) {
                Label("核心交易纪律 / 机构法则", systemImage: "lightbulb.fill").font(.system(size: 12.5, weight: .bold)).foregroundStyle(theme.accent)
                Text(ch.keyRule).font(.system(size: 13.5, weight: .semibold)).lineSpacing(4).foregroundStyle(theme.ink)
            }
            .padding(12).frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 12).fill(theme.accent.opacity(0.11)))
        }.radarCard(highlight: true)

        if !relatedIds.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text("本章关联的当前实时市场信号（点入实战验证）").font(.system(size: 14, weight: .bold)).foregroundStyle(theme.ink)
                ForEach(relatedIds, id: \.self) { aid in
                    if let asset = store.asset(for: aid) {
                        linkedAssetRow(asset)
                    }
                }
            }.radarCard()
        }
    }

    func relatedAssetsForPlaybook(_ ch: PlaybookChapter) -> [String] {
        let text = ch.title + " " + ch.summary + " " + ch.cat
        var out: [String] = []
        if text.contains("净流动性") || text.contains("TGA") || text.contains("Fed") { out.append("netLiq") }
        if text.contains("TIPS") || text.contains("实际利率") { out.append("realYield") }
        if text.contains("ERP") || text.contains("股债") { out.append("hs300Erp") }
        if text.contains("黄金") || text.contains("央行") { out.append("gold") }
        if text.contains("白银") || text.contains("金银比") { out.append("goldSilverRatio") }
        if text.contains("铜") { out.append("copper") }
        if text.contains("美元") || text.contains("DXY") { out.append("dxy") }
        if text.contains("日元") || text.contains("Carry") { out.append("jpy") }
        if text.contains("VIX") || text.contains("恐慌") { out.append("vix") }
        if text.contains("两融") || text.contains("杠杆") { out.append("margin") }
        if text.contains("美债") || text.contains("倒挂") || text.contains("TLT") { out.append("tlt") }
        if text.contains("比特币") || text.contains("BTC") { out.append("btc") }
        if text.contains("沪深") || text.contains("红利") { out.append("hs300") }
        if out.isEmpty { out = ["gold", "realYield", "hs300Erp"] }
        return Array(out.prefix(4))
    }

    // MARK: - 通用复用组件：关联资产跳转行 & 最近历史数据表

    func linkedAssetRow(_ asset: AssetDestination) -> some View {
        let s = store.series(for: asset.id)
        let pct = s.dayPct
        let dir = (pct ?? 0) > 0 ? 1 : ((pct ?? 0) < 0 ? -1 : 0)
        return Button {
            dismiss()
            router.dismissOverlaysAndPush(.assetDetail(id: asset.id))
        } label: {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(asset.title).font(.system(size: 13.5, weight: .bold)).foregroundStyle(theme.ink)
                    Text(s.last?.dateStr ?? "").font(.system(size: 10.5, design: .monospaced)).foregroundStyle(theme.inkMuted)
                }
                Spacer()
                Text(Fmt.num(s.last?.value, digits: asset.digits) + asset.unit).font(.system(size: 13.5, weight: .bold, design: .monospaced)).foregroundStyle(theme.ink)
                DeltaPill(text: asset.unit == "%" ? Fmt.signed(s.dayDelta, digits: 2) : (pct.map { Fmt.signed($0, digits: 2, suffix: "%") } ?? "—"), direction: dir)
                Image(systemName: "chevron.right").font(.system(size: 10)).foregroundStyle(theme.inkMuted)
            }
            .padding(.vertical, 6).padding(.horizontal, 10)
            .background(RoundedRectangle(cornerRadius: 11).fill(theme.cardSecondary.opacity(0.75)))
        }.buttonStyle(.plain)
    }

    func recentSeriesTable(title: String, points: [TimePoint], unit: String, digits: Int, signedVal: Bool, limit: Int) -> some View {
        let rev = Array(points.suffix(limit).reversed())
        return VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.system(size: 14.5, weight: .bold)).foregroundStyle(theme.ink)
            ForEach(Array(rev.enumerated()), id: \.offset) { idx, pt in
                let prevVal: Double? = (idx + 1 < rev.count) ? rev[idx + 1].value : nil
                let diff = prevVal.map { pt.value - $0 }
                HStack {
                    Text(pt.dateStr).font(.system(size: 12, design: .monospaced)).foregroundStyle(theme.inkSecondary)
                    Spacer()
                    Text((signedVal ? Fmt.signed(pt.value, digits: digits) : Fmt.num(pt.value, digits: digits)) + unit)
                        .font(.system(size: 12.5, weight: .bold, design: .monospaced))
                        .foregroundStyle(signedVal ? (pt.value >= 0 ? theme.upRed : theme.downGreen) : theme.ink)
                    if let df = diff {
                        Text(Fmt.signed(df, digits: digits))
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(df > 0 ? theme.upRed : (df < 0 ? theme.downGreen : theme.inkMuted))
                            .frame(width: 68, alignment: .trailing)
                    }
                }
                .padding(.vertical, 3.5)
                if idx < rev.count - 1 { Divider().overlay(theme.hairline) }
            }
        }.radarCard()
    }
}
