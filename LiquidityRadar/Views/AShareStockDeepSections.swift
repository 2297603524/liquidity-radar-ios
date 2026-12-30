import SwiftUI
import UIKit

/// 观潮 v9.1 A 股个股 6 维 F10 全景子模块（供任意 5,504 只 A 股在 UniverseStockDetailView 中零延迟展示）
/// 涵盖：实时分时图 + 五档买卖盘口 + 主力大单资金流 + F10 多季度财报 + 十大流通股东/户数趋势 + 概念主营分红 + 公告研报

// MARK: - 1. 今日 1 分钟分时图 + 五档买卖盘口 + 近 10 日主力资金流

struct CNIntradayOrderBookSection: View {
    @Environment(\.radarTheme) private var theme
    let orderBook: CNOrderBookSnapshot?
    let minuteDate: String
    let minutes: [CNMinutePoint]
    let capitalFlows: [CNStockCapitalFlowDay]
    let isLoading: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            // A. 今日 1 分钟分时走势图
            if minutes.count >= 5 {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("分时走势").font(.system(size: 14.5, weight: .bold)).foregroundStyle(theme.ink)
                        Spacer()
                        Text(minuteDate.isEmpty ? "来源日期未提供" : "\(minuteDate) \(minutes.last?.time ?? "")").font(.caption).foregroundStyle(theme.inkSecondary)
                    }
                    let matchedBook: CNOrderBookSnapshot? = orderBook.flatMap { q in
                        FastDateFmt.ymdShanghai(q.updatedAt) == minuteDate ? q : nil
                    }
                    CNMinuteCanvas(points: minutes, prevClose: matchedBook?.prevClose ?? minutes.first?.price ?? 0)
                        .frame(height: 165)
                    HStack(spacing: 14) {
                        HStack(spacing: 4) { Circle().fill(theme.blue).frame(width: 7, height: 7); Text("分时价").font(.system(size: 10.5)).foregroundStyle(theme.inkMuted) }
                        HStack(spacing: 4) { Circle().fill(theme.accent).frame(width: 7, height: 7); Text("分时均价").font(.system(size: 10.5)).foregroundStyle(theme.inkMuted) }
                        Spacer()
                        if let ob = matchedBook {
                            Text("振幅 \(Fmt.num(ob.amplitudePct, digits: 2))% · 量比 \(Fmt.num(ob.volRatio, digits: 2))")
                                .font(.system(size: 10.5, design: .monospaced)).foregroundStyle(theme.inkSecondary)
                        }
                    }
                }.radarCard(padding: 13)
            }

            // B. 实时五档买卖盘口 + 内外盘 + 委比
            if let ob = orderBook {
                let maxLots = max(1, (ob.asks + ob.bids).map(\.lots).max() ?? 1)
                VStack(alignment: .leading, spacing: 9) {
                    HStack {
                        Text("五档买卖盘口").font(.system(size: 14.5, weight: .bold)).foregroundStyle(theme.ink)
                        Spacer()
                        let wbCol = ob.weibiPct >= 0 ? theme.upRed : theme.downGreen
                        Text("委比 \(Fmt.signed(ob.weibiPct, digits: 1, suffix: "%"))")
                            .font(.system(size: 11.5, weight: .bold, design: .monospaced)).foregroundStyle(wbCol)
                            .padding(.horizontal, 8).padding(.vertical, 3).background(Capsule().fill(wbCol.opacity(0.15)))
                    }

                    Text("盘口 \(FastDateFmt.ymdHmsShanghai(ob.updatedAt)) 北京时间")
                        .font(.caption).foregroundStyle(theme.inkSecondary)
                    HStack(spacing: 12) {
                        // 左侧卖五 → 卖一
                        VStack(spacing: 5) {
                            ForEach(ob.asks) { lv in
                                orderRow(lv, maxLots: maxLots, barColor: theme.downGreen, prevClose: ob.prevClose)
                            }
                        }
                        Divider().overlay(theme.hairline)
                        // 右侧买一 → 买五
                        VStack(spacing: 5) {
                            ForEach(ob.bids) { lv in
                                orderRow(lv, maxLots: maxLots, barColor: theme.upRed, prevClose: ob.prevClose)
                            }
                        }
                    }

                    // 内外盘比例条
                    let totIO = max(1, ob.outerVol + ob.innerVol)
                    let outerRatio = Double(ob.outerVol) / Double(totIO)
                    VStack(spacing: 4) {
                        HStack {
                            Text("外盘(主动买) \(ob.outerVol)手").font(.system(size: 10.5, weight: .semibold, design: .monospaced)).foregroundStyle(theme.upRed)
                            Spacer()
                            Text("内盘(主动卖) \(ob.innerVol)手").font(.system(size: 10.5, weight: .semibold, design: .monospaced)).foregroundStyle(theme.downGreen)
                        }
                        AnimatedBreadthBar(upRatio: outerRatio * 100.0)
                    }
                }.radarCard(padding: 13)
            } else if isLoading {
                RadarLoadingSkeletonView(rows: 2, message: "直连腾讯实时五档盘口与分时…")
            }

            // C. 主力资金流向结构（超大单/大单/中单/小单 + 近 10 日明细）
            if let today = capitalFlows.first {
                VStack(alignment: .leading, spacing: 9) {
                    HStack {
                        Text("主力大单资金流向").font(.system(size: 14.5, weight: .bold)).foregroundStyle(theme.ink)
                        Spacer()
                        let col = today.netWan >= 0 ? theme.upRed : theme.downGreen
                        Text("净流 \(fmtFlow(today.netWan))").font(.system(size: 12, weight: .bold, design: .monospaced)).foregroundStyle(col)
                    }
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                        flowPill("超大单净流", today.superWan)
                        flowPill("大单净流", today.largeWan)
                        flowPill("中单净流", today.medWan)
                        flowPill("小单净流", today.smallWan)
                    }
                    if capitalFlows.count > 1 {
                        Divider().overlay(theme.hairline)
                        ForEach(capitalFlows.prefix(6)) { day in
                            let col = day.netWan >= 0 ? theme.upRed : theme.downGreen
                            HStack {
                                Text(day.date).font(.system(size: 11, design: .monospaced)).foregroundStyle(theme.inkMuted).frame(width: 82, alignment: .leading)
                                Text(Fmt.signed(day.pct, digits: 2, suffix: "%"))
                                    .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                                    .foregroundStyle(day.pct >= 0 ? theme.upRed : theme.downGreen).frame(width: 58, alignment: .trailing)
                                Spacer()
                                Text("净流 \(fmtFlow(day.netWan))").font(.system(size: 11.5, weight: .bold, design: .monospaced)).foregroundStyle(col)
                                Text("占\(Fmt.signed(day.mainRatioPct, digits: 1, suffix: "%"))").font(.system(size: 10.5, design: .monospaced)).foregroundStyle(theme.inkMuted).frame(width: 56, alignment: .trailing)
                            }.padding(.vertical, 2)
                        }
                    }
                }.radarCard(padding: 13)
            }
        }
    }

    private func orderRow(_ lv: CNOrderLevel, maxLots: Int, barColor: Color, prevClose: Double) -> some View {
        let pxCol = lv.price > prevClose ? theme.upRed : (lv.price < prevClose ? theme.downGreen : theme.ink)
        let ratio = min(1.0, max(0.0, Double(lv.lots) / Double(maxLots)))
        return ZStack(alignment: .trailing) {
            RoundedRectangle(cornerRadius: 4)
                .fill(barColor.opacity(0.16))
                .scaleEffect(x: ratio, y: 1, anchor: .trailing)
            HStack(spacing: 4) {
                Text(lv.label).font(.system(size: 10.5, weight: .semibold)).foregroundStyle(theme.inkMuted)
                Spacer()
                Text(lv.price > 0 ? Fmt.num(lv.price, digits: 2) : "--")
                    .font(.system(size: 11.5, weight: .bold, design: .monospaced)).foregroundStyle(pxCol)
                Text("\(lv.lots)")
                    .font(.system(size: 10.5, design: .monospaced)).foregroundStyle(theme.inkSecondary).frame(width: 44, alignment: .trailing)
            }.padding(.horizontal, 4)
        }.frame(height: 20)
    }

    private func flowPill(_ title: String, _ wan: Double) -> some View {
        let col = wan >= 0 ? theme.upRed : theme.downGreen
        return HStack {
            Text(title).font(.system(size: 11)).foregroundStyle(theme.inkMuted)
            Spacer()
            Text(fmtFlow(wan)).font(.system(size: 12, weight: .bold, design: .monospaced)).foregroundStyle(col)
        }
        .padding(.horizontal, 10).padding(.vertical, 8)
        .liquidGlassInset(cornerRadius: 10)
    }

    private func fmtFlow(_ wan: Double) -> String {
        abs(wan) >= 10000 ? Fmt.signed(wan / 10000.0, digits: 2, suffix: "亿") : Fmt.signed(wan, digits: 0, suffix: "万")
    }
}

private struct CNMinuteCanvas: View {
    @Environment(\.radarTheme) private var theme
    let points: [CNMinutePoint]
    let prevClose: Double

    var body: some View {
        Canvas { ctx, size in
            guard points.count >= 2 else { return }
            let prices = points.map(\.price) + points.map(\.avgPrice) + (prevClose > 0 ? [prevClose] : [])
            let lo = prices.min() ?? 0
            let hi = prices.max() ?? 1
            let span = max(hi - lo, max(0.01, lo * 0.004))
            let chartH = size.height * 0.78
            let volTop = size.height * 0.81
            let volH = size.height * 0.18
            let maxVol = max(1.0, points.map(\.volume).max() ?? 1.0)

            func xFor(_ i: Int) -> CGFloat {
                CGFloat(i) / CGFloat(max(points.count - 1, 1)) * size.width
            }
            func yFor(_ v: Double) -> CGFloat {
                chartH - CGFloat((v - lo) / span) * (chartH - 8) - 4
            }

            // 昨收虚线
            if prevClose > 0 {
                let py = yFor(prevClose)
                var dash = Path(); dash.move(to: CGPoint(x: 0, y: py)); dash.addLine(to: CGPoint(x: size.width, y: py))
                ctx.stroke(dash, with: .color(theme.inkMuted.opacity(0.4)), style: StrokeStyle(lineWidth: 0.8, dash: [4, 3]))
            }

            // 价格折线 & 渐变填充
            var linePath = Path()
            var fillPath = Path()
            var avgPath = Path()
            for (i, pt) in points.enumerated() {
                let x = xFor(i), y = yFor(pt.price), ay = yFor(pt.avgPrice)
                if i == 0 {
                    linePath.move(to: CGPoint(x: x, y: y))
                    fillPath.move(to: CGPoint(x: x, y: chartH))
                    fillPath.addLine(to: CGPoint(x: x, y: y))
                    avgPath.move(to: CGPoint(x: x, y: ay))
                } else {
                    linePath.addLine(to: CGPoint(x: x, y: y))
                    fillPath.addLine(to: CGPoint(x: x, y: y))
                    avgPath.addLine(to: CGPoint(x: x, y: ay))
                }
            }
            fillPath.addLine(to: CGPoint(x: size.width, y: chartH))
            fillPath.closeSubpath()

            ctx.fill(fillPath, with: .linearGradient(
                Gradient(colors: [theme.blue.opacity(0.24), theme.blue.opacity(0.01)]),
                startPoint: CGPoint(x: 0, y: 0), endPoint: CGPoint(x: 0, y: chartH)
            ))
            ctx.stroke(linePath, with: .color(theme.blue), lineWidth: 1.5)
            ctx.stroke(avgPath, with: .color(theme.accent), lineWidth: 1.1)

            // 成交量柱
            let barW = max(1.0, size.width / CGFloat(points.count) - 0.5)
            for (i, pt) in points.enumerated() {
                let prevP = i > 0 ? points[i - 1].price : prevClose
                let col = pt.price >= prevP ? theme.upRed.opacity(0.55) : theme.downGreen.opacity(0.55)
                let h = CGFloat(pt.volume / maxVol) * volH
                ctx.fill(Path(CGRect(x: xFor(i), y: volTop + (volH - h), width: barW, height: h)), with: .color(col))
            }
        }
    }
}

// MARK: - 2. F10 核心财务面板（离线全量秒开 + 实时 10 期财报趋势）

struct CNFinancialF10Section: View {
    @Environment(\.radarTheme) private var theme
    let offlineProfile: CNStockRichProfile?
    let financials: [CNQuarterFinancial]
    let isLoading: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            // 离线内置全量 5,504 股核心财务卡（断网也 0ms 秒开）
            if let p = offlineProfile {
                VStack(alignment: .leading, spacing: 9) {
                    HStack {
                        Text("核心财务与盈利快照").font(.system(size: 14.5, weight: .bold)).foregroundStyle(theme.ink)
                        Spacer()
                        Text("\(p.reportDate.isEmpty ? "最新财报" : p.reportDate) · \(p.industry)")
                            .font(.system(size: 10.5, design: .monospaced)).foregroundStyle(theme.inkMuted)
                    }
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                        StatTile(title: "营业总收入", value: "\(Fmt.num(p.revenueYi, digits: 2))亿", suffix: Fmt.signed(p.revYoy, digits: 1, suffix: "%"))
                        StatTile(title: "归母净利润", value: "\(Fmt.num(p.netProfitYi, digits: 2))亿", suffix: Fmt.signed(p.profitYoy, digits: 1, suffix: "%"))
                        StatTile(title: "ROE 净资产收益", value: Fmt.num(p.roe, digits: 2), suffix: "%")
                        StatTile(title: "销售毛利率", value: Fmt.num(p.grossMargin, digits: 2), suffix: "%")
                        StatTile(title: "每股收益 EPS", value: "¥\(Fmt.num(p.eps, digits: 2))", suffix: "")
                        StatTile(title: "资产负债率", value: Fmt.num(p.debtRatio, digits: 1), suffix: "%")
                    }
                    if p.marginBalYi > 0 {
                        HStack {
                            Image(systemName: "bolt.fill").font(.system(size: 11)).foregroundStyle(theme.accent)
                            Text("两融余额 \(Fmt.num(p.marginBalYi, digits: 2)) 亿 · 最新融资净买 \(Fmt.signed(p.marginNetWan, digits: 0, suffix: "万"))")
                                .font(.system(size: 11.5, weight: .semibold, design: .monospaced)).foregroundStyle(theme.inkSecondary)
                            Spacer()
                        }
                        .padding(.horizontal, 10).padding(.vertical, 8).liquidGlassInset(cornerRadius: 10)
                    }
                }.radarCard(padding: 13)
            }

            // 实时 F10 近 10 个报告期完整财报表
            if !financials.isEmpty {
                VStack(alignment: .leading, spacing: 9) {
                    HStack {
                        Text("F10 近 \(financials.count) 期财务演进趋势").font(.system(size: 14.5, weight: .bold)).foregroundStyle(theme.ink)
                        Spacer()
                        Text("按报告期").font(.caption).foregroundStyle(theme.inkSecondary)
                    }
                    ForEach(financials) { f in
                        VStack(alignment: .leading, spacing: 5) {
                            HStack {
                                Text(f.period).font(.system(size: 13, weight: .bold)).foregroundStyle(theme.accent)
                                Spacer()
                                Text("ROE \(Fmt.num(f.roe, digits: 1))% · 毛利 \(Fmt.num(f.grossMargin, digits: 1))% · 净利 \(Fmt.num(f.netMargin, digits: 1))%")
                                    .font(.system(size: 10.5, design: .monospaced)).foregroundStyle(theme.inkMuted)
                            }
                            HStack(spacing: 0) {
                                finCell("营收", "\(Fmt.num(f.revYi, digits: 1))亿", Fmt.signed(f.revYoy, digits: 1, suffix: "%"), f.revYoy >= 0 ? theme.upRed : theme.downGreen)
                                finCell("归母净利", "\(Fmt.num(f.profitYi, digits: 1))亿", Fmt.signed(f.profitYoy, digits: 1, suffix: "%"), f.profitYoy >= 0 ? theme.upRed : theme.downGreen)
                                finCell("EPS / 现金流", Fmt.num(f.eps, digits: 2), "OCF \(Fmt.num(f.ocfPerShare, digits: 2))", theme.inkSecondary)
                                finCell("负债率", "\(Fmt.num(f.debtRatio, digits: 1))%", "BPS \(Fmt.num(f.bvps, digits: 1))", theme.inkSecondary)
                            }
                        }
                        .padding(.vertical, 5)
                        Divider().overlay(theme.hairline)
                    }
                }.radarCard(padding: 13)
            } else if isLoading {
                RadarLoadingSkeletonView(rows: 3, message: "直连拉取近 10 期 F10 财报明细…")
            }
        }
    }

    private func finCell(_ t: String, _ v: String, _ sub: String, _ col: Color) -> some View {
        VStack(alignment: .leading, spacing: 1.5) {
            Text(t).font(.system(size: 9.5)).foregroundStyle(theme.inkMuted)
            Text(v).font(.system(size: 11.5, weight: .bold, design: .monospaced)).foregroundStyle(theme.ink).lineLimit(1).minimumScaleFactor(0.75)
            Text(sub).font(.system(size: 10, weight: .semibold, design: .monospaced)).foregroundStyle(col).lineLimit(1).minimumScaleFactor(0.75)
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - 3. 筹码与十大流通股东（离线股东户数 + 实时 F10 十大流通股东）

struct CNShareholdersF10Section: View {
    @Environment(\.radarTheme) private var theme
    let offlineProfile: CNStockRichProfile?
    let freeHolders: [CNFreeHolder]
    let freeHolderDate: String
    let holderTrend: [CNHolderCountPoint]
    let isLoading: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let p = offlineProfile, p.holderNum > 0 {
                let col = p.holderChgPct < 0 ? theme.upRed : theme.downGreen
                HStack(spacing: 10) {
                    StatTile(title: "最新股东户数", value: "\(p.holderNum)", suffix: "户")
                    StatTile(title: "较上期变化", value: Fmt.signed(p.holderChgPct, digits: 1), suffix: "%")
                    StatTile(title: "户均持股金额", value: Fmt.num(p.avgHoldWan, digits: 1), suffix: "万")
                }
                .overlay(alignment: .topTrailing) {
                    Text(p.holderChgPct < 0 ? "筹码集中" : "筹码发散")
                        .font(.system(size: 9.5, weight: .bold)).foregroundStyle(col)
                        .padding(.horizontal, 6).padding(.vertical, 2).background(Capsule().fill(col.opacity(0.15)))
                        .padding(6)
                }
            }

            if !holderTrend.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text("历期股东户数与筹码集中度走势").font(.system(size: 14.5, weight: .bold)).foregroundStyle(theme.ink)
                    ForEach(holderTrend) { h in
                        let col = h.chgPct < 0 ? theme.upRed : theme.downGreen
                        HStack {
                            Text(h.date).font(.system(size: 11.5, design: .monospaced)).foregroundStyle(theme.inkMuted).frame(width: 84, alignment: .leading)
                            Text("\(h.count) 户").font(.system(size: 12, weight: .bold, design: .monospaced)).foregroundStyle(theme.ink)
                            Spacer()
                            Text("户均 \(Fmt.num(h.avgHoldAmtWan, digits: 1))万").font(.system(size: 11, design: .monospaced)).foregroundStyle(theme.inkSecondary)
                            Text(Fmt.signed(h.chgPct, digits: 1, suffix: "%")).font(.system(size: 11.5, weight: .bold, design: .monospaced)).foregroundStyle(col).frame(width: 58, alignment: .trailing)
                        }.padding(.vertical, 2.5)
                        Divider().overlay(theme.hairline)
                    }
                }.radarCard(padding: 13)
            }

            if !freeHolders.isEmpty {
                let maxRatio = max(1.0, freeHolders.map(\.ratioPct).max() ?? 1.0)
                VStack(alignment: .leading, spacing: 9) {
                    HStack {
                        Text("十大流通股东").font(.system(size: 14.5, weight: .bold)).foregroundStyle(theme.ink)
                        Spacer()
                        if !freeHolderDate.isEmpty {
                            Text("截止 \(freeHolderDate)").font(.system(size: 10.5, design: .monospaced)).foregroundStyle(theme.inkMuted)
                        }
                    }
                    ForEach(freeHolders) { h in
                        let tagCol: Color = h.changeTag.contains("新进") ? theme.purple : (h.changeTag.contains("增") || (!h.changeTag.contains("-") && h.changeTag != "不变" && h.changeTag != "减持") ? theme.upRed : (h.changeTag.contains("减") || h.changeTag.contains("-") ? theme.downGreen : theme.inkMuted))
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(alignment: .top, spacing: 6) {
                                Text("\(h.rank)").font(.system(size: 10.5, weight: .bold, design: .monospaced)).foregroundStyle(theme.accent).frame(width: 18)
                                Text(h.name).font(.system(size: 12.5, weight: .semibold)).foregroundStyle(theme.ink).lineLimit(2)
                                Spacer(minLength: 4)
                                Text("\(Fmt.num(h.ratioPct, digits: 2))%").font(.system(size: 12, weight: .bold, design: .monospaced)).foregroundStyle(theme.ink)
                                Text(String(h.changeTag.prefix(8))).font(.system(size: 9.5, weight: .bold)).foregroundStyle(tagCol)
                                    .padding(.horizontal, 5.5).padding(.vertical, 2).background(Capsule().fill(tagCol.opacity(0.14)))
                            }
                            ProgressBarSlim(ratio: min(1.0, h.ratioPct / maxRatio), color: theme.blue).frame(height: 4)
                        }.padding(.vertical, 3)
                    }
                }.radarCard(padding: 13)
            } else if isLoading {
                RadarLoadingSkeletonView(rows: 3, message: "直连拉取十大流通股东明细…")
            }
        }
    }
}

// MARK: - 4. 概念题材 + 主营构成 + 公司概况 + 历年分红

struct CNProfileConceptionSection: View {
    @Environment(\.radarTheme) private var theme
    let offlineProfile: CNStockRichProfile?
    let bundle: CNStockF10Bundle
    let isLoading: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            // 公司档案
            VStack(alignment: .leading, spacing: 6) {
                Text("公司基本档案").font(.system(size: 14.5, weight: .bold)).foregroundStyle(theme.ink)
                if !bundle.orgName.isEmpty {
                    Text(bundle.orgName).font(.system(size: 13, weight: .semibold)).foregroundStyle(theme.accent)
                }
                HStack(spacing: 10) {
                    if let p = offlineProfile, !p.tradeMarket.isEmpty {
                        infoChip(p.tradeMarket, theme.blue)
                    }
                    if !bundle.province.isEmpty { infoChip(bundle.province, theme.teal) }
                    if !bundle.chairman.isEmpty { infoChip("董事长 \(bundle.chairman)", theme.purple) }
                }
                let ind = !bundle.industryPath.isEmpty ? bundle.industryPath : (offlineProfile?.industry ?? "")
                if !ind.isEmpty {
                    Text("所属行业：\(ind)").font(.system(size: 12)).foregroundStyle(theme.inkSecondary)
                }
                if let p = offlineProfile, !p.divPlan.isEmpty {
                    Text("最新分红：\(p.divPlan) (\(p.divDate))").font(.system(size: 12, weight: .semibold)).foregroundStyle(theme.rawGreen)
                }
            }.radarCard(padding: 13)

            // 所属概念板块标签墙
            if !bundle.concepts.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text("所属概念与题材板块 (\(bundle.concepts.count))").font(.system(size: 14.5, weight: .bold)).foregroundStyle(theme.ink)
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 82), spacing: 7)], alignment: .leading, spacing: 7) {
                        ForEach(bundle.concepts, id: \.self) { tag in
                            Text(tag).font(.system(size: 11.5, weight: .semibold)).foregroundStyle(theme.ink)
                                .lineLimit(1).minimumScaleFactor(0.8)
                                .padding(.horizontal, 9).padding(.vertical, 5.5)
                                .frame(maxWidth: .infinity)
                                .liquidGlassInset(cornerRadius: 9)
                        }
                    }
                }.radarCard(padding: 13)
            }

            // 主营业务收入构成
            if !bundle.segments.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text("主营业务收入构成").font(.system(size: 14.5, weight: .bold)).foregroundStyle(theme.ink)
                    ForEach(bundle.segments) { seg in
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text(seg.name).font(.system(size: 12.5, weight: .semibold)).foregroundStyle(theme.ink).lineLimit(1)
                                Spacer()
                                Text("\(Fmt.num(seg.revYi, digits: 2))亿 (\(Fmt.num(seg.ratioPct, digits: 1))%)")
                                    .font(.system(size: 11.5, weight: .bold, design: .monospaced)).foregroundStyle(theme.accent)
                            }
                            ProgressBarSlim(ratio: min(1.0, seg.ratioPct / 100.0), color: theme.accent).frame(height: 5)
                        }
                    }
                }.radarCard(padding: 13)
            }

            // 核心题材要点
            if !bundle.coreThemes.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text("核心题材要点").font(.system(size: 14.5, weight: .bold)).foregroundStyle(theme.ink)
                    ForEach(Array(bundle.coreThemes.enumerated()), id: \.offset) { _, pair in
                        VStack(alignment: .leading, spacing: 3) {
                            Text("· \(pair.0)").font(.system(size: 12.5, weight: .bold)).foregroundStyle(theme.accent)
                            Text(pair.1).font(.system(size: 11.5)).lineSpacing(3).foregroundStyle(theme.inkSecondary)
                        }
                    }
                }.radarCard(padding: 13)
            }

            // 历年分红派息历史
            if !bundle.bonuses.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text("历年分红派息方案").font(.system(size: 14.5, weight: .bold)).foregroundStyle(theme.ink)
                    ForEach(bundle.bonuses) { b in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(b.plan).font(.system(size: 12.5, weight: .bold)).foregroundStyle(theme.ink)
                                Text("公告 \(b.noticeDate) · 除权 \(b.exDate.isEmpty ? "--" : b.exDate)")
                                    .font(.system(size: 10.5, design: .monospaced)).foregroundStyle(theme.inkMuted)
                            }
                            Spacer()
                            Text(b.progress).font(.system(size: 10, weight: .bold)).foregroundStyle(theme.rawGreen)
                                .padding(.horizontal, 6.5).padding(.vertical, 2).background(Capsule().fill(theme.rawGreen.opacity(0.15)))
                        }.padding(.vertical, 3)
                        Divider().overlay(theme.hairline)
                    }
                }.radarCard(padding: 13)
            } else if isLoading {
                RadarLoadingSkeletonView(rows: 2, message: "直连加载概念板块、主营构成与分红档案…")
            }
        }
    }

    private func infoChip(_ t: String, _ col: Color) -> some View {
        Text(t).font(.system(size: 10.5, weight: .bold)).foregroundStyle(col)
            .padding(.horizontal, 8).padding(.vertical, 3).background(Capsule().fill(col.opacity(0.15)))
    }
}

// MARK: - 5. 最新公司公告 & 券商机构研报

struct CNAnnouncementsReportsSection: View {
    @Environment(\.radarTheme) private var theme
    let consensus: AShareConsensusItem?
    let announcements: [CNAnnouncementItem]
    let reports: [CNResearchReportItem]
    let isLoading: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let c = consensus {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("券商一致预期评级与盈利预测").font(.system(size: 14.5, weight: .bold)).foregroundStyle(theme.ink)
                        Spacer()
                        Text("\(c.orgNum) 家机构覆盖").font(.system(size: 11, weight: .bold, design: .monospaced)).foregroundStyle(theme.accent)
                            .padding(.horizontal, 7).padding(.vertical, 2.5).background(Capsule().fill(theme.accent.opacity(0.15)))
                    }
                    HStack(spacing: 10) {
                        StatTile(title: "买入 / 增持", value: "\(c.buyNum) / \(c.addNum)", suffix: "家")
                        StatTile(title: "2026E / 2027E EPS", value: "\(Fmt.num(c.eps2026, digits: 2)) / \(Fmt.num(c.eps2027, digits: 2))", suffix: "")
                    }
                    if c.targetHigh > 0 {
                        HStack {
                            Text("机构一致目标价区间").font(.system(size: 11.5)).foregroundStyle(theme.inkMuted)
                            Spacer()
                            Text("¥\(Fmt.num(c.targetLow, digits: 2)) ~ ¥\(Fmt.num(c.targetHigh, digits: 2))")
                                .font(.system(size: 12.5, weight: .bold, design: .monospaced)).foregroundStyle(theme.rawGreen)
                        }.padding(.horizontal, 10).padding(.vertical, 7).liquidGlassInset(cornerRadius: 10)
                    }
                }.radarCard(padding: 13, highlight: true)
            }
            if !reports.isEmpty {
                VStack(alignment: .leading, spacing: 9) {
                    HStack {
                        Text("券商机构研报与盈利预测 (\(reports.count))").font(.system(size: 14.5, weight: .bold)).foregroundStyle(theme.ink)
                        Spacer()
                        Text("按研报日期").font(.caption).foregroundStyle(theme.inkSecondary)
                    }
                    ForEach(reports) { r in
                        let col = r.rating.contains("买") ? theme.upRed : (r.rating.contains("增") ? theme.orange : theme.blue)
                        VStack(alignment: .leading, spacing: 5) {
                            HStack {
                                Text(r.org).font(.system(size: 12, weight: .bold)).foregroundStyle(theme.accent)
                                Text(r.rating).font(.system(size: 10, weight: .bold)).foregroundStyle(col)
                                    .padding(.horizontal, 6).padding(.vertical, 1.5).background(Capsule().fill(col.opacity(0.15)))
                                Spacer()
                                Text(r.date).font(.system(size: 10.5, design: .monospaced)).foregroundStyle(theme.inkMuted)
                            }
                            Text(r.title).font(.system(size: 13, weight: .semibold)).foregroundStyle(theme.ink).lineLimit(2)
                            if r.epsThisYear != "--" || r.epsNextYear != "--" {
                                Text("预测 EPS：今年 \(r.epsThisYear) / 明年 \(r.epsNextYear)")
                                    .font(.system(size: 10.5, design: .monospaced)).foregroundStyle(theme.inkSecondary)
                            }
                        }.padding(.vertical, 4)
                        Divider().overlay(theme.hairline)
                    }
                }.radarCard(padding: 13)
            }

            if !announcements.isEmpty {
                VStack(alignment: .leading, spacing: 9) {
                    Text("最新上市公司公告 (\(announcements.count))").font(.system(size: 14.5, weight: .bold)).foregroundStyle(theme.ink)
                    ForEach(announcements) { a in
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text(a.category).font(.system(size: 10, weight: .bold)).foregroundStyle(theme.blue)
                                    .padding(.horizontal, 6.5).padding(.vertical, 1.5).background(Capsule().fill(theme.blue.opacity(0.14)))
                                Spacer()
                                Text(a.date).font(.system(size: 10.5, design: .monospaced)).foregroundStyle(theme.inkMuted)
                            }
                            Text(a.title).font(.system(size: 12.5, weight: .medium)).foregroundStyle(theme.ink).lineLimit(2)
                        }.padding(.vertical, 3.5)
                        Divider().overlay(theme.hairline)
                    }
                }.radarCard(padding: 13)
            } else if isLoading {
                RadarLoadingSkeletonView(rows: 3, message: "直连拉取公司公告与券商研报…")
            } else if reports.isEmpty {
                RadarEmptyStateView(icon: "doc.text", title: "暂无最新公告与研报", message: "下拉刷新可重新直连东财公告与研报中心。", primaryTitle: "了解") {}
            }
        }
    }
}
