import SwiftUI
import Charts

// MARK: - DCASimulatorView 回测结果卡片 / 组合定投区 / 标的 Picker

extension DCASimulatorView {

    var dcaPKArenaCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("全 7 大定投策略同台 PK 榜（按 XIRR 排序 · 点击秒切）", systemImage: "trophy.fill")
                .font(.system(size: 13.5, weight: .bold)).foregroundStyle(theme.ink)
            ForEach(Array(dcaArena.enumerated()), id: \.element.id) { idx, row in
                let active = row.modeId == strategyMode.rawValue
                Button {
                    if let m = DCAStrategyMode(rawValue: row.modeId) {
                        RadarHaptics.selection()
                        strategyMode = m
                    }
                } label: {
                    HStack(spacing: 8) {
                        Text("\(idx + 1)")
                            .font(.system(size: 10.5, weight: .heavy, design: .monospaced))
                            .foregroundStyle(idx < 2 ? theme.onAccent : theme.inkMuted)
                            .frame(width: 20, height: 20)
                            .background(Circle().fill(idx == 0 ? theme.accent : (idx == 1 ? theme.rawGreen : theme.cardSecondary)))
                        VStack(alignment: .leading, spacing: 1.5) {
                            Text(row.title).font(.system(size: 12.5, weight: active ? .heavy : .bold)).foregroundStyle(active ? theme.accent : theme.ink)
                            Text("投入 ¥\(Fmt.num(row.invested / 10000.0, digits: 1))万 · 回撤 \(Fmt.num(row.maxDD, digits: 1))% · 期末 ¥\(Fmt.num(row.finalValue / 10000.0, digits: 1))万")
                                .font(.system(size: 10, design: .monospaced)).foregroundStyle(theme.inkMuted)
                        }
                        Spacer()
                        VStack(alignment: .trailing, spacing: 1.5) {
                            Text("XIRR \(row.xirr.map { Fmt.signed($0, digits: 1, suffix: "%") } ?? "—")")
                                .font(.system(size: 11.5, weight: .bold, design: .monospaced))
                                .foregroundStyle((row.xirr ?? 0) >= 0 ? theme.rawGreen : theme.rawRed)
                            Text("总收益 \(Fmt.signed(row.totalRet, digits: 1, suffix: "%"))")
                                .font(.system(size: 10, design: .monospaced)).foregroundStyle(theme.inkSecondary)
                        }
                    }
                    .padding(.horizontal, 9).padding(.vertical, 7)
                    .background(RoundedRectangle(cornerRadius: 10).fill(active ? theme.accent.opacity(0.14) : theme.cardSecondary.opacity(0.55)))
                }.buttonStyle(.plain)
            }
        }.radarCard(padding: 13)
    }

    var rollingWinRateCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("任意月份起投 · 历史滚动定投胜率矩阵", systemImage: "chart.bar.fill")
                .font(.system(size: 13.5, weight: .bold)).foregroundStyle(theme.ink)
            Text("每月等额投入，在最后一笔的次月末估值，不计股息和费用。区间互有重叠，胜率为历史正收益占比。")
                .font(.system(size: 10.5)).foregroundStyle(theme.inkMuted)
            HStack(spacing: 6) {
                Text("持有期").frame(width: 56, alignment: .leading)
                Text("胜率").frame(maxWidth: .infinity, alignment: .trailing)
                Text("中位收益").frame(maxWidth: .infinity, alignment: .trailing)
                Text("最差区间").frame(maxWidth: .infinity, alignment: .trailing)
                Text("样本").frame(width: 36, alignment: .trailing)
            }
            .font(.system(size: 10, weight: .semibold)).foregroundStyle(theme.inkMuted)
            Divider().overlay(theme.hairline)
            ForEach(rollingStats) { st in
                HStack(spacing: 6) {
                    Text(st.label).font(.system(size: 11.5, weight: .bold)).foregroundStyle(theme.ink).frame(width: 56, alignment: .leading)
                    Text("\(Fmt.num(st.winRatePct, digits: 1))%")
                        .font(.system(size: 11.5, weight: .heavy, design: .monospaced))
                        .foregroundStyle(st.winRatePct >= 80 ? theme.rawGreen : (st.winRatePct >= 60 ? theme.accent : theme.rawRed))
                        .frame(maxWidth: .infinity, alignment: .trailing)
                    Text(Fmt.signed(st.medianReturnPct, digits: 1, suffix: "%"))
                        .font(.system(size: 11, design: .monospaced)).foregroundStyle(theme.ink)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                    Text(Fmt.signed(st.worstReturnPct, digits: 1, suffix: "%"))
                        .font(.system(size: 11, design: .monospaced)).foregroundStyle(theme.downGreen)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                    Text("\(st.sampleCount)").font(.system(size: 10.5, design: .monospaced)).foregroundStyle(theme.inkMuted).frame(width: 36, alignment: .trailing)
                }.padding(.vertical, 2)
                Text("中间 50% 的收益区间 \(Fmt.signed(st.p25ReturnPct, digits: 1, suffix: "%")) 至 \(Fmt.signed(st.p75ReturnPct, digits: 1, suffix: "%")) · XIRR 中位 \(Fmt.signed(st.medianXIRR, digits: 1, suffix: "%"))")
                    .font(.caption2.monospacedDigit()).foregroundStyle(theme.inkSecondary)
                Divider().overlay(theme.hairline)
            }
        }.radarCard(padding: 13)
    }

    func resultChartCard(_ res: DCAResult) -> some View {
        let alpha = res.smartRet - res.normalRet
        return VStack(alignment: .leading, spacing: 11) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("收益率对比 (\(res.periods) 期 · \(frequency.title))").font(.system(size: 15, weight: .bold)).foregroundStyle(theme.ink)
                    Text(res.dateRangeText).font(.system(size: 10.5, design: .monospaced)).foregroundStyle(theme.inkMuted)
                    HStack(spacing: 5) {
                        Image(systemName: res.isRealPrice ? "checkmark.seal.fill" : "waveform.path")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(res.isRealPrice ? theme.rawGreen : theme.accent)
                        Text(res.priceSourceLabel)
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(res.isRealPrice ? theme.rawGreen : theme.inkMuted)
                    }
                }
                Spacer()
                DeltaPill(text: "相差 \(Fmt.signed(alpha, digits: 1, suffix: "个百分点"))", direction: alpha >= 0 ? 1 : -1)
            }

            Text("按上一期信号成交，现金收益为零。温度用 PE、PB 的历史分位，估值超过 45 天或不足 6 个观测时改用另一项。两者都缺时参考价格分位，价格不足 6 期按中性处理。")
                .font(.caption).foregroundStyle(theme.inkSecondary).fixedSize(horizontal: false, vertical: true)
            FluidSegmentedBar(
                options: [(0, "收益率三线对比"), (1, "微笑曲线(市价vs持仓成本)")],
                selection: $chartMode
            )

            if chartMode == 0 {
                Chart {
                    RuleMark(y: .value("0", 0)).lineStyle(StrokeStyle(lineWidth: 0.7, dash: [3, 3])).foregroundStyle(theme.inkMuted.opacity(0.5))
                    ForEach(res.curveSmart) { pt in
                        LineMark(x: .value("D", pt.date), y: .value("智能定投", pt.value), series: .value("S", "SMART"))
                            .lineStyle(StrokeStyle(lineWidth: 2.3)).foregroundStyle(theme.rawGreen)
                    }
                    ForEach(res.curveNormal) { pt in
                        LineMark(x: .value("D", pt.date), y: .value("普通定投", pt.value), series: .value("S", "NORM"))
                            .lineStyle(StrokeStyle(lineWidth: 1.6, dash: [4, 3])).foregroundStyle(theme.blue)
                    }
                    ForEach(res.curveLumpSum) { pt in
                        LineMark(x: .value("D", pt.date), y: .value("一次性买入", pt.value), series: .value("S", "LUMP"))
                            .lineStyle(StrokeStyle(lineWidth: 1.3, dash: [2, 3])).foregroundStyle(theme.orange.opacity(0.85))
                    }
                }
                .chartXAxis { AxisMarks(values: .automatic(desiredCount: 4)) { _ in AxisValueLabel().font(.system(size: 9.5, design: .monospaced)).foregroundStyle(theme.inkMuted) } }
                .chartYAxis { AxisMarks(position: .trailing, values: .automatic(desiredCount: 4)) { _ in AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5)).foregroundStyle(theme.hairline); AxisValueLabel().font(.system(size: 9.5, design: .monospaced)).foregroundStyle(theme.inkMuted) } }
                .frame(height: 220)

                HStack(spacing: 10) {
                    HStack(spacing: 4) { Circle().fill(theme.rawGreen).frame(width: 7, height: 7); Text(strategyMode.shortTitle).font(.system(size: 10.5, weight: .semibold)).foregroundStyle(theme.inkSecondary) }
                    HStack(spacing: 4) { Circle().fill(theme.blue).frame(width: 7, height: 7); Text("普通定投").font(.system(size: 10.5, weight: .semibold)).foregroundStyle(theme.inkSecondary) }
                    HStack(spacing: 4) { Circle().fill(theme.orange).frame(width: 7, height: 7); Text("期初买入 (\(Fmt.signed(res.lumpSumRet, digits: 0, suffix: "%")))").font(.system(size: 10.5, weight: .semibold)).foregroundStyle(theme.inkSecondary) }
                    Spacer()
                }
            } else {
                Chart {
                    ForEach(res.priceCurve) { pt in
                        LineMark(x: .value("D", pt.date), y: .value("市场净值", pt.value), series: .value("S", "PX"))
                            .lineStyle(StrokeStyle(lineWidth: 2.0)).foregroundStyle(theme.accent)
                    }
                    ForEach(res.normCostCurve) { pt in
                        LineMark(x: .value("D", pt.date), y: .value("普通均价", pt.value), series: .value("S", "NC"))
                            .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [4, 3])).foregroundStyle(theme.blue)
                    }
                    ForEach(res.smartCostCurve) { pt in
                        LineMark(x: .value("D", pt.date), y: .value("智能均价", pt.value), series: .value("S", "SC"))
                            .lineStyle(StrokeStyle(lineWidth: 2.1)).foregroundStyle(theme.rawGreen)
                    }
                }
                .chartXAxis { AxisMarks(values: .automatic(desiredCount: 4)) { _ in AxisValueLabel().font(.system(size: 9.5, design: .monospaced)).foregroundStyle(theme.inkMuted) } }
                .chartYAxis { AxisMarks(position: .trailing, values: .automatic(desiredCount: 4)) { _ in AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5)).foregroundStyle(theme.hairline); AxisValueLabel().font(.system(size: 9.5, design: .monospaced)).foregroundStyle(theme.inkMuted) } }
                .frame(height: 220)

                HStack(spacing: 10) {
                    HStack(spacing: 4) { Circle().fill(theme.accent).frame(width: 7, height: 7); Text("市场价(Base100)").font(.system(size: 10.5, weight: .semibold)).foregroundStyle(theme.inkSecondary) }
                    HStack(spacing: 4) { Circle().fill(theme.rawGreen).frame(width: 7, height: 7); Text("智能持仓均价").font(.system(size: 10.5, weight: .semibold)).foregroundStyle(theme.inkSecondary) }
                    HStack(spacing: 4) { Circle().fill(theme.blue).frame(width: 7, height: 7); Text("普通持仓均价").font(.system(size: 10.5, weight: .semibold)).foregroundStyle(theme.inkSecondary) }
                    Spacer()
                }
                Text("以起投时市价为 100。卖出按比例结转持仓成本，已实现损益不冲减剩余份额成本。")
                    .font(.system(size: 10)).foregroundStyle(theme.inkMuted)
            }
        }.radarCard(highlight: true)
    }

    func bearStressCard(_ res: DCAResult) -> some View {
        return VStack(alignment: .leading, spacing: 9) {
            Label("历史浮亏与资金压力", systemImage: "shield.lefthalf.filled")
                .font(.system(size: 13.5, weight: .bold)).foregroundStyle(theme.ink)
            HStack(spacing: 7) {
                zoneMini("最深历史浮亏", "¥\(Fmt.num(res.maxFloatingLossYuan / 10000.0, digits: 2))万", theme.downGreen)
                zoneMini("最长连续浮亏", "\(res.maxUnderwaterPeriods) 期", theme.orange)
                zoneMini("智能夏普", res.smartSharpe.map { Fmt.num($0, digits: 2) } ?? "—", theme.accent)
                zoneMini("单期最高投入", "¥\(Fmt.num(res.peakPeriodAmount, digits: 0))", theme.blue)
            }
            Text("样本中连续 365 天内最高累计新增投入 ¥\(Fmt.num(res.peakYearAmount, digits: 0))，不含止盈现金再投入。样本不足一年时以实际区间计算。")
                .font(.system(size: 10.5)).foregroundStyle(theme.inkMuted).lineSpacing(2.2)
        }.radarCard(padding: 13)
    }

    @ViewBuilder
    var portfolioDCASection: some View {
        let preset = portfolioPresets[min(portPresetIdx, portfolioPresets.count - 1)]
        VStack(alignment: .leading, spacing: 11) {
            Text("选择四象限跨市场定投组合（真实 SQLite 多指数日K月度联合回测）")
                .font(.system(size: 12, weight: .bold)).foregroundStyle(theme.inkSecondary)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 7) {
                    ForEach(Array(portfolioPresets.enumerated()), id: \.offset) { idx, p in
                        let act = portPresetIdx == idx
                        Button {
                            RadarHaptics.selection()
                            portPresetIdx = idx
                        } label: {
                            Text(p.title)
                                .font(.system(size: 12, weight: act ? .bold : .medium))
                                .foregroundStyle(act ? theme.onAccent : theme.inkSecondary)
                                .padding(.horizontal, 11).padding(.vertical, 6.5)
                                .background(Capsule().fill(act ? theme.accent : theme.cardSecondary))
                        }.buttonStyle(.plain)
                    }
                }
            }
            Text(preset.desc).font(.system(size: 11)).foregroundStyle(theme.inkMuted)

            VStack(alignment: .leading, spacing: 3) {
                HStack {
                    Text("每月组合定投总预算").font(.system(size: 12, weight: .semibold)).foregroundStyle(theme.inkSecondary)
                    Spacer()
                    Text("¥\(Fmt.num(portMonthlyBudget, digits: 0)) / 月").font(.system(size: 13.5, weight: .bold, design: .monospaced)).foregroundStyle(theme.accent)
                }
                Slider(value: $portMonthlyBudget, in: 1000...30000, step: 1000).tint(theme.accent)
            }

            HStack(spacing: 12) {
                Toggle("年度动态再平衡", isOn: $portRebalanceAnnual).font(.system(size: 11.5, weight: .semibold)).tint(theme.rawGreen)
                Toggle("用预设股息率再投", isOn: $includeDividend).font(.system(size: 11.5, weight: .semibold)).tint(theme.blue)
            }
        }.radarCard(padding: 13)

        Toggle("单边交易费率 0.01%", isOn: $useRealFee).font(.subheadline).tint(theme.accent)
        Text("以各市场最近的连续共同月份为准，每满 12 期检查一次，任一权重偏离至少 3 个百分点才再平衡。跨市场按各自币种的涨跌幅模拟，未计汇率、税费与跟踪误差。")
            .font(.caption).foregroundStyle(theme.inkSecondary)
        if isComputingPort {
            RadarLoadingSkeletonView(rows: 3, message: "正在联合回测多指数四象限定投组合…")
        } else if let pr = portResult {
            let ddSaved = pr.ddReductionPct
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(preset.title) vs 单一沪深300定投").font(.system(size: 14.5, weight: .bold)).foregroundStyle(theme.ink)
                        Text("\(pr.dateRangeText) · 共 \(pr.periods) 个月 · 再平衡 \(pr.rebalanceCount) 次")
                            .font(.system(size: 10.5, design: .monospaced)).foregroundStyle(theme.inkMuted)
                    }
                    Spacer()
                    DeltaPill(text: ddSaved >= 0 ? "回撤少\(Fmt.num(ddSaved, digits: 1))个百分点" : "回撤多\(Fmt.num(-ddSaved, digits: 1))个百分点", direction: ddSaved >= 0 ? 1 : 0)
                }

                Chart {
                    RuleMark(y: .value("0", 0)).lineStyle(StrokeStyle(lineWidth: 0.7, dash: [3, 3])).foregroundStyle(theme.inkMuted.opacity(0.5))
                    ForEach(pr.curvePort) { pt in
                        LineMark(x: .value("D", pt.date), y: .value("四象限组合", pt.value), series: .value("S", "PORT"))
                            .lineStyle(StrokeStyle(lineWidth: 2.3)).foregroundStyle(theme.rawGreen)
                    }
                    ForEach(pr.curveBench) { pt in
                        LineMark(x: .value("D", pt.date), y: .value("单一沪深300", pt.value), series: .value("S", "BENCH"))
                            .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [4, 3])).foregroundStyle(theme.blue)
                    }
                }
                .chartXAxis { AxisMarks(values: .automatic(desiredCount: 4)) { _ in AxisValueLabel().font(.system(size: 9.5, design: .monospaced)).foregroundStyle(theme.inkMuted) } }
                .chartYAxis { AxisMarks(position: .trailing, values: .automatic(desiredCount: 4)) { _ in AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5)).foregroundStyle(theme.hairline); AxisValueLabel().font(.system(size: 9.5, design: .monospaced)).foregroundStyle(theme.inkMuted) } }
                .frame(height: 215)

                HStack(spacing: 12) {
                    HStack(spacing: 4) { Circle().fill(theme.rawGreen).frame(width: 7, height: 7); Text("组合定投 (\(Fmt.signed(pr.totalRet, digits: 1, suffix: "%")))").font(.system(size: 10.5, weight: .semibold)).foregroundStyle(theme.inkSecondary) }
                    HStack(spacing: 4) { Circle().fill(theme.blue).frame(width: 7, height: 7); Text("单投沪深300 (\(Fmt.signed(pr.benchRet, digits: 1, suffix: "%")))").font(.system(size: 10.5, weight: .semibold)).foregroundStyle(theme.inkSecondary) }
                }
            }.radarCard(highlight: true)

            LazyVGrid(columns: [GridItem(.flexible(), spacing: 9), GridItem(.flexible(), spacing: 9)], spacing: 9) {
                StatTile(title: "组合年化 XIRR", value: pr.xirr.map { Fmt.signed($0, digits: 1) } ?? "—", suffix: pr.xirr != nil ? "%" : "")
                StatTile(title: "沪深300 XIRR", value: pr.benchXIRR.map { Fmt.signed($0, digits: 1) } ?? "—", suffix: pr.benchXIRR != nil ? "%" : "")
                StatTile(title: "组合最大回撤", value: Fmt.num(pr.maxDD, digits: 1), suffix: "%")
                StatTile(title: "沪深300最大回撤", value: Fmt.num(pr.benchMaxDD, digits: 1), suffix: "%")
                StatTile(title: "组合夏普比率", value: pr.sharpe.map { Fmt.num($0, digits: 2) } ?? "—", suffix: "")
                StatTile(title: "期末总资产", value: "¥\(Fmt.num(pr.finalValue / 10000.0, digits: 1))", suffix: "万")
            }

            VStack(alignment: .leading, spacing: 8) {
                Text("各资产腿期末贡献与权重漂移").font(.system(size: 13.5, weight: .bold)).foregroundStyle(theme.ink)
                ForEach(pr.legSummaries) { leg in
                    HStack {
                        Text(leg.name).font(.system(size: 13, weight: .bold)).foregroundStyle(theme.ink)
                        Text("目标 \(Int(leg.targetWeightPct))% → 期末 \(Int(leg.endWeightPct))%")
                            .font(.system(size: 10.5, design: .monospaced)).foregroundStyle(theme.inkMuted)
                        Spacer()
                        Text("¥\(Fmt.num(leg.finalValue / 10000.0, digits: 1))万")
                            .font(.system(size: 12.5, weight: .bold, design: .monospaced)).foregroundStyle(theme.accent)
                    }.padding(.vertical, 3)
                }
            }.radarCard(padding: 13)
        } else {
            Label("组合需要所有标的至少 12 个连续的共同交易月。当前样本不足，请切换组合或更新数据库。", systemImage: "calendar.badge.exclamationmark")
                .font(.footnote).foregroundStyle(theme.inkSecondary).radarCard()
        }
    }

    func resultMetricsGrid(_ res: DCAResult) -> some View {
        let openYearly = {
            RadarHaptics.light()
            activeSheet = .drill(.dcaBreakdown(indexName: selectedName, rows: res.yearlyRows))
        }
        return LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
            Button(action: openYearly) {
                StatTile(title: "智能累计收益率", value: Fmt.signed(res.smartRet, digits: 1), suffix: "%", showChevron: true)
            }.buttonStyle(ScalePressStyle())
            Button(action: openYearly) {
                StatTile(title: "普通累计收益率", value: Fmt.signed(res.normalRet, digits: 1), suffix: "%", showChevron: true)
            }.buttonStyle(ScalePressStyle())
            Button(action: openYearly) {
                StatTile(title: "智能年化 XIRR", value: res.smartXIRR.map { Fmt.signed($0, digits: 1) } ?? "—", suffix: res.smartXIRR != nil ? "%" : "", showChevron: true)
            }.buttonStyle(ScalePressStyle())
            Button(action: openYearly) {
                StatTile(title: "普通年化 XIRR", value: res.normalXIRR.map { Fmt.signed($0, digits: 1) } ?? "—", suffix: res.normalXIRR != nil ? "%" : "", showChevron: true)
            }.buttonStyle(ScalePressStyle())
            Button(action: openYearly) {
                StatTile(title: "智能最大回撤", value: Fmt.num(res.smartMaxDD, digits: 1), suffix: "%", showChevron: true)
            }.buttonStyle(ScalePressStyle())
            Button(action: openYearly) {
                StatTile(title: "期初买入最大回撤", value: Fmt.num(res.lumpSumMaxDD, digits: 1), suffix: "%", showChevron: true)
            }.buttonStyle(ScalePressStyle())
            Button(action: openYearly) {
                StatTile(title: "智能期末总资产", value: "¥\(Fmt.num(res.smartValue / 10000.0, digits: 1))", suffix: "万", showChevron: true)
            }.buttonStyle(ScalePressStyle())
            Button(action: openYearly) {
                StatTile(title: "普通期末市值", value: "¥\(Fmt.num(res.normalValue / 10000.0, digits: 1))", suffix: "万", showChevron: true)
            }.buttonStyle(ScalePressStyle())
        }
    }

    func zoneAllocationCard(_ res: DCAResult) -> some View {
        let tot = max(1.0, res.lowZoneInvested + res.midZoneInvested + res.highZoneInvested)
        let lowP = res.lowZoneInvested / tot * 100.0
        let midP = res.midZoneInvested / tot * 100.0
        let highP = res.highZoneInvested / tot * 100.0
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("智能定投资金落点与成本剖析").font(.system(size: 14.5, weight: .bold)).foregroundStyle(theme.ink)
                Spacer()
                Text("点击上方指标看逐年明细")
                    .font(.system(size: 10)).foregroundStyle(theme.inkMuted)
            }

            Canvas { ctx, size in
                let gap: CGFloat = 2
                let segs: [(Double, Color)] = [(lowP, theme.rawGreen), (midP, theme.accent), (highP, theme.rawRed)].filter { $0.0 > 0 }
                guard !segs.isEmpty else { return }
                let usableW = max(1, size.width - gap * CGFloat(segs.count - 1))
                var x: CGFloat = 0
                for (pct, col) in segs {
                    let w = max(2, usableW * CGFloat(pct / 100.0))
                    ctx.fill(Path(roundedRect: CGRect(x: x, y: 0, width: w, height: size.height), cornerRadius: size.height / 2), with: .color(col))
                    x += w + gap
                }
            }.frame(height: 7)

            HStack(spacing: 8) {
                zoneMini("低估区投入", "¥\(Fmt.num(res.lowZoneInvested / 10000, digits: 1))万 (\(Int(lowP))%)", theme.rawGreen)
                zoneMini("合理区投入", "¥\(Fmt.num(res.midZoneInvested / 10000, digits: 1))万 (\(Int(midP))%)", theme.accent)
                zoneMini("高估区投入", "¥\(Fmt.num(res.highZoneInvested / 10000, digits: 1))万 (\(Int(highP))%)", theme.rawRed)
            }

            HStack(spacing: 8) {
                zoneMini("智能总本金", "¥\(Fmt.num(res.smartInvested / 10000, digits: 1))万", theme.ink)
                zoneMini("盈利期胜率", "\(Fmt.num(res.smartWinRate, digits: 0))% vs \(Fmt.num(res.normalWinRate, digits: 0))%", theme.blue)
                if res.smartCashPool > 100 {
                    zoneMini("止盈现金池", "¥\(Fmt.num(res.smartCashPool / 10000, digits: 2))万", theme.teal)
                } else {
                    zoneMini("成本优化", res.costAdvantagePct >= 0 ? "低 \(Fmt.num(res.costAdvantagePct, digits: 1))%" : "高 \(Fmt.num(-res.costAdvantagePct, digits: 1))%", res.costAdvantagePct >= 0 ? theme.rawGreen : theme.orange)
                }
            }
        }.radarCard(padding: 13)
    }

    func zoneMini(_ t: String, _ v: String, _ col: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(t).font(.system(size: 9.5)).foregroundStyle(theme.inkMuted).lineLimit(1)
            Text(v).font(.system(size: 11, weight: .bold, design: .monospaced)).foregroundStyle(col).lineLimit(1).minimumScaleFactor(0.75)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 8).padding(.vertical, 7)
        .liquidGlassInset(cornerRadius: 9)
    }
}

struct DCATargetPickerSheet: View {
    @EnvironmentObject private var store: MarketStore
    @Environment(\.radarTheme) private var theme
    @Environment(\.dismiss) private var dismiss
    let selectedName: String
    let onSelect: (_ code: String, _ name: String, _ klineSymbol: String) -> Void

    @State private var query: String = ""
    @FocusState private var focused: Bool

    @State private var hits: [OmniSearchEntry] = []
    @State private var lookingUp = false

    private var popularEva: [EvaItem] {
        let items = store.data?.eva.items ?? []
        let hotCodes = ["SH000300", "SZ399006", "SH000905", "SH000852", "SH000016", "SH000688", "BJ899050", "SH000922", "NDX", "SP500", "HKHSI", "HKHSTECH"]
        var out: [EvaItem] = []
        for c in hotCodes {
            if let it = items.first(where: { $0.code.uppercased() == c }) { out.append(it) }
        }
        for it in items where !out.contains(where: { $0.code == it.code }) {
            out.append(it)
        }
        return out
    }

    @ViewBuilder
    private var defaultEvaList: some View {
        Text("全市场核心宽基与行业指数（点击切换）")
            .font(.system(size: 11.5, weight: .bold)).foregroundStyle(theme.inkMuted)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 4)

        ForEach(popularEva) { it in
            Button {
                let prof = ValuationDCAEngine.profile(for: it)
                let sym = prof.primaryEtfSymbol ?? it.code.lowercased()
                onSelect(it.code, it.name, sym)
            } label: {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(it.name).font(.system(size: 14, weight: .bold)).foregroundStyle(theme.ink)
                        Text("\(it.code) · PE分位 \(Fmt.num(it.pePct, digits: 0))%").font(.system(size: 11, design: .monospaced)).foregroundStyle(theme.inkMuted)
                    }
                    Spacer()
                    if it.name == selectedName {
                        Image(systemName: "checkmark.circle.fill").foregroundStyle(theme.accent)
                    }
                }
                .padding(11)
                .background(RoundedRectangle(cornerRadius: 12).fill(theme.cardSecondary.opacity(0.65)))
            }.buttonStyle(.plain)
        }
    }

    @ViewBuilder
    private var searchHitsList: some View {
        if lookingUp {
            ProgressView().padding()
        } else if hits.isEmpty {
            Text("未找到匹配的定投标的").font(.system(size: 13)).foregroundStyle(theme.inkMuted).padding(.top, 30)
        } else {
            ForEach(hits) { h in
                Button {
                    onSelect(h.code, h.name, h.symbol)
                } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 6) {
                                Text(h.name).font(.system(size: 14, weight: .bold)).foregroundStyle(theme.ink)
                                Text(h.kind.badgeText).font(.system(size: 9.5, weight: .bold)).foregroundStyle(theme.accent)
                                    .padding(.horizontal, 5).padding(.vertical, 1.5)
                                    .background(Capsule().fill(theme.accent.opacity(0.14)))
                            }
                            Text("\(h.code) · \(h.subtitle)").font(.system(size: 11, design: .monospaced)).foregroundStyle(theme.inkMuted).lineLimit(1)
                        }
                        Spacer()
                        Image(systemName: "chevron.right").font(.system(size: 11)).foregroundStyle(theme.inkMuted)
                    }
                    .padding(11)
                    .background(RoundedRectangle(cornerRadius: 12).fill(theme.cardSecondary.opacity(0.65)))
                }.buttonStyle(.plain)
            }
        }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass").foregroundStyle(theme.accent)
                    TextField("搜指数/ETF/股票或拼音缩写 (如 hs300, cyb, zjky, nvda)", text: $query)
                        .focused($focused)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    if !query.isEmpty {
                        Button { query = "" } label: {
                            Image(systemName: "xmark.circle.fill").foregroundStyle(theme.inkMuted)
                        }
                    }
                }
                .padding(.horizontal, 12).padding(.vertical, 10)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(theme.cardSecondary))
                .padding(.horizontal, 16).padding(.vertical, 10)

                ScrollView(.vertical, showsIndicators: true) {
                    LazyVStack(spacing: 8) {
                        if query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            defaultEvaList
                        } else {
                            searchHitsList
                        }
                    }
                    .padding(.horizontal, 16).padding(.bottom, 24)
                }
            }
            .background(AmbientCanvasBackground())
            .navigationTitle("选择定投标的")
            .marketTask(id: query) {
                let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
                lookingUp = !q.isEmpty
                hits = []
                let eva = store.data?.eva.items ?? []
                let found = await Task.detached(priority: .userInitiated) {
                    PinyinSearchEngine.shared.search(query: q, evaItems: eva, limit: 100).filter {
                        if $0.kind == .catalog { return FullHistoryKlineLoader.tencentSymbol(forCatalogId: $0.symbol) != nil }
                        return [.stock, .etf, .valuation, .flagship].contains($0.kind)
                    }
                }.value
                guard !Task.isCancelled else { return }
                hits = found
                lookingUp = false
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("关闭") { dismiss() } }
            }
            .onAppear {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { focused = true }
            }
        }
    }
}

