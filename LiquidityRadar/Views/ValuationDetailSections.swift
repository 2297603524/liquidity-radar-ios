import SwiftUI
import UIKit

// MARK: - 1. 综合估值温度仪表盘头卡（0–100° 多维温度 + 估值方法论 + 异常背离预警）

struct ValuationTemperatureHeroCard: View {
    @Environment(\.radarTheme) private var theme
    let report: ComprehensiveValuationReport

    private var stageColor: Color {
        switch report.stage.tone {
        case 2:  return theme.rawGreen
        case 1:  return theme.teal
        case 0:  return theme.accent
        case -1: return theme.orange
        default: return theme.rawRed
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            // 顶部元数据标签行
            HStack(spacing: 6) {
                Text(report.item.code)
                    .font(.system(size: 12, weight: .semibold, design: .monospaced))
                    .foregroundStyle(theme.inkMuted)
                tagChip(report.profile.category.rawValue, color: theme.blue)
                tagChip(report.profile.method.shortName, color: theme.purple)
                tagChip(report.profile.volatilityTier, color: report.profile.volatilityTier == "极高波" ? theme.rawRed : theme.inkSecondary)
                Spacer(minLength: 0)
            }

            // 综合估值温度 + 吸引力评分主读数
            HStack(alignment: .bottom, spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("综合估值温度")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(theme.inkMuted)
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text("\(Fmt.num(report.temperature, digits: 1))°")
                            .font(.system(size: 32, weight: .heavy, design: .monospaced))
                            .monospacedDigit()
                            .foregroundStyle(stageColor)
                        Text(report.stage.title)
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(stageColor)
                            .padding(.horizontal, 9).padding(.vertical, 3.5)
                            .background(Capsule().fill(stageColor.opacity(0.16)))
                    }
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 3) {
                    Text("定投吸引力")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(theme.inkMuted)
                    HStack(alignment: .firstTextBaseline, spacing: 2) {
                        Text("\(report.totalScore)")
                            .font(.system(size: 24, weight: .heavy, design: .monospaced))
                            .foregroundStyle(report.totalScore >= 65 ? theme.rawGreen : (report.totalScore <= 40 ? theme.rawRed : theme.accent))
                        Text("/100")
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(theme.inkMuted)
                    }
                }
            }

            // 6 段连续温度刻度条 + 当前指示针
            temperatureScaleBar

            // PE / PB 双分位进度条
            HStack(spacing: 12) {
                LiquidityGaugeBar(
                    title: report.hasPeDistortion ? "PE (失真/亏损)" : "PE 历史分位",
                    value: report.hasPeDistortion ? 0 : report.item.pePct,
                    tag: report.hasPeDistortion ? "失真" : "\(Fmt.num(report.item.pe, digits: 2))x"
                )
                LiquidityGaugeBar(
                    title: "PB 历史分位",
                    value: report.item.pbPct,
                    tag: "\(Fmt.num(report.item.pb, digits: 2))x"
                )
            }

            // PE 失真或 PE/PB 严重背离警示条
            if let alert = report.divergenceAlert {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(theme.orange)
                        .padding(.top, 1)
                    Text(alert)
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(theme.ink)
                        .lineSpacing(3)
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .fill(theme.orange.opacity(0.13))
                        .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(theme.orange.opacity(0.35), lineWidth: 0.8))
                )
            }

            // 指数结构与估值方法论简评
            VStack(alignment: .leading, spacing: 4) {
                Text(report.profile.cycleNote)
                    .font(.system(size: 12))
                    .foregroundStyle(theme.inkSecondary)
                    .lineSpacing(3)
                Text("定价基准：\(report.profile.method.rawValue) · 无风险锚 \(report.riskFreeLabel) \(Fmt.num(report.riskFreeRate, digits: 2))% · \(report.liquidityLabel) \(Fmt.num(report.liquidityScore, digits: 1))")
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundStyle(theme.inkMuted)
            }
        }
        .radarCard(padding: 14, highlight: true)
    }

    private var temperatureScaleBar: some View {
        VStack(spacing: 5) {
            GeometryReader { geo in
                let w = max(1, geo.size.width)
                let pos = min(max(report.temperature / 100.0, 0.01), 0.99) * w
                ZStack(alignment: .leading) {
                    HStack(spacing: 2) {
                        Capsule().fill(theme.rawGreen.opacity(0.85)).frame(width: w * 0.15)
                        Capsule().fill(theme.teal.opacity(0.80)).frame(width: w * 0.15)
                        Capsule().fill(theme.teal.opacity(0.45)).frame(width: w * 0.15)
                        Capsule().fill(theme.accent.opacity(0.70)).frame(width: w * 0.20)
                        Capsule().fill(theme.orange.opacity(0.80)).frame(width: w * 0.15)
                        Capsule().fill(theme.rawRed.opacity(0.90))
                    }
                    .frame(height: 7)

                    Circle()
                        .fill(theme.ink)
                        .frame(width: 13, height: 13)
                        .overlay(Circle().strokeBorder(stageColor, lineWidth: 2.5))
                        .offset(x: min(max(0, pos - 6.5), w - 13))
                }
            }
            .frame(height: 14)

            HStack {
                Text("0° 冰点").foregroundStyle(theme.rawGreen)
                Spacer()
                Text("30° 低估").foregroundStyle(theme.teal)
                Spacer()
                Text("50° 中枢").foregroundStyle(theme.accent)
                Spacer()
                Text("70° 警戒").foregroundStyle(theme.orange)
                Spacer()
                Text("100° 过热").foregroundStyle(theme.rawRed)
            }
            .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
        }
    }

    private func tagChip(_ text: String, color: Color) -> some View {
        Text(text)
            .font(.system(size: 10, weight: .bold))
            .foregroundStyle(color)
            .padding(.horizontal, 7).padding(.vertical, 2.5)
            .background(Capsule().fill(color.opacity(0.14)))
    }
}

// MARK: - 2. 交互式专属定投作战方案卡（实时调预算/频率/风险偏好 + 执行清单 + 止盈方案）

struct InteractiveDCAPlanCard: View {
    @Environment(\.radarTheme) private var theme
    let report: ComprehensiveValuationReport
    let hasTenYearChart: Bool
    let onOpenSimulator: () -> Void

    @State private var baseMonthlyBudget: Double = 3000
    @State private var frequency: DCAFrequency = .monthly
    @State private var riskProfile: DCARiskProfile = .balanced

    private var plan: PersonalizedDCAPlan {
        ValuationDCAEngine.computePlan(
            report: report,
            baseMonthlyBudget: baseMonthlyBudget,
            frequency: frequency,
            riskProfile: riskProfile
        )
    }

    private var accentColor: Color {
        if plan.recommendedMultiplier >= 1.2 { return theme.rawGreen }
        if plan.recommendedMultiplier >= 0.7 { return theme.accent }
        return theme.rawRed
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                HStack(spacing: 6) {
                    Image(systemName: "target")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(accentColor)
                    Text("专属智能定投作战方案")
                        .font(.system(size: 15.5, weight: .bold))
                        .foregroundStyle(theme.ink)
                }
                Spacer()
                Text(plan.recommendedMultiplier <= 0.01 ? "暂停加仓" : "\(Fmt.num(plan.recommendedMultiplier, digits: 1))× 倍率")
                    .font(.system(size: 12, weight: .heavy, design: .monospaced))
                    .foregroundStyle(theme.onAccent)
                    .padding(.horizontal, 10).padding(.vertical, 4)
                    .background(Capsule().fill(accentColor))
            }

            // 一句话核心执行指令
            Text(plan.actionHeadline)
                .font(.system(size: 13.5, weight: .bold))
                .foregroundStyle(accentColor)
                .lineSpacing(3)

            // 关键输出 4 宫格
            HStack(spacing: 7) {
                planMetricCell("本期建议/月", plan.monthlySuggestedAmount <= 0 ? "¥0" : "¥\(Fmt.num(plan.monthlySuggestedAmount, digits: 0))", accentColor)
                planMetricCell("每\(frequency.rawValue)扣款", plan.perPeriodAmount <= 0 ? "¥0" : "¥\(Fmt.num(plan.perPeriodAmount, digits: 0))", theme.ink)
                planMetricCell("单指仓位上限", "≤\(Int(plan.suggestedMaxWeightPct))%", theme.blue)
                planMetricCell("现金安全垫", "\(Int(plan.cashReserveSuggestionPct))%", theme.purple)
            }

            // 参数交互调节区
            VStack(alignment: .leading, spacing: 9) {
                VStack(spacing: 3) {
                    HStack {
                        Text("基准月定投预算")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(theme.inkSecondary)
                        Spacer()
                        Text("¥\(Fmt.num(baseMonthlyBudget, digits: 0)) / 月")
                            .font(.system(size: 13, weight: .bold, design: .monospaced))
                            .foregroundStyle(theme.accent)
                    }
                    Slider(value: $baseMonthlyBudget, in: 500...30000, step: 500)
                        .tint(theme.accent)
                }

                HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("扣款频率").font(.system(size: 10.5, weight: .semibold)).foregroundStyle(theme.inkMuted)
                        HStack(spacing: 4) {
                            ForEach(DCAFrequency.allCases) { f in
                                pillChoice(f.rawValue, active: frequency == f) { frequency = f }
                            }
                        }
                    }
                    Spacer(minLength: 6)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("风险偏好").font(.system(size: 10.5, weight: .semibold)).foregroundStyle(theme.inkMuted)
                        HStack(spacing: 4) {
                            ForEach(DCARiskProfile.allCases) { rp in
                                pillChoice(String(rp.rawValue.prefix(2)), active: riskProfile == rp) { riskProfile = rp }
                            }
                        }
                    }
                }
            }
            .padding(10)
            .liquidGlassInset(cornerRadius: 12)

            // 具体执行纪律清单
            VStack(alignment: .leading, spacing: 6) {
                Text("落地执行纪律")
                    .font(.system(size: 12.5, weight: .bold))
                    .foregroundStyle(theme.ink)
                ForEach(Array(plan.executionChecklist.enumerated()), id: \.offset) { idx, line in
                    HStack(alignment: .top, spacing: 7) {
                        Text("\(idx + 1)")
                            .font(.system(size: 10, weight: .heavy, design: .monospaced))
                            .foregroundStyle(theme.accent)
                            .frame(width: 16, height: 16)
                            .background(Circle().fill(theme.accent.opacity(0.16)))
                            .padding(.top, 1)
                        Text(line)
                            .font(.system(size: 12))
                            .foregroundStyle(theme.inkSecondary)
                            .lineSpacing(3)
                    }
                }
            }

            // 三段式止盈退出方案
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 5) {
                    Image(systemName: "flag.checkered")
                        .font(.system(size: 11.5, weight: .bold))
                        .foregroundStyle(theme.rawRed)
                    Text("三段式止盈退出纪律")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(theme.ink)
                }
                Text(plan.takeProfitPlan)
                    .font(.system(size: 11.8))
                    .foregroundStyle(theme.inkSecondary)
                    .lineSpacing(3.2)
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .liquidGlassInset(cornerRadius: 11)

            // 一键跳转 10 年智能定投回测
            Button {
                RadarHaptics.light()
                onOpenSimulator()
            } label: {
                HStack {
                    Image(systemName: "calendar.badge.clock")
                        .font(.system(size: 13.5, weight: .bold))
                    Text(hasTenYearChart ? "用「\(report.item.name)」真实 10 年数据做智能定投回测" : "打开 10 年指数估值智能定投模拟器")
                        .font(.system(size: 13, weight: .bold))
                    Spacer()
                    Image(systemName: "arrow.right")
                        .font(.system(size: 11.5, weight: .bold))
                }
                .foregroundStyle(theme.onAccent)
                .padding(.horizontal, 13).padding(.vertical, 10.5)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(theme.accent))
            }
            .buttonStyle(ScalePressStyle())
        }
        .radarCard(padding: 14)
    }

    private func planMetricCell(_ title: String, _ val: String, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.system(size: 9.5)).foregroundStyle(theme.inkMuted).lineLimit(1)
            Text(val).font(.system(size: 12, weight: .bold, design: .monospaced)).foregroundStyle(color).lineLimit(1).minimumScaleFactor(0.75)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 7).padding(.vertical, 7)
        .liquidGlassInset(cornerRadius: 10)
    }

    private func pillChoice(_ title: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button {
            RadarHaptics.selection()
            action()
        } label: {
            Text(title)
                .font(.system(size: 11, weight: active ? .bold : .medium))
                .foregroundStyle(active ? theme.onAccent : theme.inkSecondary)
                .padding(.horizontal, 8.5).padding(.vertical, 5)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(active ? theme.accent : theme.cardSecondary))
        }
        .buttonStyle(.plain)
    }
}

// MARK: - 3. 6 档全周期「买-持-卖」触发纪律阶梯表

struct DCADisciplineLadderCard: View {
    @Environment(\.radarTheme) private var theme
    let report: ComprehensiveValuationReport

    private func colorForStage(_ s: DCATempStage) -> Color {
        switch s.tone {
        case 2:  return theme.rawGreen
        case 1:  return theme.teal
        case 0:  return theme.accent
        case -1: return theme.orange
        default: return theme.rawRed
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                HStack(spacing: 6) {
                    Image(systemName: "slider.vertical.3")
                        .font(.system(size: 13.5, weight: .bold))
                        .foregroundStyle(theme.accent)
                    Text("全周期 6 档「买-持-卖」触发纪律表")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(theme.ink)
                }
                Spacer()
                Text(report.peBand != nil ? "精确PE/PB锚" : "分位锚")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(theme.inkMuted)
            }

            VStack(spacing: 6) {
                ForEach(report.disciplineTiers) { tier in
                    let col = colorForStage(tier.stage)
                    VStack(alignment: .leading, spacing: 5) {
                        HStack(spacing: 6) {
                            Text(tier.stage.title)
                                .font(.system(size: 12.5, weight: .bold))
                                .foregroundStyle(col)
                            Text(tier.tempRangeLabel)
                                .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                                .foregroundStyle(theme.inkMuted)
                            if tier.isCurrent {
                                Text("当前所在")
                                    .font(.system(size: 9.5, weight: .heavy))
                                    .foregroundStyle(theme.onAccent)
                                    .padding(.horizontal, 6).padding(.vertical, 2)
                                    .background(Capsule().fill(col))
                            }
                            Spacer()
                            if tier.takeProfitPct > 0 && tier.multiplier <= 0.01 {
                                Text("止盈 \(tier.takeProfitPct)%/月")
                                    .font(.system(size: 11.5, weight: .bold, design: .monospaced))
                                    .foregroundStyle(theme.rawRed)
                            } else {
                                Text("\(Fmt.num(tier.multiplier, digits: 1))× 定投")
                                    .font(.system(size: 11.5, weight: .bold, design: .monospaced))
                                    .foregroundStyle(col)
                            }
                        }

                        HStack(spacing: 10) {
                            Text(tier.peTriggerText)
                                .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                                .foregroundStyle(theme.ink)
                            Text("·").foregroundStyle(theme.inkMuted)
                            Text(tier.pbTriggerText)
                                .font(.system(size: 10.5, design: .monospaced))
                                .foregroundStyle(theme.inkSecondary)
                            Spacer()
                            Text(tier.actionTitle)
                                .font(.system(size: 10.5, weight: .semibold))
                                .foregroundStyle(theme.inkSecondary)
                        }

                        if tier.isCurrent {
                            Text(tier.actionDetail)
                                .font(.system(size: 11.5))
                                .foregroundStyle(theme.ink)
                                .lineSpacing(2.5)
                        }
                    }
                    .padding(.horizontal, 10).padding(.vertical, 8.5)
                    .background(
                        RoundedRectangle(cornerRadius: 11, style: .continuous)
                            .fill(tier.isCurrent ? col.opacity(0.14) : theme.cardSecondary.opacity(0.65))
                            .overlay(
                                RoundedRectangle(cornerRadius: 11, style: .continuous)
                                    .strokeBorder(tier.isCurrent ? col.opacity(0.65) : theme.hairline, lineWidth: tier.isCurrent ? 1.2 : 0.6)
                            )
                    )
                }
            }
        }
        .radarCard(padding: 14)
    }
}

// MARK: - 4. 博格公式预期年化收益拆解 + 四维机构打分卡

struct BogleAndFourDimCard: View {
    @Environment(\.radarTheme) private var theme
    let report: ComprehensiveValuationReport

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            // 博格三因子拆解
            HStack {
                HStack(spacing: 6) {
                    Image(systemName: "function")
                        .font(.system(size: 13.5, weight: .bold))
                        .foregroundStyle(theme.accent)
                    Text("博格公式 · 预期年化回报拆解")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(theme.ink)
                }
                Spacer()
                Text("约 \(Fmt.num(report.bogle.totalExpectedPct, digits: 1))%/年")
                    .font(.system(size: 14, weight: .heavy, design: .monospaced))
                    .foregroundStyle(report.bogle.totalExpectedPct >= 10 ? theme.rawGreen : theme.accent)
            }

            HStack(spacing: 7) {
                boglePill("① 股息现金流", "+\(Fmt.num(report.bogle.dividendYieldPct, digits: 2))%", theme.rawGreen)
                boglePill("② 盈利复利", "+\(Fmt.num(report.bogle.earningsGrowthPct, digits: 1))%", theme.blue)
                boglePill("③ 估值回归", Fmt.signed(report.bogle.valuationReversionPct, digits: 1, suffix: "%"), report.bogle.valuationReversionPct >= 0 ? theme.teal : theme.rawRed)
            }

            Text(report.bogle.explanation)
                .font(.system(size: 11.5))
                .foregroundStyle(theme.inkSecondary)
                .lineSpacing(3)

            Divider().overlay(theme.hairline)

            // 格雷厄姆安全边际与核心定价指标
            HStack(spacing: 7) {
                statMini("盈利收益率", report.hasPeDistortion ? "—" : "\(Fmt.num(report.earningsYield, digits: 2))%", theme.ink)
                statMini("专属ERP", report.hasPeDistortion ? "—" : Fmt.signed(report.indexERP, digits: 2, suffix: "%"), report.indexERP >= 4.0 ? theme.rawGreen : theme.accent)
                statMini("股息-国债", Fmt.signed(report.divSpread, digits: 2, suffix: "%"), report.divSpread >= 0 ? theme.rawGreen : theme.inkSecondary)
                statMini("PB/ROE", report.pbPerRoe.map { Fmt.num($0, digits: 2) } ?? "—", (report.pbPerRoe ?? 9) <= 1.5 ? theme.rawGreen : theme.ink)
            }

            HStack(alignment: .top, spacing: 6) {
                Image(systemName: "shield.lefthalf.filled")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(theme.accent)
                    .padding(.top, 1)
                Text(report.grahamNumberHint)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(theme.ink)
                    .lineSpacing(2.5)
            }
            .padding(9)
            .frame(maxWidth: .infinity, alignment: .leading)
            .liquidGlassInset(cornerRadius: 10)

            Divider().overlay(theme.hairline)

            // 四维量化打分
            VStack(alignment: .leading, spacing: 8) {
                Text("四维机构量化打分")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(theme.ink)
                ForEach(report.dimensions) { dim in
                    let col: Color = dim.score >= 68 ? theme.rawGreen : (dim.score <= 40 ? theme.rawRed : theme.accent)
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(dim.title).font(.system(size: 12, weight: .semibold)).foregroundStyle(theme.ink)
                            Text(dim.tag).font(.system(size: 10, weight: .bold)).foregroundStyle(col)
                                .padding(.horizontal, 6).padding(.vertical, 1.5)
                                .background(Capsule().fill(col.opacity(0.14)))
                            Spacer()
                            Text("\(dim.score) 分").font(.system(size: 12, weight: .bold, design: .monospaced)).foregroundStyle(col)
                        }
                        ProgressBarSlim(ratio: Double(dim.score) / 100.0, color: col).frame(height: 5)
                        Text(dim.detail).font(.system(size: 10.5)).foregroundStyle(theme.inkMuted)
                    }
                }
            }
        }
        .radarCard(padding: 14)
    }

    private func boglePill(_ title: String, _ val: String, _ col: Color) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.system(size: 10)).foregroundStyle(theme.inkMuted).lineLimit(1)
            Text(val).font(.system(size: 14, weight: .heavy, design: .monospaced)).foregroundStyle(col).lineLimit(1).minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 9).padding(.vertical, 8)
        .liquidGlassInset(cornerRadius: 10)
    }

    private func statMini(_ title: String, _ val: String, _ col: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.system(size: 9.5)).foregroundStyle(theme.inkMuted).lineLimit(1)
            Text(val).font(.system(size: 11.5, weight: .bold, design: .monospaced)).foregroundStyle(col).lineLimit(1).minimumScaleFactor(0.75)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 7).padding(.vertical, 7)
        .liquidGlassInset(cornerRadius: 9)
    }
}

// MARK: - 5. 10 年历史估值精密统计带（Z-Score / 7 档分位标尺 / 均值回归盈亏比）

struct ValuationBandStatsCard: View {
    @Environment(\.radarTheme) private var theme
    let band: ValuationBandStats

    private var digits: Int { band.metricName == "PB" ? 2 : 1 }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("\(band.metricName) 历史分布与均值回归测算")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(theme.ink)
                Spacer()
                Text("\(Fmt.num(band.spanYears, digits: 1))年 · \(band.sampleCount)样本")
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundStyle(theme.inkMuted)
            }

            // 均值回归空间 + Z-Score + 盈亏比
            HStack(spacing: 7) {
                bandBox("回归中位空间", Fmt.signed(band.upsideToMedianPct, digits: 1, suffix: "%"), band.upsideToMedianPct >= 0 ? theme.rawGreen : theme.rawRed)
                bandBox("极寒(P15)风险", Fmt.signed(band.downsideToP15Pct, digits: 1, suffix: "%"), band.downsideToP15Pct >= 0 ? theme.rawGreen : theme.orange)
                bandBox("隐含盈亏比", band.riskRewardRatio > 0 ? "\(Fmt.num(band.riskRewardRatio, digits: 2)):1" : "偏低", band.riskRewardRatio >= 1.5 ? theme.rawGreen : theme.accent)
                bandBox("Z-Score", Fmt.signed(band.zScore, digits: 2, suffix: "σ"), band.zScore <= -0.8 ? theme.rawGreen : (band.zScore >= 0.8 ? theme.rawRed : theme.ink))
            }

            // 7 档历史分位精确标尺
            VStack(alignment: .leading, spacing: 5) {
                HStack {
                    Text("历史精确分位标尺")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(theme.inkMuted)
                    Spacer()
                    Text("均值 \(Fmt.num(band.mean, digits: digits)) · 区间 \(Fmt.num(band.minVal, digits: digits))–\(Fmt.num(band.maxVal, digits: digits))")
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(theme.inkMuted)
                }

                HStack(spacing: 4) {
                    qCell("P10", band.p10, theme.rawGreen)
                    qCell("P20", band.p20, theme.rawGreen)
                    qCell("P30", band.p30, theme.teal)
                    qCell("中位", band.p50, theme.accent)
                    qCell("P70", band.p70, theme.orange)
                    qCell("P80", band.p80, theme.rawRed)
                    qCell("P90", band.p90, theme.rawRed)
                }
            }
        }
        .radarCard(padding: 13)
    }

    private func bandBox(_ title: String, _ val: String, _ col: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.system(size: 9.5)).foregroundStyle(theme.inkMuted).lineLimit(1)
            Text(val).font(.system(size: 12, weight: .bold, design: .monospaced)).foregroundStyle(col).lineLimit(1).minimumScaleFactor(0.75)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 7).padding(.vertical, 7)
        .liquidGlassInset(cornerRadius: 9)
    }

    private func qCell(_ label: String, _ val: Double, _ col: Color) -> some View {
        VStack(spacing: 2) {
            Text(label).font(.system(size: 9, weight: .bold)).foregroundStyle(col)
            Text(Fmt.num(val, digits: digits)).font(.system(size: 10.5, weight: .bold, design: .monospaced)).foregroundStyle(theme.ink).lineLimit(1).minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(col.opacity(0.10)))
    }
}

// MARK: - 6. 实盘场内跟踪 ETF 直达卡（SQLite 毫秒级读取真实价格与成交额）

struct LinkedETFsCard: View {
    @Environment(\.radarTheme) private var theme
    let indexName: String
    let etfs: [CNFundItem]
    var otcFunds: [OTCIndexFundInfo] = []
    let onSelectETF: (CNFundItem) -> Void
    @State private var copiedCode: String? = nil

    var body: some View {
        if !etfs.isEmpty || !otcFunds.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    HStack(spacing: 6) {
                        Image(systemName: etfs.isEmpty ? "building.columns.fill" : "arrow.triangle.branch")
                            .font(.system(size: 13.5, weight: .bold))
                            .foregroundStyle(theme.blue)
                        Text(etfs.isEmpty ? "关联场外指数基金（暂无场内 ETF）" : "关联实盘场内 ETF（点入看 K 线）")
                            .font(.system(size: 14.5, weight: .bold))
                            .foregroundStyle(theme.ink)
                    }
                    Spacer()
                    Text(etfs.isEmpty ? "\(otcFunds.count) 只场外" : "\(etfs.count) 只主力")
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundStyle(theme.inkMuted)
                }

                if !etfs.isEmpty {
                    VStack(spacing: 0) {
                        ForEach(Array(etfs.enumerated()), id: \.element.id) { idx, etf in
                            Button {
                                RadarHaptics.light()
                                onSelectETF(etf)
                            } label: {
                                HStack(spacing: 10) {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(etf.name)
                                            .font(.system(size: 13.5, weight: .bold))
                                            .foregroundStyle(theme.ink)
                                            .lineLimit(1)
                                        Text("\(etf.code) · \(etf.fundType) · 日额 \(Fmt.num(etf.amountYi, digits: 2))亿")
                                            .font(.system(size: 10.5, design: .monospaced))
                                            .foregroundStyle(theme.inkMuted)
                                    }
                                    Spacer()
                                    VStack(alignment: .trailing, spacing: 2) {
                                        Text("¥\(Fmt.num(etf.price, digits: 3))")
                                            .font(.system(size: 13.5, weight: .bold, design: .monospaced))
                                            .foregroundStyle(theme.ink)
                                        Text(Fmt.signed(etf.pct, digits: 2, suffix: "%"))
                                            .font(.system(size: 11, weight: .bold, design: .monospaced))
                                            .foregroundStyle(etf.pct >= 0 ? theme.upRed : theme.downGreen)
                                    }
                                    Image(systemName: "chevron.right")
                                        .font(.system(size: 10.5, weight: .semibold))
                                        .foregroundStyle(theme.inkMuted)
                                }
                                .padding(.vertical, 9)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            if idx < etfs.count - 1 {
                                Divider().overlay(theme.hairline)
                            }
                        }
                    }
                }

                if !otcFunds.isEmpty {
                    if !etfs.isEmpty {
                        Divider().overlay(theme.hairline)
                        Text("关联场外指数/联接基金（点代码复制）")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(theme.inkSecondary)
                    } else {
                        Text("\(indexName) 目前尚无场内上市 ETF，以下为精准跟踪该指数的主流场外指数基金（点击代码一键复制）：")
                            .font(.system(size: 11.5))
                            .foregroundStyle(theme.inkSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    VStack(spacing: 0) {
                        ForEach(Array(otcFunds.enumerated()), id: \.element.id) { idx, f in
                            Button {
                                UIPasteboard.general.string = f.code
                                RadarHaptics.success()
                                copiedCode = f.code
                            } label: {
                                HStack(spacing: 10) {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(f.name)
                                            .font(.system(size: 13.5, weight: .bold))
                                            .foregroundStyle(theme.ink)
                                            .lineLimit(1)
                                        Text("\(f.code) · \(f.manager) · \(f.note)")
                                            .font(.system(size: 10.5, design: .monospaced))
                                            .foregroundStyle(theme.inkMuted)
                                            .lineLimit(1)
                                    }
                                    Spacer()
                                    Text(copiedCode == f.code ? "已复制" : "复制代码")
                                        .font(.system(size: 10.5, weight: .bold))
                                        .foregroundStyle(copiedCode == f.code ? theme.rawGreen : theme.accent)
                                        .padding(.horizontal, 8).padding(.vertical, 4)
                                        .background(Capsule().fill((copiedCode == f.code ? theme.rawGreen : theme.accent).opacity(0.14)))
                                }
                                .padding(.vertical, 8.5)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            if idx < otcFunds.count - 1 {
                                Divider().overlay(theme.hairline)
                            }
                        }
                    }
                }
            }
            .radarCard(padding: 13)
        }
    }
}

// MARK: - 7. 专属风控与避坑清单卡

struct ValuationRiskChecklistCard: View {
    @Environment(\.radarTheme) private var theme
    let warnings: [String]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "exclamationmark.shield.fill")
                    .font(.system(size: 13.5, weight: .bold))
                    .foregroundStyle(theme.orange)
                Text("专属风控与避坑指南")
                    .font(.system(size: 14.5, weight: .bold))
                    .foregroundStyle(theme.ink)
            }
            ForEach(Array(warnings.enumerated()), id: \.offset) { _, w in
                HStack(alignment: .top, spacing: 7) {
                    Circle().fill(theme.orange).frame(width: 5, height: 5).padding(.top, 6)
                    Text(w)
                        .font(.system(size: 12))
                        .foregroundStyle(theme.inkSecondary)
                        .lineSpacing(3.2)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .radarCard(padding: 13)
    }
}


// MARK: - 8. 全市场 63 指数估值温度计 + 今日四象限黄金定投组合生成器（用于 MacroView 顶栏）

struct MarketValuationPulseAndComboCard: View {
    @Environment(\.radarTheme) private var theme
    let eva: EvaPack
    let snapshot: V5Snapshot?
    let onOpenIndex: (String) -> Void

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

            // 低估/适中/高估分布比例条
            let total = max(1, p.lowCount + p.fairCount + p.highCount)
            GeometryReader { geo in
                let w = max(1, geo.size.width)
                HStack(spacing: 2) {
                    if p.lowCount > 0 {
                        Capsule().fill(theme.rawGreen).frame(width: w * CGFloat(p.lowCount) / CGFloat(total))
                    }
                    if p.fairCount > 0 {
                        Capsule().fill(theme.accent).frame(width: w * CGFloat(p.fairCount) / CGFloat(total))
                    }
                    if p.highCount > 0 {
                        Capsule().fill(theme.rawRed)
                    }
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
