import SwiftUI

// MARK: - 8. 全市场 63 指数估值温度计 + 今日四象限黄金定投组合生成器（用于 MacroView 顶栏）

struct MarketValuationPulseAndComboCard: View {
    @EnvironmentObject private var store: MarketStore
    @Environment(\.radarTheme) private var theme
    let eva: EvaPack
    let snapshot: V5Snapshot?
    let onOpenIndex: (String) -> Void
    var onOpenPortfolioDCA: (() -> Void)? = nil

    @State private var showComboDetail: Bool = true
    @State private var monthlyTotalBudget: Double = 5000

    private var pulse: MarketValuationPulse {
        ValuationDCAEngine.buildMarketPulse(eva: eva, snapshot: snapshot)
    }

    private var combo: RecommendedDCAPortfolio {
        ValuationDCAEngine.buildRecommendedPortfolio(eva: eva, snapshot: snapshot, totalMonthlyBudget: monthlyTotalBudget)
    }

    private var tempColor: Color {
        if pulse.avgTemperature < 32 { return theme.rawGreen }
        if pulse.avgTemperature < 50 { return theme.teal }
        if pulse.avgTemperature < 65 { return theme.accent }
        return theme.rawRed
    }

    var body: some View {
        let p = pulse
        VStack(alignment: .leading, spacing: 11) {
            // 全市场温度计头部
            HStack(alignment: .center, spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Image(systemName: "thermometer.medium")
                            .font(.system(size: 13.5, weight: .bold))
                            .foregroundStyle(tempColor)
                        Text("全市场 \(eva.items.count) 指数估值温度计")
                            .font(.system(size: 14.5, weight: .bold))
                            .foregroundStyle(theme.ink)
                    }
                    Text(p.marketStageLabel)
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(tempColor)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 1) {
                    Text("\(Fmt.num(p.avgTemperature, digits: 1))°")
                        .font(.system(size: 24, weight: .heavy, design: .monospaced))
                        .monospacedDigit()
                        .foregroundStyle(tempColor)
                    Text("均ERP \(Fmt.signed(p.avgERP, digits: 1, suffix: "%"))")
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(theme.inkMuted)
                }
            }

            // 低估/适中/高估分布比例条（纯 Canvas 零 GeometryReader）
            let total = max(1, p.lowCount + p.fairCount + p.highCount)
            Canvas { ctx, size in
                let segs: [(Int, Color)] = [
                    (p.lowCount, theme.rawGreen),
                    (p.fairCount, theme.accent),
                    (p.highCount, theme.rawRed)
                ].filter { $0.0 > 0 }
                guard !segs.isEmpty else { return }
                let gap: CGFloat = 2
                let usableW = max(1, size.width - gap * CGFloat(segs.count - 1))
                var curX: CGFloat = 0
                for (cnt, col) in segs {
                    let sw = usableW * CGFloat(cnt) / CGFloat(total)
                    let rect = CGRect(x: curX, y: 0, width: max(2, sw), height: size.height)
                    ctx.fill(Path(roundedRect: rect, cornerRadius: size.height / 2), with: .color(col))
                    curX += sw + gap
                }
            }
            .frame(height: 6)

            HStack(spacing: 12) {
                Text("偏低/低估 \(p.lowCount)只").foregroundStyle(theme.rawGreen)
                Text("合理中枢 \(p.fairCount)只").foregroundStyle(theme.accent)
                Text("偏高/过热 \(p.highCount)只").foregroundStyle(theme.rawRed)
                Spacer()
                Text("冰点 \(p.freezingCount)只").foregroundStyle(theme.teal)
            }
            .font(.system(size: 10.5, weight: .semibold, design: .monospaced))

            Text(p.marketAdvice)
                .font(.system(size: 11.8))
                .foregroundStyle(theme.inkSecondary)
                .lineSpacing(3)

            Divider().overlay(theme.hairline)

            // 四象限黄金定投组合开关
            Button {
                RadarHaptics.selection()
                withAnimation(RadarMotion.snappy) { showComboDetail.toggle() }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "sparkles")
                        .font(.system(size: 12.5, weight: .bold))
                        .foregroundStyle(theme.accent)
                    Text("今日四象限定投黄金组合（自动避雷失真/高估）")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(theme.ink)
                    Spacer()
                    Image(systemName: showComboDetail ? "chevron.up" : "chevron.down")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(theme.inkMuted)
                }
            }
            .buttonStyle(.plain)

            if showComboDetail {
                let c = combo
                VStack(alignment: .leading, spacing: 9) {
                    // 月总预算滑块
                    VStack(spacing: 2) {
                        HStack {
                            Text("每月定投总预算")
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundStyle(theme.inkSecondary)
                            Spacer()
                            Text("¥\(Fmt.num(monthlyTotalBudget, digits: 0)) / 月")
                                .font(.system(size: 13, weight: .bold, design: .monospaced))
                                .foregroundStyle(theme.accent)
                        }
                        Slider(value: $monthlyTotalBudget, in: 1000...50000, step: 1000)
                            .tint(theme.accent)
                    }

                    // 组合核心加权指标
                    HStack(spacing: 6) {
                        miniComboStat("组合温度", "\(Fmt.num(c.blendedTemp, digits: 1))°", c.blendedTemp < 40 ? theme.rawGreen : theme.accent)
                        miniComboStat("预期年化", "\(Fmt.num(c.blendedExpectedReturn, digits: 1))%", theme.rawGreen)
                        miniComboStat("组合股息", "\(Fmt.num(c.blendedDivYield, digits: 2))%", theme.blue)
                    }

                    // 4 个象限标的明细行（点入直达单指数深度作战台）
                    VStack(spacing: 6) {
                        ForEach(c.slots) { slot in
                            Button {
                                RadarHaptics.light()
                                onOpenIndex(slot.report.item.code)
                            } label: {
                                HStack(spacing: 9) {
                                    VStack(alignment: .leading, spacing: 2) {
                                        HStack(spacing: 5) {
                                            Text(slot.roleTitle)
                                                .font(.system(size: 10, weight: .bold))
                                                .foregroundStyle(theme.accent)
                                                .padding(.horizontal, 6).padding(.vertical, 2)
                                                .background(Capsule().fill(theme.accent.opacity(0.14)))
                                            Text(slot.report.item.name)
                                                .font(.system(size: 13.5, weight: .bold))
                                                .foregroundStyle(theme.ink)
                                        }
                                        Text(slot.reason)
                                            .font(.system(size: 10.5))
                                            .foregroundStyle(theme.inkMuted)
                                            .lineLimit(1)
                                    }
                                    Spacer()
                                    VStack(alignment: .trailing, spacing: 2) {
                                        Text("¥\(Fmt.num(slot.monthlyAmount, digits: 0))")
                                            .font(.system(size: 13.5, weight: .heavy, design: .monospaced))
                                            .foregroundStyle(theme.rawGreen)
                                        Text("占比 \(Int(slot.weightPct))%")
                                            .font(.system(size: 10, design: .monospaced))
                                            .foregroundStyle(theme.inkMuted)
                                    }
                                    Image(systemName: "chevron.right")
                                        .font(.system(size: 10, weight: .semibold))
                                        .foregroundStyle(theme.inkMuted)
                                }
                                .padding(.horizontal, 10).padding(.vertical, 8)
                                .liquidGlassInset(cornerRadius: 11)
                            }
                            .buttonStyle(ScalePressStyle())
                        }
                    }

                    Text(c.cashBufferAdvice)
                        .font(.system(size: 11))
                        .foregroundStyle(theme.inkSecondary)
                        .lineSpacing(2.5)

                    HStack(spacing: 8) {
                        Button {
                            RadarHaptics.medium()
                            DCAPlanStore.shared.adoptRecommendedPortfolio(c)
                            store.showToast("已将四象限组合（\(c.slots.count)只指数）加入我的定投计划")
                        } label: {
                            Label("一键采纳至定投计划", systemImage: "checkmark.circle.fill")
                                .font(.system(size: 11.5, weight: .bold))
                                .foregroundStyle(theme.onAccent)
                                .frame(maxWidth: .infinity).padding(.vertical, 8.5)
                                .background(RoundedRectangle(cornerRadius: 10).fill(theme.rawGreen))
                        }.buttonStyle(ScalePressStyle())

                        if let onPort = onOpenPortfolioDCA {
                            Button {
                                RadarHaptics.light()
                                onPort()
                            } label: {
                                Label("四象限组合回测", systemImage: "chart.xyaxis.line")
                                    .font(.system(size: 11.5, weight: .bold))
                                    .foregroundStyle(theme.blue)
                                    .frame(maxWidth: .infinity).padding(.vertical, 8.5)
                                    .background(RoundedRectangle(cornerRadius: 10).fill(theme.blue.opacity(0.14)))
                            }.buttonStyle(ScalePressStyle())
                        }
                    }
                }
            }
        }
        .radarCard(padding: 13, highlight: true)
    }

    private func miniComboStat(_ title: String, _ val: String, _ col: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.system(size: 9.5)).foregroundStyle(theme.inkMuted)
            Text(val).font(.system(size: 12.5, weight: .bold, design: .monospaced)).foregroundStyle(col)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 9).padding(.vertical, 6)
        .liquidGlassInset(cornerRadius: 9)
    }
}

// MARK: - 9. 历史同估值温度区间未来 1Y/3Y 真实胜率矩阵卡（来自 index_valuation_stats）

struct HistoricalTempForwardReturnCard: View {
    @Environment(\.radarTheme) private var theme
    let indexName: String
    let currentTemp: Double
    let rows: [IndexValuationStatRow]

    private var currentBucket: Int {
        min(4, max(0, Int(currentTemp / 20.0)))
    }

    var body: some View {
        let curRow = rows.first { $0.bucketIdx == currentBucket }
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("历史分组 · 1 年与 3 年正收益占比", systemImage: "clock.arrow.circlepath")
                    .font(.system(size: 14, weight: .bold)).foregroundStyle(theme.ink)
                Spacer()
                Text("当前 \(Fmt.num(currentTemp, digits: 0))°")
                    .font(.system(size: 11, weight: .heavy, design: .monospaced))
                    .foregroundStyle(theme.accent)
                    .padding(.horizontal, 7).padding(.vertical, 2.5)
                    .background(Capsule().fill(theme.accent.opacity(0.14)))
            }

            if let cr = curRow {
                let winCol = cr.fwd1yWinRate >= 65 ? theme.rawGreen : (cr.fwd1yWinRate <= 40 ? theme.rawRed : theme.accent)
                Text("\(cr.method) · \(cr.bucketLabel) · 截至 \(cr.lastDay)\n1 年样本 \(cr.sampleDays) 个，3 年样本 \(cr.samples3) 个。1 年收益第 10 百分位 \(Fmt.signed(cr.tail10, digits: 1, suffix: "%"))，最差 \(Fmt.signed(cr.fwd1yMin, digits: 1, suffix: "%"))。\n隔日滚动样本有重叠。历史分位与当前综合温度口径不同，仅作区间参考。")
                    .font(.system(size: 11.8, weight: .medium))
                    .foregroundStyle(winCol)
                    .lineSpacing(2.6)
                    .padding(9)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .liquidGlassInset(cornerRadius: 10)
            }

            HStack(spacing: 4) {
                Text("温度档").frame(width: 74, alignment: .leading)
                Text("1年胜率").frame(maxWidth: .infinity, alignment: .trailing)
                Text("1年中位").frame(maxWidth: .infinity, alignment: .trailing)
                Text("3年胜率").frame(maxWidth: .infinity, alignment: .trailing)
                Text("3年中位").frame(maxWidth: .infinity, alignment: .trailing)
            }
            .font(.system(size: 9.5, weight: .semibold)).foregroundStyle(theme.inkMuted)
            Divider().overlay(theme.hairline)

            ForEach(rows) { r in
                let isCur = r.bucketIdx == currentBucket
                HStack(spacing: 4) {
                    HStack(spacing: 3) {
                        if isCur { Circle().fill(theme.accent).frame(width: 5, height: 5) }
                        Text(r.bucketLabel).lineLimit(1).minimumScaleFactor(0.8)
                    }
                    .font(.system(size: 10.5, weight: isCur ? .heavy : .semibold))
                    .foregroundStyle(isCur ? theme.accent : theme.ink)
                    .frame(width: 74, alignment: .leading)

                    Text("\(Fmt.num(r.fwd1yWinRate, digits: 0))%")
                        .font(.system(size: 10.8, weight: .bold, design: .monospaced))
                        .foregroundStyle(r.fwd1yWinRate >= 65 ? theme.rawGreen : (r.fwd1yWinRate <= 40 ? theme.rawRed : theme.ink))
                        .frame(maxWidth: .infinity, alignment: .trailing)

                    Text(Fmt.signed(r.fwd1yMedian, digits: 1, suffix: "%"))
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundStyle(r.fwd1yMedian >= 0 ? theme.upRed : theme.downGreen)
                        .frame(maxWidth: .infinity, alignment: .trailing)

                    Text(r.fwd3yWinRate >= 0 ? "\(Fmt.num(r.fwd3yWinRate, digits: 0))%" : "—")
                        .font(.system(size: 10.8, weight: .bold, design: .monospaced))
                        .foregroundStyle(r.fwd3yWinRate >= 70 ? theme.rawGreen : (r.fwd3yWinRate >= 0 && r.fwd3yWinRate <= 40 ? theme.rawRed : theme.inkMuted))
                        .frame(maxWidth: .infinity, alignment: .trailing)

                    Text(r.fwd3yWinRate >= 0 ? Fmt.signed(r.fwd3yMedian, digits: 1, suffix: "%") : "—")
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundStyle(r.fwd3yWinRate >= 0 ? (r.fwd3yMedian >= 0 ? theme.upRed : theme.downGreen) : theme.inkMuted)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                }
                .padding(.vertical, 4)
                .padding(.horizontal, isCur ? 6 : 0)
                .background(RoundedRectangle(cornerRadius: 7).fill(isCur ? theme.accent.opacity(0.11) : Color.clear))
            }
        }
        .radarCard(padding: 13)
    }
}

// MARK: - 10. 我的实盘定投作战计划与每期打卡账本（自动按实时温度算扣款 + 同步持仓账本 + 一键温度预警）

struct MyDCAExecutionPlanCard: View {
    @EnvironmentObject private var store: MarketStore
    @Environment(\.radarTheme) private var theme
    @ObservedObject private var planStore = DCAPlanStore.shared
    let eva: EvaPack
    let snapshot: V5Snapshot?
    let onOpenIndex: (String) -> Void

    @State private var expanded: Bool = true
    @State private var draft: ExecutionDraft?
    @State private var pendingRemoval: DCAPlanItem?

    var body: some View {
        let calc = planStore.computeThisPeriodOutflow(eva: eva, snapshot: snapshot)
        VStack(alignment: .leading, spacing: 10) {
            Button {
                withAnimation(RadarMotion.snappy) { expanded.toggle() }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "checklist.checked").font(.system(size: 14, weight: .bold)).foregroundStyle(theme.rawGreen)
                    VStack(alignment: .leading, spacing: 1.5) {
                        Text("我的定投作战计划 (\(planStore.plans.count)只)")
                            .font(.system(size: 14, weight: .bold)).foregroundStyle(theme.ink)
                        Text(planStore.plans.isEmpty ? "点上方「采纳组合」或单指数页添加持久化定投清单" : "各计划本期尚未打卡合计 ¥\(Fmt.num(calc.totalSuggested, digits: 2))")
                            .font(.system(size: 10.5, design: .monospaced)).foregroundStyle(planStore.plans.isEmpty ? theme.inkMuted : theme.rawGreen)
                    }
                    Spacer()
                    Image(systemName: expanded ? "chevron.up" : "chevron.down").font(.system(size: 11, weight: .bold)).foregroundStyle(theme.inkMuted)
                }
            }.buttonStyle(.plain)

            if expanded && (!planStore.plans.isEmpty || !planStore.records.isEmpty) {
                DCAMonthlyBudgetSummary(planStore: planStore)
                ForEach(planStore.plans.filter { !$0.enabled }) { paused in
                    HStack {
                        Text(paused.name).font(.subheadline)
                        Text("已暂停").font(.caption).foregroundStyle(theme.inkMuted)
                        Spacer()
                        Button("恢复") { planStore.togglePlan(id: paused.id) }
                        Button("移除", role: .destructive) { pendingRemoval = paused }
                    }.buttonStyle(.borderless).font(.subheadline)
                }
            }
            if expanded && !calc.items.isEmpty {
                HStack(spacing: 8) {
                    Text("估值日 \(eva.date) · 仅记账，不自动交易")
                        .font(.caption).foregroundStyle(theme.inkSecondary)
                    Spacer()
                    Button {
                        RadarHaptics.light()
                        store.generateDCAPlanAlerts(plans: planStore.plans.filter(\.enabled))
                    } label: {
                        Label("设温度预警", systemImage: "bell.badge.plus")
                            .font(.system(size: 10.5, weight: .bold)).foregroundStyle(theme.rawRed)
                            .padding(.horizontal, 8).padding(.vertical, 5)
                            .background(Capsule().fill(theme.rawRed.opacity(0.13)))
                    }.buttonStyle(.plain)
                }

                VStack(spacing: 7) {
                    ForEach(calc.items, id: \.plan.id) { row in
                        let col = row.mult >= 1.2 ? theme.rawGreen : (row.mult <= 0.4 ? theme.rawRed : theme.accent)
                        let todayDone = PlanCalendar.completed(row.plan, today: FastDateFmt.ymdShanghai())
                        HStack(spacing: 8) {
                            Button { onOpenIndex(row.plan.code) } label: {
                                VStack(alignment: .leading, spacing: 2) {
                                    HStack(spacing: 5) {
                                        Text(row.plan.name).font(.system(size: 13.5, weight: .bold)).foregroundStyle(theme.ink)
                                        Text(row.stageTitle == "待估值" ? "待估值" : "\(Fmt.num(row.temp, digits: 0))° · \(Fmt.num(row.mult, digits: 1))×")
                                            .font(.system(size: 9.5, weight: .bold, design: .monospaced)).foregroundStyle(col)
                                            .padding(.horizontal, 5.5).padding(.vertical, 1.5)
                                            .background(Capsule().fill(col.opacity(0.14)))
                                    }
                                    Text("\(row.plan.frequencyRaw) · 基准 ¥\(Fmt.num(row.plan.baseMonthlyAmount, digits: 0))/月 · 已投 \(row.plan.totalExecutedCount) 期 (¥\(Fmt.num(row.plan.totalExecutedAmount / 10000.0, digits: 2))万)")
                                        .font(.system(size: 10, design: .monospaced)).foregroundStyle(theme.inkMuted)
                                }
                                .contentShape(Rectangle())
                            }.buttonStyle(.plain)

                            Spacer(minLength: 4)

                            VStack(alignment: .trailing, spacing: 3) {
                                Text(todayDone ? "本期已投" : executionLabel(amount: row.suggested, stage: row.stageTitle))
                                    .font(.system(size: 13, weight: .heavy, design: .monospaced)).foregroundStyle(col)
                                HStack(spacing: 5) {
                                    if !todayDone && row.stageTitle != "待估值" {
                                        Button {
                                            RadarHaptics.medium()
                                            draft = ExecutionDraft(plan: row.plan, amount: row.suggested, temp: row.temp, multiplier: row.mult)
                                        } label: {
                                            Text(row.suggested > 0 ? "打卡" : "补记成交")
                                                .font(.system(size: 10, weight: .bold))
                                                .foregroundStyle(todayDone ? theme.inkMuted : theme.onAccent)
                                                .padding(.horizontal, 10).padding(.vertical, 7)
                                                .background(Capsule().fill(todayDone ? theme.cardSecondary : theme.rawGreen))
                                        }.buttonStyle(.plain).disabled(todayDone)
                                    }
                                    Menu {
                                        PlanParameterMenus(plan: row.plan, planStore: planStore)
                                        Button("暂停计划") { planStore.togglePlan(id: row.plan.id) }
                                        Button("移除计划", role: .destructive) { pendingRemoval = row.plan }
                                    } label: {
                                        Image(systemName: "ellipsis.circle").font(.title3).frame(width: 34, height: 36)
                                    }.accessibilityLabel("管理\(row.plan.name)定投计划")
                                }
                            }
                        }
                        .padding(9.5)
                        .liquidGlassInset(cornerRadius: 10)
                    }
                }
            }
        }
        .radarCard(padding: 13)
        .confirmationDialog("移除这项计划？已记账的持仓会保留。", isPresented: Binding(
            get: { pendingRemoval != nil }, set: { if !$0 { pendingRemoval = nil } }
        ), titleVisibility: .visible, presenting: pendingRemoval) { plan in
            Button("移除 \(plan.name)", role: .destructive) { planStore.removePlan(id: plan.id) }
        }
        .sheet(item: $draft) { item in
            ExecutionForm(draft: item) { amount, price, shares, sync in
                let saved = planStore.recordExecution(plan: item.plan, amount: amount, temperature: item.temp,
                    multiplier: item.multiplier, syncToLedger: sync, latestPrice: price, shares: shares,
                    note: sync ? "\(item.plan.etfSymbol) · \(shares) 份 × \(price)" : "手动确认")
                if saved { store.showToast(sync ? "已记录成交并同步持仓" : "已记入定投账本") }
                return saved
            }
        }
    }

    private func executionLabel(amount: Double, stage: String) -> String {
        if stage == "待估值" { return "数据待更新" }
        if stage == "预算调整" {
            return amount > 0 ? "限额后 ¥\(Fmt.num(amount, digits: 2))" : "预算不足"
        }
        return amount > 0 ? "¥\(Fmt.num(amount, digits: 2))" : "暂停新增"
    }
}

private struct PlanParameterMenus: View {
    let plan: DCAPlanItem
    @ObservedObject var planStore: DCAPlanStore

    var body: some View {
        Menu("周期 · \(plan.frequencyRaw)") {
            ForEach(DCAFrequency.allCases) { frequency in
                Button(frequency.rawValue) { update(frequency: frequency.rawValue) }
            }
        }
        Menu("偏好 · \(plan.riskProfileRaw)") {
            ForEach(DCARiskProfile.allCases) { risk in
                Button(risk.rawValue) { update(risk: risk.rawValue) }
            }
        }
    }

    private func update(frequency: String? = nil, risk: String? = nil) {
        planStore.addOrUpdatePlan(code: plan.code, name: plan.name, etfSymbol: plan.etfSymbol,
            baseMonthlyAmount: plan.baseMonthlyAmount, frequencyRaw: frequency ?? plan.frequencyRaw,
            riskProfileRaw: risk ?? plan.riskProfileRaw, paydayDay: plan.paydayDay)
    }
}

private struct DCAMonthlyBudgetSummary: View {
    @ObservedObject var planStore: DCAPlanStore
    @Environment(\.radarTheme) private var theme
    @State private var draft = ""
    @State private var editing = false

    var body: some View {
        let spent = planStore.spentThisMonth
        let limit = planStore.monthlyLimit
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("本月已投 ¥\(Fmt.num(spent, digits: 2))").font(.subheadline.weight(.semibold))
                Spacer()
                Button(limit > 0 ? "调整月限额" : "设月限额") {
                    draft = limit > 0 ? String(format: "%.2f", limit) : ""
                    editing = true
                }.font(.subheadline)
            }
            if limit > 0 {
                ProgressView(value: min(1, max(0, spent / limit))).tint(spent > limit ? theme.orange : theme.accent)
                Text("月限额 ¥\(Fmt.num(limit, digits: 2)) · \(spent > limit ? "已超" : "剩余") ¥\(Fmt.num(abs(limit - spent), digits: 2))")
                    .monospacedDigit()
                Text("按北京时间自然月汇总实际投入。未打卡计划超出余额时按比例缩减，本月后续各周不预留。").foregroundStyle(theme.inkSecondary)
            }
            if !planStore.records.isEmpty {
                DisclosureGroup("最近打卡") {
                    ForEach(Array(planStore.records.prefix(10))) { item in
                        HStack {
                            Text(item.date).monospacedDigit().foregroundStyle(theme.inkSecondary)
                            Text(item.name)
                            Spacer()
                            Text("¥\(Fmt.num(item.amount, digits: 2))").monospacedDigit()
                        }.padding(.vertical, 3)
                    }
                }
            }
        }
        .font(.caption)
        .padding(10)
        .liquidGlassInset(cornerRadius: 10)
        .alert("每月投入限额", isPresented: $editing) {
            TextField("输入金额（元）", text: $draft).keyboardType(.decimalPad)
            Button("保存") { if let value = Double(draft) { planStore.setMonthlyLimit(value) } }
                .disabled(!(0.01...1e10).contains(Double(draft) ?? 0))
            if limit > 0 { Button("取消限额", role: .destructive) { planStore.setMonthlyLimit(0) } }
            Button("返回", role: .cancel) {}
        } message: {
            Text("仅影响本机定投金额建议。仍可按真实成交额记账。")
        }
    }
}

private struct ExecutionDraft: Identifiable {
    let plan: DCAPlanItem
    let amount, temp, multiplier: Double
    var id: String { plan.id }
}

private struct ExecutionForm: View {
    @Environment(\.dismiss) private var dismiss
    let draft: ExecutionDraft
    let save: (Double, Double, Double, Bool) -> Bool
    @State private var sync = false
    @State private var cash = ""
    @State private var unit = ""
    @State private var quantity = ""
    @State private var error = false

    var body: some View {
        let px = Double(unit) ?? 0
        let count = Double(quantity) ?? 0
        let amount = sync ? px * count : (Double(cash) ?? 0)
        NavigationStack {
            Form {
                Section("确认已成交的金额") {
                    LabeledContent("本期参考", value: "¥\(Fmt.num(draft.amount, digits: 2))")
                    if !draft.plan.etfSymbol.isEmpty {
                        Toggle("同步 \(draft.plan.etfSymbol) 持仓", isOn: $sync)
                    }
                    if sync {
                        LabeledContent("持仓账本可用现金", value: "¥\(Fmt.num(PortfolioLedgerStore.shared.balance.yuan, digits: 2))")
                        Text("同步时会从账本扣款，现金不足请先充值。").font(.caption)
                        TextField("实际成交均价（元）", text: $unit).keyboardType(.decimalPad)
                        TextField("实际成交份额", text: $quantity).keyboardType(.numberPad)
                    } else {
                        TextField("实际投入金额（元）", text: $cash).keyboardType(.decimalPad)
                    }
                    LabeledContent("入账合计", value: "¥\(Fmt.num(amount, digits: 2))")
                    if let remaining = DCAPlanStore.shared.remainingThisMonth, amount > remaining + 0.00001 {
                        Text("超出本月剩余额度 ¥\(Fmt.num(remaining, digits: 2))。如已成交，请按实际金额记账。").foregroundStyle(.orange)
                    } else if amount > draft.amount { Text("本次超出参考金额，请核对。").foregroundStyle(.orange) }
                }
                Section("每期仅记录一次，不会向券商下单") {
                    Button("确认打卡") {
                        if save(amount, px, count, sync) { dismiss() } else { error = true }
                    }.disabled(!(0.01...1e10).contains(amount) || (sync && (px <= 0 || count <= 0 || count.rounded() != count)))
                    if error { Text(sync ? "未记账，请核对可用现金、成交数据和本期打卡状态。" : "计划已变化或本期已记录，请返回核对。").foregroundStyle(.red) }
                }
            }
            .navigationTitle(draft.plan.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } } }
        }
        .onAppear { cash = String(format: "%.2f", draft.amount) }
    }
}
