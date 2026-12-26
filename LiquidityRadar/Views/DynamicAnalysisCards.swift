import SwiftUI

// MARK: - 1. 个股 5 维动态量化 + 基本面 + 排雷诊断卡（100% 液态玻璃）

struct StockDynamicAnalysisCard: View {
    @Environment(\.radarTheme) private var theme
    let report: StockDynamicReport
    let currency: String
    let digits: Int
    @State private var expanded: Bool = true

    private var toneColor: Color {
        report.stanceTone > 0 ? theme.upRed : (report.stanceTone < 0 ? theme.downGreen : theme.accent)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            // 标题 + 实时动态总分
            HStack(alignment: .center) {
                HStack(spacing: 6) {
                    Image(systemName: "sparkles.rectangle.stack.fill")
                        .font(.system(size: 14, weight: .bold)).foregroundStyle(theme.accent)
                    Text("实时动态综合诊股").font(.system(size: 15, weight: .bold)).foregroundStyle(theme.ink)
                }
                Spacer()
                HStack(spacing: 6) {
                    Text(report.stance).font(.system(size: 10.5, weight: .bold)).foregroundStyle(toneColor)
                        .padding(.horizontal, 7.5).padding(.vertical, 3).background(Capsule().fill(toneColor.opacity(0.16)))
                    Text("\(report.totalScore)分")
                        .font(.system(size: 17, weight: .heavy, design: .monospaced)).foregroundStyle(toneColor)
                        .contentTransition(.numericText())
                }
            }

            // 动态核心结论
            Text(report.executiveVerdict)
                .font(.system(size: 12.5)).lineSpacing(3.5).foregroundStyle(theme.inkSecondary)

            // 关键价位与前瞻估值条
            HStack(spacing: 7) {
                levelPill("动态支撑", "\(currency)\(Fmt.num(report.supportPrice, digits: digits))", theme.rawGreen)
                levelPill("MA20 强弱线", "\(currency)\(Fmt.num(report.ma20, digits: digits))", theme.blue)
                levelPill("动态压力", "\(currency)\(Fmt.num(report.resistancePrice, digits: digits))", theme.rawRed)
                if let up = report.targetUpsidePct {
                    levelPill("一致目标空间", Fmt.signed(up, digits: 1, suffix: "%"), up >= 0 ? theme.upRed : theme.downGreen)
                }
            }

            // 4 大排雷扫描灯
            if !report.riskBadges.isEmpty {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 7), GridItem(.flexible(), spacing: 7)], spacing: 7) {
                    ForEach(report.riskBadges) { b in
                        let col = b.isDanger ? theme.rawRed : theme.rawGreen
                        HStack(spacing: 5) {
                            Image(systemName: b.isDanger ? "exclamationmark.triangle.fill" : "checkmark.shield.fill")
                                .font(.system(size: 11, weight: .bold)).foregroundStyle(col)
                            Text(b.label).font(.system(size: 11, weight: .bold)).foregroundStyle(theme.ink).lineLimit(1).minimumScaleFactor(0.8)
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 9).padding(.vertical, 6.5)
                        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(col.opacity(0.11))
                            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(col.opacity(0.30), lineWidth: 0.7)))
                    }
                }
            }

            // 5 维动态评分拆解（可折叠）
            Button {
                withAnimation(RadarMotion.snappy) { expanded.toggle() }
            } label: {
                HStack {
                    Text("五维实时量化拆解与多空要点").font(.system(size: 12, weight: .bold)).foregroundStyle(theme.accent)
                    Spacer()
                    Text("数据基准 \(report.updatedTag)").font(.system(size: 10, design: .monospaced)).foregroundStyle(theme.inkMuted)
                    Image(systemName: expanded ? "chevron.up" : "chevron.down").font(.system(size: 10, weight: .bold)).foregroundStyle(theme.accent)
                }
            }.buttonStyle(.plain)

            if expanded {
                VStack(spacing: 8) {
                    ForEach(report.dimensions) { dim in
                        let col = dim.score >= 68 ? theme.upRed : (dim.score <= 40 ? theme.downGreen : theme.accent)
                        VStack(alignment: .leading, spacing: 3.5) {
                            HStack {
                                Text(dim.title).font(.system(size: 11.5, weight: .bold)).foregroundStyle(theme.ink)
                                Spacer()
                                Text(dim.summary).font(.system(size: 10.5)).foregroundStyle(theme.inkMuted).lineLimit(1)
                                Text("\(dim.score)").font(.system(size: 12, weight: .bold, design: .monospaced)).foregroundStyle(col).frame(width: 26, alignment: .trailing)
                            }
                            ProgressBarSlim(ratio: Double(dim.score) / 100.0, color: col).frame(height: 4.5)
                        }
                    }

                    if !report.highlights.isEmpty {
                        Divider().overlay(theme.hairline).padding(.vertical, 2)
                        VStack(alignment: .leading, spacing: 5) {
                            ForEach(Array(report.highlights.prefix(5).enumerated()), id: \.offset) { _, line in
                                HStack(alignment: .top, spacing: 6) {
                                    Circle().fill(theme.accent).frame(width: 4.5, height: 4.5).padding(.top, 5.5)
                                    Text(line).font(.system(size: 11.5)).lineSpacing(2.5).foregroundStyle(theme.inkSecondary)
                                }
                            }
                        }
                    }
                }
            }
        }.radarCard(padding: 13, highlight: true)
    }

    private func levelPill(_ title: String, _ val: String, _ col: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.system(size: 9.5)).foregroundStyle(theme.inkMuted).lineLimit(1)
            Text(val).font(.system(size: 11.5, weight: .bold, design: .monospaced)).foregroundStyle(col).lineLimit(1).minimumScaleFactor(0.75)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 8).padding(.vertical, 7)
        .liquidGlassInset(cornerRadius: 10)
    }
}

// MARK: - 2. 指数与跨资产宏观联动动态研判卡（100% 液态玻璃）

struct IndexDynamicAnalysisCard: View {
    @Environment(\.radarTheme) private var theme
    let report: IndexDynamicReport

    private var toneColor: Color {
        report.regimeTone > 0 ? theme.upRed : (report.regimeTone < 0 ? theme.downGreen : theme.accent)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack {
                HStack(spacing: 6) {
                    Image(systemName: "waveform.path.ecg.rectangle.fill")
                        .font(.system(size: 14, weight: .bold)).foregroundStyle(theme.accent)
                    Text("实时宏观联动动态研判").font(.system(size: 15, weight: .bold)).foregroundStyle(theme.ink)
                }
                Spacer()
                Text("\(report.regimeLabel) · \(report.macroScore)分")
                    .font(.system(size: 11, weight: .bold, design: .monospaced)).foregroundStyle(toneColor)
                    .padding(.horizontal, 8).padding(.vertical, 3).background(Capsule().fill(toneColor.opacity(0.15)))
            }

            ProgressBarSlim(ratio: Double(report.macroScore) / 100.0, color: toneColor).frame(height: 5)

            Text(report.verdict)
                .font(.system(size: 12.5)).lineSpacing(3.5).foregroundStyle(theme.inkSecondary)

            HStack(spacing: 7) {
                statBox("近1年分位", "\(Fmt.num(report.pct1Y, digits: 1))%", report.pct1Y < 30 ? theme.rawGreen : (report.pct1Y > 75 ? theme.rawRed : theme.accent))
                statBox("偏离60日线", Fmt.signed(report.ma60DevPct, digits: 1, suffix: "%"), report.ma60DevPct >= 0 ? theme.upRed : theme.downGreen)
                statBox("偏离年线", Fmt.signed(report.ma250DevPct, digits: 1, suffix: "%"), report.ma250DevPct >= 0 ? theme.upRed : theme.downGreen)
                statBox("RSI(14)", Fmt.num(report.rsi14, digits: 1), theme.ink)
            }

            if !report.tailwinds.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text("实时顺风驱动因子 (\(report.tailwinds.count))").font(.system(size: 11.5, weight: .bold)).foregroundStyle(theme.upRed)
                    ForEach(report.tailwinds, id: \.self) { t in
                        HStack(alignment: .top, spacing: 6) {
                            Image(systemName: "arrow.up.right.circle.fill").font(.system(size: 10.5)).foregroundStyle(theme.upRed).padding(.top, 2)
                            Text(t).font(.system(size: 11.5)).lineSpacing(2.5).foregroundStyle(theme.inkSecondary)
                        }
                    }
                }
                .padding(10).frame(maxWidth: .infinity, alignment: .leading).liquidGlassInset(cornerRadius: 11)
            }

            if !report.headwinds.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text("实时逆风约束因子 (\(report.headwinds.count))").font(.system(size: 11.5, weight: .bold)).foregroundStyle(theme.downGreen)
                    ForEach(report.headwinds, id: \.self) { h in
                        HStack(alignment: .top, spacing: 6) {
                            Image(systemName: "exclamationmark.circle.fill").font(.system(size: 10.5)).foregroundStyle(theme.downGreen).padding(.top, 2)
                            Text(h).font(.system(size: 11.5)).lineSpacing(2.5).foregroundStyle(theme.inkSecondary)
                        }
                    }
                }
                .padding(10).frame(maxWidth: .infinity, alignment: .leading).liquidGlassInset(cornerRadius: 11)
            }
        }.radarCard(padding: 13, highlight: true)
    }

    private func statBox(_ t: String, _ v: String, _ col: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(t).font(.system(size: 9.5)).foregroundStyle(theme.inkMuted).lineLimit(1)
            Text(v).font(.system(size: 12, weight: .bold, design: .monospaced)).foregroundStyle(col).lineLimit(1).minimumScaleFactor(0.75)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 8).padding(.vertical, 7)
        .liquidGlassInset(cornerRadius: 10)
    }
}

// MARK: - 3. 63 估值指数动态定价与智能定投建议卡（100% 液态玻璃）

struct ValuationDynamicAnalysisCard: View {
    @Environment(\.radarTheme) private var theme
    let report: ValuationDynamicReport

    private var toneColor: Color {
        report.dcaTone > 0 ? theme.rawGreen : (report.dcaTone < 0 ? theme.rawRed : theme.accent)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack {
                HStack(spacing: 6) {
                    Image(systemName: "chart.bar.doc.horizontal.fill").font(.system(size: 14, weight: .bold)).foregroundStyle(theme.accent)
                    Text("估值 × 流动性动态定价分析").font(.system(size: 15, weight: .bold)).foregroundStyle(theme.ink)
                }
                Spacer()
                Text("\(Fmt.num(report.dcaMultiplier, digits: 1))x 定投")
                    .font(.system(size: 12, weight: .heavy, design: .monospaced)).foregroundStyle(theme.onAccent)
                    .padding(.horizontal, 9).padding(.vertical, 3.5).background(Capsule().fill(toneColor))
            }

            Text(report.dcaLabel)
                .font(.system(size: 13, weight: .bold)).foregroundStyle(toneColor)

            Text(report.verdict)
                .font(.system(size: 12.5)).lineSpacing(3.5).foregroundStyle(theme.inkSecondary)

            HStack(spacing: 7) {
                cell("盈利收益率", "\(Fmt.num(report.earningsYield, digits: 2))%", theme.ink)
                cell("专属股债ERP", Fmt.signed(report.indexERP, digits: 2, suffix: "%"), report.indexERP >= 4.5 ? theme.rawGreen : theme.accent)
                cell("股息vs国债", Fmt.signed(report.divSpread, digits: 2, suffix: "%"), report.divSpread > 0 ? theme.rawGreen : theme.inkSecondary)
                cell("隐含年化", "\(Fmt.num(report.impliedReturnPct, digits: 1))%", theme.accent)
            }
        }.radarCard(padding: 13, highlight: true)
    }

    private func cell(_ t: String, _ v: String, _ col: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(t).font(.system(size: 9.5)).foregroundStyle(theme.inkMuted).lineLimit(1)
            Text(v).font(.system(size: 11.5, weight: .bold, design: .monospaced)).foregroundStyle(col).lineLimit(1).minimumScaleFactor(0.75)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 8).padding(.vertical, 7)
        .liquidGlassInset(cornerRadius: 10)
    }
}
