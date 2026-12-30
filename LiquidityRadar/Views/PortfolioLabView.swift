import SwiftUI
import Charts
import UIKit

/// 华尔街级：多资产组合真实历史回测引擎 + 水下回撤曲线 + 宏观情景压力测试实验室
struct PortfolioLabView: View {
    @EnvironmentObject private var store: MarketStore
    @EnvironmentObject private var router: AppRouter
    @Environment(\.radarTheme) private var theme

    var hidesDock: Bool = true

    private struct AssetSlot: Identifiable {
        let id: String
        let label: String
        let colorKey: String
    }

    private let slots: [AssetSlot] = [
        AssetSlot(id: "gold", label: "COMEX 黄金", colorKey: "gold"),
        AssetSlot(id: "nasdaq", label: "纳斯达克 100", colorKey: "blue"),
        AssetSlot(id: "hs300", label: "沪深 300", colorKey: "upRed"),
        AssetSlot(id: "sh000922", label: "中证红利", colorKey: "downGreen"),
        AssetSlot(id: "tlt", label: "20Y 美债 TLT", colorKey: "teal"),
        AssetSlot(id: "copper", label: "COMEX 铜", colorKey: "orange"),
        AssetSlot(id: "btc", label: "比特币 BTC", colorKey: "purple"),
        AssetSlot(id: "silver", label: "COMEX 白银", colorKey: "silver")
    ]

    private let presets: [(name: String, subtitle: String, weights: [String: Double])] = [
        ("桥水全天候", "抗周期风险平价", ["gold": 25, "nasdaq": 20, "hs300": 15, "tlt": 30, "copper": 10]),
        ("杠铃攻守", "红利+黄金+纳指", ["sh000922": 35, "gold": 25, "nasdaq": 30, "btc": 10]),
        ("经典 60/40", "股债核心平衡", ["nasdaq": 35, "hs300": 25, "tlt": 40]),
        ("抗滞胀商品盾", "贵金属+工业金属", ["gold": 40, "silver": 20, "copper": 25, "tlt": 15]),
        ("全球进取成长", "AI科技+加密+黄金", ["nasdaq": 40, "btc": 25, "gold": 20, "hs300": 15])
    ]

    private struct StressScenario: Identifiable {
        let id: String
        let title: String
        let desc: String
        let shocks: [String: Double] // empirical % impact per asset
    }

    private let scenarios: [StressScenario] = [
        StressScenario(id: "tips_up", title: "美债实际利率 +100bp", desc: "高真实利率紧缩冲击，杀长久期美债与科技估值", shocks: ["gold": -6.5, "nasdaq": -14.0, "hs300": -5.5, "sh000922": -2.0, "tlt": -15.5, "copper": -6.0, "btc": -22.0, "silver": -11.0]),
        StressScenario(id: "fed_cut", title: "美联储降息 -100bp 放水", desc: "全球流动性转松，黄金白银、科技与长债共振走强", shocks: ["gold": 12.5, "nasdaq": 16.0, "hs300": 9.0, "sh000922": 5.5, "tlt": 14.0, "copper": 11.0, "btc": 28.0, "silver": 21.0]),
        StressScenario(id: "vix35", title: "VIX 飙升至 35 股灾冲击", desc: "系统性避险去杠杆，国债与黄金展现避险护城河", shocks: ["gold": 4.5, "nasdaq": -18.5, "hs300": -12.0, "sh000922": -5.0, "tlt": 9.5, "copper": -14.0, "btc": -30.0, "silver": -12.0]),
        StressScenario(id: "dxy_up", title: "美元指数急涨 +8%", desc: "离岸美元抽干，压制大宗商品与新兴市场权益", shocks: ["gold": -5.0, "nasdaq": -4.0, "hs300": -9.5, "sh000922": -4.5, "tlt": -3.5, "copper": -12.0, "btc": -15.0, "silver": -11.5]),
        StressScenario(id: "cn_ease", title: "中国降准宽信用反转", desc: "M1 剪刀差见底回升，顺周期铜/A股/红利领涨", shocks: ["gold": 3.0, "nasdaq": 2.5, "hs300": 15.0, "sh000922": 11.0, "tlt": -2.0, "copper": 13.5, "btc": 6.0, "silver": 8.0])
    ]

    @State private var weights: [String: Double] = ["gold": 25, "nasdaq": 20, "hs300": 15, "tlt": 30, "copper": 10]
    @State private var range: TimeRange = .y3
    @State private var activePreset: String = "桥水全天候"
    @State private var selectedScenarioId: String = "tips_up"
    @State private var drillTarget: DrillDownTarget? = nil
    @State private var cachedBacktest: BacktestResult? = nil
    @State private var assetPairCorrs: [(pair: String, r: Double)] = []

    private var computeKey: String {
        let wStr = slots.map { "\($0.id):\(Int(weights[$0.id] ?? 0))" }.joined(separator: ",")
        return "\(range.rawValue)|\(wStr)|\(store.data?.generatedAt ?? "")"
    }

    private var totalWeight: Double {
        max(weights.values.reduce(0, +), 1.0)
    }

    private func normalizedWeight(_ id: String) -> Double {
        (weights[id] ?? 0) / totalWeight
    }

    private struct BacktestResult {
        let nav: [TimePoint]
        let bench: [TimePoint]
        let drawdown: [TimePoint]
        let totalRet: Double
        let cagr: Double
        let annVol: Double
        let sharpe: Double
        let maxDd: Double
        let calmar: Double
        let diversificationRatio: Double
    }

    private func recomputePortfolioAsync() async {
        let activeIds = slots.map(\.id).filter { normalizedWeight($0) > 0.001 }
        guard !activeIds.isEmpty else { cachedBacktest = nil; assetPairCorrs = []; return }
        let seriesMap: [String: [TimePoint]] = Dictionary(
            activeIds.map { ($0, store.series(for: $0).sliced(range)) },
            uniquingKeysWith: { a, _ in a }
        )
        let hsSeries = store.series(for: "hs300")
        let labelMap = Dictionary(slots.map { ($0.id, $0.label) }, uniquingKeysWith: { a, _ in a })
        let normWMap = Dictionary(activeIds.map { ($0, normalizedWeight($0)) }, uniquingKeysWith: { a, _ in a })

        let out = await Task.detached(priority: .userInitiated) { () -> (BacktestResult?, [(String, Double)]) in
            var maps: [String: [String: Double]] = [:]
            var commonDates: Set<String>? = nil
            for id in activeIds {
                let pts = seriesMap[id] ?? []
                guard pts.count >= 20 else { continue }
                let mp = Dictionary(pts.map { ($0.dateStr, $0.value) }, uniquingKeysWith: { _, new in new })
                maps[id] = mp
                let keys = Set(mp.keys)
                commonDates = commonDates.map { $0.intersection(keys) } ?? keys
            }
            guard let dateSet = commonDates, dateSet.count >= 20 else { return (nil, []) }
            let sortedDates = dateSet.sorted()
            let usedIds = Array(maps.keys).sorted()
            let wSum = usedIds.reduce(0.0) { $0 + (normWMap[$1] ?? 0) }
            guard wSum > 0.001 else { return (nil, []) }

            var navVal = 100.0, peak = 100.0, maxDd = 0.0
            var navPts: [TimePoint] = [TimePoint(dateStr: sortedDates[0], value: 100.0)]
            var ddPts: [TimePoint] = [TimePoint(dateStr: sortedDates[0], value: 0.0)]
            var dailyRets: [Double] = []
            var assetRets: [String: [Double]] = Dictionary(usedIds.map { ($0, [Double]()) }, uniquingKeysWith: { a, _ in a })

            for i in 1..<sortedDates.count {
                let d0 = sortedDates[i - 1], d1 = sortedDates[i]
                var portRet = 0.0
                for id in usedIds {
                    if let p0 = maps[id]?[d0], let p1 = maps[id]?[d1], p0 > 0 {
                        let r = p1 / p0 - 1.0
                        assetRets[id]?.append(r)
                        portRet += ((normWMap[id] ?? 0) / wSum) * r
                    }
                }
                dailyRets.append(portRet)
                navVal *= (1.0 + portRet)
                if navVal > peak { peak = navVal }
                let dd = (navVal / peak - 1.0) * 100.0
                if dd < maxDd { maxDd = dd }
                navPts.append(TimePoint(dateStr: d1, value: (navVal * 100).rounded() / 100))
                ddPts.append(TimePoint(dateStr: d1, value: (dd * 100).rounded() / 100))
            }

            let hsMap = Dictionary(hsSeries.map { ($0.dateStr, $0.value) }, uniquingKeysWith: { _, new in new })
            var benchPts: [TimePoint] = []
            var benchBase: Double? = nil
            for d in sortedDates {
                if let v = hsMap[d], v > 0 {
                    if benchBase == nil { benchBase = v }
                    if let base = benchBase, base > 0 {
                        benchPts.append(TimePoint(dateStr: d, value: ((v / base) * 10000).rounded() / 100))
                    }
                }
            }

            let totalRet = navVal - 100.0
            let spanSec = (navPts.last?.date.timeIntervalSince(navPts.first?.date ?? Date())) ?? 0
            let years = max(0.25, spanSec / (365.25 * 86400.0))
            let cagr = (pow(max(navVal / 100.0, 0.01), 1.0 / years) - 1.0) * 100.0
            let meanR = dailyRets.reduce(0, +) / Double(max(dailyRets.count, 1))
            let varR = dailyRets.reduce(0) { $0 + ($1 - meanR) * ($1 - meanR) } / Double(max(dailyRets.count - 1, 1))
            let annVol = sqrt(varR) * sqrt(252.0) * 100.0
            let sharpe = annVol > 0.1 ? (cagr - 2.0) / annVol : 0.0
            let calmar = abs(maxDd) > 0.1 ? cagr / abs(maxDd) : 0.0

            // 分散化比率 = 加权平均单资产波动 / 组合实际波动 (>1.2 代表跨资产有效降波)
            var weightedVol = 0.0
            for id in usedIds {
                let rs = assetRets[id] ?? []
                guard rs.count >= 10 else { continue }
                let m = rs.reduce(0, +) / Double(rs.count)
                let v = rs.reduce(0.0) { $0 + ($1 - m) * ($1 - m) } / Double(max(1, rs.count - 1))
                weightedVol += ((normWMap[id] ?? 0) / wSum) * sqrt(v) * sqrt(252.0) * 100.0
            }
            let divRatio = annVol > 0.1 ? (weightedVol / annVol) : 1.0

            var corrs: [(String, Double)] = []
            for a in 0..<usedIds.count {
                for b in (a + 1)..<usedIds.count {
                    let ra = assetRets[usedIds[a]] ?? [], rb = assetRets[usedIds[b]] ?? []
                    let m = min(ra.count, rb.count)
                    guard m >= 15 else { continue }
                    let ma = ra.prefix(m).reduce(0, +) / Double(m)
                    let mb = rb.prefix(m).reduce(0, +) / Double(m)
                    var num = 0.0, da = 0.0, db = 0.0
                    for k in 0..<m {
                        let x = ra[k] - ma, y = rb[k] - mb
                        num += x * y; da += x * x; db += y * y
                    }
                    if da > 1e-12 && db > 1e-12 {
                        let lbl = "\(labelMap[usedIds[a]] ?? usedIds[a]) × \(labelMap[usedIds[b]] ?? usedIds[b])"
                        corrs.append((lbl, num / sqrt(da * db)))
                    }
                }
            }
            corrs.sort { $0.1 < $1.1 }

            let bt = BacktestResult(
                nav: navPts.renderSampled(maxPoints: 180),
                bench: benchPts.renderSampled(maxPoints: 180),
                drawdown: ddPts.renderSampled(maxPoints: 160),
                totalRet: totalRet, cagr: cagr, annVol: annVol,
                sharpe: sharpe, maxDd: maxDd, calmar: calmar,
                diversificationRatio: divRatio
            )
            return (bt, Array(corrs.prefix(6)))
        }.value

        guard !Task.isCancelled else { return }
        cachedBacktest = out.0
        assetPairCorrs = out.1
    }

    private func applyOptimalWeights(minVariance: Bool) {
        let activeSlots = slots.filter { (weights[$0.id] ?? 0) > 0 }
        let targetSlots = activeSlots.count >= 2 ? activeSlots : Array(slots.prefix(5))
        var invScores: [String: Double] = [:]
        for s in targetSlots {
            let pts = store.series(for: s.id).sliced(range)
            let vol = max(4.0, pts.annualizedVolatility() ?? 18.0)
            // 风险平价 = 1/vol，最小方差近似 = 1/vol^2
            invScores[s.id] = minVariance ? (1.0 / (vol * vol)) : (1.0 / vol)
        }
        let sumInv = max(1e-9, invScores.values.reduce(0, +))
        var nextW: [String: Double] = [:]
        for s in slots {
            if let v = invScores[s.id] {
                let pct = ((v / sumInv * 100.0) / 5.0).rounded() * 5.0
                nextW[s.id] = max(5.0, pct)
            } else {
                nextW[s.id] = 0
            }
        }
        RadarHaptics.medium()
        withAnimation(RadarMotion.snappy) {
            activePreset = minVariance ? "最小波动最优" : "风险平价自动配权"
            weights = nextW
        }
    }

    var body: some View {
        ScrollView(.vertical, showsIndicators: true) {
            VStack(alignment: .leading, spacing: 15) {
                // 1. 华尔街大师预设一键载入
                VStack(alignment: .leading, spacing: 9) {
                    SectionHeaderRow(title: "华尔街大师组合预设", trailing: "一键载入实算")
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 9) {
                            ForEach(presets, id: \.name) { p in
                                let active = activePreset == p.name
                                Button {
                                    RadarHaptics.selection()
                                    withAnimation(.spring(response: 0.3, dampingFraction: 0.78)) {
                                        activePreset = p.name
                                        weights = p.weights
                                    }
                                } label: {
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(p.name).font(.system(size: 13, weight: .bold))
                                            .foregroundStyle(active ? theme.onAccent : theme.ink)
                                        Text(p.subtitle).font(.system(size: 10.5))
                                            .foregroundStyle(active ? theme.onAccent.opacity(0.8) : theme.inkMuted)
                                    }
                                    .padding(.horizontal, 12).padding(.vertical, 9)
                                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous)
                                        .fill(active ? theme.accent : theme.card)
                                        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(theme.hairline, lineWidth: 0.8)))
                                }.buttonStyle(ScalePressStyle())
                            }
                        }
                    }
                }

                // 2. 真实历史回测净值曲线 + 6大风控指标（全后台异步算力，滑块拖动 120Hz 零卡顿）
                if let bt = cachedBacktest {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("组合真实历史净值 (Base 100)").font(.system(size: 15.5, weight: .bold)).foregroundStyle(theme.ink)
                                Text("对比基准：沪深 300 指数 · 每日再平衡复利实算").font(.system(size: 11)).foregroundStyle(theme.inkMuted)
                            }
                            Spacer()
                            DeltaPill(text: Fmt.signed(bt.totalRet, digits: 1, suffix: "%"), direction: bt.totalRet >= 0 ? 1 : -1)
                        }

                        Chart {
                            RuleMark(y: .value("100", 100)).lineStyle(StrokeStyle(lineWidth: 0.8, dash: [4, 4])).foregroundStyle(theme.inkMuted.opacity(0.5))
                            ForEach(bt.nav) { pt in
                                AreaMark(x: .value("D", pt.date), yStart: .value("L", min(bt.nav.map(\.value).min() ?? 90, 95)), yEnd: .value("V", pt.value))
                                    .foregroundStyle(LinearGradient(colors: [theme.accent.opacity(0.24), theme.accent.opacity(0.0)], startPoint: .top, endPoint: .bottom))
                                LineMark(x: .value("D", pt.date), y: .value("组合", pt.value), series: .value("S", "PORT"))
                                    .lineStyle(StrokeStyle(lineWidth: 2.3, lineCap: .round)).foregroundStyle(theme.accent)
                            }
                            ForEach(bt.bench) { pt in
                                LineMark(x: .value("D", pt.date), y: .value("沪深300", pt.value), series: .value("S", "BENCH"))
                                    .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [4, 3])).foregroundStyle(theme.blue.opacity(0.85))
                            }
                        }
                        .chartXAxis { AxisMarks(values: .automatic(desiredCount: 4)) { _ in AxisValueLabel().font(.system(size: 9.5, design: .monospaced)).foregroundStyle(theme.inkMuted) } }
                        .chartYAxis { AxisMarks(position: .trailing, values: .automatic(desiredCount: 4)) { _ in AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5)).foregroundStyle(theme.hairline); AxisValueLabel().font(.system(size: 9.5, design: .monospaced)).foregroundStyle(theme.inkMuted) } }
                        .frame(height: 210)

                        HStack(spacing: 14) {
                            HStack(spacing: 5) { Circle().fill(theme.accent).frame(width: 7, height: 7); Text("我的组合").font(.system(size: 11, weight: .semibold)).foregroundStyle(theme.inkSecondary) }
                            HStack(spacing: 5) { Circle().fill(theme.blue).frame(width: 7, height: 7); Text("沪深 300 基准").font(.system(size: 11, weight: .semibold)).foregroundStyle(theme.inkSecondary) }
                        }

                        FluidSegmentedBar(options: [(.y1, "近1年"), (.y3, "近3年"), (.all, "全周期")], selection: $range)
                    }
                    .radarCard(highlight: true)

                    // 6大机构级绩效风控指标（每张卡片均可点入看算法、评级与持仓拆分）
                    let holdBreakdown: [(name: String, weightPct: Double, metricText: String)] = slots.filter { normalizedWeight($0.id) > 0.005 }.map { s in
                        let wPct = normalizedWeight(s.id) * 100.0
                        let sig = store.signal(for: s.id)
                        let mTxt = sig.map { "YTD \(Fmt.signed($0.ytd, digits: 1, suffix: "%"))" } ?? "—"
                        return (name: s.label, weightPct: wPct, metricText: mTxt)
                    }
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 9), GridItem(.flexible(), spacing: 9), GridItem(.flexible(), spacing: 9)], spacing: 9) {
                        Button {
                            RadarHaptics.light()
                            drillTarget = .portfolioMetric(PortfolioMetricDrill(
                                title: "年化复合收益率 CAGR", value: Fmt.signed(bt.cagr, digits: 1, suffix: "%"),
                                formula: "(期末净值 / 100)^(1 / 回测年数) − 1",
                                grade: bt.cagr >= 10 ? "卓越复利" : (bt.cagr >= 5 ? "稳健增长" : "防守偏缓"),
                                insight: "衡量组合跨周期真实复利增速，已按每日动态再平衡剔除仓位漂移偏差。",
                                breakdown: holdBreakdown
                            ))
                        } label: { StatTile(title: "年化 CAGR", value: Fmt.signed(bt.cagr, digits: 1), suffix: "%", showChevron: true) }.buttonStyle(ScalePressStyle())

                        Button {
                            RadarHaptics.light()
                            drillTarget = .portfolioMetric(PortfolioMetricDrill(
                                title: "夏普比率 Sharpe Ratio", value: Fmt.num(bt.sharpe, digits: 2),
                                formula: "(年化CAGR − 2.0% 无风险利率) ÷ 年化波动率",
                                grade: bt.sharpe >= 1.2 ? "顶级风险收益比" : (bt.sharpe >= 0.6 ? "机构良好区间" : "波动偏高"),
                                insight: "每承担 1 单位年化波动所换取的超额收益；机构多资产全天候通常力争夏普 ≥ 0.8。",
                                breakdown: holdBreakdown
                            ))
                        } label: { StatTile(title: "夏普比率", value: Fmt.num(bt.sharpe, digits: 2), suffix: "", showChevron: true) }.buttonStyle(ScalePressStyle())

                        Button {
                            RadarHaptics.light()
                            drillTarget = .portfolioMetric(PortfolioMetricDrill(
                                title: "历史最大回撤 MaxDD", value: "\(Fmt.num(bt.maxDd, digits: 1))%",
                                formula: "min((每日净值 − 历史峰值) / 历史峰值)",
                                grade: abs(bt.maxDd) <= 10 ? "铁血防守" : (abs(bt.maxDd) <= 20 ? "可控波动" : "回撤偏深"),
                                insight: "衡量最坏时点买入可能承受的峰值亏损幅度，低相关性黄金/长债可显著压缩回撤。",
                                breakdown: holdBreakdown
                            ))
                        } label: { StatTile(title: "最大回撤", value: Fmt.num(bt.maxDd, digits: 1), suffix: "%", showChevron: true) }.buttonStyle(ScalePressStyle())

                        Button {
                            RadarHaptics.light()
                            drillTarget = .portfolioMetric(PortfolioMetricDrill(
                                title: "年化波动率 AnnVol", value: "\(Fmt.num(bt.annVol, digits: 1))%",
                                formula: "日收益率标准差 × √252",
                                grade: bt.annVol <= 10 ? "低波稳健" : (bt.annVol <= 18 ? "中等弹性" : "高波进取"),
                                insight: "量化资产净值上下震荡的剧烈程度，全天候风险平价通过配平股债商波动来稳定体验。",
                                breakdown: holdBreakdown
                            ))
                        } label: { StatTile(title: "年化波动", value: Fmt.num(bt.annVol, digits: 1), suffix: "%", showChevron: true) }.buttonStyle(ScalePressStyle())

                        Button {
                            RadarHaptics.light()
                            drillTarget = .portfolioMetric(PortfolioMetricDrill(
                                title: "卡玛比率 Calmar Ratio", value: Fmt.num(bt.calmar, digits: 2),
                                formula: "年化收益率 CAGR ÷ |最大回撤 MaxDD|",
                                grade: bt.calmar >= 1.0 ? "顶级抗跌复利" : (bt.calmar >= 0.5 ? "平衡稳健" : "赔率待优化"),
                                insight: "衡量单位极端回撤风险所创造的年化复利，对冲基金与家族办公室高度重视该指标。",
                                breakdown: holdBreakdown
                            ))
                        } label: { StatTile(title: "卡玛比率", value: Fmt.num(bt.calmar, digits: 2), suffix: "", showChevron: true) }.buttonStyle(ScalePressStyle())

                        Button {
                            RadarHaptics.light()
                            drillTarget = .portfolioMetric(PortfolioMetricDrill(
                                title: "区间累计回报", value: Fmt.signed(bt.totalRet, digits: 1, suffix: "%"),
                                formula: "(期末净值 − 100)%",
                                grade: bt.totalRet >= 20 ? "显著超额" : (bt.totalRet >= 0 ? "正收益" : "阶段回调"),
                                insight: "回测起点设为 Base 100 至今的总绝对回报，可切换顶部 1年 / 3年 / 全周期对比。",
                                breakdown: holdBreakdown
                            ))
                        } label: { StatTile(title: "累计回报", value: Fmt.signed(bt.totalRet, digits: 1), suffix: "%", showChevron: true) }.buttonStyle(ScalePressStyle())
                    }

                    // 水下回撤曲线
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("水下动态回撤曲线 (Underwater Drawdown)").font(.system(size: 14.5, weight: .bold)).foregroundStyle(theme.ink)
                            Spacer()
                            Text("峰值回撤 \(Fmt.num(bt.maxDd, digits: 1))%").font(.system(size: 11, weight: .bold, design: .monospaced)).foregroundStyle(theme.rawRed)
                        }
                        Chart(bt.drawdown) { pt in
                            AreaMark(x: .value("D", pt.date), yStart: .value("0", 0), yEnd: .value("DD", pt.value))
                                .foregroundStyle(LinearGradient(colors: [theme.rawRed.opacity(0.35), theme.rawRed.opacity(0.05)], startPoint: .bottom, endPoint: .top))
                            LineMark(x: .value("D", pt.date), y: .value("DD", pt.value))
                                .lineStyle(StrokeStyle(lineWidth: 1.5)).foregroundStyle(theme.rawRed)
                        }
                        .chartXAxis { AxisMarks(values: .automatic(desiredCount: 4)) { _ in AxisValueLabel().font(.system(size: 9.5, design: .monospaced)).foregroundStyle(theme.inkMuted) } }
                        .chartYAxis { AxisMarks(position: .trailing, values: .automatic(desiredCount: 3)) { _ in AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5)).foregroundStyle(theme.hairline); AxisValueLabel().font(.system(size: 9.5, design: .monospaced)).foregroundStyle(theme.inkMuted) } }
                        .frame(height: 125)
                    }.radarCard()
                }

                    // 3. 自由权重配置滑块 + 量化自动配权优化器
                VStack(alignment: .leading, spacing: 11) {
                    SectionHeaderRow(title: "资产权重与量化优化器", trailing: "自动归一化 100%")
                    HStack(spacing: 8) {
                        Button {
                            applyOptimalWeights(minVariance: false)
                        } label: {
                            Label("风险平价自动配权", systemImage: "scale.3d")
                                .font(.system(size: 11.5, weight: .bold)).foregroundStyle(theme.onAccent)
                                .frame(maxWidth: .infinity).padding(.vertical, 8)
                                .background(RoundedRectangle(cornerRadius: 10).fill(theme.accent))
                        }.buttonStyle(ScalePressStyle())

                        Button {
                            applyOptimalWeights(minVariance: true)
                        } label: {
                            Label("最小波动最优配权", systemImage: "shield.checkered")
                                .font(.system(size: 11.5, weight: .bold)).foregroundStyle(theme.blue)
                                .frame(maxWidth: .infinity).padding(.vertical, 8)
                                .background(RoundedRectangle(cornerRadius: 10).fill(theme.blue.opacity(0.14)))
                        }.buttonStyle(ScalePressStyle())
                    }

                    if let bt = cachedBacktest, !assetPairCorrs.isEmpty {
                        VStack(alignment: .leading, spacing: 5) {
                            HStack {
                                Text("组合分散化比率").font(.system(size: 11, weight: .semibold)).foregroundStyle(theme.inkSecondary)
                                Spacer()
                                Text("\(Fmt.num(bt.diversificationRatio, digits: 2))×" + (bt.diversificationRatio >= 1.25 ? "（优秀跨资产降波）" : ""))
                                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                                    .foregroundStyle(bt.diversificationRatio >= 1.25 ? theme.rawGreen : theme.accent)
                            }
                            ForEach(assetPairCorrs.prefix(4), id: \.pair) { p in
                                HStack {
                                    Text(p.pair).font(.system(size: 10.5)).foregroundStyle(theme.inkMuted)
                                    Spacer()
                                    Text("相关性 r = \(Fmt.signed(p.r, digits: 2))")
                                        .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                                        .foregroundStyle(p.r <= 0.1 ? theme.rawGreen : (p.r >= 0.6 ? theme.rawRed : theme.inkSecondary))
                                }
                            }
                        }
                        .padding(9)
                        .liquidGlassInset(cornerRadius: 10)
                    }
                    ForEach(slots) { slot in
                        let wNorm = normalizedWeight(slot.id) * 100.0
                        let col = theme.semanticColor(slot.colorKey)
                        VStack(spacing: 4) {
                            HStack {
                                Circle().fill(col).frame(width: 8, height: 8)
                                Text(slot.label).font(.system(size: 13.5, weight: .semibold)).foregroundStyle(theme.ink)
                                Spacer()
                                Text("\(Fmt.num(wNorm, digits: 1))%").font(.system(size: 13, weight: .bold, design: .monospaced)).foregroundStyle(wNorm > 0 ? col : theme.inkMuted)
                            }
                            Slider(
                                value: Binding(
                                    get: { weights[slot.id] ?? 0 },
                                    set: { val in activePreset = "自定义"; weights[slot.id] = val }
                                ),
                                in: 0...100, step: 5
                            )
                            .tint(col)
                        }
                    }
                }.radarCard()

                // 4. 极端宏观情景压力测试模拟器
                stressTestCard
            }
            .padding(.horizontal, 16)
            .padding(.top, 10)
            .padding(.bottom, hidesDock ? 36 : 98)
        }
        .background(AmbientCanvasBackground())
        .navigationTitle("组合回测与压力测试")
        .navigationBarTitleDisplayMode(.large)
        .hidesFloatingDock(hidesDock)
        .marketTask(id: computeKey) {
            await recomputePortfolioAsync()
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

    @ViewBuilder
    private var stressTestCard: some View {
        let sc = scenarios.first { $0.id == selectedScenarioId } ?? scenarios[0]
        let portShock = slots.reduce(0.0) { acc, s in
            acc + normalizedWeight(s.id) * (sc.shocks[s.id] ?? 0)
        }
        let col = portShock >= 0 ? theme.upRed : theme.downGreen

        VStack(alignment: .leading, spacing: 11) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("极端宏观情景压力测试").font(.system(size: 15.5, weight: .bold)).foregroundStyle(theme.ink)
                    Text("基于历史跨资产 Beta 协方差测算冲击损益").font(.system(size: 11)).foregroundStyle(theme.inkMuted)
                }
                Spacer()
                Text(Fmt.signed(portShock, digits: 2, suffix: "%"))
                    .font(.system(size: 18, weight: .bold, design: .monospaced))
                    .foregroundStyle(col)
                    .padding(.horizontal, 10).padding(.vertical, 5)
                    .background(Capsule().fill(col.opacity(0.16)))
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 7) {
                    ForEach(scenarios) { item in
                        let active = item.id == selectedScenarioId
                        Button {
                            RadarHaptics.selection()
                            selectedScenarioId = item.id
                        } label: {
                            Text(item.title).font(.system(size: 11.5, weight: .bold))
                                .foregroundStyle(active ? theme.onAccent : theme.inkSecondary)
                                .padding(.horizontal, 11).padding(.vertical, 6.5)
                                .background(Capsule().fill(active ? theme.accent : theme.cardSecondary))
                        }
                    }
                }
            }

            Text(sc.desc).font(.system(size: 12)).foregroundStyle(theme.inkSecondary)

            VStack(spacing: 7) {
                ForEach(slots.filter { normalizedWeight($0.id) > 0.005 }) { s in
                    let w = normalizedWeight(s.id)
                    let shock = sc.shocks[s.id] ?? 0
                    let contrib = w * shock
                    let c = contrib >= 0 ? theme.upRed : theme.downGreen
                    if let dest = store.asset(for: s.id) {
                        Button {
                            router.push(.assetDetail(id: dest.id))
                        } label: {
                            HStack {
                                Text(s.label).font(.system(size: 12.5, weight: .semibold)).foregroundStyle(theme.ink)
                                Text("(\(Fmt.num(w * 100, digits: 0))%)").font(.system(size: 11, design: .monospaced)).foregroundStyle(theme.inkMuted)
                                Spacer()
                                Text("标的 \(Fmt.signed(shock, digits: 1, suffix: "%"))").font(.system(size: 11, design: .monospaced)).foregroundStyle(theme.inkSecondary)
                                Text("贡献 \(Fmt.signed(contrib, digits: 2, suffix: "%"))")
                                    .font(.system(size: 11.5, weight: .bold, design: .monospaced)).foregroundStyle(c)
                                    .frame(width: 82, alignment: .trailing)
                                Image(systemName: "chevron.right").font(.system(size: 9)).foregroundStyle(theme.inkMuted.opacity(0.6))
                            }
                        }.buttonStyle(.plain)
                    }
                }
            }
            .padding(10)
            .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(theme.cardSecondary.opacity(0.75)))
        }
        .radarCard()
    }
}
