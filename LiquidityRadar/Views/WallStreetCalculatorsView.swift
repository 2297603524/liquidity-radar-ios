import SwiftUI
import Charts

/// 华尔街 6 合 1 机构级金融计算器套件：DCF估值 / 期权Black-Scholes Greeks / FIRE复利 / 凯利公式 / 债券久期 / 补仓摊薄
struct WallStreetCalculatorsView: View {
    @Environment(\.radarTheme) private var theme
    var initialTab: Int = 0
    var hidesDock: Bool = true

    @State private var tab: Int = 0
    @State private var didInit: Bool = false

    // DCF state
    @State private var fcf: Double = 100       // 亿元
    @State private var growth5y: Double = 12   // %
    @State private var wacc: Double = 9.0      // %
    @State private var termG: Double = 3.0     // %
    @State private var sharesYi: Double = 10.0 // 亿股

    // Black-Scholes state
    @State private var spot: Double = 100
    @State private var strike: Double = 105
    @State private var daysToExp: Double = 60
    @State private var rfRate: Double = 4.2
    @State private var ivPct: Double = 28

    // FIRE Compound state
    @State private var initCapWan: Double = 30
    @State private var monthlyK: Double = 5
    @State private var annRetPct: Double = 9.0
    @State private var inflPct: Double = 2.0
    @State private var years: Double = 20

    // Kelly state
    @State private var winRatePct: Double = 55
    @State private var payoffRatio: Double = 1.8

    // Bond Duration state
    @State private var couponPct: Double = 3.0
    @State private var ytmPct: Double = 2.2
    @State private var bondYears: Double = 20

    // Cost Average state
    @State private var holdShares: Double = 1000
    @State private var holdCost: Double = 20.0
    @State private var addShares: Double = 1000
    @State private var addPrice: Double = 14.0

    var body: some View {
        ScrollView(.vertical, showsIndicators: true) {
            LazyVStack(alignment: .leading, spacing: 14) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 7) {
                        ForEach([(0, "DCF估值"), (1, "期权Greeks"), (2, "复利FIRE"), (3, "凯利风控"), (4, "债券久期"), (5, "补仓摊薄")], id: \.0) { idx, title in
                            let active = tab == idx
                            Button { tab = idx } label: {
                                Text(title).font(.system(size: 12.5, weight: .bold))
                                    .foregroundStyle(active ? theme.onAccent : theme.inkSecondary)
                                    .padding(.horizontal, 12).padding(.vertical, 7)
                                    .background(Capsule().fill(active ? theme.accent : theme.cardSecondary))
                            }
                        }
                    }
                }

                if tab == 0 { dcfSection }
                else if tab == 1 { blackScholesSection }
                else if tab == 2 { fireSection }
                else if tab == 3 { kellySection }
                else if tab == 4 { bondSection }
                else { costAvgSection }
            }
            .padding(.horizontal, 16)
            .padding(.top, 10)
            .padding(.bottom, hidesDock ? 36 : 98)
        }
        .background(AmbientCanvasBackground())
        .navigationTitle("华尔街金融计算器")
        .navigationBarTitleDisplayMode(.large)
        .hidesFloatingDock(hidesDock)
        .onAppear { if !didInit { didInit = true; tab = initialTab } }
    }

    // MARK: - 1. DCF 自由现金流折现 + 3×3 敏感性矩阵

    private func dcfIntrinsic(_ f: Double, _ g: Double, _ r: Double, _ tg: Double) -> Double {
        let rate = max(r / 100.0, tg / 100.0 + 0.01)
        let gr = g / 100.0, tgr = tg / 100.0
        var pv = 0.0, cur = f
        for yr in 1...5 {
            cur *= (1.0 + gr)
            pv += cur / pow(1.0 + rate, Double(yr))
        }
        let tv = (cur * (1.0 + tgr)) / (rate - tgr)
        pv += tv / pow(1.0 + rate, 5.0)
        return pv
    }

    @ViewBuilder
    private var dcfSection: some View {
        let ev = dcfIntrinsic(fcf, growth5y, wacc, termG)
        let perShare = ev / max(sharesYi, 0.1)
        let mos30 = perShare * 0.70

        VStack(alignment: .leading, spacing: 10) {
            Text("DCF 企业内在价值折现结果").font(.system(size: 14, weight: .bold)).foregroundStyle(theme.inkSecondary)
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 9), GridItem(.flexible(), spacing: 9)], spacing: 9) {
                StatTile(title: "企业总内在价值", value: Fmt.num(ev, digits: 0), suffix: "亿元")
                StatTile(title: "每股合理估值", value: Fmt.num(perShare, digits: 2), suffix: "元")
                StatTile(title: "30% 安全边际买点", value: Fmt.num(mos30, digits: 2), suffix: "元")
                StatTile(title: "对应隐含 FCF 倍数", value: Fmt.num(ev / max(fcf, 1), digits: 1), suffix: "x")
            }
        }.radarCard(highlight: true)

        VStack(alignment: .leading, spacing: 10) {
            calcSlider("基期自由现金流 FCF", value: $fcf, range: 10...1000, step: 10, fmt: "\(Fmt.num(fcf, digits: 0)) 亿")
            calcSlider("前 5 年复合增速 g", value: $growth5y, range: 0...35, step: 1, fmt: "\(Fmt.num(growth5y, digits: 0))%")
            calcSlider("折现率 WACC", value: $wacc, range: 6...16, step: 0.5, fmt: "\(Fmt.num(wacc, digits: 1))%")
            calcSlider("永续增长率", value: $termG, range: 1...5, step: 0.5, fmt: "\(Fmt.num(termG, digits: 1))%")
            calcSlider("总股本", value: $sharesYi, range: 1...200, step: 1, fmt: "\(Fmt.num(sharesYi, digits: 0)) 亿股")
        }.radarCard()

        // 3×3 敏感性矩阵（WACC × 前5年增速）
        let wList = [wacc - 1.0, wacc, wacc + 1.0]
        let gList = [max(0, growth5y - 3), growth5y, growth5y + 3]
        VStack(alignment: .leading, spacing: 8) {
            Text("WACC × 增速 每股估值敏感性矩阵（元）").font(.system(size: 14, weight: .bold)).foregroundStyle(theme.ink)
            HStack {
                Text("WACC \\ g").font(.system(size: 10.5, weight: .bold)).foregroundStyle(theme.inkMuted).frame(width: 68, alignment: .leading)
                ForEach(gList, id: \.self) { g in
                    Text("g=\(Fmt.num(g, digits: 0))%").font(.system(size: 11, weight: .bold, design: .monospaced)).foregroundStyle(theme.accent).frame(maxWidth: .infinity)
                }
            }
            ForEach(wList, id: \.self) { w in
                HStack {
                    Text("\(Fmt.num(w, digits: 1))%").font(.system(size: 11, weight: .bold, design: .monospaced)).foregroundStyle(theme.inkSecondary).frame(width: 68, alignment: .leading)
                    ForEach(gList, id: \.self) { g in
                        let v = dcfIntrinsic(fcf, g, w, termG) / max(sharesYi, 0.1)
                        Text(Fmt.num(v, digits: 1))
                            .font(.system(size: 12, weight: .bold, design: .monospaced))
                            .foregroundStyle((w == wacc && g == growth5y) ? theme.onAccent : theme.ink)
                            .frame(maxWidth: .infinity).padding(.vertical, 6)
                            .background(RoundedRectangle(cornerRadius: 7).fill((w == wacc && g == growth5y) ? theme.accent : theme.cardSecondary))
                    }
                }
            }
        }.radarCard()
    }

    // MARK: - 2. 期权 Black-Scholes 定价与五大 Greeks

    private func normCDF(_ x: Double) -> Double {
        return 0.5 * (1.0 + erf(x / sqrt(2.0)))
    }
    private func normPDF(_ x: Double) -> Double {
        return exp(-0.5 * x * x) / sqrt(2.0 * Double.pi)
    }

    @ViewBuilder
    private var blackScholesSection: some View {
        let s = max(spot, 1), k = max(strike, 1)
        let t = max(daysToExp / 365.0, 0.003)
        let r = rfRate / 100.0, sig = max(ivPct / 100.0, 0.01)
        let sqrtT = sqrt(t)
        let d1 = (log(s / k) + (r + 0.5 * sig * sig) * t) / (sig * sqrtT)
        let d2 = d1 - sig * sqrtT
        let callPx = s * normCDF(d1) - k * exp(-r * t) * normCDF(d2)
        let putPx = k * exp(-r * t) * normCDF(-d2) - s * normCDF(-d1)
        let deltaC = normCDF(d1)
        let deltaP = deltaC - 1.0
        let gamma = normPDF(d1) / (s * sig * sqrtT)
        let vega = s * normPDF(d1) * sqrtT / 100.0
        let thetaC = (-(s * normPDF(d1) * sig) / (2 * sqrtT) - r * k * exp(-r * t) * normCDF(d2)) / 365.0
        let thetaP = (-(s * normPDF(d1) * sig) / (2 * sqrtT) + r * k * exp(-r * t) * normCDF(-d2)) / 365.0

        VStack(alignment: .leading, spacing: 10) {
            Text("Black-Scholes 欧式期权理论价与 Greeks").font(.system(size: 14.5, weight: .bold)).foregroundStyle(theme.ink)
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 9), GridItem(.flexible(), spacing: 9)], spacing: 9) {
                StatTile(title: "看涨 Call 理论价", value: Fmt.num(callPx, digits: 2), suffix: "")
                StatTile(title: "看跌 Put 理论价", value: Fmt.num(putPx, digits: 2), suffix: "")
                StatTile(title: "Delta (Call / Put)", value: "\(Fmt.num(deltaC, digits: 2)) / \(Fmt.num(deltaP, digits: 2))", suffix: "")
                StatTile(title: "Gamma (方向加速度)", value: Fmt.num(gamma, digits: 4), suffix: "")
                StatTile(title: "Theta (Call / Put 日损)", value: "\(Fmt.num(thetaC, digits: 3)) / \(Fmt.num(thetaP, digits: 3))", suffix: "")
                StatTile(title: "Vega (IV+1%变化)", value: Fmt.num(vega, digits: 3), suffix: "")
            }
        }.radarCard(highlight: true)

        VStack(alignment: .leading, spacing: 10) {
            calcSlider("标的现价 S", value: $spot, range: 20...500, step: 5, fmt: Fmt.num(spot, digits: 0))
            calcSlider("行权价 K", value: $strike, range: 20...500, step: 5, fmt: Fmt.num(strike, digits: 0))
            calcSlider("距到期天数", value: $daysToExp, range: 7...365, step: 7, fmt: "\(Int(daysToExp)) 天")
            calcSlider("隐含波动率 IV", value: $ivPct, range: 10...120, step: 2, fmt: "\(Int(ivPct))%")
            calcSlider("无风险利率 r", value: $rfRate, range: 0...8, step: 0.2, fmt: "\(Fmt.num(rfRate, digits: 1))%")
        }.radarCard()
    }

    // MARK: - 3. 复利与 FIRE 财务自由曲线

    private func computeFireSeries() -> (nomPts: [(Int, Double)], realPts: [(Int, Double)], totalIn: Double, finalNom: Double, finalReal: Double, monthly4Pct: Double, yrsInt: Int) {
        let yrsInt = max(5, Int(years))
        let rNom = annRetPct / 100.0
        let rReal = (1.0 + rNom) / (1.0 + inflPct / 100.0) - 1.0
        var nomPts: [(Int, Double)] = []
        var realPts: [(Int, Double)] = []
        var curN = initCapWan, curR = initCapWan
        for y in 0...yrsInt {
            nomPts.append((y, curN)); realPts.append((y, curR))
            curN = curN * (1.0 + rNom) + (monthlyK * 1.2)
            curR = curR * (1.0 + rReal) + (monthlyK * 1.2)
        }
        let totalIn = initCapWan + monthlyK * 1.2 * Double(yrsInt)
        let finalNom = nomPts.last?.1 ?? 0
        let finalReal = realPts.last?.1 ?? 0
        let monthly4Pct = (finalReal * 10000.0 * 0.04) / 12.0
        return (nomPts, realPts, totalIn, finalNom, finalReal, monthly4Pct, yrsInt)
    }

    @ViewBuilder
    private var fireSection: some View {
        let res = computeFireSeries()

        VStack(alignment: .leading, spacing: 10) {
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 9), GridItem(.flexible(), spacing: 9)], spacing: 9) {
                StatTile(title: "\(res.yrsInt)年名义总资产", value: Fmt.num(res.finalNom, digits: 1), suffix: "万")
                StatTile(title: "剔除通胀实际购买力", value: Fmt.num(res.finalReal, digits: 1), suffix: "万")
                StatTile(title: "累计投入本金", value: Fmt.num(res.totalIn, digits: 1), suffix: "万")
                StatTile(title: "4%法则月被动现金流", value: "¥\(Fmt.num(res.monthly4Pct, digits: 0))", suffix: "/月")
            }

            Chart {
                ForEach(res.nomPts, id: \.0) { p in
                    LineMark(x: .value("年", p.0), y: .value("名义", p.1), series: .value("S", "NOM")).lineStyle(StrokeStyle(lineWidth: 2.3)).foregroundStyle(theme.accent)
                }
                ForEach(res.realPts, id: \.0) { p in
                    LineMark(x: .value("年", p.0), y: .value("实际", p.1), series: .value("S", "REAL")).lineStyle(StrokeStyle(lineWidth: 1.8, dash: [4, 3])).foregroundStyle(theme.rawGreen)
                }
            }.frame(height: 185)
        }.radarCard(highlight: true)

        VStack(alignment: .leading, spacing: 10) {
            calcSlider("初始本金", value: $initCapWan, range: 0...500, step: 10, fmt: "\(Int(initCapWan)) 万")
            calcSlider("每月定投", value: $monthlyK, range: 0...50, step: 1, fmt: "\(Int(monthlyK)) 千/月")
            calcSlider("预期年化收益", value: $annRetPct, range: 2...20, step: 0.5, fmt: "\(Fmt.num(annRetPct, digits: 1))%")
            calcSlider("长期通胀率", value: $inflPct, range: 0...6, step: 0.5, fmt: "\(Fmt.num(inflPct, digits: 1))%")
            calcSlider("复利年限", value: $years, range: 5...40, step: 1, fmt: "\(Int(years)) 年")
        }.radarCard()
    }

    // MARK: - 4. 凯利公式与回撤修复表

    @ViewBuilder
    private var kellySection: some View {
        let p = winRatePct / 100.0, q = 1.0 - p, b = max(payoffRatio, 0.2)
        let fullK = max(0, (p * b - q) / b) * 100.0
        let halfK = fullK * 0.5
        let edge = (p * b - q) * 100.0

        VStack(alignment: .leading, spacing: 10) {
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 9), GridItem(.flexible(), spacing: 9)], spacing: 9) {
                StatTile(title: "满凯利理论仓位", value: Fmt.num(fullK, digits: 1), suffix: "%")
                StatTile(title: "机构推荐半凯利", value: Fmt.num(halfK, digits: 1), suffix: "%")
                StatTile(title: "单笔数学期望 EV", value: Fmt.signed(edge, digits: 1), suffix: "%")
                StatTile(title: "盈亏平衡最低胜率", value: Fmt.num(100.0 / (1.0 + b), digits: 1), suffix: "%")
            }
            calcSlider("策略历史胜率 p", value: $winRatePct, range: 20...85, step: 1, fmt: "\(Int(winRatePct))%")
            calcSlider("平均盈亏比 b", value: $payoffRatio, range: 0.5...5.0, step: 0.1, fmt: "\(Fmt.num(payoffRatio, digits: 1)) : 1")
        }.radarCard(highlight: true)

        VStack(alignment: .leading, spacing: 8) {
            Text("亏损回撤 vs 回本所需涨幅（铁律速查）").font(.system(size: 14, weight: .bold)).foregroundStyle(theme.ink)
            ForEach([10, 20, 30, 40, 50, 60, 70, 80], id: \.self) { dd in
                let need = (1.0 / (1.0 - Double(dd) / 100.0) - 1.0) * 100.0
                HStack {
                    Text("亏损 -\(dd)%").font(.system(size: 12.5, weight: .bold, design: .monospaced)).foregroundStyle(theme.downGreen)
                    Spacer()
                    Text("回本需涨 +\(Fmt.num(need, digits: 1))%").font(.system(size: 12.5, weight: .bold, design: .monospaced)).foregroundStyle(theme.upRed)
                }.padding(.vertical, 2)
            }
        }.radarCard()
    }

    // MARK: - 5. 债券价格与修正久期

    private func computeBondMetrics() -> (px: Double, modDur: Double, shock100bp: Double) {
        let c = couponPct / 100.0 * 100.0
        let y = max(ytmPct / 100.0, 0.001)
        let n = max(1, Int(bondYears))
        var px = 0.0, weightedT = 0.0
        for t in 1...n {
            let cf = (t == n) ? (c + 100.0) : c
            let pv = cf / pow(1.0 + y, Double(t))
            px += pv
            weightedT += Double(t) * pv
        }
        let macDur = weightedT / max(px, 0.01)
        let modDur = macDur / (1.0 + y)
        return (px, modDur, -modDur)
    }

    @ViewBuilder
    private var bondSection: some View {
        let bm = computeBondMetrics()

        VStack(alignment: .leading, spacing: 10) {
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 9), GridItem(.flexible(), spacing: 9)], spacing: 9) {
                StatTile(title: "理论全价 (面值100)", value: Fmt.num(bm.px, digits: 2), suffix: "")
                StatTile(title: "修正久期 ModDur", value: Fmt.num(bm.modDur, digits: 2), suffix: "年")
                StatTile(title: "利率 +100bp 价格冲击", value: Fmt.signed(bm.shock100bp, digits: 1), suffix: "%")
                StatTile(title: "利率 -100bp 潜在涨幅", value: Fmt.signed(-bm.shock100bp, digits: 1), suffix: "%")
            }
            calcSlider("票面年息率", value: $couponPct, range: 0.5...7.0, step: 0.25, fmt: "\(Fmt.num(couponPct, digits: 2))%")
            calcSlider("市场到期收益率 YTM", value: $ytmPct, range: 0.5...8.0, step: 0.1, fmt: "\(Fmt.num(ytmPct, digits: 2))%")
            calcSlider("剩余期限", value: $bondYears, range: 1...30, step: 1, fmt: "\(Int(bondYears)) 年")
        }.radarCard(highlight: true)
    }

    // MARK: - 6. 补仓摊薄成本计算器

    @ViewBuilder
    private var costAvgSection: some View {
        let totSh = max(holdShares + addShares, 1)
        let newCost = (holdShares * holdCost + addShares * addPrice) / totSh
        let reboundNeed = addPrice > 0 ? ((newCost / addPrice - 1.0) * 100.0) : 0
        let oldRebound = addPrice > 0 ? ((holdCost / addPrice - 1.0) * 100.0) : 0

        VStack(alignment: .leading, spacing: 10) {
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 9), GridItem(.flexible(), spacing: 9)], spacing: 9) {
                StatTile(title: "补仓后新均价", value: Fmt.num(newCost, digits: 2), suffix: "")
                StatTile(title: "补仓后解套需涨", value: Fmt.signed(reboundNeed, digits: 1), suffix: "%")
                StatTile(title: "原仓位解套需涨", value: Fmt.signed(oldRebound, digits: 1), suffix: "%")
                StatTile(title: "总投入资金", value: Fmt.num(holdShares * holdCost + addShares * addPrice, digits: 0), suffix: "")
            }
            calcSlider("原持仓数量", value: $holdShares, range: 100...20000, step: 100, fmt: "\(Int(holdShares))")
            calcSlider("原持仓成本价", value: $holdCost, range: 2...200, step: 1, fmt: Fmt.num(holdCost, digits: 1))
            calcSlider("拟补仓数量", value: $addShares, range: 100...20000, step: 100, fmt: "\(Int(addShares))")
            calcSlider("拟补仓买入价", value: $addPrice, range: 1...200, step: 1, fmt: Fmt.num(addPrice, digits: 1))
        }.radarCard(highlight: true)
    }

    private func calcSlider(_ label: String, value: Binding<Double>, range: ClosedRange<Double>, step: Double, fmt: String) -> some View {
        VStack(spacing: 3) {
            HStack {
                Text(label).font(.system(size: 12.5, weight: .semibold)).foregroundStyle(theme.inkSecondary)
                Spacer()
                Text(fmt)
                    .font(.system(size: 13.5, weight: .bold, design: .monospaced))
                    .monospacedDigit()
                    .contentTransition(.numericText())
                    .foregroundStyle(theme.accent)
                    .animation(RadarMotion.micro, value: fmt)
            }
            Slider(value: value, in: range, step: step).tint(theme.accent)
        }
    }
}
