import SwiftUI
import Charts
import UIKit

// MARK: - 1. 全市场 39 资产量化信号扫描雷达（RSI / MACD / 均线 / 52W回撤 / 夏普）

struct SignalScannerView: View {
    @EnvironmentObject private var store: MarketStore
    @EnvironmentObject private var router: AppRouter
    @Environment(\.radarTheme) private var theme
    var initialTag: String = "全部"
    var hidesDock: Bool = true

    @State private var filterTag: String = "全部"
    @State private var sortMode: Int = 0 // 0=趋势得分, 1=20日动量, 2=RSI最低(超卖), 3=夏普最高
    @State private var catFilter: String = "全部"
    @State private var minScore: Double = 0
    @State private var showFilterSheet: Bool = false
    @State private var didInit: Bool = false

    private let filterOptions = ["全部", "多头突破", "MACD金叉", "RSI超卖坑", "均线空头", "震荡蓄势"]

    private var categories: [String] {
        var out = ["全部"]
        for s in (store.data?.quant?.signals ?? []) { if !out.contains(s.category) { out.append(s.category) } }
        return out
    }

    private var rows: [QuantSignalRow] {
        let all = store.data?.quant?.signals ?? []
        let sub = all.filter { r in
            (filterTag == "全部" || r.signalTag == filterTag) &&
            (catFilter == "全部" || r.category == catFilter) &&
            Double(r.trendScore) >= minScore
        }
        switch sortMode {
        case 1: return sub.sorted { $0.chg20d > $1.chg20d }
        case 2: return sub.sorted { $0.rsi14 < $1.rsi14 }
        case 3: return sub.sorted { ($0.sharpe ?? -99) > ($1.sharpe ?? -99) }
        default: return sub.sorted { $0.trendScore > $1.trendScore }
        }
    }

    private func tagColor(_ tag: String) -> Color {
        switch tag {
        case "多头突破":   return theme.upRed
        case "MACD金叉":   return theme.accent
        case "RSI超卖坑":  return theme.rawGreen
        case "均线空头":   return theme.downGreen
        case "RSI超买区":  return theme.orange
        default:           return theme.blue
        }
    }

    var body: some View {
        ScrollView(.vertical, showsIndicators: true) {
            LazyVStack(alignment: .leading, spacing: 13) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 7) {
                        ForEach(filterOptions, id: \.self) { t in
                            let active = filterTag == t
                            Button {
                                UISelectionFeedbackGenerator().selectionChanged()
                                filterTag = t
                            } label: {
                                Text(t).font(.system(size: 12, weight: .bold))
                                    .foregroundStyle(active ? theme.onAccent : theme.inkSecondary)
                                    .padding(.horizontal, 12).padding(.vertical, 6.5)
                                    .background(Capsule().fill(active ? theme.accent : theme.cardSecondary))
                            }
                        }
                    }
                }

                HStack {
                    FluidSegmentedBar(
                        options: [(0, "趋势分"), (1, "20日强"), (2, "RSI低"), (3, "夏普高")],
                        selection: $sortMode
                    )
                    FilterTriggerButton(title: "筛选", activeCount: (catFilter != "全部" ? 1 : 0) + (minScore > 0 ? 1 : 0)) {
                        showFilterSheet = true
                    }
                }

                ActiveFilterChipsBar(
                    chips: [
                        catFilter != "全部" ? ActiveFilterChip(id: "c", label: "类别: \(catFilter)") { catFilter = "全部" } : nil,
                        minScore > 0 ? ActiveFilterChip(id: "s", label: "趋势分 ≥ \(Int(minScore))") { minScore = 0 } : nil
                    ].compactMap { $0 }
                ) { filterTag = "全部"; catFilter = "全部"; minScore = 0 }

                Text("实时扫描 \(rows.count) 项跨资产 · 点击任意标的直达 K 线蜡烛图与 MACD/RSI 副图")
                    .font(.system(size: 11, design: .monospaced)).foregroundStyle(theme.inkMuted)

                if rows.isEmpty {
                    RadarEmptyStateView(
                        icon: "dot.radiowaves.left.and.right",
                        title: "没有符合条件的量化信号",
                        message: "当前标签或趋势分阈值下暂无命中资产，可重置筛选查看全部 39 项跨资产雷达。",
                        primaryTitle: "重置信号筛选",
                        primaryAction: { filterTag = "全部"; catFilter = "全部"; minScore = 0 }
                    )
                } else {
                    LazyVStack(spacing: 9) {
                        ForEach(rows) { r in
                            Button {
                                router.openSmartAsset(id: r.id)
                            } label: {
                                signalCard(r)
                            }.buttonStyle(ScalePressStyle())
                        }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 10)
            .padding(.bottom, hidesDock ? 36 : 98)
        }
        .background(AmbientCanvasBackground())
        .navigationTitle("量化信号扫描雷达")
        .navigationBarTitleDisplayMode(.large)
        .hidesFloatingDock(hidesDock)
        .onAppear { if !didInit { didInit = true; filterTag = initialTag } }
        .sheet(isPresented: $showFilterSheet) {
            NavigationStack {
                ScrollView(.vertical, showsIndicators: true) {
                    LazyVStack(alignment: .leading, spacing: 14) {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("资产大类").font(.system(size: 14, weight: .bold))
                            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                                ForEach(categories, id: \.self) { c in
                                    let active = catFilter == c
                                    Button { catFilter = c } label: {
                                        Text(c).font(.system(size: 12, weight: .bold))
                                            .foregroundStyle(active ? theme.onAccent : theme.inkSecondary)
                                            .frame(maxWidth: .infinity).padding(.vertical, 8)
                                            .background(RoundedRectangle(cornerRadius: 10).fill(active ? theme.accent : theme.cardSecondary))
                                    }
                                }
                            }
                        }.radarCard()
                        VStack(alignment: .leading, spacing: 5) {
                            HStack { Text("最低趋势评分").font(.system(size: 13.5, weight: .bold)); Spacer(); Text("≥ \(Int(minScore)) 分").font(.system(size: 13, weight: .bold, design: .monospaced)).foregroundStyle(theme.accent) }
                            Slider(value: $minScore, in: 0...90, step: 10).tint(theme.accent)
                        }.radarCard()
                        HStack(spacing: 10) {
                            Button("重置") { catFilter = "全部"; minScore = 0; filterTag = "全部" }
                                .font(.system(size: 14, weight: .bold)).foregroundStyle(theme.inkSecondary)
                                .frame(maxWidth: .infinity).padding(.vertical, 12).background(RoundedRectangle(cornerRadius: 12).fill(theme.cardSecondary))
                            Button("查看 \(rows.count) 项信号") { showFilterSheet = false }
                                .font(.system(size: 14, weight: .bold)).foregroundStyle(theme.onAccent)
                                .frame(maxWidth: .infinity).padding(.vertical, 12).background(RoundedRectangle(cornerRadius: 12).fill(theme.accent))
                        }
                    }.padding(16)
                }
                .background(AmbientCanvasBackground())
                .navigationTitle("量化雷达高级筛选")
                .navigationBarTitleDisplayMode(.inline)
            }
            .environment(\.radarTheme, theme)
            .preferredColorScheme(theme.colorScheme)
            .presentationDetents([.medium])
            .presentationDragIndicator(.visible)
            .liquidGlassSheetBackdrop()
        }
    }

    private func signalCard(_ r: QuantSignalRow) -> some View {
        let tc = tagColor(r.signalTag)
        let scoreCol = r.trendScore >= 65 ? theme.upRed : (r.trendScore <= 35 ? theme.downGreen : theme.accent)
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(r.name).font(.system(size: 14.5, weight: .bold)).foregroundStyle(theme.ink)
                        Text(r.category).font(.system(size: 9.5, weight: .semibold)).foregroundStyle(theme.inkMuted)
                            .padding(.horizontal, 6).padding(.vertical, 2).background(Capsule().fill(theme.cardSecondary))
                    }
                    Text("\(Fmt.num(r.price, digits: r.digits))\(r.unit) · \(r.date)")
                        .font(.system(size: 11.5, design: .monospaced)).foregroundStyle(theme.inkSecondary)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 4) {
                    Text(r.signalTag).font(.system(size: 11, weight: .bold)).foregroundStyle(tc)
                        .padding(.horizontal, 8).padding(.vertical, 3).background(Capsule().fill(tc.opacity(0.15)))
                    Text("趋势 \(r.trendScore) 分").font(.system(size: 11.5, weight: .bold, design: .monospaced)).foregroundStyle(scoreCol)
                }
            }

            ProgressBarSlim(ratio: Double(r.trendScore) / 100.0, color: scoreCol).frame(height: 4.5)

            HStack(spacing: 0) {
                miniMetric("20日", r.unit == "%" ? Fmt.signed(r.chg20d, digits: 2) : Fmt.signed(r.chg20d, digits: 1, suffix: "%"), r.chg20d >= 0 ? theme.upRed : theme.downGreen)
                miniMetric("年内YTD", r.unit == "%" ? Fmt.signed(r.ytd, digits: 2) : Fmt.signed(r.ytd, digits: 1, suffix: "%"), r.ytd >= 0 ? theme.upRed : theme.downGreen)
                miniMetric("RSI(14)", Fmt.num(r.rsi14, digits: 1), r.rsi14 <= 32 ? theme.rawGreen : (r.rsi14 >= 70 ? theme.rawRed : theme.ink))
                miniMetric("距52W高", "\(Fmt.num(r.dd52w, digits: 1))%", theme.inkSecondary)
                miniMetric("夏普", r.sharpe.map { Fmt.num($0, digits: 2) } ?? "—", theme.accent)
            }
        }
        .radarCard(padding: 13)
    }

    private func miniMetric(_ l: String, _ v: String, _ c: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(l).font(.system(size: 9.5)).foregroundStyle(theme.inkMuted)
            Text(v).font(.system(size: 11.5, weight: .bold, design: .monospaced)).monospacedDigit().foregroundStyle(c).lineLimit(1).minimumScaleFactor(0.75)
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - 2. 指数估值智能定投实验室（4大策略 × 真实ETF复权行情 × XIRR年化 × 止盈再平衡）

enum DCAStrategyMode: Int, CaseIterable, Identifiable {
    case valuationTemp = 0
    case takeProfitRebalance = 1
    case grahamEarningsYield = 2
    case maDeviationDual = 3

    var id: Int { rawValue }

    var shortTitle: String {
        switch self {
        case .valuationTemp:       return "估值温度倍投"
        case .takeProfitRebalance: return "倍投+止盈轮动"
        case .grahamEarningsYield: return "盈利收益率法"
        case .maDeviationDual:     return "估值×年线双核"
        }
    }

    var description: String {
        switch self {
        case .valuationTemp:
            return "无未来函数计算历史 PE+PB 综合分位：冰点(<15%)全倍投、低估(15-30%)加速、合理(30-70%)标准投、高估(>75%)暂停。"
        case .takeProfitRebalance:
            return "解决“会买不会卖”！低估倍投收集筹码；估值突破止盈线时每月分批兑现 20% 转入 2.2% 货基现金池，回落至 <35% 自动加仓回流！"
        case .grahamEarningsYield:
            return "经典格雷厄姆法则：盈利收益率(1/PE) ≥10% 重仓倍投，8%-10% 稳步加仓，6.4%-8% 减量持有，<6.4% 停止加仓并分批止盈 15%。"
        case .maDeviationDual:
            return "估值 + 趋势双核增强：低估区叠加跌破 12 月均线超 8% 时额外 +0.5× 抄底；高于 12 月均线超 25% 且高估时坚决停投。"
        }
    }
}

enum DCAHorizonOption: Int, CaseIterable, Identifiable {
    case all = 0
    case y5 = 60
    case y3 = 36
    case y1 = 12

    var id: Int { rawValue }
    var title: String {
        switch self {
        case .all: return "全历史"
        case .y5:  return "近5年"
        case .y3:  return "近3年"
        case .y1:  return "近1年"
        }
    }
}

struct DCASimulatorView: View {
    @EnvironmentObject private var store: MarketStore
    @EnvironmentObject private var router: AppRouter
    @Environment(\.radarTheme) private var theme
    var initialCode: String = "SH000300"
    var hidesDock: Bool = true

    @State private var selectedCode: String = "SH000300"
    @State private var strategyMode: DCAStrategyMode = .takeProfitRebalance
    @State private var horizon: DCAHorizonOption = .all
    @State private var monthlyAmount: Double = 3000
    @State private var lowMultiplier: Double = 2.0
    @State private var takeProfitPct: Double = 78.0
    @State private var etfPriceCache: [String: [String: Double]] = [:] // code -> [YYYY-MM: close]
    @State private var etfSymbolUsed: [String: String] = [:]
    @State private var drillTarget: DrillDownTarget? = nil
    @State private var didInit: Bool = false

    private var availableIndices: [EvaItem] {
        guard let eva = store.data?.eva else { return [] }
        return eva.items.filter { (eva.peHist[$0.code]?.count ?? 0) >= 60 }
    }

    private var selectedItem: EvaItem? {
        availableIndices.first(where: { $0.code == selectedCode })
    }

    private struct DCAResult {
        let months: Int
        let priceSourceLabel: String
        let isRealETFPrice: Bool
        let normalInvested: Double
        let normalValue: Double
        let normalRet: Double
        let normalXIRR: Double?
        let normalMaxDD: Double
        let normalWinRate: Double
        let smartInvested: Double
        let smartValue: Double       // 持仓市值 + 止盈现金池
        let smartCashPool: Double    // 止盈落袋现金池
        let smartRet: Double
        let smartXIRR: Double?
        let smartMaxDD: Double
        let smartWinRate: Double
        let costAdvantagePct: Double // 智能均摊持仓成本相对普通定投的降低百分比
        let lowZoneInvested: Double
        let midZoneInvested: Double
        let highZoneInvested: Double
        let takeProfitEvents: Int
        let curveNormal: [TimePoint]
        let curveSmart: [TimePoint]
        let yearlyRows: [DCAYearRow]
    }

    private func ensureETFPriceLoaded(for code: String) {
        if etfPriceCache[code] != nil { return }
        guard let item = store.data?.eva.items.first(where: { $0.code == code }) else { return }
        let prof = ValuationDCAEngine.profile(for: item)
        guard let sym = prof.primaryEtfSymbol else {
            etfPriceCache[code] = [:]
            return
        }
        let bars = UniverseDB.shared.fetchKlineBars(symbol: sym, limit: 2600)
        var ymMap: [String: Double] = [:]
        for b in bars where b.close > 0 {
            let ym = String(b.dateStr.prefix(7))
            ymMap[ym] = b.close // 取每月最后一个有效交易日收盘价
        }
        etfPriceCache[code] = ymMap
        etfSymbolUsed[code] = sym
    }

    private var simResult: DCAResult? {
        guard let eva = store.data?.eva,
              let pePts = eva.peHist[selectedCode], pePts.count >= 40 else { return nil }
        let pbPts = eva.pbHist[selectedCode] ?? []
        var pbByYM: [String: Double] = [:]
        for p in pbPts where p.value > 0 { pbByYM[String(p.dateStr.prefix(7))] = p.value }

        // 按月采样（每月取首条有效观测）
        var fullMonthly: [(pt: TimePoint, ym: String, pb: Double?)] = []
        var seenYM = Set<String>()
        for p in pePts where p.value > 0 {
            let ym = String(p.dateStr.prefix(7))
            if !seenYM.contains(ym) {
                seenYM.insert(ym)
                fullMonthly.append((p, ym, pbByYM[ym]))
            }
        }
        guard fullMonthly.count >= 12 else { return nil }

        // 检查真实 ETF 月度价格覆盖度
        let realMap = etfPriceCache[selectedCode] ?? [:]
        let realSym = etfSymbolUsed[selectedCode] ?? ""

        // 根据回测周期确定起始索引（注意：历史估值分位始终基于 fullMonthly[0...idx]，严格无未来函数！）
        let startIndex: Int = {
            if horizon == .all { return 0 }
            return max(0, fullMonthly.count - horizon.rawValue)
        }()
        let activeSlice = Array(fullMonthly[startIndex..<fullMonthly.count])
        guard activeSlice.count >= 6 else { return nil }

        let matchedRealCount = activeSlice.filter { realMap[$0.ym] != nil }.count
        let useRealETF = matchedRealCount >= max(12, Int(Double(activeSlice.count) * 0.65))

        // 构建回测月度点列（如果用真实 ETF 价格，仅截取有真实价格覆盖的连续月段）
        var simIndices: [Int] = []
        if useRealETF {
            for idx in startIndex..<fullMonthly.count where realMap[fullMonthly[idx].ym] != nil {
                simIndices.append(idx)
            }
        } else {
            simIndices = Array(startIndex..<fullMonthly.count)
        }
        guard simIndices.count >= 6 else { return nil }

        let allPEs = fullMonthly.map { $0.pt.value }
        var normShares = 0.0, normInv = 0.0
        var smartShares = 0.0, smartInv = 0.0, smartCash = 0.0
        var lowInv = 0.0, midInv = 0.0, highInv = 0.0
        var tpEvents = 0
        var normWins = 0, smartWins = 0
        var normPeakRet = -999.0, normMaxDD = 0.0
        var smartPeakRet = -999.0, smartMaxDD = 0.0
        var normCF: [(days: Double, amount: Double)] = []
        var smartCF: [(days: Double, amount: Double)] = []
        var cNorm: [TimePoint] = [], cSmart: [TimePoint] = []
        var pxHistory: [Double] = []
        var byYear: [String: (normInv: Double, normVal: Double, smartInv: Double, smartVal: Double, tempSum: Double, tempCnt: Int, cash: Double)] = [:]

        let startDate = fullMonthly[simIndices[0]].pt.date
        var lastPx = 1.0

        for (step, globalIdx) in simIndices.enumerated() {
            let item = fullMonthly[globalIdx]
            let peVal = item.pt.value

            // 1) 无未来函数综合历史分位（Expanding Window）
            let peHistSlice = allPEs[0...globalIdx]
            let pePct = Double(peHistSlice.filter { $0 <= peVal }.count) / Double(peHistSlice.count) * 100.0
            var tempPct = pePct
            if let curPb = item.pb {
                let pbSlice = fullMonthly[0...globalIdx].compactMap { $0.pb }
                if pbSlice.count >= 6 {
                    let pbPct = Double(pbSlice.filter { $0 <= curPb }.count) / Double(pbSlice.count) * 100.0
                    tempPct = 0.65 * pePct + 0.35 * pbPct
                }
            }

            // 2) 当月资产价格（优先真实 ETF 收盘价，其次 PE × 5% 盈利复利模型）
            let px: Double = {
                if useRealETF, let rp = realMap[item.ym], rp > 0 { return rp }
                return peVal * pow(1.05, Double(step) / 12.0)
            }()
            lastPx = px
            pxHistory.append(px)
            let daysSinceStart = max(0.0, item.pt.date.timeIntervalSince(startDate) / 86400.0)

            // 3) 现金池按月计提 2.2% 年化货基收益
            if smartCash > 0 {
                smartCash *= pow(1.022, 1.0 / 12.0)
            }

            // 4) 普通等额定投
            normInv += monthlyAmount
            normShares += monthlyAmount / px
            normCF.append((daysSinceStart, -monthlyAmount))

            // 5) 四大智能定投策略决策引擎
            var mult = 1.0
            switch strategyMode {
            case .valuationTemp:
                if tempPct < 15 { mult = lowMultiplier }
                else if tempPct < 30 { mult = (1.0 + lowMultiplier) * 0.5 }
                else if tempPct < 70 { mult = 1.0 }
                else if tempPct < 80 { mult = 0.4 }
                else { mult = 0.0 }

            case .takeProfitRebalance:
                if tempPct < 15 { mult = lowMultiplier }
                else if tempPct < 30 { mult = (1.0 + lowMultiplier) * 0.5 }
                else if tempPct < 65 { mult = 1.0 }
                else if tempPct < takeProfitPct { mult = 0.35 }
                else {
                    mult = 0.0
                    // 触发高估分批止盈：每月赎回 20% 持仓转入安全现金池
                    if smartShares > 0 {
                        let redeemShares = smartShares * 0.20
                        smartShares -= redeemShares
                        smartCash += redeemShares * px
                        tpEvents += 1
                    }
                }
                // 当估值再度回到 <35% 低估区时，从止盈现金池每月回流 35% 加码抄底（不增加额外本金！）
                if tempPct < 35 && smartCash > 100 {
                    let redeploy = smartCash * 0.35
                    smartCash -= redeploy
                    smartShares += redeploy / px
                }

            case .grahamEarningsYield:
                let ey = peVal > 0 ? (100.0 / peVal) : 0
                if ey >= 10.0 { mult = lowMultiplier }
                else if ey >= 8.0 { mult = 1.25 }
                else if ey >= 6.4 { mult = 0.75 }
                else {
                    mult = 0.0
                    if smartShares > 0 {
                        let redeemShares = smartShares * 0.15
                        smartShares -= redeemShares
                        smartCash += redeemShares * px
                        tpEvents += 1
                    }
                }

            case .maDeviationDual:
                let ma12: Double = {
                    let slice = pxHistory.suffix(12)
                    return slice.reduce(0, +) / Double(max(1, slice.count))
                }()
                let devPct = ma12 > 0 ? ((px / ma12 - 1.0) * 100.0) : 0
                if tempPct < 30 {
                    mult = lowMultiplier + (devPct <= -8.0 ? 0.5 : 0.0)
                } else if tempPct < 70 {
                    mult = devPct <= -10.0 ? 1.3 : 1.0
                } else {
                    mult = devPct >= 20.0 ? 0.0 : 0.35
                }
            }

            let amt = monthlyAmount * mult
            if amt > 0 {
                smartInv += amt
                smartShares += amt / px
                smartCF.append((daysSinceStart, -amt))
                if tempPct < 30 { lowInv += amt }
                else if tempPct < 70 { midInv += amt }
                else { highInv += amt }
            }

            // 6) 记录净值曲线、胜率与最大回撤
            let nVal = normShares * px
            let sVal = smartShares * px + smartCash
            let nRet = normInv > 0 ? (nVal / normInv - 1.0) * 100.0 : 0
            let sRet = smartInv > 0 ? (sVal / smartInv - 1.0) * 100.0 : 0
            if nRet > 0 { normWins += 1 }
            if sRet > 0 { smartWins += 1 }

            let nNav = 1.0 + nRet / 100.0
            let sNav = 1.0 + sRet / 100.0
            if nNav > normPeakRet { normPeakRet = nNav }
            if sNav > smartPeakRet { smartPeakRet = sNav }
            if normPeakRet > 0 { normMaxDD = min(normMaxDD, (nNav / normPeakRet - 1.0) * 100.0) }
            if smartPeakRet > 0 { smartMaxDD = min(smartMaxDD, (sNav / smartPeakRet - 1.0) * 100.0) }

            cNorm.append(TimePoint(dateStr: item.pt.dateStr, value: (nRet * 10).rounded() / 10))
            cSmart.append(TimePoint(dateStr: item.pt.dateStr, value: (sRet * 10).rounded() / 10))

            let yr = String(item.pt.dateStr.prefix(4))
            let prev = byYear[yr]
            byYear[yr] = (normInv, nVal, smartInv, sVal, (prev?.tempSum ?? 0) + tempPct, (prev?.tempCnt ?? 0) + 1, smartCash)
        }

        guard normInv > 0, smartInv > 0 else { return nil }
        let finalDays = max(30.0, fullMonthly[simIndices[simIndices.count - 1]].pt.date.timeIntervalSince(startDate) / 86400.0)
        let nValFinal = normShares * lastPx
        let sValFinal = smartShares * lastPx + smartCash
        normCF.append((finalDays, nValFinal))
        smartCF.append((finalDays, sValFinal))

        let normAvgCost = normShares > 0 ? (normInv / normShares) : lastPx
        let smartAvgCost = smartShares > 0 ? (max(0, smartInv - smartCash) / smartShares) : lastPx
        let costAdv = normAvgCost > 0 ? ((1.0 - smartAvgCost / normAvgCost) * 100.0) : 0

        let yearlyList = byYear.keys.sorted().compactMap { yr -> DCAYearRow? in
            guard let v = byYear[yr] else { return nil }
            return DCAYearRow(
                id: yr, year: yr,
                normInv: v.normInv, normVal: v.normVal,
                smartInv: v.smartInv, smartVal: v.smartVal,
                avgTempPct: v.tempCnt > 0 ? (v.tempSum / Double(v.tempCnt)) : 50.0,
                realizedCash: v.cash
            )
        }

        let priceLabel = useRealETF ? "真实 ETF 复权行情 (\(realSym.uppercased()))" : "PE×5%盈利复利锚（无长期ETF）"

        return DCAResult(
            months: simIndices.count,
            priceSourceLabel: priceLabel,
            isRealETFPrice: useRealETF,
            normalInvested: normInv, normalValue: nValFinal,
            normalRet: (nValFinal / normInv - 1.0) * 100.0,
            normalXIRR: ValuationDCAEngine.solveXIRR(cashFlows: normCF),
            normalMaxDD: normMaxDD,
            normalWinRate: Double(normWins) / Double(simIndices.count) * 100.0,
            smartInvested: smartInv, smartValue: sValFinal, smartCashPool: smartCash,
            smartRet: (sValFinal / smartInv - 1.0) * 100.0,
            smartXIRR: ValuationDCAEngine.solveXIRR(cashFlows: smartCF),
            smartMaxDD: smartMaxDD,
            smartWinRate: Double(smartWins) / Double(simIndices.count) * 100.0,
            costAdvantagePct: costAdv,
            lowZoneInvested: lowInv, midZoneInvested: midInv, highZoneInvested: highInv,
            takeProfitEvents: tpEvents,
            curveNormal: cNorm, curveSmart: cSmart, yearlyRows: yearlyList
        )
    }

    var body: some View {
        ScrollView(.vertical, showsIndicators: true) {
            LazyVStack(alignment: .leading, spacing: 14) {
                configPanel
                if let res = simResult {
                    resultChartCard(res)
                    resultMetricsGrid(res)
                    zoneAllocationCard(res)
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 10)
            .padding(.bottom, hidesDock ? 36 : 98)
        }
        .background(AmbientCanvasBackground())
        .navigationTitle("智能定投实验室")
        .navigationBarTitleDisplayMode(.large)
        .hidesFloatingDock(hidesDock)
        .onAppear {
            if !didInit {
                didInit = true
                selectedCode = initialCode
            }
            ensureETFPriceLoaded(for: selectedCode)
        }
        .onChange(of: selectedCode) { newCode in
            ensureETFPriceLoaded(for: newCode)
        }
        .sheet(item: $drillTarget) { target in
            DrillDownSheetView(target: target)
                .environmentObject(store)
                .environmentObject(router)
                .environment(\.radarTheme, theme)
                .preferredColorScheme(theme.colorScheme)
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
                .liquidGlassSheetBackdrop()
        }
    }

    private var configPanel: some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack {
                Text("选择 10 年历史估值指数").font(.system(size: 13.5, weight: .bold)).foregroundStyle(theme.ink)
                Spacer()
                if let it = selectedItem {
                    Button {
                        router.push(.valuationDetail(code: it.code))
                    } label: {
                        HStack(spacing: 3) {
                            Text("查看当下作战台")
                            Image(systemName: "arrow.up.right")
                        }
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(theme.accent)
                    }
                    .buttonStyle(.plain)
                }
            }

            Picker("指数", selection: $selectedCode) {
                ForEach(availableIndices) { it in
                    Text("\(it.name) (PE分位 \(Fmt.num(it.pePct, digits: 0))%)").tag(it.code)
                }
            }
            .pickerStyle(.menu)
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 11).fill(theme.cardSecondary))

            // 4 大定投策略切换
            VStack(alignment: .leading, spacing: 6) {
                Text("智能定投策略模式").font(.system(size: 12, weight: .bold)).foregroundStyle(theme.inkSecondary)
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 7), GridItem(.flexible(), spacing: 7)], spacing: 7) {
                    ForEach(DCAStrategyMode.allCases) { m in
                        let active = strategyMode == m
                        Button {
                            UISelectionFeedbackGenerator().selectionChanged()
                            strategyMode = m
                        } label: {
                            Text(m.shortTitle)
                                .font(.system(size: 11.5, weight: active ? .bold : .medium))
                                .foregroundStyle(active ? theme.onAccent : theme.inkSecondary)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 8)
                                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(active ? theme.accent : theme.cardSecondary))
                        }.buttonStyle(.plain)
                    }
                }
                Text(strategyMode.description)
                    .font(.system(size: 11))
                    .foregroundStyle(theme.inkMuted)
                    .lineSpacing(2.5)
            }

            // 回测周期
            HStack(spacing: 6) {
                Text("回测区间").font(.system(size: 12, weight: .semibold)).foregroundStyle(theme.inkSecondary)
                Spacer()
                ForEach(DCAHorizonOption.allCases) { h in
                    let active = horizon == h
                    Button {
                        UISelectionFeedbackGenerator().selectionChanged()
                        horizon = h
                    } label: {
                        Text(h.title)
                            .font(.system(size: 11, weight: active ? .bold : .medium))
                            .foregroundStyle(active ? theme.onAccent : theme.inkSecondary)
                            .padding(.horizontal, 9).padding(.vertical, 5)
                            .background(Capsule().fill(active ? theme.blue : theme.cardSecondary))
                    }.buttonStyle(.plain)
                }
            }

            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text("基准月定投金额").font(.system(size: 12.5, weight: .semibold)).foregroundStyle(theme.inkSecondary)
                    Spacer()
                    Text("¥\(Fmt.num(monthlyAmount, digits: 0)) / 月").font(.system(size: 13.5, weight: .bold, design: .monospaced)).foregroundStyle(theme.accent)
                }
                Slider(value: $monthlyAmount, in: 1000...20000, step: 500).tint(theme.accent)
            }

            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text("低估极寒区加仓倍数").font(.system(size: 12.5, weight: .semibold)).foregroundStyle(theme.inkSecondary)
                    Spacer()
                    Text("\(Fmt.num(lowMultiplier, digits: 1))× 倍投").font(.system(size: 13.5, weight: .bold, design: .monospaced)).foregroundStyle(theme.rawGreen)
                }
                Slider(value: $lowMultiplier, in: 1.5...3.0, step: 0.5).tint(theme.rawGreen)
            }

            if strategyMode == .takeProfitRebalance {
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("高估分批止盈触发线").font(.system(size: 12.5, weight: .semibold)).foregroundStyle(theme.inkSecondary)
                        Spacer()
                        Text("温度 ≥ \(Int(takeProfitPct))°").font(.system(size: 13.5, weight: .bold, design: .monospaced)).foregroundStyle(theme.rawRed)
                    }
                    Slider(value: $takeProfitPct, in: 65...90, step: 1).tint(theme.rawRed)
                }
            }
        }.radarCard()
    }

    private func resultChartCard(_ res: DCAResult) -> some View {
        let alpha = res.smartRet - res.normalRet
        return VStack(alignment: .leading, spacing: 11) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("历史累计收益率对比 (\(res.months) 个月)").font(.system(size: 15, weight: .bold)).foregroundStyle(theme.ink)
                    HStack(spacing: 5) {
                        Image(systemName: res.isRealETFPrice ? "checkmark.seal.fill" : "waveform.path")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(res.isRealETFPrice ? theme.rawGreen : theme.accent)
                        Text(res.priceSourceLabel)
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(res.isRealETFPrice ? theme.rawGreen : theme.inkMuted)
                    }
                }
                Spacer()
                DeltaPill(text: "超额 \(Fmt.signed(alpha, digits: 1, suffix: "%"))", direction: alpha >= 0 ? 1 : -1)
            }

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
            }
            .chartXAxis { AxisMarks(values: .automatic(desiredCount: 4)) { _ in AxisValueLabel().font(.system(size: 9.5, design: .monospaced)).foregroundStyle(theme.inkMuted) } }
            .chartYAxis { AxisMarks(position: .trailing, values: .automatic(desiredCount: 4)) { _ in AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5)).foregroundStyle(theme.hairline); AxisValueLabel().font(.system(size: 9.5, design: .monospaced)).foregroundStyle(theme.inkMuted) } }
            .frame(height: 215)

            HStack(spacing: 14) {
                HStack(spacing: 5) { Circle().fill(theme.rawGreen).frame(width: 7, height: 7); Text(strategyMode.shortTitle).font(.system(size: 11, weight: .semibold)).foregroundStyle(theme.inkSecondary) }
                HStack(spacing: 5) { Circle().fill(theme.blue).frame(width: 7, height: 7); Text("普通等额定投").font(.system(size: 11, weight: .semibold)).foregroundStyle(theme.inkSecondary) }
                Spacer()
                if res.takeProfitEvents > 0 {
                    Text("触发止盈 \(res.takeProfitEvents) 次").font(.system(size: 10.5, weight: .bold)).foregroundStyle(theme.teal)
                }
            }
        }.radarCard(highlight: true)
    }

    private func resultMetricsGrid(_ res: DCAResult) -> some View {
        let idxName = selectedItem?.name ?? selectedCode
        let openYearly = {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            drillTarget = .dcaBreakdown(indexName: idxName, rows: res.yearlyRows)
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
                StatTile(title: "普通最大回撤", value: Fmt.num(res.normalMaxDD, digits: 1), suffix: "%", showChevron: true)
            }.buttonStyle(ScalePressStyle())
            Button(action: openYearly) {
                StatTile(title: "智能期末总资产", value: "¥\(Fmt.num(res.smartValue / 10000.0, digits: 1))", suffix: "万", showChevron: true)
            }.buttonStyle(ScalePressStyle())
            Button(action: openYearly) {
                StatTile(title: "普通期末市值", value: "¥\(Fmt.num(res.normalValue / 10000.0, digits: 1))", suffix: "万", showChevron: true)
            }.buttonStyle(ScalePressStyle())
        }
    }

    private func zoneAllocationCard(_ res: DCAResult) -> some View {
        let tot = max(1.0, res.lowZoneInvested + res.midZoneInvested + res.highZoneInvested)
        let lowP = res.lowZoneInvested / tot * 100.0
        let midP = res.midZoneInvested / tot * 100.0
        let highP = res.highZoneInvested / tot * 100.0
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("智能定投资金落点与成本剖析").font(.system(size: 14.5, weight: .bold)).foregroundStyle(theme.ink)
                Spacer()
                Text("点击上方任意指标看逐年明细")
                    .font(.system(size: 10)).foregroundStyle(theme.inkMuted)
            }

            GeometryReader { geo in
                let w = max(1, geo.size.width)
                HStack(spacing: 2) {
                    if lowP > 0 { Capsule().fill(theme.rawGreen).frame(width: w * CGFloat(lowP / 100.0)) }
                    if midP > 0 { Capsule().fill(theme.accent).frame(width: w * CGFloat(midP / 100.0)) }
                    if highP > 0 { Capsule().fill(theme.rawRed) }
                }
            }.frame(height: 7)

            HStack(spacing: 8) {
                zoneMini("低估区投入", "¥\(Fmt.num(res.lowZoneInvested / 10000, digits: 1))万 (\(Int(lowP))%)", theme.rawGreen)
                zoneMini("合理区投入", "¥\(Fmt.num(res.midZoneInvested / 10000, digits: 1))万 (\(Int(midP))%)", theme.accent)
                zoneMini("高估区投入", "¥\(Fmt.num(res.highZoneInvested / 10000, digits: 1))万 (\(Int(highP))%)", theme.rawRed)
            }

            HStack(spacing: 8) {
                zoneMini("智能总本金", "¥\(Fmt.num(res.smartInvested / 10000, digits: 1))万", theme.ink)
                zoneMini("盈利月胜率", "\(Fmt.num(res.smartWinRate, digits: 0))% vs \(Fmt.num(res.normalWinRate, digits: 0))%", theme.blue)
                if res.smartCashPool > 100 {
                    zoneMini("止盈现金池", "¥\(Fmt.num(res.smartCashPool / 10000, digits: 2))万", theme.teal)
                } else {
                    zoneMini("成本优化", res.costAdvantagePct >= 0 ? "低 \(Fmt.num(res.costAdvantagePct, digits: 1))%" : "高 \(Fmt.num(-res.costAdvantagePct, digits: 1))%", res.costAdvantagePct >= 0 ? theme.rawGreen : theme.orange)
                }
            }
        }.radarCard(padding: 13)
    }

    private func zoneMini(_ t: String, _ v: String, _ col: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(t).font(.system(size: 9.5)).foregroundStyle(theme.inkMuted).lineLimit(1)
            Text(v).font(.system(size: 11, weight: .bold, design: .monospaced)).foregroundStyle(col).lineLimit(1).minimumScaleFactor(0.75)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 8).padding(.vertical, 7)
        .liquidGlassInset(cornerRadius: 9)
    }
}

// MARK: - 3. 宏观周期时钟 & 2021-2026 历史同象限大类资产胜率矩阵

struct MacroClockView: View {
    @EnvironmentObject private var store: MarketStore
    @EnvironmentObject private var router: AppRouter
    @Environment(\.radarTheme) private var theme
    var initialRegime: String = ""
    var hidesDock: Bool = true

    @State private var selectedRegime: String = ""
    @State private var drillTarget: DrillDownTarget? = nil
    @State private var didInit: Bool = false

    var body: some View {
        ScrollView(.vertical, showsIndicators: true) {
            LazyVStack(alignment: .leading, spacing: 15) {
                if let rs = store.data?.quant?.regimeStats {
                    // 1. GLI × CLI 流动性四象限坐标时钟
                    VStack(alignment: .leading, spacing: 11) {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("GLI × CLI 流动性周期四象限时钟").font(.system(size: 15.5, weight: .bold)).foregroundStyle(theme.ink)
                                Text("横轴 CLI 中国流动性 (\(Fmt.num(rs.clockX, digits: 1))) · 纵轴 GLI 全球流动性 (\(Fmt.num(rs.clockY, digits: 1)))")
                                    .font(.system(size: 11, design: .monospaced)).foregroundStyle(theme.inkMuted)
                            }
                            Spacer()
                            Text(rs.currentRegime).font(.system(size: 11.5, weight: .bold)).foregroundStyle(theme.accent)
                                .padding(.horizontal, 9).padding(.vertical, 4).background(Capsule().fill(theme.accent.opacity(0.16)))
                        }

                        quadrantCanvas(x: rs.clockX, y: rs.clockY)
                            .frame(height: 195)

                        Text(rs.advice)
                            .font(.system(size: 12.5)).lineSpacing(3.5).foregroundStyle(theme.inkSecondary)
                            .padding(10)
                            .background(RoundedRectangle(cornerRadius: 11).fill(theme.cardSecondary.opacity(0.75)))
                    }.radarCard(highlight: true)

                    // 2. 历史同象限 60 日大类资产实测收益率与胜率榜
                    let activeRegName = selectedRegime.isEmpty ? rs.currentRegime : selectedRegime
                    VStack(alignment: .leading, spacing: 11) {
                        SectionHeaderRow(title: "历史同象限 60日胜率实测", trailing: "2021–2026 真数据回测")

                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 7) {
                                ForEach(rs.regimes) { reg in
                                    let active = reg.regime == activeRegName
                                    Button {
                                        UISelectionFeedbackGenerator().selectionChanged()
                                        selectedRegime = reg.regime
                                    } label: {
                                        HStack(spacing: 4) {
                                            if reg.isCurrent { Circle().fill(active ? theme.onAccent : theme.accent).frame(width: 6, height: 6) }
                                            Text("\(reg.regime) (\(reg.days)日)").font(.system(size: 11.5, weight: .bold))
                                        }
                                        .foregroundStyle(active ? theme.onAccent : theme.inkSecondary)
                                        .padding(.horizontal, 11).padding(.vertical, 6.5)
                                        .background(Capsule().fill(active ? theme.accent : theme.cardSecondary))
                                    }
                                }
                            }
                        }

                        if let bucket = rs.regimes.first(where: { $0.regime == activeRegName }) {
                            VStack(spacing: 9) {
                                ForEach(bucket.assets) { a in
                                    let col = a.avgRet60d >= 0 ? theme.upRed : theme.downGreen
                                    Button {
                                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                        drillTarget = .macroClockAsset(assetName: a.name, assetId: clockAssetId(a.id), regimes: rs.regimes)
                                    } label: {
                                        HStack(spacing: 10) {
                                            Text(a.name).font(.system(size: 13.5, weight: .bold)).foregroundStyle(theme.ink).frame(width: 64, alignment: .leading)
                                            ProgressBarSlim(ratio: a.winRate / 100.0, color: a.winRate >= 60 ? theme.rawGreen : (a.winRate <= 40 ? theme.rawRed : theme.accent))
                                                .frame(height: 6.5)
                                            Text("胜率 \(Fmt.num(a.winRate, digits: 0))%")
                                                .font(.system(size: 11.5, weight: .semibold, design: .monospaced)).foregroundStyle(theme.inkSecondary).frame(width: 64, alignment: .trailing)
                                            Text(Fmt.signed(a.avgRet60d, digits: 1, suffix: "%"))
                                                .font(.system(size: 12.5, weight: .bold, design: .monospaced)).foregroundStyle(col).frame(width: 56, alignment: .trailing)
                                            Image(systemName: "chevron.right").font(.system(size: 9.5)).foregroundStyle(theme.inkMuted.opacity(0.6))
                                        }
                                        .contentShape(Rectangle())
                                    }.buttonStyle(.plain)
                                }
                            }.radarCard(padding: 13)
                        }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 10)
            .padding(.bottom, hidesDock ? 36 : 98)
        }
        .background(AmbientCanvasBackground())
        .navigationTitle("宏观周期与历史胜率")
        .navigationBarTitleDisplayMode(.large)
        .hidesFloatingDock(hidesDock)
        .onAppear { if !didInit { didInit = true; selectedRegime = initialRegime } }
        .sheet(item: $drillTarget) { target in
            DrillDownSheetView(target: target)
                .environmentObject(store)
                .environmentObject(router)
                .environment(\.radarTheme, theme)
                .preferredColorScheme(theme.colorScheme)
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
                .liquidGlassSheetBackdrop()
        }
    }

    private func clockAssetId(_ raw: String) -> String? {
        store.asset(for: raw) != nil ? raw : nil
    }

    private func quadrantCanvas(x: Double, y: Double) -> some View {
        GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height
            let px = min(max(x / 100.0, 0.05), 0.95) * w
            let py = (1.0 - min(max(y / 100.0, 0.05), 0.95)) * h
            ZStack {
                RoundedRectangle(cornerRadius: 14, style: .continuous).fill(theme.cardSecondary.opacity(0.6))
                // 4 quadrant tint boxes
                VStack(spacing: 0) {
                    HStack(spacing: 0) {
                        quadBox("外宽内紧", theme.blue.opacity(0.10))
                        quadBox("全球共振宽松", theme.rawGreen.opacity(0.13))
                    }
                    HStack(spacing: 0) {
                        quadBox("双重收紧", theme.rawRed.opacity(0.12))
                        quadBox("外紧内宽", theme.accent.opacity(0.13))
                    }
                }.clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))

                // Crosshair axes at 50/50
                Path { p in
                    p.move(to: CGPoint(x: w / 2, y: 0)); p.addLine(to: CGPoint(x: w / 2, y: h))
                    p.move(to: CGPoint(x: 0, y: h / 2)); p.addLine(to: CGPoint(x: w, y: h / 2))
                }.stroke(theme.hairline, style: StrokeStyle(lineWidth: 1, dash: [4, 4]))

                // Glowing current position dot
                Circle().fill(theme.accent.opacity(0.28)).frame(width: 30, height: 30).position(x: px, y: py)
                Circle().fill(theme.accent).frame(width: 12, height: 12)
                    .overlay(Circle().strokeBorder(Color.white, lineWidth: 2))
                    .shadow(color: theme.accent, radius: 6)
                    .position(x: px, y: py)
            }
        }
    }

    private func quadBox(_ title: String, _ fill: Color) -> some View {
        ZStack {
            fill
            Text(title).font(.system(size: 11.5, weight: .bold)).foregroundStyle(theme.inkSecondary.opacity(0.85))
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - 4. 机构投研百科手册（离线内置 24 章实战框架）

struct PlaybookView: View {
    @EnvironmentObject private var store: MarketStore
    @EnvironmentObject private var router: AppRouter
    @Environment(\.radarTheme) private var theme
    var initialCat: String = "全部"
    var hidesDock: Bool = true

    @State private var selectedCat: String = "全部"
    @State private var query: String = ""
    @State private var didInit: Bool = false

    private var chapters: [PlaybookChapter] {
        let dbCh = UniverseDB.shared.fetchResearchChapters()
        return dbCh.isEmpty ? (store.data?.quant?.playbook ?? []) : dbCh
    }

    private var categories: [String] {
        var out = ["全部"]
        for c in chapters { if !out.contains(c.cat) { out.append(c.cat) } }
        return out
    }

    private var filtered: [PlaybookChapter] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return chapters.filter { ch in
            (selectedCat == "全部" || ch.cat == selectedCat) &&
            (q.isEmpty || ch.title.lowercased().contains(q) || ch.summary.lowercased().contains(q) || ch.keyRule.lowercased().contains(q))
        }
    }

    var body: some View {
        ScrollView(.vertical, showsIndicators: true) {
            LazyVStack(alignment: .leading, spacing: 13) {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass").font(.system(size: 13.5)).foregroundStyle(theme.inkMuted)
                    TextField("搜索 60 章宏观、估值、量化与行为金融框架（如 DCF、海龟、ERP）", text: $query)
                        .font(.system(size: 13.5)).foregroundStyle(theme.ink)
                    if !query.isEmpty { Button { query = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(theme.inkMuted) } }
                }
                .padding(.horizontal, 12).padding(.vertical, 10)
                .liquidGlassInset(cornerRadius: 13)

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 7) {
                        ForEach(categories, id: \.self) { cat in
                            let active = selectedCat == cat
                            Button {
                                UISelectionFeedbackGenerator().selectionChanged()
                                selectedCat = cat
                            } label: {
                                Text(cat).font(.system(size: 12, weight: .bold))
                                    .foregroundStyle(active ? theme.onAccent : theme.inkSecondary)
                                    .padding(.horizontal, 12).padding(.vertical, 6.5)
                                    .background(Capsule().fill(active ? theme.accent : theme.cardSecondary))
                            }
                        }
                    }
                }

                if filtered.isEmpty {
                    RadarEmptyStateView(
                        icon: "book.closed",
                        title: "没有匹配的投研章节",
                        message: "可清空搜索关键词或切换至「全部」分类浏览 60 章完整机构投研框架。",
                        primaryTitle: "查看全部 60 章",
                        primaryAction: { query = ""; selectedCat = "全部" }
                    )
                } else {
                    LazyVStack(spacing: 10) {
                        ForEach(filtered) { ch in
                            Button {
                                router.push(.playbookDetail(id: ch.id))
                            } label: {
                                VStack(alignment: .leading, spacing: 8) {
                                    HStack {
                                        Text(ch.cat).font(.system(size: 10, weight: .bold)).foregroundStyle(theme.accent)
                                            .padding(.horizontal, 7).padding(.vertical, 2.5).background(Capsule().fill(theme.accent.opacity(0.15)))
                                        Spacer()
                                        Text(ch.id.uppercased()).font(.system(size: 10, design: .monospaced)).foregroundStyle(theme.inkMuted)
                                        Image(systemName: "chevron.right").font(.system(size: 9.5, weight: .semibold)).foregroundStyle(theme.inkMuted.opacity(0.65))
                                    }
                                    Text(ch.title).font(.system(size: 15, weight: .bold)).foregroundStyle(theme.ink).multilineTextAlignment(.leading)
                                    Text(ch.summary).font(.system(size: 13)).lineSpacing(3.5).foregroundStyle(theme.inkSecondary).multilineTextAlignment(.leading).lineLimit(3)
                                    HStack(alignment: .top, spacing: 6) {
                                        Image(systemName: "lightbulb.fill").font(.system(size: 11.5)).foregroundStyle(theme.accent).padding(.top, 2)
                                        Text(ch.keyRule).font(.system(size: 12, weight: .semibold)).lineSpacing(3).foregroundStyle(theme.ink).multilineTextAlignment(.leading).lineLimit(2)
                                    }
                                    .padding(9)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .background(RoundedRectangle(cornerRadius: 10).fill(theme.accent.opacity(0.09)))
                                }.radarCard(padding: 14)
                            }.buttonStyle(ScalePressStyle())
                        }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 10)
            .padding(.bottom, hidesDock ? 36 : 98)
        }
        .background(AmbientCanvasBackground())
        .navigationTitle("机构量化投研手册")
        .navigationBarTitleDisplayMode(.large)
        .hidesFloatingDock(hidesDock)
        .onAppear { if !didInit { didInit = true; selectedCat = initialCat } }
    }
}
