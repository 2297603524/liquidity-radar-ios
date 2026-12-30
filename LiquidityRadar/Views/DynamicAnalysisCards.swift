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
                    Text("综合诊股").font(.system(size: 15, weight: .bold)).foregroundStyle(theme.ink)
                }
                Spacer()
                HStack(spacing: 6) {
                    Text(report.stance).font(.system(size: 10.5, weight: .bold)).foregroundStyle(toneColor)
                        .padding(.horizontal, 7.5).padding(.vertical, 3).background(Capsule().fill(toneColor.opacity(0.16)))
                    Text("\(report.totalScore)分")
                        .font(.system(size: 17, weight: .heavy, design: .monospaced)).foregroundStyle(toneColor)
                }
            }

            // 动态核心结论
            Text(report.executiveVerdict)
                .font(.system(size: 12.5)).lineSpacing(3.5).foregroundStyle(theme.inkSecondary)

            if let up = report.targetUpsidePct {
                Text("一致预期空间 \(Fmt.signed(up, digits: 1, suffix: "%"))")
                    .font(.caption).foregroundStyle(theme.inkSecondary)
            }

            // v12.0 全 36 表深度 Alpha / F-Score / 聪明钱 / 可转债摘要条
            if report.alphaRank != nil || report.piotroskiF != nil || report.smartMoneyScore != nil {
                HStack(spacing: 6) {
                    if let rk = report.alphaRank, let sc = report.alphaScore {
                        alphaMiniBox("Alpha排名", "#\(rk)", "\(Fmt.num(sc, digits: 1))分", sc >= 70 ? theme.upRed : theme.accent)
                    }
                    if let f = report.piotroskiF {
                        alphaMiniBox("Piotroski", "F-\(f)/9", f >= 7 ? "质优" : (f >= 4 ? "中性" : "偏弱"), f >= 7 ? theme.rawGreen : (f <= 3 ? theme.rawRed : theme.inkSecondary))
                    }
                    if let sm = report.smartMoneyScore {
                        alphaMiniBox("聪明钱", "\(sm)分", sm >= 65 ? "共振" : "常态", sm >= 65 ? theme.upRed : theme.blue)
                    }
                    if let ev = report.eventCatalystScore {
                        alphaMiniBox("事件催化", "\(ev)分", ev >= 60 ? "偏多" : (ev <= 40 ? "警惕" : "中性"), ev >= 60 ? theme.orange : theme.inkMuted)
                    }
                }
            }

            if report.financialStreakText != nil || report.linkedCBondText != nil {
                VStack(alignment: .leading, spacing: 4) {
                    if let streak = report.financialStreakText {
                        HStack(spacing: 5) {
                            Image(systemName: "flame.fill").font(.system(size: 10.5)).foregroundStyle(theme.upRed)
                            Text(streak).font(.system(size: 11, weight: .semibold)).foregroundStyle(theme.ink)
                        }
                    }
                    if let cb = report.linkedCBondText {
                        HStack(spacing: 5) {
                            Image(systemName: "link.circle.fill").font(.system(size: 10.5)).foregroundStyle(theme.orange)
                            Text("关联转债：\(cb)").font(.system(size: 11, weight: .medium, design: .monospaced)).foregroundStyle(theme.inkSecondary).lineLimit(1)
                        }
                    }
                }
                .padding(.horizontal, 9).padding(.vertical, 7)
                .frame(maxWidth: .infinity, alignment: .leading)
                .liquidGlassInset(cornerRadius: 10)
            }

            // 行业相对估值 + 杜邦现金流含金量 + 实战操作剧本
            if report.industryRelativeText != nil || report.dupontCashflowText != nil || !report.actionPlaybook.isEmpty {
                VStack(alignment: .leading, spacing: 5) {
                    if let rel = report.industryRelativeText {
                        HStack(spacing: 5) {
                            Image(systemName: "building.2.crop.circle.fill").font(.system(size: 11)).foregroundStyle(theme.blue)
                            Text(rel).font(.system(size: 11.2, weight: .semibold)).foregroundStyle(theme.ink)
                        }
                    }
                    if let dup = report.dupontCashflowText {
                        HStack(alignment: .top, spacing: 5) {
                            Image(systemName: "drop.halffull").font(.system(size: 11)).foregroundStyle(theme.teal).padding(.top, 1.5)
                            Text(dup).font(.system(size: 11)).foregroundStyle(theme.inkSecondary).lineSpacing(2)
                        }
                    }
                    if !report.actionPlaybook.isEmpty {
                        HStack(alignment: .top, spacing: 5) {
                            Image(systemName: "target").font(.system(size: 11, weight: .bold)).foregroundStyle(theme.accent).padding(.top, 1.5)
                            Text(report.actionPlaybook).font(.system(size: 11.5, weight: .medium)).foregroundStyle(theme.ink).lineSpacing(2.5)
                        }
                    }
                }
                .padding(9.5)
                .frame(maxWidth: .infinity, alignment: .leading)
                .liquidGlassInset(cornerRadius: 11)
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
                    Text("评分拆解与多空要点").font(.system(size: 12, weight: .bold)).foregroundStyle(theme.accent)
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

    private func alphaMiniBox(_ label: String, _ value: String, _ sub: String, _ col: Color) -> some View {
        VStack(alignment: .leading, spacing: 1.5) {
            Text(label).font(.system(size: 9)).foregroundStyle(theme.inkMuted).lineLimit(1)
            Text(value).font(.system(size: 12, weight: .heavy, design: .monospaced)).foregroundStyle(col).lineLimit(1).minimumScaleFactor(0.75)
            Text(sub).font(.system(size: 9, weight: .semibold)).foregroundStyle(theme.inkSecondary).lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 7).padding(.vertical, 6)
        .liquidGlassInset(cornerRadius: 9)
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
                    Text("宏观联动分析").font(.system(size: 15, weight: .bold)).foregroundStyle(theme.ink)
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
                statBox("Z-Score", Fmt.signed(report.zScore, digits: 2, suffix: "σ"), report.zScore <= -1 ? theme.rawGreen : (report.zScore >= 1 ? theme.rawRed : theme.ink))
                statBox("偏离60日线", Fmt.signed(report.ma60DevPct, digits: 1, suffix: "%"), report.ma60DevPct >= 0 ? theme.upRed : theme.downGreen)
                statBox("RSI(14)", Fmt.num(report.rsi14, digits: 1), theme.ink)
            }

            if !report.actionAdvice.isEmpty {
                HStack(alignment: .top, spacing: 6) {
                    Image(systemName: "lightbulb.fill").font(.system(size: 11.5)).foregroundStyle(theme.accent).padding(.top, 1.5)
                    Text(report.actionAdvice).font(.system(size: 11.8, weight: .medium)).foregroundStyle(theme.ink).lineSpacing(2.5)
                }
                .padding(9.5)
                .frame(maxWidth: .infinity, alignment: .leading)
                .liquidGlassInset(cornerRadius: 10)
            }

            if !report.tailwinds.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text("顺风驱动因子 (\(report.tailwinds.count))").font(.system(size: 11.5, weight: .bold)).foregroundStyle(theme.upRed)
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
                    Text("逆风约束因子 (\(report.headwinds.count))").font(.system(size: 11.5, weight: .bold)).foregroundStyle(theme.downGreen)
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


// MARK: - 4. 指数核心驱动归因卡（「本指数受什么影响最大？」· 实时权重与多空状态 · 点因子直达宏观图）

struct IndexDriverAttributionCard: View {
    @Environment(\.radarTheme) private var theme
    let report: IndexDriverReport
    var currentAssetId: String? = nil
    let onTapDriver: (String) -> Void

    private func jumpTarget(for factor: IndexDriverFactor) -> String? {
        guard let aid = factor.linkedAssetId, !aid.isEmpty else { return nil }
        if let cur = currentAssetId, aid.lowercased() == cur.lowercased() { return nil }
        return aid
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                HStack(spacing: 6) {
                    Image(systemName: "dial.high.fill")
                        .font(.system(size: 13.5, weight: .bold))
                        .foregroundStyle(theme.accent)
                    Text("核心驱动归因 · 受什么影响最大？")
                        .font(.system(size: 14.5, weight: .bold))
                        .foregroundStyle(theme.ink)
                }
                Spacer()
                Text(report.categoryLabel)
                    .font(.system(size: 9.5, weight: .bold))
                    .foregroundStyle(theme.blue)
                    .padding(.horizontal, 7).padding(.vertical, 2.5)
                    .background(Capsule().fill(theme.blue.opacity(0.13)))
            }

            // 第一核心驱动一句话结论
            if let top = report.factors.first {
                let topCol: Color = top.tone > 0 ? theme.upRed : (top.tone < 0 ? theme.downGreen : theme.accent)
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 5) {
                        Text("TOP 1 最大影响")
                            .font(.system(size: 9.5, weight: .heavy))
                            .foregroundStyle(theme.onAccent)
                            .padding(.horizontal, 6).padding(.vertical, 2)
                            .background(Capsule().fill(theme.accent))
                        Text("\(top.name)（权重 \(top.weightPct)%）")
                            .font(.system(size: 12.5, weight: .bold))
                            .foregroundStyle(theme.ink)
                        Spacer()
                        Text(top.statusTag)
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(topCol)
                    }
                    Text(report.topDriverSummary)
                        .font(.system(size: 11.5))
                        .foregroundStyle(theme.inkSecondary)
                        .lineSpacing(2.6)
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .liquidGlassInset(cornerRadius: 11)
            }

            // 4 大驱动因子权重条 + 实时读数 + 可点击直达
            VStack(spacing: 8) {
                ForEach(Array(report.factors.enumerated()), id: \.element.id) { idx, f in
                    let col: Color = f.tone > 0 ? theme.upRed : (f.tone < 0 ? theme.downGreen : theme.accent)
                    let targetId = jumpTarget(for: f)
                    Button {
                        if let aid = targetId {
                            onTapDriver(aid)
                        }
                    } label: {
                        VStack(alignment: .leading, spacing: 4.5) {
                            HStack(spacing: 6) {
                                Text("\(idx + 1)")
                                    .font(.system(size: 9.5, weight: .heavy, design: .monospaced))
                                    .foregroundStyle(idx == 0 ? theme.onAccent : theme.inkMuted)
                                    .frame(width: 16, height: 16)
                                    .background(Circle().fill(idx == 0 ? theme.accent : theme.cardSecondary))
                                Text(f.name)
                                    .font(.system(size: 12.5, weight: .bold))
                                    .foregroundStyle(theme.ink)
                                    .lineLimit(1)
                                Spacer(minLength: 4)
                                Text("权重 \(f.weightPct)%")
                                    .font(.system(size: 10.5, weight: .heavy, design: .monospaced))
                                    .foregroundStyle(theme.accent)
                                Text(f.statusTag)
                                    .font(.system(size: 9.5, weight: .bold))
                                    .foregroundStyle(col)
                                    .padding(.horizontal, 6).padding(.vertical, 1.5)
                                    .background(Capsule().fill(col.opacity(0.14)))
                            }

                            ProgressBarSlim(ratio: Double(f.weightPct) / 50.0, color: col).frame(height: 4.5)

                            HStack(spacing: 6) {
                                Text("实时：\(f.liveValueText)")
                                    .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                                    .foregroundStyle(theme.ink)
                                Spacer()
                                if targetId != nil {
                                    Text("看该指标 ›")
                                        .font(.system(size: 10, weight: .semibold))
                                        .foregroundStyle(theme.blue)
                                }
                            }

                            Text(f.mechanism)
                                .font(.system(size: 11))
                                .foregroundStyle(theme.inkMuted)
                                .lineSpacing(2.4)
                                .multilineTextAlignment(.leading)
                        }
                        .padding(9.5)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .liquidGlassInset(cornerRadius: 10)
                    }
                    .buttonStyle(.plain)
                    .disabled(targetId == nil)
                }
            }
        }
        .radarCard(padding: 13)
    }
}

// MARK: - 日线技术分析

struct QuantTechDiagnosisCard: View {
    @Environment(\.radarTheme) private var theme
    let diag: QuantTechDiagnosis
    let unit: String
    let digits: Int
    let symbol: String
    let name: String
    @State private var showResearch = false
    @State private var showMethod = false
    @State private var showFactors = true

    private var point: TechnicalReading { diag.point }
    private var tint: Color { color(point.bucket) }
    private func color(_ sign: Int) -> Color {
        sign > 0 ? theme.upRed : (sign < 0 ? theme.downGreen : theme.inkSecondary)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("日线技术分析", systemImage: "waveform.path.ecg")
                    .font(.headline).foregroundStyle(theme.ink)
                Spacer()
                Text("\(point.bucket > 0 ? "偏多" : (point.bucket < 0 ? "偏空" : "中性"))  \(point.score) 分")
                    .font(.subheadline.bold()).monospacedDigit().foregroundStyle(tint)
            }
            Text("历史日线 · \(diag.date) · \(diag.count) 根 · 收盘 \(Fmt.num(diag.price, digits: digits))\(unit)")
                .font(.caption).foregroundStyle(theme.inkMuted)
            ProgressBarSlim(ratio: Double(point.score) / 100, color: tint).frame(height: 5)
            Text("\(diag.regime)   ADX \(Fmt.num(point.wilder.adx, digits: 1))   ATR \(Fmt.num(point.wilder.atr / diag.price * 100))%")
                .font(.subheadline.weight(.medium)).monospacedDigit().foregroundStyle(theme.ink)
            HStack(spacing: 6) {
                metric("前 20 日低", Fmt.num(point.priorLow, digits: digits))
                metric("收盘 − 2 ATR", Fmt.num(diag.riskLine, digits: digits))
                metric("前 20 日高", Fmt.num(point.priorHigh, digits: digits))
            }
            HStack(spacing: 6) {
                metric("5 日涨跌", Fmt.signed(diag.returns[0], digits: 1, suffix: "%"))
                metric("20 日涨跌", Fmt.signed(diag.returns[1], digits: 1, suffix: "%"))
                metric("60 日涨跌", Fmt.signed(diag.returns[2], digits: 1, suffix: "%"))
            }
            Text(diag.summary).font(.subheadline).foregroundStyle(theme.inkSecondary)
            if let rank = diag.bandwidthRank {
                Text("布林带宽 \(Fmt.num(point.bandwidth))% · 历史分位 \(Fmt.num(rank, digits: 0))%\(rank <= 10 ? " · 波动收窄" : "")")
                    .font(.caption).foregroundStyle(theme.inkSecondary)
            }
            if point.mfi == nil {
                Text("量价数据不足，已将权重分配给其余五项。").font(.caption).foregroundStyle(theme.orange)
            }
            if let div = point.divergence { Text(div).font(.caption.bold()).foregroundStyle(theme.blue) }
            Divider()
            DisclosureGroup(isExpanded: $showFactors) {
                ForEach(diag.factors) { f in factorRow(f) }
            } label: {
                Text("因子得分与贡献").font(.subheadline.bold()).foregroundStyle(theme.ink)
            }
            historicalOutcomes
            DisclosureGroup("计算方法与数据范围", isExpanded: $showMethod) {
                Text("50 分为中性。总分为 50 加各项贡献，贡献为因子分减 50 后乘权重。ADX 从 18 至 30 时，权重由区间模式逐渐转向趋势模式，震荡指标从反向变为顺势。EMA120 从第 120 根起参与。背离需拐点后两根日线确认。带宽与此前最多 252 日比较。风险线仅衡量波动距离。")
                Text("去重或过滤 \(diag.rejected) 根。日线可能来自离线库或缓存，末根盘中可能变化。评分不混入盘口报价。")
            }.font(.caption).foregroundStyle(theme.inkSecondary)
            Button { showResearch = true } label: {
                Label("用这组日线回测评分策略", systemImage: "chart.xyaxis.line")
                    .font(.subheadline.bold()).frame(maxWidth: .infinity).padding(.vertical, 5)
            }.buttonStyle(.bordered).tint(theme.accent)
        }
        .radarCard(padding: 14, highlight: true)
        .sheet(isPresented: $showResearch) {
            NavigationStack {
                StrategyBacktestView(initialSymbol: symbol, initialName: name, preloadedBars: diag.bars)
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) { Button("完成") { showResearch = false } }
                    }
            }
        }
    }

    private func metric(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.caption2).foregroundStyle(theme.inkMuted)
            Text(value).font(.subheadline.weight(.semibold)).monospacedDigit().foregroundStyle(theme.ink)
                .lineLimit(1).minimumScaleFactor(0.72)
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private func factorRow(_ f: QuantTechFactor) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(f.id).font(.subheadline.weight(.medium))
                Spacer()
                if f.weight > 0 {
                    Text("\(f.score) 分 · 权重 \(Fmt.num(f.weight * 100, digits: 1))%")
                    Text(Fmt.signed(f.impact, digits: 1)).bold()
                        .foregroundStyle(color(f.score - 50))
                } else { Text("未计分") }
            }.monospacedDigit().foregroundStyle(theme.ink)
            Text(f.reading).foregroundStyle(theme.inkSecondary).fixedSize(horizontal: false, vertical: true)
        }.font(.caption).padding(.vertical, 6)
    }

    private var historicalOutcomes: some View {
        let h = diag.history
        return VStack(alignment: .leading, spacing: 7) {
            Text("同档信号之后的 20 日 · \(h.count) 次").font(.subheadline.bold()).foregroundStyle(theme.ink)
            if h.medianPct != nil {
                HStack {
                    metric("上涨占比", Fmt.num(h.positivePct, digits: 1) + "%")
                    metric("收益中位数", Fmt.signed(h.medianPct, digits: 1, suffix: "%"))
                    metric("最低收益", Fmt.signed(h.worstPct, digits: 1, suffix: "%"))
                }
            } else {
                Text("不足 10 次，暂不展示分布。").font(.caption).foregroundStyle(theme.orange)
            }
            Text("按 ≤40、41–59、≥60 分分组。从最早同档日的次日开盘到第 20 日收盘，区间不重叠，未扣成本。历史频率不代表未来概率。")
                .font(.caption).foregroundStyle(theme.inkMuted)
        }
    }
}
