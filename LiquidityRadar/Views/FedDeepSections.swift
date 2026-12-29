import SwiftUI

// MARK: - 美联储深度研判引擎与模块化视图（120Hz 零过绘 · 全实时数据驱动）

struct FedPolicySnapshot {
    let rateUpper: Double
    let rateLower: Double
    let us2y: Double
    let us10y: Double
    let curve10_2: Double
    let realTips10y: Double
    let breakeven10y: Double
    let realPolicyRate: Double          // Fed 上限 − 10Y 通胀预期
    let restrictivenessBp: Double       // 相对中性实际利率 r*(0.75%) 的紧缩程度 (bp)
    let marketImpliedSpreadBp: Double   // US2Y − Fed上限 (bp)
    let impliedSteps25bp: Double        // 市场隐含未来加/降息次数（每次 25bp）
    let impliedPricingLabel: String
    let cycleStanceTitle: String
    let cycleTone: Int                  // -1=紧缩鹰派, 0=观望平台, 1=宽松鸽派
    let nextMeetingDaysLeft: Int?
    let fedAssetsT: Double
    let fedPeakAssetsT: Double
    let qtTotalDropT: Double
    let qtMonthlyPaceB: Double
    let tgaT: Double
    let rrpT: Double
    let netLiqT: Double
    let debtT: Double
    let interestAnnualB: Double
    let pressureDimensions: [(title: String, score: Int, tag: String, detail: String)]
    let summaryVerdict: String
}

struct FedAssetImpactItem: Identifiable {
    let id: String
    let assetId: String
    let name: String
    let stanceLabel: String
    let tone: Int // 1=顺风, 0=震荡, -1=承压
    let transmission: String
}

struct FedCycleArchiveItem: Identifiable {
    let id: String
    let era: String
    let period: String
    let isHike: Bool
    let ratePath: String
    let totalBp: String
    let durationMonths: Int
    let outcome: String
    let assetPlaybook: String
}

enum FedAnalysisEngine {

    static func buildSnapshot(us: USMacroPack, fed: FedPack, netLiq: NetLiquidityPack) -> FedPolicySnapshot {
        let upper = fed.series.last?.value ?? 4.25
        let lower = max(0.0, upper - 0.25)
        let us2 = us.us2.series.last?.value ?? upper
        let us10 = us.us10.series.last?.value ?? (us2 + 0.2)
        let spread = us.usSpread.series.last?.value ?? (us10 - us2)
        let tips = us.realYield.series.last?.value ?? 2.0
        let be = us.breakeven.series.last?.value ?? max(1.5, us10 - tips)

        let realPolicy = upper - be
        let restrictBp = (realPolicy - 0.75) * 100.0
        let impliedBp = (us2 - upper) * 100.0
        let impliedSteps = impliedBp / 25.0

        let pricingLabel: String = {
            if impliedBp >= 35 { return "鹰派定价 · 市场押注继续加息 (\(Fmt.signed(impliedSteps, digits: 1))次)" }
            if impliedBp >= 12 { return "偏鹰预期 · 高利率更久 / 小幅加息风险" }
            if impliedBp <= -40 { return "鸽派抢跑 · 市场定价年内大幅降息 (\(Fmt.signed(impliedSteps, digits: 1))次)" }
            if impliedBp <= -15 { return "温和偏鸽 · 2Y美债定价小幅降息空间" }
            return "中性锚定 · 市场定价与当前政策利率基本一致"
        }()

        let lastTurn = fed.turns.last
        let (stanceTitle, tone): (String, Int) = {
            if let t = lastTurn, t.change > 0 {
                return ("再紧缩 / 预防式加息周期", -1)
            }
            if let t = lastTurn, t.change < 0 {
                return upper >= 4.0 ? ("高位降息 / 限制性趋缓", 0) : ("降息宽松周期", 1)
            }
            return upper >= 4.0 ? ("高利率限制平台期", -1) : ("中性利率观察期", 0)
        }()

        // 计算距离下次 FOMC 议息会议剩余天数
        let nextDays: Int? = {
            let nextDt = DateParse.parse(fed.nextMeeting)
            let diff = Int(ceil(nextDt.timeIntervalSinceNow / 86400.0))
            return abs(diff) <= 180 ? diff : nil
        }()

        // 资产负债表与 QT 进度
        let fedNow = netLiq.latestFed ?? netLiq.fed.last?.value ?? 6.37
        let fedPeak = max(fedNow, netLiq.fed.map(\.value).max() ?? 8.96)
        let qtDrop = max(0.0, fedPeak - fedNow)
        let qtPaceB: Double = {
            let arr = netLiq.fed
            guard arr.count >= 13, let lastPt = arr.last else { return 0 }
            let cut = lastPt.date.addingTimeInterval(-90 * 86400.0)
            let prev = arr.last(where: { $0.date <= cut }) ?? arr[max(0, arr.count - 13)]
            let months = max(1.0, lastPt.date.timeIntervalSince(prev.date) / (30.4 * 86400.0))
            return (lastPt.value - prev.value) * 1000.0 / months // 十亿美元/月，负值为缩表
        }()
        let tga = netLiq.latestTga ?? netLiq.tga.last?.value ?? 0.90
        let rrp = netLiq.latestRrp ?? netLiq.rrp.last?.value ?? 0.01
        let nl = netLiq.latest ?? netLiq.net.last?.value ?? (fedNow - tga - rrp)
        let debt = us.debt.series.last?.value ?? 40.0
        let interestB = us.interest.series.last?.value ?? 1300.0

        // 4 维货币政策压力评分（越高代表紧缩/约束压力越大）
        let sRate = Int(min(98, max(10, upper / 6.0 * 100.0)))
        let sTips = Int(min(98, max(10, (tips + 0.5) / 3.5 * 100.0)))
        let sQT = Int(min(96, max(15, (qtDrop / 3.0 * 70.0) + (rrp < 0.15 ? 25.0 : 5.0))))
        let sFiscal = Int(min(98, max(20, interestB / 1500.0 * 100.0)))

        let dims: [(String, Int, String, String)] = [
            ("政策利率限制性", sRate, realPolicy >= 1.5 ? "强限制" : (realPolicy >= 0.5 ? "温和紧缩" : "偏宽松"),
             "名义 \(Fmt.num(upper, digits: 2))% − 通胀预期 \(Fmt.num(be, digits: 2))% = 实际政策利率 \(Fmt.signed(realPolicy, digits: 2, suffix: "%"))（高于中性 r* 约 \(Fmt.signed(restrictBp, digits: 0, suffix: "bp"))）"),
            ("长端 TIPS 压制", sTips, tips >= 2.2 ? "高压折现" : (tips >= 1.5 ? "偏高" : "舒适"),
             "10Y TIPS 实际收益率 \(Fmt.num(tips, digits: 2))%，直接决定科技成长股与无息资产估值贴现率"),
            ("QT 缩表与 RRP 垫", sQT, rrp < 0.1 ? "RRP耗尽临界" : "稳步缩表",
             "已自峰值缩表 $\(Fmt.num(qtDrop, digits: 2))T（近季 \(Fmt.signed(qtPaceB, digits: 0, suffix: "B$/月"))），ON RRP 仅剩 $\(Fmt.num(rrp * 1000, digits: 0))B"),
            ("财政付息硬约束", sFiscal, interestB >= 1200 ? "财政主导警戒" : "可控",
             "联邦总债 $\(Fmt.num(debt, digits: 2))T，年化利息支出达 $\(Fmt.num(interestB, digits: 0))B/年，封锁长期无上限加息空间")
        ]

        let verdict = "当前联邦基金目标区间 \(Fmt.num(lower, digits: 2))%–\(Fmt.num(upper, digits: 2))%，实际政策利率达 \(Fmt.signed(realPolicy, digits: 2, suffix: "%"))，处「\(stanceTitle)」。"
            + "美债 2Y（\(Fmt.num(us2, digits: 2))%）相对政策利率偏离 \(Fmt.signed(impliedBp, digits: 0, suffix: "bp"))，表明债券市场\(impliedBp >= 15 ? "仍在定价鹰派加息/更高更久风险" : (impliedBp <= -15 ? "已提前博弈未来降息转向" : "处于谨慎观望均衡"))。"
            + "叠加 ON RRP 仅剩 $\(Fmt.num(rrp * 1000, digits: 0))B 与年化付息 $\(Fmt.num(interestB, digits: 0))B 的财政约束，美联储正处于“抗通胀 vs 防金融/财政失血”的高难度走钢丝阶段。"

        return FedPolicySnapshot(
            rateUpper: upper, rateLower: lower, us2y: us2, us10y: us10, curve10_2: spread,
            realTips10y: tips, breakeven10y: be, realPolicyRate: realPolicy, restrictivenessBp: restrictBp,
            marketImpliedSpreadBp: impliedBp, impliedSteps25bp: impliedSteps, impliedPricingLabel: pricingLabel,
            cycleStanceTitle: stanceTitle, cycleTone: tone, nextMeetingDaysLeft: nextDays,
            fedAssetsT: fedNow, fedPeakAssetsT: fedPeak, qtTotalDropT: qtDrop, qtMonthlyPaceB: qtPaceB,
            tgaT: tga, rrpT: rrp, netLiqT: nl, debtT: debt, interestAnnualB: interestB,
            pressureDimensions: dims, summaryVerdict: verdict
        )
    }

    static func buildAssetImpacts(snap: FedPolicySnapshot) -> [FedAssetImpactItem] {
        let highTips = snap.realTips10y >= 2.2
        let hawkish = snap.marketImpliedSpreadBp >= 20
        let fiscalStress = snap.interestAnnualB >= 1200

        return [
            FedAssetImpactItem(
                id: "gold", assetId: "gold", name: "COMEX 黄金",
                stanceLabel: fiscalStress ? "财政信用顺风 · 高位震荡" : (highTips ? "实际利率压制" : "宽松顺风"),
                tone: fiscalStress ? 1 : (highTips ? -1 : 1),
                transmission: "短线受 TIPS \(Fmt.num(snap.realTips10y, digits: 2))% 压制机会成本，但美国年化付息 $\(Fmt.num(snap.interestAnnualB, digits: 0))B 与央行去美元化构成强劲中长期底部支撑。"
            ),
            FedAssetImpactItem(
                id: "nasdaq", assetId: "nasdaq", name: "纳斯达克 100",
                stanceLabel: (highTips && hawkish) ? "贴现率压制估值" : "盈利抗衡利率",
                tone: (highTips && hawkish) ? -1 : 0,
                transmission: "长久期 AI/科技股对 10Y 实际利率（\(Fmt.num(snap.realTips10y, digits: 2))%）高度敏感；鹰派 2Y 美债抬升期间更依赖巨头业绩超预期对冲杀估值。"
            ),
            FedAssetImpactItem(
                id: "tlt", assetId: "tlt", name: "20Y+ 长端美债 TLT",
                stanceLabel: snap.us10y >= 4.8 ? "高票息赔率区 · 波动大" : "降息交易顺风",
                tone: snap.us10y >= 4.8 ? 0 : 1,
                transmission: "美债 10Y 逼近 \(Fmt.num(snap.us10y, digits: 2))%，票息保护丰厚但面临财政发债供给与再通胀扰动，需等经济/就业降温确认右侧拐点。"
            ),
            FedAssetImpactItem(
                id: "dxy", assetId: "dxy", name: "美元指数 DXY",
                stanceLabel: hawkish ? "利差支撑偏强" : "利差收窄承压",
                tone: hawkish ? 1 : -1,
                transmission: "美联储目标利率 \(Fmt.num(snap.rateUpper, digits: 2))% 与 2Y 美债 \(Fmt.num(snap.us2y, digits: 2))% 维持全球主要发达经济体最高利差，支撑美元维持强势。"
            ),
            FedAssetImpactItem(
                id: "hkHSI", assetId: "hkHSI", name: "恒生指数 / 港股",
                stanceLabel: (hawkish || highTips) ? "外资流动性掣肘" : "离岸流动性改善",
                tone: (hawkish || highTips) ? -1 : 1,
                transmission: "港股联系汇率制直面美债分母端折现（\(Fmt.num(snap.us10y, digits: 2))%），高利率阶段外资回流受阻，主要依赖低估值分红与南向资金承接。"
            ),
            FedAssetImpactItem(
                id: "hs300", assetId: "hs300", name: "沪深 300 / A 股",
                stanceLabel: "以我为主 · 汇率制约边际",
                tone: 0,
                transmission: "中美 10Y 利差深度倒挂阶段制约国内大幅降息节奏，但 A 股定价核心仍由国内盈利、CLI 流动性与高股债 ERP 决定。"
            )
        ]
    }

    static let historicalCycles: [FedCycleArchiveItem] = [
        FedCycleArchiveItem(
            id: "c2026", era: "沃什抗通胀周期", period: "2026.09 – 至今", isHike: true,
            ratePath: "3.75% → 4.25%+", totalBp: "+50bp+", durationMonths: 4,
            outcome: "中东油价破百引发二次通胀担忧，预防式重启加息",
            assetPlaybook: "美债长端上冲 5%，实际利率高企压制高估值成长，能源/黄金与短债现金具防御优势。"
        ),
        FedCycleArchiveItem(
            id: "c2024", era: "后通胀首次降息", period: "2024.09 – 2026.08", isHike: false,
            ratePath: "5.50% → 3.75%", totalBp: "-175bp", durationMonths: 23,
            outcome: "通胀阶段回落至 2.4% 触发 50bp 预防式首降，经济维持韧性",
            assetPlaybook: "降息落地后黄金与纳指屡创新高，美债长端反而因财政赤字与韧性经济呈现熊陡。"
        ),
        FedCycleArchiveItem(
            id: "c2022", era: "40年最猛加息潮", period: "2022.03 – 2023.07", isHike: true,
            ratePath: "0.25% → 5.50%", totalBp: "+525bp", durationMonths: 16,
            outcome: "应对 9.1% 世纪通胀，连续 4 次 75bp 暴力加息，引发硅谷银行事件",
            assetPlaybook: "2022 年股债双杀（纳指 -33%、TLT -31%），美元与原油独秀；加息尾声 AI 引领科技大反攻。"
        ),
        FedCycleArchiveItem(
            id: "c2019", era: "保险式降息+疫情归零", period: "2019.08 – 2020.03", isHike: false,
            ratePath: "2.50% → 0.25%", totalBp: "-225bp", durationMonths: 8,
            outcome: "先贸易摩擦保险降息，后 2020 年 3 月疫情紧急归零+无限 QE",
            assetPlaybook: "无限流动性催生全球资产史诗级大牛市：纳指、黄金、加密与核心成长全面暴涨。"
        ),
        FedCycleArchiveItem(
            id: "c2015", era: "耶伦/鲍威尔正常化", period: "2015.12 – 2018.12", isHike: true,
            ratePath: "0.25% → 2.50%", totalBp: "+225bp", durationMonths: 36,
            outcome: "告别 7 年零利率并启动首轮 QT 缩表，2018Q4 触发美股技术性熊市",
            assetPlaybook: "温和加息前两年美股慢牛，直到 2018 年底加息+QT 共振触发流动性危机逼出鲍威尔转鸽。"
        ),
        FedCycleArchiveItem(
            id: "c2007", era: "次贷危机大救市", period: "2007.09 – 2008.12", isHike: false,
            ratePath: "5.25% → 0.25%", totalBp: "-500bp", durationMonths: 15,
            outcome: "房地产泡沫破裂与雷曼倒闭，首次启用 QE1/QE2/QE3 非常规印钞",
            assetPlaybook: "硬着陆降息前半段美股暴跌 -50%，美债与美元暴涨避险；QE 启动后黄金 3 年翻倍至 1920 美元。"
        ),
        FedCycleArchiveItem(
            id: "c2004", era: "格林斯潘渐进17连加", period: "2004.06 – 2006.06", isHike: true,
            ratePath: "1.00% → 5.25%", totalBp: "+425bp", durationMonths: 24,
            outcome: "每次严格 +25bp 透明加息，但长端收益率拒不上行（格林斯潘之谜）",
            assetPlaybook: "新兴市场、大宗商品与黄金超级周期狂飙，直到 2006 年曲线倒挂 14 个月后刺破楼市泡沫。"
        ),
        FedCycleArchiveItem(
            id: "c1994", era: "先发制人软着陆典范", period: "1994.02 – 1995.02", isHike: true,
            ratePath: "3.00% → 6.00%", totalBp: "+300bp", durationMonths: 12,
            outcome: "1 年内突袭加息 300bp 成功压制通胀并实现教科书级软着陆",
            assetPlaybook: "1994 年爆发全球债市大屠杀（美债暴跌），但 1995 年停止加息并小幅降息后开启 5 年科技大牛市。"
        )
    ]

    static let fomcWatchIndicators: [(name: String, target: String, why: String)] = [
        ("核心 PCE 物价同比", "美联储法定目标 2.0%", "相比 CPI，FOMC 货币政策锚定核心 PCE；连续 3 个月高于 2.8% 将锁死降息空间。"),
        ("非农就业 & 失业率（萨姆规则）", "失业率 3 个月均值较年内低点升 ≥0.5%", "一旦触发萨姆规则（Sahm Rule），美联储将从“抗通胀”瞬间切换为“50bp 紧急防衰退降息”。"),
        ("2 年期美债收益率 (US 2Y)", "领先美联储实际动作 3–6 个月", "华尔街最诚实的联储定价器：US 2Y 显著高于政策利率=加息压力，显著低于=降息倒计时。"),
        ("FOMC 点阵图 (SEP 中位数)", "每年 3/6/9/12 月公布", "揭示 19 位票委对今明两年及长期中性利率 (Longer Run r*) 的集体中位数预期。"),
        ("银行准备金 & ON RRP 余额", "准备金警戒线 ≈ $3.0T", "ON RRP 耗尽后，QT 直接抽血银行准备金；若回购利率飙升（如 2019.09），美联储必须立即停止缩表。")
    ]
}

// MARK: - 1. 美联储货币政策总控台

struct FedPolicyDashboardCard: View {
    @Environment(\.radarTheme) private var theme
    let fed: FedPack
    let snap: FedPolicySnapshot

    private var stanceColor: Color {
        snap.cycleTone < 0 ? theme.rawRed : (snap.cycleTone > 0 ? theme.rawGreen : theme.accent)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            // 顶部目标利率区间 + 会议倒计时
            HStack(alignment: .top, spacing: 10) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Text("联邦基金目标利率区间")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(theme.inkMuted)
                        Text(snap.cycleStanceTitle)
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(stanceColor)
                            .padding(.horizontal, 7).padding(.vertical, 2)
                            .background(Capsule().fill(stanceColor.opacity(0.15)))
                    }
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text("\(Fmt.num(snap.rateLower, digits: 2))% – \(Fmt.num(snap.rateUpper, digits: 2))%")
                            .font(.system(size: 27, weight: .heavy, design: .monospaced))
                            .monospacedDigit()
                            .foregroundStyle(theme.ink)
                    }
                }
                Spacer(minLength: 4)
                VStack(alignment: .trailing, spacing: 4) {
                    if let days = snap.nextMeetingDaysLeft {
                        Text(days >= 0 ? "距议息 \(days) 天" : "议息已近")
                            .font(.system(size: 11, weight: .heavy, design: .monospaced))
                            .foregroundStyle(theme.onAccent)
                            .padding(.horizontal, 8).padding(.vertical, 3)
                            .background(Capsule().fill(theme.accent))
                    }
                    Text("下次 \(fed.nextMeeting)")
                        .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                        .foregroundStyle(theme.accent)
                    Text("上次 \(fed.lastMeeting)")
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(theme.inkMuted)
                }
            }

            // 4 项华尔街联储核心定价指标
            HStack(spacing: 6) {
                metricCell("实际政策利率", Fmt.signed(snap.realPolicyRate, digits: 2, suffix: "%"), snap.realPolicyRate >= 1.5 ? theme.rawRed : theme.rawGreen)
                metricCell("2Y隐含定价", Fmt.signed(snap.marketImpliedSpreadBp, digits: 0, suffix: "bp"), snap.marketImpliedSpreadBp >= 15 ? theme.rawRed : (snap.marketImpliedSpreadBp <= -15 ? theme.rawGreen : theme.accent))
                metricCell("10Y−2Y斜率", Fmt.signed(snap.curve10_2, digits: 2, suffix: "%"), snap.curve10_2 < 0 ? theme.rawRed : theme.teal)
                metricCell("年化付息", "$\(Fmt.num(snap.interestAnnualB, digits: 0))B", snap.interestAnnualB >= 1200 ? theme.rawRed : theme.accent)
            }

            // 2Y 美债市场隐含路径横幅
            HStack(spacing: 7) {
                Image(systemName: "waveform.path.ecg")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(stanceColor)
                Text("市场前置定价（2Y 美债 \(Fmt.num(snap.us2y, digits: 2))%）：\(snap.impliedPricingLabel)")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(theme.ink)
                    .lineSpacing(2.5)
            }
            .padding(9)
            .frame(maxWidth: .infinity, alignment: .leading)
            .liquidGlassInset(cornerRadius: 10)

            // 综合深度研判
            Text(snap.summaryVerdict)
                .font(.system(size: 12))
                .foregroundStyle(theme.inkSecondary)
                .lineSpacing(3.2)

            Divider().overlay(theme.hairline)

            // 4 维货币紧缩/约束压力条
            VStack(alignment: .leading, spacing: 8) {
                Text("四维货币政策约束与紧缩压力计")
                    .font(.system(size: 12.5, weight: .bold))
                    .foregroundStyle(theme.ink)
                ForEach(Array(snap.pressureDimensions.enumerated()), id: \.offset) { _, d in
                    let col: Color = d.score >= 70 ? theme.rawRed : (d.score >= 48 ? theme.accent : theme.rawGreen)
                    VStack(alignment: .leading, spacing: 3.5) {
                        HStack {
                            Text(d.title).font(.system(size: 11.8, weight: .semibold)).foregroundStyle(theme.ink)
                            Text(d.tag).font(.system(size: 9.5, weight: .bold)).foregroundStyle(col)
                                .padding(.horizontal, 6).padding(.vertical, 1.5)
                                .background(Capsule().fill(col.opacity(0.14)))
                            Spacer()
                            Text("\(d.score) / 100").font(.system(size: 11, weight: .bold, design: .monospaced)).foregroundStyle(col)
                        }
                        ProgressBarSlim(ratio: Double(d.score) / 100.0, color: col).frame(height: 4.5)
                        Text(d.detail).font(.system(size: 10.5)).foregroundStyle(theme.inkMuted)
                    }
                }
            }

            // 35 年联邦基金利率阶梯主图
            VStack(alignment: .leading, spacing: 6) {
                Text("美联储 35 年目标利率阶梯周期 (1990–2026)")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(theme.ink)
                InteractiveSeriesChart(points: fed.series, accentColor: theme.accent, unit: "%", digits: 2, defaultRange: .all, isStep: true, height: 205, chartTitle: "美联储目标利率")
            }
        }
        .radarCard(padding: 14, highlight: true)
    }

    private func metricCell(_ title: String, _ val: String, _ col: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.system(size: 9.5)).foregroundStyle(theme.inkMuted).lineLimit(1)
            Text(val).font(.system(size: 11.5, weight: .bold, design: .monospaced)).foregroundStyle(col).lineLimit(1).minimumScaleFactor(0.72)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 7).padding(.vertical, 7)
        .liquidGlassInset(cornerRadius: 9)
    }
}

// MARK: - 2. 美联储资产负债表 & QT 缩表三驾马车深度拆解

struct FedBalanceSheetQTCard: View {
    @Environment(\.radarTheme) private var theme
    let netLiq: NetLiquidityPack
    let snap: FedPolicySnapshot
    let onOpenNetLiq: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("美联储资产负债表与 QT 缩表监测")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(theme.ink)
                    Text("美元净流动性 = Fed总资产 − 财政部TGA − 隔夜逆回购RRP")
                        .font(.system(size: 10.5))
                        .foregroundStyle(theme.inkMuted)
                }
                Spacer()
                Button(action: onOpenNetLiq) {
                    HStack(spacing: 3) {
                        Text("详图")
                        Image(systemName: "arrow.up.right")
                    }
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(theme.accent)
                }
                .buttonStyle(.plain)
            }

            HStack(spacing: 6) {
                bsCell("Fed 总资产", "$\(Fmt.num(snap.fedAssetsT, digits: 2))T", theme.blue)
                bsCell("财政部 TGA", "-$\(Fmt.num(snap.tgaT, digits: 2))T", theme.orange)
                bsCell("隔夜 RRP", "-$\(Fmt.num(snap.rrpT, digits: 2))T", snap.rrpT < 0.1 ? theme.rawRed : theme.purple)
                bsCell("净流动性", "$\(Fmt.num(snap.netLiqT, digits: 2))T", theme.rawGreen)
            }

            // QT 缩表进度条与 ON RRP 耗尽警报
            VStack(alignment: .leading, spacing: 5) {
                HStack {
                    Text("本轮 QT 累计缩表：自峰值 $\(Fmt.num(snap.fedPeakAssetsT, digits: 2))T 降至 $\(Fmt.num(snap.fedAssetsT, digits: 2))T")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(theme.inkSecondary)
                    Spacer()
                    Text("-$\(Fmt.num(snap.qtTotalDropT, digits: 2))T")
                        .font(.system(size: 11.5, weight: .bold, design: .monospaced))
                        .foregroundStyle(theme.rawRed)
                }
                let dropRatio = snap.fedPeakAssetsT > 0 ? min(1.0, snap.qtTotalDropT / (snap.fedPeakAssetsT * 0.4)) : 0.5
                ProgressBarSlim(ratio: dropRatio, color: theme.blue).frame(height: 5)

                if snap.rrpT < 0.12 {
                    HStack(alignment: .top, spacing: 7) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.system(size: 11.5, weight: .bold))
                            .foregroundStyle(theme.orange)
                            .padding(.top, 1)
                        Text("ON RRP 缓冲垫耗尽警报：隔夜逆回购仅余 $\(Fmt.num(snap.rrpT * 1000, digits: 0))B，后续缩表与财政部发债吸金将直接消耗商业银行准备金，货币市场波动风险上升，美联储停止 QT 窗口临近。")
                            .font(.system(size: 11))
                            .foregroundStyle(theme.ink)
                            .lineSpacing(2.6)
                    }
                    .padding(9)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(theme.orange.opacity(0.13))
                            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(theme.orange.opacity(0.32), lineWidth: 0.7))
                    )
                }
            }

            if netLiq.fed.count >= 10 && netLiq.net.count >= 10 {
                DualSeriesChart(
                    nameA: "Fed总资产", seriesA: netLiq.fed, colorA: theme.blue,
                    nameB: "美元净流动", seriesB: netLiq.net, colorB: theme.rawGreen,
                    unit: "T$", digits: 2, defaultRange: .y3, height: 185
                )
            }
        }
        .radarCard(padding: 13)
    }

    private func bsCell(_ title: String, _ val: String, _ col: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.system(size: 9.5)).foregroundStyle(theme.inkMuted).lineLimit(1)
            Text(val).font(.system(size: 11.5, weight: .bold, design: .monospaced)).foregroundStyle(col).lineLimit(1).minimumScaleFactor(0.75)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 7).padding(.vertical, 7)
        .liquidGlassInset(cornerRadius: 9)
    }
}

// MARK: - 3. 美债 10Y 费雪分解卡（名义 = 实际 TIPS + 通胀预期 Breakeven）

struct FedFisherDecompositionCard: View {
    @Environment(\.radarTheme) private var theme
    let snap: FedPolicySnapshot

    var body: some View {
        let total = max(0.01, snap.realTips10y + snap.breakeven10y)
        let realShare = min(max(snap.realTips10y / total, 0.08), 0.92)
        let driverHint = snap.realTips10y > snap.breakeven10y
            ? "当前美债收益率由「TIPS 实际利率（\(Fmt.num(snap.realTips10y, digits: 2))%）」主导，属于典型“紧缩杀估值”结构；一旦实际利率见顶回落，黄金、长债与成长股将迎来最强弹性。"
            : "当前美债收益率由「通胀预期（\(Fmt.num(snap.breakeven10y, digits: 2))%）」主导，属于“再通胀交易”结构，实物大宗商品（铜/油/金）与价值股占优。"

        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("10Y 美债费雪分解（名义 = 实际 + 通胀）")
                    .font(.system(size: 14.5, weight: .bold))
                    .foregroundStyle(theme.ink)
                Spacer()
                Text("\(Fmt.num(snap.us10y, digits: 2))%")
                    .font(.system(size: 14, weight: .heavy, design: .monospaced))
                    .foregroundStyle(theme.rawRed)
            }

            Canvas { ctx, size in
                let gap: CGFloat = 2
                let usableW = max(1, size.width - gap)
                let leftW = max(2, usableW * CGFloat(realShare))
                let rightW = max(2, usableW - leftW)
                ctx.fill(Path(roundedRect: CGRect(x: 0, y: 0, width: leftW, height: size.height), cornerRadius: size.height / 2), with: .color(theme.rawRed))
                ctx.fill(Path(roundedRect: CGRect(x: leftW + gap, y: 0, width: rightW, height: size.height), cornerRadius: size.height / 2), with: .color(theme.orange))
            }
            .frame(height: 7)

            HStack(spacing: 8) {
                HStack(spacing: 5) {
                    Circle().fill(theme.rawRed).frame(width: 7, height: 7)
                    Text("10Y TIPS 实际利率 \(Fmt.num(snap.realTips10y, digits: 2))% (\(Int(realShare * 100))%)")
                        .font(.system(size: 11, weight: .semibold, design: .monospaced))
                        .foregroundStyle(theme.ink)
                }
                Spacer()
                HStack(spacing: 5) {
                    Circle().fill(theme.orange).frame(width: 7, height: 7)
                    Text("通胀预期 \(Fmt.num(snap.breakeven10y, digits: 2))%")
                        .font(.system(size: 11, weight: .semibold, design: .monospaced))
                        .foregroundStyle(theme.inkSecondary)
                }
            }

            Text(driverHint)
                .font(.system(size: 11.8))
                .foregroundStyle(theme.inkSecondary)
                .lineSpacing(3)
        }
        .radarCard(padding: 13)
    }
}

// MARK: - 4. 美联储政策 → 6 大核心资产实时传导矩阵

struct FedAssetImpactMatrixCard: View {
    @Environment(\.radarTheme) private var theme
    let impacts: [FedAssetImpactItem]
    let onOpenAsset: (String) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                HStack(spacing: 6) {
                    Image(systemName: "arrow.triangle.swap")
                        .font(.system(size: 13.5, weight: .bold))
                        .foregroundStyle(theme.accent)
                    Text("美联储政策 → 六大核心资产传导矩阵")
                        .font(.system(size: 14.5, weight: .bold))
                        .foregroundStyle(theme.ink)
                }
                Spacer()
                Text("点入看行情")
                    .font(.system(size: 10.5))
                    .foregroundStyle(theme.inkMuted)
            }

            VStack(spacing: 7) {
                ForEach(impacts) { item in
                    let col: Color = item.tone > 0 ? theme.rawGreen : (item.tone < 0 ? theme.rawRed : theme.accent)
                    Button {
                        onOpenAsset(item.assetId)
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text(item.name)
                                    .font(.system(size: 13.5, weight: .bold))
                                    .foregroundStyle(theme.ink)
                                Spacer()
                                Text(item.stanceLabel)
                                    .font(.system(size: 10.5, weight: .bold))
                                    .foregroundStyle(col)
                                    .padding(.horizontal, 7).padding(.vertical, 2.5)
                                    .background(Capsule().fill(col.opacity(0.14)))
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundStyle(theme.inkMuted)
                            }
                            Text(item.transmission)
                                .font(.system(size: 11.3))
                                .foregroundStyle(theme.inkSecondary)
                                .lineSpacing(2.6)
                                .multilineTextAlignment(.leading)
                        }
                        .padding(10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .liquidGlassInset(cornerRadius: 11)
                    }
                    .buttonStyle(ScalePressStyle())
                }
            }
        }
        .radarCard(padding: 13)
    }
}

// MARK: - 5. 1990–2026 美联储 8 大完整加息/降息周期对比档案

struct FedHistoricalCyclesCard: View {
    @Environment(\.radarTheme) private var theme
    @State private var filter: Int = 0 // 0=全部, 1=加息周期, 2=降息周期
    @State private var expandedId: String? = "c2026"

    private var filtered: [FedCycleArchiveItem] {
        switch filter {
        case 1: return FedAnalysisEngine.historicalCycles.filter(\.isHike)
        case 2: return FedAnalysisEngine.historicalCycles.filter { !$0.isHike }
        default: return FedAnalysisEngine.historicalCycles
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("1990–2026 美联储 8 大周期全景复盘")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(theme.ink)
                    Text("点任意周期展开宏观结局与大类资产胜负规律")
                        .font(.system(size: 10.5))
                        .foregroundStyle(theme.inkMuted)
                }
                Spacer()
            }

            FluidSegmentedBar(options: [(0, "全部 8 轮"), (1, "加息周期"), (2, "降息周期")], selection: $filter)

            VStack(spacing: 7) {
                ForEach(filtered) { cy in
                    let isOpen = expandedId == cy.id
                    let col: Color = cy.isHike ? theme.rawRed : theme.rawGreen
                    Button {
                        RadarHaptics.selection()
                        expandedId = isOpen ? nil : cy.id
                    } label: {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack(spacing: 6) {
                                Text(cy.isHike ? "加息" : "降息")
                                    .font(.system(size: 10, weight: .heavy))
                                    .foregroundStyle(theme.onAccent)
                                    .padding(.horizontal, 6).padding(.vertical, 2)
                                    .background(Capsule().fill(col))
                                Text(cy.era)
                                    .font(.system(size: 13.5, weight: .bold))
                                    .foregroundStyle(theme.ink)
                                Spacer()
                                Text(cy.totalBp)
                                    .font(.system(size: 12, weight: .heavy, design: .monospaced))
                                    .foregroundStyle(col)
                                Image(systemName: isOpen ? "chevron.up" : "chevron.down")
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundStyle(theme.inkMuted)
                            }

                            HStack(spacing: 8) {
                                Text(cy.period)
                                Text("·")
                                Text(cy.ratePath)
                                Text("·")
                                Text("历时 \(cy.durationMonths) 月")
                            }
                            .font(.system(size: 10.5, design: .monospaced))
                            .foregroundStyle(theme.inkMuted)

                            if isOpen {
                                Divider().overlay(theme.hairline)
                                VStack(alignment: .leading, spacing: 5) {
                                    Text("宏观结局：\(cy.outcome)")
                                        .font(.system(size: 11.8, weight: .medium))
                                        .foregroundStyle(theme.ink)
                                        .lineSpacing(2.6)
                                    Text("资产规律：\(cy.assetPlaybook)")
                                        .font(.system(size: 11.5))
                                        .foregroundStyle(theme.inkSecondary)
                                        .lineSpacing(2.8)
                                }
                            }
                        }
                        .padding(10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .liquidGlassInset(cornerRadius: 11)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .radarCard(padding: 13)
    }
}

// MARK: - 6. 美联储 vs 全球主要央行利差矩阵 + FOMC 决策 5 大看盘指标

struct FedGlobalSpreadAndFOMCCard: View {
    @Environment(\.radarTheme) private var theme
    let fedRate: Double
    let onOpenCalendar: () -> Void
    let onOpenCentralBanks: () -> Void

    @State private var majorBanks: [CentralBankItem] = []

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            // 全球主要央行利差对比
            if !majorBanks.isEmpty {
                HStack {
                    Text("美联储 vs 全球核心央行利差")
                        .font(.system(size: 14.5, weight: .bold))
                        .foregroundStyle(theme.ink)
                    Spacer()
                    Button(action: onOpenCentralBanks) {
                        HStack(spacing: 3) {
                            Text("12央行全览")
                            Image(systemName: "arrow.up.right")
                        }
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(theme.accent)
                    }
                    .buttonStyle(.plain)
                }

                VStack(spacing: 0) {
                    ForEach(Array(majorBanks.enumerated()), id: \.element.id) { idx, cb in
                        let diffBp = (cb.policyRate - fedRate) * 100.0
                        HStack(spacing: 8) {
                            VStack(alignment: .leading, spacing: 1.5) {
                                Text(cb.bankName).font(.system(size: 13, weight: .bold)).foregroundStyle(theme.ink)
                                Text("\(cb.region) · \(cb.stance)").font(.system(size: 10.5)).foregroundStyle(theme.inkMuted)
                            }
                            Spacer()
                            VStack(alignment: .trailing, spacing: 1.5) {
                                Text("政策 \(Fmt.num(cb.policyRate, digits: 2))% · 10Y \(Fmt.num(cb.yield10y, digits: 2))%")
                                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                                    .foregroundStyle(theme.ink)
                                Text("相对 Fed \(Fmt.signed(diffBp, digits: 0, suffix: "bp"))")
                                    .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                                    .foregroundStyle(diffBp < 0 ? theme.blue : theme.rawRed)
                            }
                        }
                        .padding(.vertical, 7.5)
                        if idx < majorBanks.count - 1 { Divider().overlay(theme.hairline) }
                    }
                }

                Divider().overlay(theme.hairline)
            }

            // FOMC 决策 5 大看盘风向标
            HStack {
                Text("FOMC 议息决策 5 大核心看盘风向标")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(theme.ink)
                Spacer()
                Button(action: onOpenCalendar) {
                    HStack(spacing: 3) {
                        Text("议息日历")
                        Image(systemName: "calendar")
                    }
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(theme.accent)
                }
                .buttonStyle(.plain)
            }

            VStack(spacing: 7) {
                ForEach(Array(FedAnalysisEngine.fomcWatchIndicators.enumerated()), id: \.offset) { idx, item in
                    VStack(alignment: .leading, spacing: 3) {
                        HStack {
                            Text("0\(idx + 1) \(item.name)")
                                .font(.system(size: 12.5, weight: .bold))
                                .foregroundStyle(theme.ink)
                            Spacer()
                            Text(item.target)
                                .font(.system(size: 10, weight: .bold, design: .monospaced))
                                .foregroundStyle(theme.accent)
                        }
                        Text(item.why)
                            .font(.system(size: 11.3))
                            .foregroundStyle(theme.inkSecondary)
                            .lineSpacing(2.6)
                    }
                    .padding(9)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .liquidGlassInset(cornerRadius: 10)
                }
            }
        }
        .radarCard(padding: 13)
        .task {
            guard majorBanks.isEmpty else { return }
            let picked = await Task.detached(priority: .utility) { () -> [CentralBankItem] in
                let all = UniverseDB.shared.fetchCentralBanks()
                let priority = ["ECB", "BOJ", "BOE", "PBOC", "SNB", "BOC"]
                let filtered = all.filter { cb in
                    let up = (cb.id + cb.bankName).uppercased()
                    return !up.contains("FED") && !cb.bankName.contains("美联储")
                }
                let sorted = filtered.sorted { a, b in
                    let ia = priority.firstIndex(where: { a.id.uppercased().contains($0) }) ?? 99
                    let ib = priority.firstIndex(where: { b.id.uppercased().contains($0) }) ?? 99
                    return ia < ib
                }
                return Array(sorted.prefix(5))
            }.value
            guard !Task.isCancelled else { return }
            majorBanks = picked
        }
    }
}
