import Foundation

// MARK: - 观潮全资产核心驱动归因引擎（「受什么影响最大？」· 全 61 项跨资产 + 57 项估值指数精准覆盖 · 零自引用）

struct IndexDriverFactor: Identifiable, Hashable {
    let id: String
    let name: String
    let weightPct: Int           // 影响力权重 %（4 因子合计 100%）
    let liveValueText: String    // 当前实时读数（缺失时明确标注，绝不伪造）
    let statusTag: String        // 顺风 / 推升上行 / 压制回落 / 中性 / 数据待同步 等
    let tone: Int                // 1=上行推力/顺风, 0=中性, -1=下行压力/逆风
    let mechanism: String        // 为什么影响该标的
    let linkedAssetId: String?   // 可直达的 MarketStore.catalog ID（严禁指向自身）
}

struct IndexDriverReport {
    let indexName: String
    let categoryLabel: String
    let topDriverSummary: String // 一句话点明“受什么影响最大”
    let factors: [IndexDriverFactor]
}

enum AssetDriverKind: String, CaseIterable {
    // 全球外汇
    case dxy
    case usdcnh
    case eurusd
    case gbpusd
    case audusd
    case jpy
    // 美国利率 / 债券 / 信用 / 波动率 / 流动性 / 财政
    case us10
    case realYield
    case usSpread
    case breakeven
    case tlt
    case hyg
    case vix
    case netLiq
    case gli
    case debt
    // 中国利率 / 利差 / 流动性 / ERP / 杠杆
    case bondCn10
    case usCnSpread
    case cli
    case hs300Erp
    case margin
    // 贵金属 / 能源 / 工业金属 / 跨资产比值 / 库存 / 黄金储备
    case gold
    case silver
    case goldSilverRatio
    case copperGoldRatio
    case crudeOil
    case natgas
    case copper
    case copperLme
    case copperShfe
    case goldReserve
    // 加密资产与海外股市
    case btc
    case usEquity
    case europeEquity
    case indiaEquity
    case hkOffshoreCN
    // A 股宽基与细分行业策略
    case aShareSmallCap
    case aShareBroker
    case aShareDividendBank
    case aShareRealEstate
    case aShareCoal
    case aShareNonFerrous
    case aShareNewEnergyEnv
    case aShareDefense
    case aShareTechGrowth
    case aShareConsumerMed
    case aShareBroadCore
    // 未知外部标的兜底（绝不强行贴成 A 股宽基）
    case globalMacroGeneric
}

enum AssetDriverEngine {

    // MARK: - 精确 ID/代码映射表（优先于关键字推导，确保全 App 已知标的 100% 精准归类）

    private static let exactKindMap: [String: AssetDriverKind] = [
        // 全球外汇 (6)
        "dxy": .dxy,
        "usdcnh": .usdcnh,
        "eurusd": .eurusd,
        "gbpusd": .gbpusd,
        "audusd": .audusd,
        "jpy": .jpy,
        // 美国利率 / 债券 / 信用 / 波动率 / 流动性 / 债务 (10)
        "us10": .us10,
        "realyield": .realYield,
        "usspread": .usSpread,
        "breakeven": .breakeven,
        "tlt": .tlt,
        "hyg": .hyg,
        "vix": .vix,
        "netliq": .netLiq,
        "gli": .gli,
        "debt": .debt,
        // 中国利率 / 利差 / 流动性 / ERP / 两融 (5)
        "bondcn10": .bondCn10,
        "uscnspread": .usCnSpread,
        "cli": .cli,
        "hs300erp": .hs300Erp,
        "margin": .margin,
        // 大宗商品 / 比值 / 库存 / 黄金储备 (11)
        "gold": .gold,
        "silver": .silver,
        "goldsilverratio": .goldSilverRatio,
        "coppergoldratio": .copperGoldRatio,
        "oil": .crudeOil,
        "brent": .crudeOil,
        "natgas": .natgas,
        "copper": .copper,
        "copperlme": .copperLme,
        "coppershfe": .copperShfe,
        "goldreserve": .goldReserve,
        // 加密资产与美股/海外市场 (6)
        "btc": .btc,
        "nasdaq": .usEquity,
        "ndx": .usEquity,
        "usinx": .usEquity,
        "sp500": .usEquity,
        "usdji": .usEquity,
        "gdaxi": .europeEquity,
        "935600": .indiaEquity,
        // 港股与离岸中国资产（含恒生科技、MSCI中国与历史旧代码）(9)
        "hkhsi": .hkOffshoreCN,
        "hkhstech": .hkOffshoreCN,
        "hkhscei": .hkOffshoreCN,
        "csih30533": .hkOffshoreCN,
        "csih11136": .hkOffshoreCN,
        "csi716567": .hkOffshoreCN,
        "hkhsscne": .hkOffshoreCN,
        "hsfml25": .hkOffshoreCN,
        "sphcmshp": .hkOffshoreCN,
        // A 股小微盘高弹性宽基 (4)
        "bj899050": .aShareSmallCap,
        "sh000852": .aShareSmallCap,
        "sz399303": .aShareSmallCap,
        "csi932000": .aShareSmallCap,
        // A 股券商 (1)
        "sz399975": .aShareBroker,
        // A 股地产 (1)
        "sz399393": .aShareRealEstate,
        // A 股煤炭 (1)
        "sz399998": .aShareCoal,
        // A 股有色金属 (1)
        "sh000819": .aShareNonFerrous,
        // A 股新能源与环保制造 (2)
        "sz399417": .aShareNewEnergyEnv,
        "sh000827": .aShareNewEnergyEnv,
        // A 股红利 / 银行 / 低波价值 (含历史旧代码)
        "sh000922": .aShareDividendBank,
        "sh000015": .aShareDividendBank,
        "csih30269": .aShareDividendBank,
        "cspsadrp": .aShareDividendBank,
        "sz399324": .aShareDividendBank,
        "csih30094": .aShareDividendBank,
        "sh000919": .aShareDividendBank,
        "sh000925": .aShareDividendBank,
        "sz399986": .aShareDividendBank,
        "csi931157": .aShareDividendBank,
        "csi930740": .aShareDividendBank,
        "spacevcp": .aShareDividendBank,
        "sz399701": .aShareDividendBank,
        "sz399702": .aShareDividendBank,
        "csi930782": .aShareDividendBank,
        // A 股国防军工 (1)
        "sz399967": .aShareDefense,
        // A 股科技与高弹性成长 (9)
        "sz399006": .aShareTechGrowth,
        "sh000688": .aShareTechGrowth,
        "sh000698": .aShareTechGrowth,
        "sh000993": .aShareTechGrowth,
        "csi931087": .aShareTechGrowth,
        "csi930652": .aShareTechGrowth,
        "csi931079": .aShareTechGrowth,
        "sz399610": .aShareTechGrowth,
        "sz399971": .aShareTechGrowth,
        // A 股消费与医药内需 (含全指可选、历史养老产业)
        "sz399997": .aShareConsumerMed,
        "sh000932": .aShareConsumerMed,
        "sz399396": .aShareConsumerMed,
        "sh000989": .aShareConsumerMed,
        "sz399989": .aShareConsumerMed,
        "sh000991": .aShareConsumerMed,
        "sh000978": .aShareConsumerMed,
        "sz399812": .aShareConsumerMed,
        // A 股核心大盘宽基 (12 + 历史旧代码)
        "hs300": .aShareBroadCore,
        "sh000300": .aShareBroadCore,
        "sh000001": .aShareBroadCore,
        "sh000510": .aShareBroadCore,
        "csi930050": .aShareBroadCore,
        "sh000016": .aShareBroadCore,
        "sz399001": .aShareBroadCore,
        "sh000905": .aShareBroadCore,
        "sz399330": .aShareBroadCore,
        "sh000010": .aShareBroadCore,
        "sh000903": .aShareBroadCore,
        "sz399317": .aShareBroadCore,
        "sz399550": .aShareBroadCore,
        "csi931142": .aShareBroadCore,
        "sh000170": .aShareBroadCore,
        "spcqvcp": .aShareBroadCore
    ]

    static func classify(codeOrId: String, name: String) -> AssetDriverKind {
        let k = codeOrId.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if let exact = exactKindMap[k] {
            return exact
        }
        let n = name
        // 按语义严格分层兜底（绝不将外汇/利率/海外资产误归入 A 股宽基）
        if n.contains("美元指数") || k == "udi" { return .dxy }
        if n.contains("人民币") || k.contains("cnh") || k.contains("cny") { return .usdcnh }
        if n.contains("欧元") || k.contains("eur") { return .eurusd }
        if n.contains("英镑") || k.contains("gbp") { return .gbpusd }
        if n.contains("澳元") || k.contains("aud") { return .audusd }
        if n.contains("日元") || k.contains("jpy") { return .jpy }

        if n.contains("中美") && n.contains("利差") { return .usCnSpread }
        if n.contains("中国") && n.contains("国债") { return .bondCn10 }
        if n.contains("实际利率") || n.contains("TIPS") { return .realYield }
        if n.contains("10Y-2Y") || n.contains("曲线") { return .usSpread }
        if n.contains("通胀预期") { return .breakeven }
        if n.contains("美债") && (n.contains("TLT") || n.contains("20Y")) { return .tlt }
        if n.contains("美债") || n.contains("10Y 名义") { return .us10 }
        if n.contains("信用债") || n.contains("HYG") { return .hyg }
        if n.contains("VIX") || n.contains("恐慌") { return .vix }
        if n.contains("净流动性") { return .netLiq }
        if n.contains("GLI") || n.contains("全球流动性") { return .gli }
        if n.contains("CLI") || n.contains("中国流动性") { return .cli }
        if n.contains("国债") && n.contains("美国") { return .debt }
        if n.contains("ERP") || n.contains("股债") { return .hs300Erp }
        if n.contains("两融") { return .margin }

        if n.contains("金银比") { return .goldSilverRatio }
        if n.contains("铜金比") { return .copperGoldRatio }
        if n.contains("黄金储备") { return .goldReserve }
        if n.contains("LME") && n.contains("铜") { return .copperLme }
        if (n.contains("上期所") || n.contains("SHFE")) && n.contains("铜") { return .copperShfe }
        if n.contains("黄金") { return .gold }
        if n.contains("白银") { return .silver }
        if n.contains("天然气") { return .natgas }
        if n.contains("原油") || n.contains("布伦特") || n.contains("WTI") { return .crudeOil }
        if n.contains("铜") && !n.contains("有色") { return .copper }
        if n.contains("比特币") || n.contains("BTC") { return .btc }

        // 港股与离岸中国资产优先于“科技”关键词，避免恒生科技被误判成 A 股科技
        if k.hasPrefix("hk") || n.contains("恒生") || n.contains("香港") || n.contains("中概") || n.contains("互联") || n.contains("国企") || n.contains("MSCI中国") {
            return .hkOffshoreCN
        }
        if n.contains("德国") || n.contains("欧洲") || n.contains("DAX") { return .europeEquity }
        if n.contains("印度") { return .indiaEquity }
        if n.contains("纳指") || n.contains("纳斯达克") || n.contains("标普") || n.contains("道琼斯") {
            return .usEquity
        }

        if n.contains("北证") || n.contains("2000") || n.contains("1000") { return .aShareSmallCap }
        if n.contains("证券") || n.contains("券商") { return .aShareBroker }
        if n.contains("地产") || n.contains("房地产") { return .aShareRealEstate }
        if n.contains("煤炭") { return .aShareCoal }
        if n.contains("有色") { return .aShareNonFerrous }
        if n.contains("新能源") || n.contains("环保") || n.contains("光伏") || n.contains("锂电") { return .aShareNewEnergyEnv }
        if n.contains("红利") || n.contains("银行") || n.contains("价值") || n.contains("基本面") { return .aShareDividendBank }
        if n.contains("军工") || n.contains("国防") || n.contains("航天") { return .aShareDefense }
        if n.contains("科创") || n.contains("创业") || n.contains("科技") || n.contains("电子") || n.contains("信息") || n.contains("5G") || n.contains("TMT") || n.contains("传媒") || n.contains("半导体") || n.contains("芯片") {
            return .aShareTechGrowth
        }
        if n.contains("白酒") || n.contains("消费") || n.contains("可选") || n.contains("食品") || n.contains("医药") || n.contains("医疗") || n.contains("养老") {
            return .aShareConsumerMed
        }
        if k.hasPrefix("sh") || k.hasPrefix("sz") || k.hasPrefix("bj") || k.hasPrefix("csi")
            || n.contains("上证") || n.contains("深证") || n.contains("沪深") || n.contains("中证") || n.contains("国证") {
            return .aShareBroadCore
        }
        return .globalMacroGeneric
    }

    // MARK: - 轻量纯 Foundation 格式化与读数工具（无 SwiftUI/Theme 依赖，可独立跑 Swift CI 回归）

    private static let intFmtLock = NSLock()
    private static let intFormatter: NumberFormatter = {
        let nf = NumberFormatter()
        nf.locale = Locale(identifier: "en_US_POSIX")
        nf.numberStyle = .decimal
        nf.maximumFractionDigits = 0
        return nf
    }()

    private static func fnum(_ v: Double?, digits: Int = 2) -> String {
        guard let v = v, v.isFinite else { return "—" }
        if abs(v) >= 1000.0 && digits == 0 {
            intFmtLock.lock()
            defer { intFmtLock.unlock() }
            return intFormatter.string(from: NSNumber(value: v)) ?? String(format: "%.0f", v)
        }
        return String(format: "%.\(max(0, min(4, digits)))f", v)
    }

    private static func fsigned(_ v: Double?, digits: Int = 2, suffix: String = "") -> String {
        guard let v = v, v.isFinite else { return "—" }
        let p = v > 0 ? "+" : ""
        return p + fnum(v, digits: digits) + suffix
    }

    private static func fmtOpt(_ v: Double?, digits: Int = 2, prefix: String = "", suffix: String = "") -> String {
        guard let v = v, v.isFinite else { return "暂无" }
        return "\(prefix)\(fnum(v, digits: digits))\(suffix)"
    }

    private static func pairText(_ aLabel: String, _ aVal: Double?, _ aDigits: Int, _ aPrefix: String = "", _ aSuffix: String = "",
                                 _ bLabel: String, _ bVal: Double?, _ bDigits: Int, _ bPrefix: String = "", _ bSuffix: String = "") -> String {
        let a = aVal.map { "\(aLabel) \(aPrefix)\(fnum($0, digits: aDigits))\(aSuffix)" }
        let b = bVal.map { "\(bLabel) \(bPrefix)\(fnum($0, digits: bDigits))\(bSuffix)" }
        let joined = [a, b].compactMap { $0 }.joined(separator: " · ")
        return joined.isEmpty ? "暂无实时数据" : joined
    }

    private static func evalStatus(_ val: Double?, _ evaluate: (Double) -> (String, Int)) -> (String, Int) {
        guard let v = val, v.isFinite else { return ("数据待同步", 0) }
        return evaluate(v)
    }

    private static func safeLink(_ link: String?, selfId: String) -> String? {
        guard let link = link, !link.isEmpty else { return nil }
        return link.lowercased() == selfId.lowercased() ? nil : link
    }

    private static func makeReport(
        name: String,
        category: String,
        summary: String,
        selfId: String,
        factors: [IndexDriverFactor]
    ) -> IndexDriverReport {
        let sanitized = factors.map { f in
            IndexDriverFactor(
                id: f.id,
                name: f.name,
                weightPct: f.weightPct,
                liveValueText: f.liveValueText,
                statusTag: f.statusTag,
                tone: f.tone,
                mechanism: f.mechanism,
                linkedAssetId: safeLink(f.linkedAssetId, selfId: selfId)
            )
        }
        return IndexDriverReport(
            indexName: name,
            categoryLabel: category,
            topDriverSummary: summary,
            factors: sanitized
        )
    }

    // MARK: - 主归因演算入口

    static func analyze(codeOrId: String, name: String, snapshot: V5Snapshot?) -> IndexDriverReport {
        let k = codeOrId.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let kind = classify(codeOrId: codeOrId, name: name)

        // 全实时快照读数（全部保持可选，缺失时不捏造假值）
        let gli = snapshot?.liquidityV2.gli.score
        let cli = snapshot?.liquidityV2.cli.score
        let us10 = snapshot?.usMacro.us10.series.last?.value
        let us2 = snapshot?.usMacro.us2.series.last?.value
        let usSpread = snapshot?.usMacro.usSpread.series.last?.value
        let be = snapshot?.usMacro.breakeven.series.last?.value
        let tips = snapshot?.usMacro.realYield.series.last?.value
        let debt = snapshot?.usMacro.debt.series.last?.value
        let interestB = snapshot?.usMacro.interest.series.last?.value
        let fedRate = snapshot?.fed.series.last?.value
        let netLiq = snapshot?.netLiquidity.latest
        let fedAssets = snapshot?.netLiquidity.latestFed
        let tga = snapshot?.netLiquidity.latestTga
        let rrp = snapshot?.netLiquidity.latestRrp

        let cn10 = snapshot?.cnMacro.bondCn10.series.last?.value
        let cnSpread = snapshot?.cnMacro.bondSpread.series.last?.value
        let usCnSpread = snapshot?.cnMacro.usCnSpread?.series.last?.value
        let erp = snapshot?.cnMacro.hs300Erp?.series.last?.value
        let m1 = snapshot?.cnMacro.m1yoy.last?.value
        let m2 = snapshot?.cnMacro.m2yoy.last?.value
        let m1m2: Double? = (m1 != nil && m2 != nil) ? ((m1 ?? 0) - (m2 ?? 0)) : nil

        let pmi = snapshot?.cnEconomy?.pmiMfg.last?.value
        let cpi = snapshot?.cnEconomy?.cpiYoy.last?.value
        let ppi = snapshot?.cnEconomy?.ppiYoy.last?.value
        let lpr5y = snapshot?.cnEconomy?.lpr5y.last?.value
        let exportYoy = snapshot?.cnEconomy?.exportYoy?.last?.value
        let retailYoy = snapshot?.cnEconomy?.retailYoy?.last?.value

        let dxy = snapshot?.markets.dxy.series.last?.value
        let cnh = snapshot?.markets.usdcnh.series.last?.value
        let jpy = snapshot?.markets.jpy.series.last?.value
        let eurusd = snapshot?.markets.extraSeries?["eurusd"]?.series.last?.value
        let hyg = snapshot?.markets.hyg.series.last?.value
        let vix = snapshot?.markets.vix.series.last?.value
        let gold = snapshot?.markets.gold.series.last?.value
        let silver = snapshot?.markets.silver.series.last?.value
        let oil = snapshot?.markets.oil.series.last?.value
        let brent = snapshot?.markets.extraSeries?["brent"]?.series.last?.value
        let natgas = snapshot?.markets.extraSeries?["natgas"]?.series.last?.value
        let copper = snapshot?.markets.copper.series.last?.value
        let copperLme = snapshot?.markets.copperLme.series.last?.value
        let copperShfe = snapshot?.markets.copperShfe.series.last?.value
        let gsRatio = snapshot?.markets.goldSilverRatio.series.last?.value
        let cgRatio = snapshot?.markets.copperGoldRatio.series.last?.value
        let sp500 = snapshot?.markets.extraSeries?["usINX"]?.series.last?.value
        let hs300Px = snapshot?.markets.hs300.series.last?.value
        let goldStreak = snapshot?.markets.goldReserve.streak

        let turnYi = snapshot?.capital.breadth.turnoverYi
        let sb20 = snapshot?.capital.southbound.sum20Yi
        let marginYi = snapshot?.capital.margin.financing.last?.value
        let hs300Pe = snapshot?.eva.items.first(where: { $0.code.uppercased() == "SH000300" })?.pe

        switch kind {

        // MARK: 1. 全球外汇（6 项）

        case .dxy:
            let s1 = evalStatus(us10) { $0 >= 4.2 ? ("高息支撑美元", 1) : ($0 <= 3.5 ? ("利率回落偏弱", -1) : ("利差中性", 0)) }
            let s2 = evalStatus(eurusd) { $0 <= 1.07 ? ("欧元偏弱托举", 1) : ($0 >= 1.12 ? ("欧元走强压制", -1) : ("区间拉锯", 0)) }
            let s3 = evalStatus(tips) { $0 >= 2.0 ? ("高实际利率支撑", 1) : ($0 <= 1.2 ? ("实际利率回落", -1) : ("中性", 0)) }
            let s4 = evalStatus(vix) { $0 >= 22 ? ("避险买盘升温", 1) : ($0 <= 15 ? ("风险偏好平稳", 0) : ("温和波动", 0)) }
            return makeReport(
                name: name, category: "全球核心储备货币指数",
                summary: "受「美联储利率与美债 10Y 利差（36%）」及「欧元/美元汇率（28%，占 DXY 篮子 57.6%）」影响最大，核心反映美国相对欧日英的利差优势与避险需求。",
                selfId: k,
                factors: [
                    IndexDriverFactor(id: "us10", name: "美联储政策利率与美债 10Y 收益率", weightPct: 36, liveValueText: pairText("美债10Y", us10, 2, "", "%", "Fed", fedRate, 2, "", "%"), statusTag: s1.0, tone: s1.1, mechanism: "美元指数的定价主轴是美国相对欧日英的利差预期；美联储高利率与美债收益率走高吸引套息资本回流美元。", linkedAssetId: "us10"),
                    IndexDriverFactor(id: "eurusd", name: "欧元/美元汇率（篮子权重 57.6%）", weightPct: 28, liveValueText: fmtOpt(eurusd, digits: 4, prefix: "EUR/USD "), statusTag: s2.0, tone: s2.1, mechanism: "欧元在 DXY 权重高达 57.6%，欧央行与美联储的政策分化及欧洲经济强弱几乎决定美元指数一半以上波动。", linkedAssetId: "eurusd"),
                    IndexDriverFactor(id: "tips", name: "美债 10Y TIPS 实际利率与通胀", weightPct: 20, liveValueText: pairText("TIPS", tips, 2, "", "%", "通胀预期", be, 2, "", "%"), statusTag: s3.0, tone: s3.1, mechanism: "扣除通胀后的美债实际收益率衡量美元真实资金回报，TIPS 走强通常会同步推升美元指数中枢。", linkedAssetId: "realYield"),
                    IndexDriverFactor(id: "vix", name: "全球避险需求与日元权重（VIX / JPY）", weightPct: 16, liveValueText: pairText("VIX", vix, 1, "", "", "JPY", jpy, 2, "", ""), statusTag: s4.0, tone: s4.1, mechanism: "日元占 DXY 权重 13.6%，且市场动荡时全球机构抢购美元现金，VIX 急升与美日利差扩大均会放大美元波动。", linkedAssetId: "vix")
                ]
            )

        case .usdcnh:
            let s1 = evalStatus(dxy) { $0 >= 103 ? ("强美元推升压力", 1) : ($0 <= 100 ? ("弱美元利好升值", -1) : ("外部中性", 0)) }
            let s2 = evalStatus(usCnSpread) { $0 <= -2.0 ? ("倒挂施压汇率", 1) : ($0 >= -1.0 ? ("倒挂收窄企稳", -1) : ("温和倒挂", 0)) }
            let s3 = evalStatus(pmi) { $0 >= 50 ? ("景气支撑人民币", -1) : ("弱复苏待确认", 0) }
            let s4 = evalStatus(cn10) { $0 <= 1.8 ? ("低利率偏松", 1) : ("利率平稳", 0) }
            return makeReport(
                name: name, category: "离岸人民币汇率（USD/CNH）",
                summary: "受「美元指数 DXY 强弱（36%）」与「中美 10Y 利差（30%）」影响最大；国内出口结汇需求与货币政策共同界定波动区间。",
                selfId: k,
                factors: [
                    IndexDriverFactor(id: "dxy", name: "美元指数 DXY 外部锚", weightPct: 36, liveValueText: fmtOpt(dxy, digits: 2, prefix: "DXY "), statusTag: s1.0, tone: s1.1, mechanism: "DXY 是离岸人民币最直接的外部定价锚：美元走强通常推升 USD/CNH（贬值压力），美元回落则释放人民币升值空间。", linkedAssetId: "dxy"),
                    IndexDriverFactor(id: "spread", name: "中美 10Y 国债利差", weightPct: 30, liveValueText: fmtOpt(usCnSpread, digits: 2, prefix: "中美利差 ", suffix: "%"), statusTag: s2.0, tone: s2.1, mechanism: "中美利差决定跨境资本套息方向；利差深度倒挂时人民币易承压，倒挂收窄则明显缓释贬值压力。", linkedAssetId: "usCnSpread"),
                    IndexDriverFactor(id: "export", name: "中国出口结汇与制造业景气", weightPct: 20, liveValueText: pairText("出口同比", exportYoy, 1, "", "%", "PMI", pmi, 1, "", ""), statusTag: s3.0, tone: s3.1, mechanism: "贸易顺差带来的企业结汇需求是人民币的底层实物买盘，PMI 改善亦增强外资配置人民币资产信心。", linkedAssetId: "cli"),
                    IndexDriverFactor(id: "cn10", name: "国内货币政策与中债利率", weightPct: 14, liveValueText: pairText("中债10Y", cn10, 2, "", "%", "CLI", cli, 1, "", ""), statusTag: s4.0, tone: s4.1, mechanism: "国内降息宽货币节奏与央行中间价逆周期调节共同决定离岸汇率的弹性与底部防线。", linkedAssetId: "bondCn10")
                ]
            )

        case .eurusd:
            let s1 = evalStatus(us10) { $0 >= 4.2 ? ("高美债压制欧元", -1) : ($0 <= 3.5 ? ("美债回落利好", 1) : ("利差均衡", 0)) }
            let s2 = evalStatus(tips) { $0 >= 2.0 ? ("美元实息占优", -1) : ($0 <= 1.2 ? ("压制缓解", 1) : ("中性", 0)) }
            let s3 = evalStatus(brent) { $0 >= 85 ? ("高能源成本承压", -1) : ($0 <= 70 ? ("能源低位利好", 1) : ("成本温和", 0)) }
            let s4 = evalStatus(vix) { $0 >= 22 ? ("避险回流美元", -1) : ($0 < 18 ? ("风偏温和利好", 1) : ("中性", 0)) }
            return makeReport(
                name: name, category: "全球第一大外汇货币对",
                summary: "受「美债 10Y 与美元强弱（38%）」及「美联储 vs 欧央行利率路径分化（28%）」影响最大，同时高度敏感于欧洲能源进口成本。",
                selfId: k,
                factors: [
                    IndexDriverFactor(id: "us10", name: "美债 10Y 与美欧利差锚", weightPct: 38, liveValueText: pairText("美债10Y", us10, 2, "", "%", "DXY", dxy, 2, "", ""), statusTag: s1.0, tone: s1.1, mechanism: "美欧国债利差是 EUR/USD 的第一定价轴，美债收益率走强吸引资本流向美元、压低欧元/美元。", linkedAssetId: "us10"),
                    IndexDriverFactor(id: "fed", name: "美联储 vs 欧央行政策分化", weightPct: 28, liveValueText: pairText("Fed", fedRate, 2, "", "%", "TIPS", tips, 2, "", "%"), statusTag: s2.0, tone: s2.1, mechanism: "欧美降息节奏与终端利率预期差直接决定外汇套息流向，主导欧元中期趋势方向。", linkedAssetId: "realYield"),
                    IndexDriverFactor(id: "energy", name: "欧洲能源成本（布油 / 天然气）", weightPct: 18, liveValueText: pairText("布油", brent, 2, "$", "", "气", natgas, 3, "$", ""), statusTag: s3.0, tone: s3.1, mechanism: "欧元区高度依赖能源进口，油气价格飙升会恶化欧洲贸易账户并拖累欧元汇率。", linkedAssetId: "brent"),
                    IndexDriverFactor(id: "vix", name: "全球避险情绪与风险偏好", weightPct: 16, liveValueText: fmtOpt(vix, digits: 1, prefix: "VIX "), statusTag: s4.0, tone: s4.1, mechanism: "全球风险升温时避险资金优先配置美元压低 EUR/USD，低波风险偏好期则利于欧元修复。", linkedAssetId: "vix")
                ]
            )

        case .gbpusd:
            let s1 = evalStatus(us10) { $0 >= 4.2 ? ("高美债施压", -1) : ($0 <= 3.5 ? ("利差改善", 1) : ("中性", 0)) }
            let s2 = evalStatus(dxy) { $0 >= 103 ? ("强美元压制", -1) : ($0 <= 100 ? ("弱美元顺风", 1) : ("区间震荡", 0)) }
            let s3 = evalStatus(vix) { $0 < 18 ? ("风偏顺风", 1) : ($0 >= 22 ? ("避险承压", -1) : ("中性", 0)) }
            let s4 = evalStatus(be) { $0 >= 2.3 ? ("通胀粘性扰动", 0) : ("通胀温和", 1) }
            return makeReport(
                name: name, category: "主要发达市场外汇",
                summary: "受「美英利率预期与美债 10Y（36%）」及「美元指数与欧系货币联动（28%）」影响最大，并自带较高全球风险偏好敏感度。",
                selfId: k,
                factors: [
                    IndexDriverFactor(id: "us10", name: "美英政策利率与美债 10Y", weightPct: 36, liveValueText: pairText("美债10Y", us10, 2, "", "%", "Fed", fedRate, 2, "", "%"), statusTag: s1.0, tone: s1.1, mechanism: "英国央行与美联储的利率预期差是英镑/美元定价的核心锚，直接牵引英美短长端利差。", linkedAssetId: "us10"),
                    IndexDriverFactor(id: "dxy", name: "美元指数与欧系货币联动", weightPct: 28, liveValueText: pairText("DXY", dxy, 2, "", "", "EUR", eurusd, 4, "", ""), statusTag: s2.0, tone: s2.1, mechanism: "英镑占 DXY 权重 11.9% 且与欧元高度共振，美元周期转折往往带动欧系货币同向波动。", linkedAssetId: "dxy"),
                    IndexDriverFactor(id: "vix", name: "全球风险偏好与信用环境", weightPct: 20, liveValueText: pairText("VIX", vix, 1, "", "", "HYG", hyg, 2, "$", ""), statusTag: s3.0, tone: s3.1, mechanism: "伦敦作为国际金融中心使英镑具备顺周期高 Beta 特征，风险偏好向好时更易获得资金青睐。", linkedAssetId: "vix"),
                    IndexDriverFactor(id: "be", name: "欧美通胀粘性与财政预期", weightPct: 16, liveValueText: pairText("通胀预期", be, 2, "", "%", "TIPS", tips, 2, "", "%"), statusTag: s4.0, tone: s4.1, mechanism: "英国服务业通胀与财政赤字预期影响英债收益率曲线，进而决定英镑的利差吸引力与信用溢价。", linkedAssetId: "breakeven")
                ]
            )

        case .audusd:
            let s1 = evalStatus(copper) { $0 >= 9500 ? ("工业金属顺风", 1) : ($0 <= 8000 ? ("商品偏弱承压", -1) : ("中性", 0)) }
            let s2 = evalStatus(pmi) { $0 >= 50 ? ("中国景气扩张", 1) : ("需求待修复", -1) }
            let s3 = evalStatus(dxy) { $0 >= 103 ? ("强美元压制", -1) : ($0 <= 100 ? ("弱美元顺风", 1) : ("中性", 0)) }
            let s4 = evalStatus(vix) { $0 < 18 ? ("风偏友好", 1) : ($0 >= 22 ? ("避险抛压", -1) : ("中性", 0)) }
            return makeReport(
                name: name, category: "大宗商品顺周期货币",
                summary: "受「工业金属与大宗商品周期（36%）」及「中国制造业与内需景气（28%）」影响最大，是典型的资源与风险偏好货币。",
                selfId: k,
                factors: [
                    IndexDriverFactor(id: "copper", name: "工业金属与大宗出口周期（铜）", weightPct: 36, liveValueText: fmtOpt(copper, digits: 0, prefix: "COMEX铜 $", suffix: "/t"), statusTag: s1.0, tone: s1.1, mechanism: "澳大利亚是铁矿、铜、煤炭与天然气出口大国，工业大宗走强直接改善贸易条件并推升澳元。", linkedAssetId: "copper"),
                    IndexDriverFactor(id: "china", name: "中国制造业补库与流动性 CLI", weightPct: 28, liveValueText: pairText("中国PMI", pmi, 1, "", "", "CLI", cli, 1, "", ""), statusTag: s2.0, tone: s2.1, mechanism: "中国是澳洲核心资源最大买家，中国稳增长政策与制造业景气回升是澳元最硬核的外部需求引擎。", linkedAssetId: "cli"),
                    IndexDriverFactor(id: "dxy", name: "美元指数与美澳利差", weightPct: 22, liveValueText: pairText("DXY", dxy, 2, "", "", "美债10Y", us10, 2, "", "%"), statusTag: s3.0, tone: s3.1, mechanism: "强美元与高美债收益率会抽离商品货币套息买盘，对 AUD/USD 形成直接外部压制。", linkedAssetId: "dxy"),
                    IndexDriverFactor(id: "vix", name: "全球风险偏好（VIX）", weightPct: 14, liveValueText: fmtOpt(vix, digits: 1, prefix: "VIX "), statusTag: s4.0, tone: s4.1, mechanism: "澳元是经典高 Beta 风险货币，低波动风险偏好环境下更具套息买盘支撑，恐慌期回撤较大。", linkedAssetId: "vix")
                ]
            )

        case .jpy:
            let s1 = evalStatus(us10) { $0 >= 4.2 ? ("宽利差推升汇率", 1) : ($0 <= 3.5 ? ("利差收窄压低", -1) : ("利差中性", 0)) }
            let s2 = evalStatus(tips) { $0 >= 2.0 ? ("高实息支撑套息", 1) : ($0 <= 1.2 ? ("套息收窄", -1) : ("中性", 0)) }
            let s3 = evalStatus(vix) { $0 >= 22 ? ("套息平仓压低", -1) : ($0 < 18 ? ("套息平稳", 1) : ("中性", 0)) }
            let s4 = evalStatus(dxy) { $0 >= 103 ? ("强美元共振", 1) : ($0 <= 100 ? ("弱美元压制", -1) : ("中性", 0)) }
            return makeReport(
                name: name, category: "全球套息交易核心汇率（USD/JPY）",
                summary: "受「美日 10Y 利差与美联储利率（42%）」及「美债实际利率 TIPS（24%）」影响最大，同时高度警惕 VIX 急升引发的套息平仓。",
                selfId: k,
                factors: [
                    IndexDriverFactor(id: "us10", name: "美日 10Y 利差与美联储利率", weightPct: 42, liveValueText: pairText("美债10Y", us10, 2, "", "%", "Fed", fedRate, 2, "", "%"), statusTag: s1.0, tone: s1.1, mechanism: "美日利差是 USD/JPY 最核心定价锚：美债收益率走高扩大套息收益，推升 USD/JPY（日元走弱）。", linkedAssetId: "us10"),
                    IndexDriverFactor(id: "tips", name: "美债 10Y 实际利率与通胀预期", weightPct: 24, liveValueText: pairText("TIPS", tips, 2, "", "%", "通胀", be, 2, "", "%"), statusTag: s2.0, tone: s2.1, mechanism: "美国高实际利率推迟降息预期，使全球套息资金持续借入低息日元配置美元资产。", linkedAssetId: "realYield"),
                    IndexDriverFactor(id: "vix", name: "全球避险与套息平仓冲击（VIX）", weightPct: 20, liveValueText: fmtOpt(vix, digits: 1, prefix: "VIX "), statusTag: s3.0, tone: s3.1, mechanism: "当 VIX 急升或美股大跌时，全球 Carry Trade 集中平仓买回日元，极易引发 USD/JPY 急跌（日元暴涨）。", linkedAssetId: "vix"),
                    IndexDriverFactor(id: "dxy", name: "美元指数与日本央行政策预期", weightPct: 14, liveValueText: fmtOpt(dxy, digits: 2, prefix: "DXY "), statusTag: s4.0, tone: s4.1, mechanism: "美元指数共振与日本央行加息/汇市干预窗口共同界定 USD/JPY 的阶段顶部区域。", linkedAssetId: "dxy")
                ]
            )

        // MARK: 2. 美国利率 / 债券 / 信用 / 波动率 / 流动性 / 财政（10 项）

        case .us10:
            let s1 = evalStatus(fedRate) { $0 >= 4.0 ? ("高政策利率托底", 1) : ($0 <= 3.0 ? ("宽松压低中枢", -1) : ("中性", 0)) }
            let s2 = evalStatus(be) { $0 >= 2.3 ? ("通胀预期推升", 1) : ($0 <= 1.9 ? ("低通胀压制", -1) : ("锚定温和", 0)) }
            let s3 = evalStatus(tips) { $0 >= 2.0 ? ("高实息驱动", 1) : ($0 <= 1.2 ? ("实息回落", -1) : ("中性", 0)) }
            let s4 = evalStatus(debt) { $0 >= 36 ? ("高发债抬溢价", 1) : ("供给可控", 0) }
            return makeReport(
                name: name, category: "全球无风险利率定价锚",
                summary: "受「美联储政策利率路径（36%）」与「10Y 通胀预期 Breakeven（28%）」影响最大，并受真实增长预期与美债供给期限溢价牵引。",
                selfId: k,
                factors: [
                    IndexDriverFactor(id: "fed", name: "美联储政策利率与收益率曲线", weightPct: 36, liveValueText: pairText("Fed", fedRate, 2, "", "%", "10Y-2Y", usSpread, 2, "", "%"), statusTag: s1.0, tone: s1.1, mechanism: "美联储政策利率路径与未来降息/加息定价直接锚定长端无风险利率中枢。", linkedAssetId: "usSpread"),
                    IndexDriverFactor(id: "be", name: "美国 10Y 通胀预期（Breakeven）", weightPct: 28, liveValueText: fmtOpt(be, digits: 2, prefix: "通胀预期 ", suffix: "%"), statusTag: s2.0, tone: s2.1, mechanism: "名义利率 = 实际利率 + 通胀预期；油价或薪资通胀粘性升温会直接推高 10Y 美债收益率。", linkedAssetId: "breakeven"),
                    IndexDriverFactor(id: "tips", name: "美国 10Y 实际利率与增长预期", weightPct: 22, liveValueText: fmtOpt(tips, digits: 2, prefix: "TIPS ", suffix: "%"), statusTag: s3.0, tone: s3.1, mechanism: "美国经济韧性与资本回报率预期推升真实资金需求，拉动实际利率与名义利率共振上行。", linkedAssetId: "realYield"),
                    IndexDriverFactor(id: "debt", name: "美国联邦债务供给与期限溢价", weightPct: 14, liveValueText: fmtOpt(debt, digits: 2, prefix: "联邦国债 $", suffix: "T"), statusTag: s4.0, tone: s4.1, mechanism: "高财政赤字与持续海量发债要求更高的长端期限溢价，限制 10Y 收益率大幅下行空间。", linkedAssetId: "debt")
                ]
            )

        case .realYield:
            let s1 = evalStatus(fedRate) { $0 >= 4.0 ? ("紧缩推升实息", 1) : ($0 <= 3.0 ? ("降息压低实息", -1) : ("中性", 0)) }
            let s2 = evalStatus(be) { $0 <= 2.1 ? ("低通胀推高实息", 1) : ($0 >= 2.5 ? ("通胀抬头压低", -1) : ("均衡", 0)) }
            let s3 = evalStatus(netLiq) { $0 < 5.8 ? ("流动性偏紧推高", 1) : ("充裕缓释", -1) }
            let s4 = evalStatus(debt) { $0 >= 36 ? ("财政发债抬升", 1) : ("中性", 0) }
            return makeReport(
                name: name, category: "美元真实资金成本基准",
                summary: "受「美联储政策利率与紧缩力度（38%）」及「10Y 通胀预期 Breakeven（26%）」影响最大，决定黄金与高估值成长股的真实折现门槛。",
                selfId: k,
                factors: [
                    IndexDriverFactor(id: "fed", name: "美联储政策利率与美债 10Y 基准", weightPct: 38, liveValueText: pairText("Fed", fedRate, 2, "", "%", "美债10Y", us10, 2, "", "%"), statusTag: s1.0, tone: s1.1, mechanism: "政策利率高出通胀预期越多，真实货币紧缩越显著，直接推升 10Y TIPS 实际利率。", linkedAssetId: "us10"),
                    IndexDriverFactor(id: "be", name: "10Y 通胀预期（名义 − 实际）", weightPct: 26, liveValueText: fmtOpt(be, digits: 2, prefix: "通胀预期 ", suffix: "%"), statusTag: s2.0, tone: s2.1, mechanism: "根据费雪公式，名义利率高位持稳而通胀预期回落时，扣除通胀后的实际利率会被动走高。", linkedAssetId: "breakeven"),
                    IndexDriverFactor(id: "netLiq", name: "美元净流动性与美联储缩表", weightPct: 20, liveValueText: fmtOpt(netLiq, digits: 2, prefix: "净流动性 $", suffix: "T"), statusTag: s3.0, tone: s3.1, mechanism: "美联储 QT 缩表与 TGA 回补收紧银行准备金供给，直接抬升全社会真实资金价格。", linkedAssetId: "netLiq"),
                    IndexDriverFactor(id: "debt", name: "美国财政赤字与中性利率 r*", weightPct: 16, liveValueText: fmtOpt(debt, digits: 2, prefix: "美债 $", suffix: "T"), statusTag: s4.0, tone: s4.1, mechanism: "长期财政扩张叠加 AI 投资需求上移中性利率估计，支撑 TIPS 实际利率维持在历史偏高区间。", linkedAssetId: "debt")
                ]
            )

        case .usSpread:
            let s1 = evalStatus(us2) { $0 <= 3.8 ? ("短端下行促陡峭", 1) : ($0 >= 4.5 ? ("高短端压平曲线", -1) : ("中性", 0)) }
            let s2 = evalStatus(be) { $0 >= 2.2 ? ("通胀抬升长端", 1) : ("通胀温和", 0) }
            let s3 = evalStatus(debt) { $0 >= 36 ? ("长债供给拉宽", 1) : ("中性", 0) }
            let s4 = evalStatus(vix) { $0 >= 22 ? ("避险定价降息", 1) : ("风偏平稳", 0) }
            return makeReport(
                name: name, category: "美债收益率曲线斜率",
                summary: "受「美联储短端利率预期（38%）」与「长端通胀预期（26%）」影响最大；从倒挂重回陡峭化往往是货币转向与周期切换的标志。",
                selfId: k,
                factors: [
                    IndexDriverFactor(id: "shortEnd", name: "美联储短端政策与 2Y 美债定价", weightPct: 38, liveValueText: pairText("Fed", fedRate, 2, "", "%", "美债2Y", us2, 2, "", "%"), statusTag: s1.0, tone: s1.1, mechanism: "2Y 美债高度映射未来政策利率，降息周期开启时短端更快下行，推动 10Y-2Y 利差走阔（牛陡）。", linkedAssetId: "us10"),
                    IndexDriverFactor(id: "be", name: "长端通胀预期与能源价格", weightPct: 26, liveValueText: pairText("通胀", be, 2, "", "%", "WTI", oil, 2, "$", ""), statusTag: s2.0, tone: s2.1, mechanism: "长期通胀预期升温会推高 10Y 收益率，造成曲线熊陡；通缩担忧则易压缩长端期限利差。", linkedAssetId: "breakeven"),
                    IndexDriverFactor(id: "debt", name: "长端美债供给与期限溢价", weightPct: 20, liveValueText: fmtOpt(debt, digits: 2, prefix: "联邦国债 $", suffix: "T"), statusTag: s3.0, tone: s3.1, mechanism: "美国财政部中长期国债增发要求更高久期补偿，直接抬高 10Y 相对 2Y 的斜率。", linkedAssetId: "debt"),
                    IndexDriverFactor(id: "credit", name: "衰退预警与信用环境（HYG / VIX）", weightPct: 16, liveValueText: pairText("HYG", hyg, 2, "$", "", "VIX", vix, 1, "", ""), statusTag: s4.0, tone: s4.1, mechanism: "历史上曲线结束深度倒挂并快速变陡常伴随经济降温，需结合 HYG 信用利差区分软着陆或衰退。", linkedAssetId: "hyg")
                ]
            )

        case .breakeven:
            let s1 = evalStatus(oil) { $0 >= 80 ? ("高油价推升通胀", 1) : ($0 <= 65 ? ("低油价压制通胀", -1) : ("温和", 0)) }
            let s2 = evalStatus(tips) { $0 >= 2.0 ? ("高实息压制预期", -1) : ($0 <= 1.2 ? ("宽松助长通胀", 1) : ("中性", 0)) }
            let s3 = evalStatus(copper) { $0 >= 9500 ? ("工业需求拉动", 1) : ("需求温和", 0) }
            let s4 = evalStatus(debt) { $0 >= 36 ? ("财政扩张支撑", 1) : ("中性", 0) }
            return makeReport(
                name: name, category: "市场隐含长期通胀锚",
                summary: "受「国际原油与能源价格（36%）」及「美联储政策信誉与实际利率（26%）」影响最大，反映债市真金白银交易的未来 10 年通胀中枢。",
                selfId: k,
                factors: [
                    IndexDriverFactor(id: "oil", name: "国际原油与大宗能源价格", weightPct: 36, liveValueText: pairText("WTI", oil, 2, "$", "", "布油", brent, 2, "$", ""), statusTag: s1.0, tone: s1.1, mechanism: "能源价格直接向交通、制造与居民 CPI 传导，是 10Y Breakeven 高频波动最直接的催化剂。", linkedAssetId: "oil"),
                    IndexDriverFactor(id: "tips", name: "美联储紧缩信誉与实际利率", weightPct: 26, liveValueText: pairText("Fed", fedRate, 2, "", "%", "TIPS", tips, 2, "", "%"), statusTag: s2.0, tone: s2.1, mechanism: "美联储维持高实际利率可将长期通胀预期压回 2% 目标，过早转松则易触发二次通胀定价。", linkedAssetId: "realYield"),
                    IndexDriverFactor(id: "copper", name: "全球工业需求周期（铜价）", weightPct: 22, liveValueText: fmtOpt(copper, digits: 0, prefix: "COMEX铜 $", suffix: "/t"), statusTag: s3.0, tone: s3.1, mechanism: "工业金属价格体现全球制造与基建热度，顺周期补库阶段往往带动通胀预期中枢抬升。", linkedAssetId: "copper"),
                    IndexDriverFactor(id: "debt", name: "美国财政赤字与美元强弱", weightPct: 16, liveValueText: pairText("美债", debt, 1, "$", "T", "DXY", dxy, 1, "", ""), statusTag: s4.0, tone: s4.1, mechanism: "持续高财政赤字与弱美元会从总需求与进口成本两端推升中长期通胀预期。", linkedAssetId: "debt")
                ]
            )

        case .tlt:
            let s1 = evalStatus(us10) { $0 <= 4.0 ? ("利率下行顺风", 1) : ($0 >= 4.5 ? ("高利率显著压制", -1) : ("区间震荡", 0)) }
            let s2 = evalStatus(be) { $0 <= 2.1 ? ("温和通胀利好", 1) : ($0 >= 2.4 ? ("再通胀逆风", -1) : ("中性", 0)) }
            let s3 = evalStatus(vix) { $0 >= 22 ? ("避险买盘顺风", 1) : ($0 < 16 ? ("风偏分流长债", 0) : ("中性", 0)) }
            let s4 = evalStatus(debt) { $0 >= 36 ? ("发债供给压制", -1) : ("供给可控", 0) }
            return makeReport(
                name: name, category: "美国超长久期国债 ETF",
                summary: "受「美债 10Y/20Y 名义收益率反向定价（42%）」与「通胀预期及美联储降息路径（26%）」影响最大；避险升温时具对冲属性。",
                selfId: k,
                factors: [
                    IndexDriverFactor(id: "us10", name: "美债长端收益率（久期反向核心）", weightPct: 42, liveValueText: fmtOpt(us10, digits: 2, prefix: "美债10Y ", suffix: "%"), statusTag: s1.0, tone: s1.1, mechanism: "TLT 修正久期约 16–17 年，债券价格与收益率严格反向；长端收益率下行是 TLT 上涨的第一引擎。", linkedAssetId: "us10"),
                    IndexDriverFactor(id: "be", name: "通胀预期与实际利率（降息空间）", weightPct: 26, liveValueText: pairText("通胀", be, 2, "", "%", "TIPS", tips, 2, "", "%"), statusTag: s2.0, tone: s2.1, mechanism: "通胀回落打开美联储降息空间直接利好超长债，再通胀抬头则是长久期债券的最大逆风。", linkedAssetId: "breakeven"),
                    IndexDriverFactor(id: "vix", name: "股市避险情绪与衰退对冲（VIX）", weightPct: 18, liveValueText: fmtOpt(vix, digits: 1, prefix: "VIX "), statusTag: s3.0, tone: s3.1, mechanism: "当权益市场恐慌或衰退预期升温时，避险资金大举买入长端美债，VIX 飙升对 TLT 形成阶段顺风。", linkedAssetId: "vix"),
                    IndexDriverFactor(id: "debt", name: "美国财政赤字与长债供给", weightPct: 14, liveValueText: fmtOpt(debt, digits: 2, prefix: "联邦国债 $", suffix: "T"), statusTag: s4.0, tone: s4.1, mechanism: "长期国债天量供给推高期限溢价，会在利率拐点期削弱超长债的价格反弹弹性。", linkedAssetId: "debt")
                ]
            )

        case .hyg:
            let s1 = evalStatus(vix) { $0 < 18 ? ("低波信用顺风", 1) : ($0 >= 24 ? ("恐慌扩利差", -1) : ("中性", 0)) }
            let s2 = evalStatus(us10) { $0 <= 4.1 ? ("再融资友好", 1) : ($0 >= 4.6 ? ("高息再融资压制", -1) : ("中性", 0)) }
            let s3 = evalStatus(gli) { $0 >= 50 ? ("流动性充裕", 1) : ("偏紧承压", -1) }
            let s4 = evalStatus(sp500) { _ in ("跟随企业盈利", 0) }
            return makeReport(
                name: name, category: "美国企业高收益信用债",
                summary: "受「VIX 风险偏好与信用利差（36%）」及「美债无风险利率与再融资成本（28%）」影响最大，兼具债性与权益违约敏感度。",
                selfId: k,
                factors: [
                    IndexDriverFactor(id: "vix", name: "市场波动率 VIX 与信用利差", weightPct: 36, liveValueText: fmtOpt(vix, digits: 1, prefix: "VIX "), statusTag: s1.0, tone: s1.1, mechanism: "高收益垃圾债隐含企业违约信用利差，与 VIX 高度负相关；低波动环境利好信用利差收窄。", linkedAssetId: "vix"),
                    IndexDriverFactor(id: "us10", name: "美债基准利率与再融资成本", weightPct: 28, liveValueText: pairText("美债10Y", us10, 2, "", "%", "10Y-2Y", usSpread, 2, "", "%"), statusTag: s2.0, tone: s2.1, mechanism: "利率久期定价叠加企业发债滚续成本，美债收益率回落可同时带来资本利得与违约压力缓释。", linkedAssetId: "us10"),
                    IndexDriverFactor(id: "netLiq", name: "美元净流动性与 GLI 环境", weightPct: 22, liveValueText: pairText("净流动性", netLiq, 2, "$", "T", "GLI", gli, 1, "", ""), statusTag: s3.0, tone: s3.1, mechanism: "美元体系流动性充裕时企业信贷渠道通畅，高收益债市场不易出现流动性踩踏。", linkedAssetId: "netLiq"),
                    IndexDriverFactor(id: "sp500", name: "美国企业盈利与经济软着陆", weightPct: 14, liveValueText: fmtOpt(sp500, digits: 0, prefix: "标普500 "), statusTag: s4.0, tone: s4.1, mechanism: "高收益债与美股共享美国企业现金流基本面，经济扩张与稳定盈利是控制违约率的核心底座。", linkedAssetId: "usINX")
                ]
            )

        case .vix:
            let s1 = evalStatus(sp500) { _ in ("锚定标普期权", 0) }
            let s2 = evalStatus(hyg) { _ in ("信用利差映射", 0) }
            let s3 = evalStatus(gli) { $0 < 45 ? ("流动性偏紧易波动", 1) : ("流动性缓释波动", -1) }
            let s4 = evalStatus(dxy) { $0 >= 104 ? ("强美元扰动风险", 1) : ("外部平稳", 0) }
            return makeReport(
                name: name, category: "美股隐含波动率与恐慌指数",
                summary: "受「标普 500 趋势与急跌冲击（36%）」及「企业信用利差 HYG（26%）」影响最大，流动性收紧或套息平仓会瞬间放大波动。",
                selfId: k,
                factors: [
                    IndexDriverFactor(id: "sp500", name: "标普 500 趋势与尾部下跌冲击", weightPct: 36, liveValueText: fmtOpt(sp500, digits: 0, prefix: "标普500 "), statusTag: s1.0, tone: s1.1, mechanism: "VIX 直接由标普 500 未来 30 天期权隐含波动率算出；股市慢牛压低 VIX，急跌引发看跌期权抢购推高 VIX。", linkedAssetId: "usINX"),
                    IndexDriverFactor(id: "hyg", name: "企业信用债利差压力（HYG）", weightPct: 26, liveValueText: fmtOpt(hyg, digits: 2, prefix: "HYG $"), statusTag: s2.0, tone: s2.1, mechanism: "高收益债承压与信用利差走阔往往同步甚至领先触发权益市场恐慌，推升 VIX 中枢。", linkedAssetId: "hyg"),
                    IndexDriverFactor(id: "netLiq", name: "美元净流动性与利率冲击", weightPct: 22, liveValueText: pairText("GLI", gli, 1, "", "", "美债10Y", us10, 2, "", "%"), statusTag: s3.0, tone: s3.1, mechanism: "流动性抽水或长端美债收益率急升冲击风险资产估值时，跨资产波动率会迅速抬升。", linkedAssetId: "netLiq"),
                    IndexDriverFactor(id: "carry", name: "日元套息去杠杆与强美元冲击", weightPct: 16, liveValueText: pairText("JPY", jpy, 2, "", "", "DXY", dxy, 1, "", ""), statusTag: s4.0, tone: s4.1, mechanism: "离岸套息交易拥挤一旦逆转或强美元引发新兴市场动荡，常在短期内触发 VIX 尖峰脉冲。", linkedAssetId: "jpy")
                ]
            )

        case .netLiq:
            let s1 = evalStatus(fedRate) { $0 <= 3.75 ? ("货币转向偏松", 1) : ("高利率偏紧", -1) }
            let s2 = evalStatus(tga) { $0 >= 0.8 ? ("TGA高位抽水", -1) : ($0 <= 0.5 ? ("TGA释放放水", 1) : ("TGA中性", 0)) }
            let s3 = evalStatus(rrp) { $0 <= 0.15 ? ("RRP缓冲见底", -1) : ("RRP尚有余量", 1) }
            let s4 = evalStatus(vix) { $0 >= 25 ? ("压力或促托底", 0) : ("金融系统平稳", 1) }
            return makeReport(
                name: name, category: "美联储体系核心水龙头",
                summary: "由公式「Fed SOMA（38%）− 财政部 TGA（30%）− 隔夜逆回购 ON RRP（20%）」直接驱动，是华尔街美元净水位的硬核底层锚。",
                selfId: k,
                factors: [
                    IndexDriverFactor(id: "soma", name: "美联储资产负债表（Fed SOMA）", weightPct: 38, liveValueText: pairText("Fed资产", fedAssets, 2, "$", "T", "利率", fedRate, 2, "", "%"), statusTag: s1.0, tone: s1.1, mechanism: "净流动性公式首项：美联储 QE 扩表直接投放基础准备金，QT 缩表则持续回收系统流动性。", linkedAssetId: "us10"),
                    IndexDriverFactor(id: "tga", name: "美国财政部一般账户（TGA 余额）", weightPct: 30, liveValueText: pairText("TGA", tga, 2, "$", "T", "国债", debt, 1, "$", "T"), statusTag: s2.0, tone: s2.1, mechanism: "公式减项：财政部发债吸金令 TGA 攀升会抽走市场资金，财政开支释放 TGA 则等价于向市场注水。", linkedAssetId: "debt"),
                    IndexDriverFactor(id: "rrp", name: "隔夜逆回购余额（ON RRP 缓冲）", weightPct: 20, liveValueText: pairText("ON RRP", rrp, 2, "$", "T", "TIPS", tips, 2, "", "%"), statusTag: s3.0, tone: s3.1, mechanism: "公式减项：资金流出 ON RRP 可对冲缩表抽水；当 RRP 接近见底耗尽后，QT 对银行准备金的挤压更直接。", linkedAssetId: "realYield"),
                    IndexDriverFactor(id: "stress", name: "金融市场压力与准备金需求（VIX / HYG）", weightPct: 12, liveValueText: pairText("VIX", vix, 1, "", "", "HYG", hyg, 2, "$", ""), statusTag: s4.0, tone: s4.1, mechanism: "一旦信用与波动压力陡增触及准备金充裕下限，往往倒逼美联储放缓缩表或重启流动性工具。", linkedAssetId: "vix")
                ]
            )

        case .gli:
            let s1 = evalStatus(netLiq) { $0 >= 6.0 ? ("美元水位充裕", 1) : ($0 <= 5.5 ? ("水位偏紧", -1) : ("水位中性", 0)) }
            let s2 = evalStatus(tips) { $0 <= 1.8 ? ("利率成本友好", 1) : ($0 >= 2.2 ? ("高实息拖累", -1) : ("中性", 0)) }
            let s3 = evalStatus(vix) { $0 < 18 ? ("风险溢价平稳", 1) : ($0 >= 24 ? ("市场承压拖累", -1) : ("中性", 0)) }
            let s4 = evalStatus(dxy) { $0 <= 101 ? ("弱美元顺风", 1) : ($0 >= 104 ? ("强美元抽水", -1) : ("中性", 0)) }
            return makeReport(
                name: name, category: "13 因子全球流动性综合模型",
                summary: "由「美元净流动性与美联储周期（35%）」与「美债实际利率 TIPS 及曲线斜率（28%）」主导，叠加信用利差与强美元外溢构成四维综合得分。",
                selfId: k,
                factors: [
                    IndexDriverFactor(id: "netLiq", name: "央行基础层（美元净流动性 / Fed）", weightPct: 35, liveValueText: pairText("净流动性", netLiq, 2, "$", "T", "Fed", fedRate, 2, "", "%"), statusTag: s1.0, tone: s1.1, mechanism: "GLI 第一支柱：美联储资产负债表扣减 TGA 与 RRP 直接决定全球美元基础货币水位。", linkedAssetId: "netLiq"),
                    IndexDriverFactor(id: "rates", name: "利率成本层（TIPS 实际利率 / 曲线）", weightPct: 28, liveValueText: pairText("TIPS", tips, 2, "", "%", "10Y-2Y", usSpread, 2, "", "%"), statusTag: s2.0, tone: s2.1, mechanism: "实际利率与美债曲线斜率衡量全球真实融资成本，高 TIPS 会显著拉低全球流动性评分。", linkedAssetId: "realYield"),
                    IndexDriverFactor(id: "credit", name: "市场承压层（HYG 信用 / VIX 波动）", weightPct: 22, liveValueText: pairText("HYG", hyg, 2, "$", "", "VIX", vix, 1, "", ""), statusTag: s3.0, tone: s3.1, mechanism: "反映企业信用融资是否顺畅与恐慌情绪强弱，是判断流动性是否陷入系统性冻结的核心指标。", linkedAssetId: "hyg"),
                    IndexDriverFactor(id: "fx", name: "离岸传导层（美元指数 / 日元套息）", weightPct: 15, liveValueText: pairText("DXY", dxy, 1, "", "", "JPY", jpy, 1, "", ""), statusTag: s4.0, tone: s4.1, mechanism: "强美元与日元套息逆转会收缩离岸美元信用扩张，铜金与风险资产同步验证流动性外溢。", linkedAssetId: "dxy")
                ]
            )

        case .debt:
            let s1 = evalStatus(us10) { $0 >= 4.2 ? ("高息加速滚债", 1) : ("利息温和", 0) }
            let s2 = evalStatus(tga) { _ in ("财政持续净发行", 1) }
            let s3 = evalStatus(tips) { $0 >= 2.0 ? ("高实息增化债压力", 1) : ("化债环境缓和", 0) }
            let s4 = evalStatus(gold) { _ in ("央行购金对冲", 1) }
            return makeReport(
                name: name, category: "美国主权财政与信用周期",
                summary: "受「联邦高利率利息支出滚雪球（38%）」与「财政赤字及 TGA 发债节奏（28%）」影响最大，长期重塑美债期限溢价与黄金信用逻辑。",
                selfId: k,
                factors: [
                    IndexDriverFactor(id: "interest", name: "联邦利息支出与美债高利率", weightPct: 38, liveValueText: pairText("年化利息", interestB, 0, "$", "B", "美债10Y", us10, 2, "", "%"), statusTag: s1.0, tone: s1.1, mechanism: "高利率环境下存量美债到期再融资成本陡增，年度利息支出已成为推升联邦赤字的最快引擎。", linkedAssetId: "us10"),
                    IndexDriverFactor(id: "fiscal", name: "财政赤字扩张与 TGA 融资节奏", weightPct: 28, liveValueText: pairText("TGA", tga, 2, "$", "T", "净流动性", netLiq, 2, "$", "T"), statusTag: s2.0, tone: s2.1, mechanism: "财政部持续赤字融资与债务上限博弈直接决定美债净供给规模及对金融体系的抽水/放水节奏。", linkedAssetId: "netLiq"),
                    IndexDriverFactor(id: "infl", name: "实际利率与名义通胀化债空间", weightPct: 18, liveValueText: pairText("通胀预期", be, 2, "", "%", "TIPS", tips, 2, "", "%"), statusTag: s3.0, tone: s3.1, mechanism: "仅当实际利率低于经济增速时债务率才易稳住；高 TIPS 叠加低增长会显著加剧财政压力。", linkedAssetId: "breakeven"),
                    IndexDriverFactor(id: "gold", name: "美元储备地位与主权信用对冲", weightPct: 16, liveValueText: pairText("DXY", dxy, 1, "", "", "黄金", gold, 0, "$", ""), statusTag: s4.0, tone: s4.1, mechanism: "美债总规模屡创新高直接催化全球央行持续增持黄金，成为贵金属长期中枢上移的底层逻辑。", linkedAssetId: "gold")
                ]
            )

        // MARK: 3. 中国利率 / 利差 / 流动性 / ERP / 两融（5 项）

        case .bondCn10:
            let s1 = evalStatus(pmi) { $0 >= 50 ? ("景气抬升收益率", 1) : ("弱复苏压低收益率", -1) }
            let s2 = evalStatus(cli) { $0 >= 52 ? ("宽货币压低利率", -1) : ("资金面偏紧", 1) }
            let s3 = evalStatus(erp) { $0 >= 5.5 ? ("股低迷助债牛", -1) : ("风险偏好回升", 1) }
            let s4 = evalStatus(usCnSpread) { $0 <= -2.5 ? ("倒挂制约下行", 1) : ("外部约束温和", 0) }
            return makeReport(
                name: name, category: "中国无风险利率定价锚",
                summary: "受「国内宏观景气与通胀中枢（36%）」及「央行货币政策与资金面（30%）」影响最大；弱复苏低通胀环境推动中债收益率下行。",
                selfId: k,
                factors: [
                    IndexDriverFactor(id: "macro", name: "国内宏观景气与通胀（PMI / CPI）", weightPct: 36, liveValueText: pairText("PMI", pmi, 1, "", "", "CPI", cpi, 1, "", "%"), statusTag: s1.0, tone: s1.1, mechanism: "经济名义增速与通胀中枢决定长端国债收益率的基本面方向，低通胀与弱复苏推动收益率走低。", linkedAssetId: "hs300"),
                    IndexDriverFactor(id: "policy", name: "央行宽货币政策与资金面（LPR / CLI）", weightPct: 30, liveValueText: pairText("LPR5Y", lpr5y, 2, "", "%", "CLI", cli, 1, "", ""), statusTag: s2.0, tone: s2.1, mechanism: "央行降准降息与低资金利率直接压低短端曲线，并向 10Y 国债收益率传导。", linkedAssetId: "cli"),
                    IndexDriverFactor(id: "erp", name: "股债跷跷板与风险偏好（ERP）", weightPct: 18, liveValueText: fmtOpt(erp, digits: 2, prefix: "沪深300 ERP ", suffix: "%"), statusTag: s3.0, tone: s3.1, mechanism: "股市低迷期资金涌入长债避险压低收益率，权益强势走牛时股债切换则推升国债收益率反弹。", linkedAssetId: "hs300Erp"),
                    IndexDriverFactor(id: "spread", name: "中美利差与汇率外部约束", weightPct: 16, liveValueText: pairText("中美利差", usCnSpread, 2, "", "%", "CNH", cnh, 3, "", ""), statusTag: s4.0, tone: s4.1, mechanism: "中美利差深度倒挂及稳汇率诉求，会在阶段性约束国内长端利率单边过快下行的空间。", linkedAssetId: "usCnSpread")
                ]
            )

        case .usCnSpread:
            let s1 = evalStatus(us10) { $0 >= 4.2 ? ("高美债加深倒挂", -1) : ($0 <= 3.5 ? ("美债回落收窄倒挂", 1) : ("美端中性", 0)) }
            let s2 = evalStatus(cn10) { $0 <= 1.8 ? ("中债低位拉宽倒挂", -1) : ("中债企稳支撑", 1) }
            let s3 = evalStatus(tips) { $0 >= 2.0 ? ("周期错位偏深", -1) : ("周期分化缓和", 1) }
            let s4 = evalStatus(dxy) { $0 >= 103 ? ("强美元共振施压", -1) : ($0 <= 100 ? ("弱美元缓释", 1) : ("中性", 0)) }
            return makeReport(
                name: name, category: "中美货币周期错位指标",
                summary: "由「美国 10Y 名义利率（40%）」与「中国 10Y 国债收益率（30%）」直接决定（中债 10Y − 美债 10Y），集中映射中美通胀与货币周期错位。",
                selfId: k,
                factors: [
                    IndexDriverFactor(id: "us10", name: "美国 10Y 名义利率走势", weightPct: 40, liveValueText: pairText("美债10Y", us10, 2, "", "%", "Fed", fedRate, 2, "", "%"), statusTag: s1.0, tone: s1.1, mechanism: "美债 10Y 是利差减项且波动远大于中债，美债收益率冲高会直接加深中美利差倒挂。", linkedAssetId: "us10"),
                    IndexDriverFactor(id: "cn10", name: "中国 10Y 国债收益率走势", weightPct: 30, liveValueText: fmtOpt(cn10, digits: 2, prefix: "中债10Y ", suffix: "%"), statusTag: s2.0, tone: s2.1, mechanism: "中债 10Y 是利差被减项，国内降息宽松压低中债收益率时会同步扩大倒挂幅度。", linkedAssetId: "bondCn10"),
                    IndexDriverFactor(id: "cycle", name: "中美通胀与实际利率分化", weightPct: 18, liveValueText: pairText("美TIPS", tips, 2, "", "%", "中CPI", cpi, 1, "", "%"), statusTag: s3.0, tone: s3.1, mechanism: "美国高实际利率与国内低通胀环境形成反向货币周期，是中美利差持续倒挂的宏观根源。", linkedAssetId: "realYield"),
                    IndexDriverFactor(id: "cnh", name: "离岸人民币与美元指数联动", weightPct: 12, liveValueText: pairText("CNH", cnh, 4, "", "", "DXY", dxy, 1, "", ""), statusTag: s4.0, tone: s4.1, mechanism: "利差倒挂收窄通常同步伴随人民币企稳升值与外资回流中国资产。", linkedAssetId: "usdcnh")
                ]
            )

        case .cli:
            let s1 = evalStatus(m1m2) { $0 >= -2.0 ? ("货币活化改善", 1) : ($0 <= -4.5 ? ("资金活化偏弱", -1) : ("温和修复", 0)) }
            let s2 = evalStatus(cn10) { $0 <= 2.0 ? ("低利率宽松顺风", 1) : ("利率偏高", -1) }
            let s3 = evalStatus(marginYi) { $0 >= 18000 ? ("杠杆增量活跃", 1) : ("增量温和", 0) }
            let s4 = evalStatus(cnh) { $0 <= 7.0 ? ("汇率空间友好", 1) : ($0 >= 7.25 ? ("外部汇率掣肘", -1) : ("汇率平稳", 0)) }
            return makeReport(
                name: name, category: "8 因子中国流动性综合模型",
                summary: "由「M1/M2 货币活化度与剪刀差（32%）」与「中债 10Y 利率及期限利差（26%）」主导，叠加两融/宽基 ETF 增量与人民币汇率构成四维模型。",
                selfId: k,
                factors: [
                    IndexDriverFactor(id: "m1m2", name: "M1 / M2 货币活化度与剪刀差", weightPct: 32, liveValueText: pairText("M1", m1, 1, "", "%", "M2", m2, 1, "", "%"), statusTag: s1.0, tone: s1.1, mechanism: "M1 相对 M2 走强代表企业活期存款与实体投资意愿回升，是国内广义流动性最核心的内生引擎。", linkedAssetId: "hs300"),
                    IndexDriverFactor(id: "cn10", name: "中债 10Y 利率与期限利差", weightPct: 26, liveValueText: pairText("中债10Y", cn10, 2, "", "%", "10Y-2Y", cnSpread, 2, "", "%"), statusTag: s2.0, tone: s2.1, mechanism: "低无风险利率降低全社会融资成本，收益率曲线陡峭化则预示宽货币正向宽信用传导。", linkedAssetId: "bondCn10"),
                    IndexDriverFactor(id: "margin", name: "资本市场增量（两融与两市成交）", weightPct: 22, liveValueText: pairText("两融", marginYi, 0, "", "亿", "成交", turnYi, 0, "", "亿"), statusTag: s3.0, tone: s3.1, mechanism: "融资余额动量与宽基 ETF 增量申购直接刻画流向股市的增量流动性水位。", linkedAssetId: "margin"),
                    IndexDriverFactor(id: "cnh", name: "离岸人民币与外部政策空间", weightPct: 20, liveValueText: pairText("CNH", cnh, 4, "", "", "利差", usCnSpread, 2, "", "%"), statusTag: s4.0, tone: s4.1, mechanism: "汇率企稳升值显著减轻跨境资金外流压力，为国内降准降息释放更大货币宽松空间。", linkedAssetId: "usdcnh")
                ]
            )

        case .hs300Erp:
            let s1 = evalStatus(hs300Pe) { $0 <= 13.0 ? ("低PE推高盈利收益", 1) : ($0 >= 16.0 ? ("估值偏高压缩ERP", -1) : ("估值合理", 0)) }
            let s2 = evalStatus(cn10) { $0 <= 2.0 ? ("低国债拉宽ERP", 1) : ("高国债压缩ERP", -1) }
            let s3 = evalStatus(cli) { $0 >= 52 ? ("流动性友好", 1) : ("偏紧等待催化", 0) }
            let s4 = evalStatus(pmi) { $0 >= 50 ? ("盈利周期支撑", 1) : ("防盈利下修", 0) }
            return makeReport(
                name: name, category: "A 股大盘股债性价比锚",
                summary: "由公式「沪深 300 盈利收益率 100/PE（38%）− 中国 10Y 国债收益率（30%）」直接决定；ERP 走高代表股票相对国债的长期赔率更优。",
                selfId: k,
                factors: [
                    IndexDriverFactor(id: "pe", name: "沪深 300 估值与盈利收益率（1/PE）", weightPct: 38, liveValueText: pairText("沪深300", hs300Px, 0, "", "", "PE", hs300Pe, 1, "", "x"), statusTag: s1.0, tone: s1.1, mechanism: "ERP 分子端：指数回落或蓝筹盈利上修会直接提高盈利收益率（100/PE），扩大权益安全边际。", linkedAssetId: "hs300"),
                    IndexDriverFactor(id: "cn10", name: "中国 10Y 国债无风险利率", weightPct: 30, liveValueText: fmtOpt(cn10, digits: 2, prefix: "中债10Y ", suffix: "%"), statusTag: s2.0, tone: s2.1, mechanism: "ERP 减项：无风险国债收益率下行会直接抬高股票相对债券的超额风险溢价，提升权益吸引力。", linkedAssetId: "bondCn10"),
                    IndexDriverFactor(id: "cli", name: "国内流动性 CLI 与成交催化", weightPct: 18, liveValueText: pairText("CLI", cli, 1, "", "", "成交", turnYi, 0, "", "亿"), statusTag: s3.0, tone: s3.1, mechanism: "高 ERP 只代表估值便宜，能否触发估值均值回归仍需国内宽松流动性与增量成交配合。", linkedAssetId: "cli"),
                    IndexDriverFactor(id: "pmi", name: "蓝筹盈利周期（制造业 PMI）", weightPct: 14, liveValueText: fmtOpt(pmi, digits: 1, prefix: "PMI "), statusTag: s4.0, tone: s4.1, mechanism: "PMI 扩张验证上市公司盈利底部夯实，避免高 ERP 演变为盈利下滑引发的估值陷阱。", linkedAssetId: "sh000001")
                ]
            )

        case .margin:
            let s1 = evalStatus(turnYi) { $0 >= 12000 ? ("放量赚钱效应强", 1) : ($0 < 8500 ? ("缩量观望", -1) : ("成交平稳", 0)) }
            let s2 = evalStatus(cli) { $0 >= 52 ? ("宽松低成本顺风", 1) : ("资金偏紧", -1) }
            let s3 = evalStatus(erp) { $0 >= 5.5 ? ("赔率底部安全垫", 1) : ($0 < 4.0 ? ("警惕高位拥挤", -1) : ("中性", 0)) }
            let s4 = evalStatus(cnh) { $0 <= 7.0 ? ("外资风偏友好", 1) : ("汇率扰动", 0) }
            return makeReport(
                name: name, category: "A 股杠杆资金风险偏好",
                summary: "受「A 股趋势赚钱效应与两市成交（38%）」及「中国流动性 CLI 与融资成本（26%）」影响最大，具鲜明的右侧顺周期动量特征。",
                selfId: k,
                factors: [
                    IndexDriverFactor(id: "trend", name: "权益赚钱效应与两市成交额", weightPct: 38, liveValueText: fmtOpt(turnYi, digits: 0, prefix: "两市成交 ", suffix: " 亿"), statusTag: s1.0, tone: s1.1, mechanism: "融资盘天然偏好右侧趋势，成长板块走强与两市成交放量是撬动两融余额扩张的第一动力。", linkedAssetId: "sz399006"),
                    IndexDriverFactor(id: "cli", name: "国内流动性 CLI 与无风险利率", weightPct: 26, liveValueText: pairText("CLI", cli, 1, "", "", "中债10Y", cn10, 2, "", "%"), statusTag: s2.0, tone: s2.1, mechanism: "宽货币降低资金成本与机会成本，直接提升高风偏投资者加杠杆意愿。", linkedAssetId: "cli"),
                    IndexDriverFactor(id: "erp", name: "市场估值安全边际（ERP）", weightPct: 20, liveValueText: fmtOpt(erp, digits: 2, prefix: "ERP ", suffix: "%"), statusTag: s3.0, tone: s3.1, mechanism: "高 ERP 低位往往对应杠杆出清尾声，而低 ERP 高两融则需防范情绪退潮时的连环去杠杆。", linkedAssetId: "hs300Erp"),
                    IndexDriverFactor(id: "cnh", name: "人民币汇率与外资情绪共振", weightPct: 16, liveValueText: pairText("CNH", cnh, 4, "", "", "DXY", dxy, 1, "", ""), statusTag: s4.0, tone: s4.1, mechanism: "人民币企稳升值改善北向资金与全市场风险偏好，助推内资杠杆资金共振进场。", linkedAssetId: "usdcnh")
                ]
            )

        // MARK: 4. 贵金属 / 能源 / 工业金属 / 跨资产比值 / 库存 / 黄金储备（11 项）

        case .gold:
            let s1 = evalStatus(tips) { $0 <= 1.8 ? ("低实息强顺风", 1) : ($0 >= 2.2 ? ("高实息机会成本", -1) : ("中性", 0)) }
            let s2 = evalStatus(dxy) { $0 <= 101 ? ("弱美元顺风", 1) : ($0 >= 103 ? ("强美元牵制", -1) : ("中性", 0)) }
            let s3 = evalStatus(debt) { $0 >= 35 ? ("信用重估长顺风", 1) : ("中性", 0) }
            let s4 = evalStatus(vix) { $0 >= 20 ? ("避险溢价升温", 1) : ("避险温和", 0) }
            let streakStr = goldStreak.map { "连增\($0)期" }
            let debtLive = [debt.map { "美债 $\(fnum($0, digits: 1))T" }, streakStr].compactMap { $0 }.joined(separator: " · ")
            return makeReport(
                name: name, category: "贵金属与主权信用对冲",
                summary: "受「美债 10Y TIPS 实际利率（34%）」「美元指数 DXY（26%）」及「美国主权债务与全球央行购金（24%）」三大主轴共同定价。",
                selfId: k,
                factors: [
                    IndexDriverFactor(id: "tips", name: "美债 10Y TIPS 实际利率", weightPct: 34, liveValueText: fmtOpt(tips, digits: 2, prefix: "TIPS ", suffix: "%"), statusTag: s1.0, tone: s1.1, mechanism: "黄金不产生利息，美债实际利率是持有黄金最核心的机会成本；TIPS 回落通常驱动金价重估。", linkedAssetId: "realYield"),
                    IndexDriverFactor(id: "dxy", name: "美元指数 DXY 计价效应", weightPct: 26, liveValueText: fmtOpt(dxy, digits: 2, prefix: "DXY "), statusTag: s2.0, tone: s2.1, mechanism: "国际黄金以美元计价，美元走弱直接推升以美元计价的名义金价并吸引非美买盘。", linkedAssetId: "dxy"),
                    IndexDriverFactor(id: "debt", name: "美国主权债务与央行持续购金", weightPct: 24, liveValueText: debtLive.isEmpty ? "暂无实时数据" : debtLive, statusTag: s3.0, tone: s3.1, mechanism: "美国财政高赤字与各国央行去美元化增配黄金，构筑了超越传统利率框架的长期信用底仓。", linkedAssetId: "debt"),
                    IndexDriverFactor(id: "vix", name: "地缘避险与抗滞胀溢价（VIX / 通胀）", weightPct: 16, liveValueText: pairText("VIX", vix, 1, "", "", "通胀", be, 2, "", "%"), statusTag: s4.0, tone: s4.1, mechanism: "地缘冲突、银行信用风险或滞胀担忧升温时，黄金兼具避险与抗通胀双重溢价。", linkedAssetId: "vix")
                ]
            )

        case .silver:
            let s1 = evalStatus(gsRatio) { $0 >= 80 ? ("金银比高位补涨空间", 1) : ("跟随黄金主轴", 0) }
            let s2 = evalStatus(pmi) { $0 >= 50 ? ("工业需求扩张", 1) : ("工业需求温和", 0) }
            let s3 = evalStatus(tips) { $0 <= 1.8 ? ("宽松顺风", 1) : ($0 >= 2.2 ? ("高实息牵制", -1) : ("中性", 0)) }
            let s4 = evalStatus(dxy) { $0 <= 101 ? ("弱美元顺风", 1) : ($0 >= 103 ? ("强美元牵制", -1) : ("中性", 0)) }
            return makeReport(
                name: name, category: "贵金属与工业双属性资产",
                summary: "受「黄金主趋势与金银比修复（36%）」及「光伏/电子工业需求周期（26%）」双核驱动，牛市中后段弹性通常显著高于黄金。",
                selfId: k,
                factors: [
                    IndexDriverFactor(id: "gold", name: "黄金主趋势与金银比均值回归", weightPct: 36, liveValueText: pairText("黄金", gold, 0, "$", "", "金银比", gsRatio, 1, "", ""), statusTag: s1.0, tone: s1.1, mechanism: "白银金融属性紧跟黄金大周期；金银比高企且贵金属走牛时，白银常出现高弹性补涨。", linkedAssetId: "gold"),
                    IndexDriverFactor(id: "ind", name: "工业与光伏制造业需求（铜 / PMI）", weightPct: 26, liveValueText: pairText("铜", copper, 0, "$", "/t", "PMI", pmi, 1, "", ""), statusTag: s2.0, tone: s2.1, mechanism: "白银过半需求来自光伏银浆与电子工业，制造业补库周期直接决定其相对黄金的超额收益。", linkedAssetId: "copper"),
                    IndexDriverFactor(id: "tips", name: "美债实际利率 TIPS 与美联储周期", weightPct: 22, liveValueText: pairText("TIPS", tips, 2, "", "%", "Fed", fedRate, 2, "", "%"), statusTag: s3.0, tone: s3.1, mechanism: "实际利率下行降低持仓成本，并促使资金从黄金向更高 Beta 的白银外溢。", linkedAssetId: "realYield"),
                    IndexDriverFactor(id: "dxy", name: "美元指数 DXY 计价效应", weightPct: 16, liveValueText: fmtOpt(dxy, digits: 2, prefix: "DXY "), statusTag: s4.0, tone: s4.1, mechanism: "弱美元对贵金属金融属性与工业金属商品属性同时构成顺风共振。", linkedAssetId: "dxy")
                ]
            )

        case .goldSilverRatio:
            let s1 = evalStatus(vix) { $0 >= 22 ? ("避险推高金银比", 1) : ($0 < 16 ? ("风偏修复压低比值", -1) : ("中性", 0)) }
            let s2 = evalStatus(pmi) { $0 >= 50 ? ("工业回暖利好白银", -1) : ("弱制造推高比值", 1) }
            let s3 = evalStatus(gold) { _ in ("看贵金属阶段节奏", 0) }
            let s4 = evalStatus(gli) { $0 >= 50 ? ("宽流动性利好白银", -1) : ("紧缩偏好黄金", 1) }
            return makeReport(
                name: name, category: "避险 vs 工业跨资产比值",
                summary: "受「全球避险情绪 VIX（36%）」与「工业补库景气周期（28%）」影响最大；恐慌时黄金抗跌推高比值，复苏与宽流动性期白银补涨压低比值。",
                selfId: k,
                factors: [
                    IndexDriverFactor(id: "vix", name: "全球避险情绪与金融压力（VIX）", weightPct: 36, liveValueText: fmtOpt(vix, digits: 1, prefix: "VIX "), statusTag: s1.0, tone: s1.1, mechanism: "危机与恐慌期黄金避险属性远强于白银，易将金银比推升至 80 以上；恐慌退潮则回落。", linkedAssetId: "vix"),
                    IndexDriverFactor(id: "ind", name: "全球工业与光伏景气（铜 / PMI）", weightPct: 28, liveValueText: pairText("铜", copper, 0, "$", "/t", "PMI", pmi, 1, "", ""), statusTag: s2.0, tone: s2.1, mechanism: "工业制造扩张拉动白银需求从而压低金银比，经济放缓则令工业属性拖累白银、推升比值。", linkedAssetId: "copper"),
                    IndexDriverFactor(id: "gold", name: "贵金属周期阶段（金价 vs 银价）", weightPct: 20, liveValueText: pairText("黄金", gold, 0, "$", "", "白银", silver, 2, "$", ""), statusTag: s3.0, tone: s3.1, mechanism: "贵金属上涨初期多由黄金领跑推高比值，主升浪中后段白银加速补涨带动比值回落。", linkedAssetId: "gold"),
                    IndexDriverFactor(id: "gli", name: "全球美元流动性 GLI", weightPct: 16, liveValueText: pairText("GLI", gli, 1, "", "", "DXY", dxy, 1, "", ""), statusTag: s4.0, tone: s4.1, mechanism: "全球流动性宽松利于高弹性白银跑赢黄金，流动性收紧时市场更偏好货币属性纯粹的黄金。", linkedAssetId: "gli")
                ]
            )

        case .copperGoldRatio:
            let s1 = evalStatus(pmi) { $0 >= 50 ? ("工业扩张推高比值", 1) : ("制造偏弱压制比值", -1) }
            let s2 = evalStatus(us10) { $0 >= 4.0 ? ("高增长利率共振", 1) : ("利率回落偏弱", -1) }
            let s3 = evalStatus(vix) { $0 >= 22 ? ("避险抬金压低比值", -1) : ("低波风险偏好", 1) }
            let s4 = evalStatus(dxy) { $0 <= 101 ? ("弱美元助工业弹性", 1) : ($0 >= 104 ? ("强美元压制", -1) : ("中性", 0)) }
            return makeReport(
                name: name, category: "增长 vs 避险领先比值",
                summary: "受「全球与中国制造业景气（36%）」及「美债 10Y 增长通胀预期（28%）」影响最大，是华尔街经典经济周期与利率方向先行指标。",
                selfId: k,
                factors: [
                    IndexDriverFactor(id: "copper", name: "全球制造业补库与工业需求（铜 / PMI）", weightPct: 36, liveValueText: pairText("铜", copper, 0, "$", "/t", "PMI", pmi, 1, "", ""), statusTag: s1.0, tone: s1.1, mechanism: "铜代表实体工业景气，金代表防卫避险；制造业扩张与补库周期直接驱动铜金比上行。", linkedAssetId: "copper"),
                    IndexDriverFactor(id: "us10", name: "美债 10Y 收益率与通胀预期", weightPct: 28, liveValueText: pairText("美债10Y", us10, 2, "", "%", "通胀", be, 2, "", "%"), statusTag: s2.0, tone: s2.1, mechanism: "铜金比与名义增长/通胀高度同步，历史上与 10Y 美债收益率长期同向运行。", linkedAssetId: "us10"),
                    IndexDriverFactor(id: "gold", name: "地缘避险与黄金信用溢价", weightPct: 20, liveValueText: pairText("黄金", gold, 0, "$", "", "VIX", vix, 1, "", ""), statusTag: s3.0, tone: s3.1, mechanism: "衰退担忧、地缘动荡或央行购金推升金价时，会显著拉低铜金比。", linkedAssetId: "gold"),
                    IndexDriverFactor(id: "dxy", name: "美元指数与全球流动性", weightPct: 16, liveValueText: pairText("DXY", dxy, 1, "", "", "GLI", gli, 1, "", ""), statusTag: s4.0, tone: s4.1, mechanism: "全球流动性宽松叠加弱美元通常利于顺周期铜价弹性跑赢防御型黄金。", linkedAssetId: "dxy")
                ]
            )

        case .crudeOil:
            let s1 = evalStatus(pmi) { $0 >= 50 ? ("需求扩张支撑", 1) : ("弱制造牵制需求", -1) }
            let s2 = evalStatus(dxy) { $0 <= 101 ? ("弱美元顺风", 1) : ($0 >= 103 ? ("强美元压制", -1) : ("中性", 0)) }
            let s3 = evalStatus(be) { $0 >= 2.2 ? ("再通胀共振", 1) : ("通胀温和", 0) }
            let s4 = evalStatus(vix) { $0 >= 22 ? ("地缘/波动扰动", 0) : ("风偏平稳", 0) }
            let peerOilId = (k == "brent") ? "oil" : "brent"
            let peerOilLabel = (k == "brent") ? "WTI" : "布油"
            let peerOilVal = (k == "brent") ? oil : brent
            return makeReport(
                name: name, category: "全球能源与地缘大宗基准",
                summary: "受「全球工业与交通消费需求（34%）」「美元指数 DXY（28%）」及「OPEC+ 供给与地缘溢价（16%）」主导，同时与通胀预期双向联动。",
                selfId: k,
                factors: [
                    IndexDriverFactor(id: "demand", name: "全球工业与出行需求周期（PMI / 铜）", weightPct: 34, liveValueText: pairText("中国PMI", pmi, 1, "", "", "铜", copper, 0, "$", "/t"), statusTag: s1.0, tone: s1.1, mechanism: "中美欧航空出行、石化与制造业景气决定原油实物消费基本盘，需求扩张直接支撑油价中枢。", linkedAssetId: "copper"),
                    IndexDriverFactor(id: "dxy", name: "美元指数 DXY 计价效应", weightPct: 28, liveValueText: fmtOpt(dxy, digits: 2, prefix: "DXY "), statusTag: s2.0, tone: s2.1, mechanism: "国际原油贸易以美元结算，强美元抬高非美进口国采购成本并压制名义油价，弱美元则构成顺风。", linkedAssetId: "dxy"),
                    IndexDriverFactor(id: "be", name: "通胀预期与美联储需求约束", weightPct: 22, liveValueText: pairText("10Y通胀", be, 2, "", "%", "Fed", fedRate, 2, "", "%"), statusTag: s3.0, tone: s3.1, mechanism: "油价与通胀预期高度共振，同时高利率环境会通过压抑全球经济增速来限制油价上方空间。", linkedAssetId: "breakeven"),
                    IndexDriverFactor(id: "geopol", name: "OPEC+ 供给纪律与地缘风险溢价", weightPct: 16, liveValueText: pairText(peerOilLabel, peerOilVal, 2, "$", "", "VIX", vix, 1, "", ""), statusTag: s4.0, tone: s4.1, mechanism: "中东产油区冲突、航运安全与 OPEC+ 减产配额主导原油短期跳空与现货升贴水溢价。", linkedAssetId: peerOilId)
                ]
            )

        case .natgas:
            let s1 = evalStatus(oil) { $0 >= 78 ? ("能源比价支撑", 1) : ($0 <= 62 ? ("油价偏弱拖累", -1) : ("能源温和", 0)) }
            let s2 = evalStatus(copper) { $0 >= 9500 ? ("电力基建景气", 1) : ("需求平稳", 0) }
            let s3 = evalStatus(be) { $0 >= 2.2 ? ("通胀预期支撑", 1) : ("温和", 0) }
            let s4 = evalStatus(dxy) { $0 <= 101 ? ("弱美元顺风", 1) : ($0 >= 104 ? ("强美元牵制", -1) : ("中性", 0)) }
            return makeReport(
                name: name, category: "北美与全球高波动能源期货",
                summary: "受「原油能源替代比价（36%）」与「季节性天气库存及 AI 燃气发电增量（26%）」影响最大，价格波动弹性远高于传统能源。",
                selfId: k,
                factors: [
                    IndexDriverFactor(id: "oil", name: "原油能源比价与全球气价联动", weightPct: 36, liveValueText: pairText("WTI", oil, 2, "$", "", "布油", brent, 2, "$", ""), statusTag: s1.0, tone: s1.1, mechanism: "天然气与原油在工业燃料及发电领域具比价替代关系，油价大周期牵引能源板块整体中枢。", linkedAssetId: "oil"),
                    IndexDriverFactor(id: "power", name: "季节性天气库存与 AI 电力增量", weightPct: 26, liveValueText: fmtOpt(copper, digits: 0, prefix: "电网锚·铜 $", suffix: "/t"), statusTag: s2.0, tone: s2.1, mechanism: "北美冬夏极端气温与库存周期主导短线剧烈波动，AI 数据中心燃气发电则成为中长期新需求引擎。", linkedAssetId: "copper"),
                    IndexDriverFactor(id: "be", name: "美国工业负荷与通胀预期", weightPct: 20, liveValueText: pairText("通胀", be, 2, "", "%", "美债10Y", us10, 2, "", "%"), statusTag: s3.0, tone: s3.1, mechanism: "北美制造业开工、化工用气负荷与宏观通胀周期共同影响天然气消费韧性。", linkedAssetId: "breakeven"),
                    IndexDriverFactor(id: "dxy", name: "美元指数与期货风险偏好", weightPct: 18, liveValueText: pairText("DXY", dxy, 2, "", "", "VIX", vix, 1, "", ""), statusTag: s4.0, tone: s4.1, mechanism: "作为以美元计价的高波动期货品种，美元强弱与对冲基金仓位情绪会显著放大阶段涨跌。", linkedAssetId: "dxy")
                ]
            )

        case .copper:
            let s1 = evalStatus(pmi) { $0 >= 50 ? ("制造补库顺风", 1) : ("内需偏弱待修复", -1) }
            let s2 = evalStatus(copperLme) { $0 <= 150000 ? ("低库存逼仓弹性", 1) : ($0 >= 280000 ? ("高库存压制", -1) : ("库存中性", 0)) }
            let s3 = evalStatus(dxy) { $0 <= 101 ? ("弱美元顺风", 1) : ($0 >= 103 ? ("强美元压制", -1) : ("中性", 0)) }
            let s4 = evalStatus(be) { $0 >= 2.2 ? ("再通胀景气支撑", 1) : ("温和", 0) }
            return makeReport(
                name: name, category: "工业金属与全球经济晴雨表",
                summary: "受「中国制造业补库与电网需求（34%）」及「LME / 上期所显性库存周期（28%）」影响最大，兼具美元金融定价与 AI 电网长期叙事。",
                selfId: k,
                factors: [
                    IndexDriverFactor(id: "china", name: "中国制造业景气与电网基建（PMI / CLI）", weightPct: 34, liveValueText: pairText("中国PMI", pmi, 1, "", "", "CLI", cli, 1, "", ""), statusTag: s1.0, tone: s1.1, mechanism: "中国消费全球逾半数精炼铜，国内制造业开工、新能源电网与基建节奏是铜价基本面主轴。", linkedAssetId: "cli"),
                    IndexDriverFactor(id: "inv", name: "全球显性库存周期（LME / 上期所）", weightPct: 28, liveValueText: pairText("LME", copperLme, 0, "", "吨", "SHFE", copperShfe, 0, "", "吨"), statusTag: s2.0, tone: s2.1, mechanism: "显性库存持续去化反映矿端紧缺与现货升水，极易触发逼仓弹性；高库存则压制上行节奏。", linkedAssetId: "copperLme"),
                    IndexDriverFactor(id: "dxy", name: "美元指数 DXY 与金融定价", weightPct: 22, liveValueText: fmtOpt(dxy, digits: 2, prefix: "DXY "), statusTag: s3.0, tone: s3.1, mechanism: "国际铜价以美元计价，美元走弱降低非美买家采购成本并吸引宏观资金做多工业金属。", linkedAssetId: "dxy"),
                    IndexDriverFactor(id: "cg", name: "全球增长通胀预期与 AI 电网开支", weightPct: 16, liveValueText: pairText("铜金比", cgRatio, 2, "", "", "通胀", be, 2, "", "%"), statusTag: s4.0, tone: s4.1, mechanism: "全球再通胀预期与新能源/AI 算力电网资本开支共同拓宽铜的中长期需求天花板。", linkedAssetId: "copperGoldRatio")
                ]
            )

        case .copperLme:
            let s1 = evalStatus(copper) { _ in ("随价差交仓/提货", 0) }
            let s2 = evalStatus(pmi) { $0 >= 50 ? ("中国进口促去库", -1) : ("弱需求易累库", 1) }
            let s3 = evalStatus(cgRatio) { _ in ("映射全球供需", 0) }
            let s4 = evalStatus(us10) { $0 >= 4.2 ? ("高息抑渠道囤货", 0) : ("低息利于补库", -1) }
            return makeReport(
                name: name, category: "海外工业金属显性库存",
                summary: "受「国际铜价与内外盘套利比价（36%）」及「中国制造业进口拉动（26%）」影响最大；持续去库通常预示海外现货偏紧。",
                selfId: k,
                factors: [
                    IndexDriverFactor(id: "copper", name: "国际铜价与期限升贴水结构", weightPct: 36, liveValueText: fmtOpt(copper, digits: 0, prefix: "COMEX铜 $", suffix: "/t"), statusTag: s1.0, tone: s1.1, mechanism: "期货贴水（Backwardation）吸引货源交仓至 LME 显性库，现货紧俏则加速下游提货出库。", linkedAssetId: "copper"),
                    IndexDriverFactor(id: "shfe", name: "中国旺季需求与上期所库存联动", weightPct: 26, liveValueText: pairText("SHFE", copperShfe, 0, "", "吨", "PMI", pmi, 1, "", ""), statusTag: s2.0, tone: s2.1, mechanism: "国内旺季去库且进口窗口打开时，会持续抽离海外 LME 显性库存，形成全球共振去库。", linkedAssetId: "copperShfe"),
                    IndexDriverFactor(id: "demand", name: "全球制造业资本开支与电网周期", weightPct: 22, liveValueText: pairText("铜金比", cgRatio, 2, "", "", "CLI", cli, 1, "", ""), statusTag: s3.0, tone: s3.1, mechanism: "欧美与亚洲工业补库和能源转型电网投资决定精炼铜表观消费增速。", linkedAssetId: "copperGoldRatio"),
                    IndexDriverFactor(id: "rate", name: "美元利率与仓储融资成本", weightPct: 16, liveValueText: pairText("美债10Y", us10, 2, "", "%", "DXY", dxy, 1, "", ""), statusTag: s4.0, tone: s4.1, mechanism: "高美元融资利率抬升贸易商持货成本，倾向压缩隐性囤货并影响显性库存显露节奏。", linkedAssetId: "us10")
                ]
            )

        case .copperShfe:
            let s1 = evalStatus(pmi) { $0 >= 50 ? ("旺季排产促去库", -1) : ("内需偏弱易累库", 1) }
            let s2 = evalStatus(copper) { _ in ("铜价影响下游拿货", 0) }
            let s3 = evalStatus(copperLme) { _ in ("沪伦比价调拨", 0) }
            let s4 = evalStatus(cnh) { $0 >= 7.2 ? ("弱汇率抬进口成本", -1) : ("汇率平稳", 0) }
            return makeReport(
                name: name, category: "国内工业金属显性库存",
                summary: "受「国内制造业与电网旺季排产（36%）」及「铜价高低对下游拿货节奏的影响（28%）」主导，直接刻画国内实体铜供需冷暖。",
                selfId: k,
                factors: [
                    IndexDriverFactor(id: "china", name: "国内制造业与电网旺季需求", weightPct: 36, liveValueText: pairText("中国PMI", pmi, 1, "", "", "CLI", cli, 1, "", ""), statusTag: s1.0, tone: s1.1, mechanism: "国内铜杆、电力电缆、家电与新能源车排产节奏直接决定上期所季节性去库速度。", linkedAssetId: "cli"),
                    IndexDriverFactor(id: "copper", name: "铜价波动与下游补库意愿", weightPct: 28, liveValueText: fmtOpt(copper, digits: 0, prefix: "COMEX铜 $", suffix: "/t"), statusTag: s2.0, tone: s2.1, mechanism: "铜价急涨阶段常抑制加工企业采购导致短期累库，价格回落则刺激刚需逢低提货去库。", linkedAssetId: "copper"),
                    IndexDriverFactor(id: "lme", name: "海外 LME 库存与沪伦比价", weightPct: 20, liveValueText: fmtOpt(copperLme, digits: 0, prefix: "LME ", suffix: " 吨"), statusTag: s3.0, tone: s3.1, mechanism: "沪伦比价决定进口盈利或出口交仓方向，上期所与 LME 库存常呈跨市调拨联动。", linkedAssetId: "copperLme"),
                    IndexDriverFactor(id: "cnh", name: "人民币汇率与进口完税成本", weightPct: 16, liveValueText: fmtOpt(cnh, digits: 4, prefix: "CNH "), statusTag: s4.0, tone: s4.1, mechanism: "人民币汇率波动影响精炼铜与铜精矿进口成本，间接牵引国内冶炼厂交仓与现货流向。", linkedAssetId: "usdcnh")
                ]
            )

        case .goldReserve:
            let s1 = evalStatus(debt) { $0 >= 35 ? ("多元化长期驱动", 1) : ("常态配置", 0) }
            let s2 = evalStatus(gold) { _ in ("市值随金价重估", 1) }
            let s3 = evalStatus(dxy) { $0 >= 102 ? ("强化外储安全垫", 1) : ("温和配置", 0) }
            let s4 = evalStatus(tips) { $0 <= 2.0 ? ("机会成本下降", 1) : ("高美债票息权衡", 0) }
            return makeReport(
                name: name, category: "国家外汇储备结构配置",
                summary: "受「美国主权债务扩张与外储多元化（36%）」及「国际金价估值与节奏（26%）」影响最大，核心体现央行长期战略底仓与信用背书逻辑。",
                selfId: k,
                factors: [
                    IndexDriverFactor(id: "debt", name: "美国主权债务扩张与外储多元化", weightPct: 36, liveValueText: fmtOpt(debt, digits: 2, prefix: "美债 $", suffix: "T"), statusTag: s1.0, tone: s1.1, mechanism: "美债规模攀升与地缘金融风险推动全球央行系统性增配黄金，分散单一主权货币信用敞口。", linkedAssetId: "debt"),
                    IndexDriverFactor(id: "gold", name: "国际金价水位与储备市值重估", weightPct: 26, liveValueText: fmtOpt(gold, digits: 0, prefix: "COMEX黄金 $"), statusTag: s2.0, tone: s2.1, mechanism: "央行虽以长期战略配置为主，但金价波动既直接改变黄金储备美元市值，也会影响月度增持节奏。", linkedAssetId: "gold"),
                    IndexDriverFactor(id: "dxy", name: "美元信用与人民币国际化背书", weightPct: 22, liveValueText: pairText("DXY", dxy, 1, "", "", "CNH", cnh, 3, "", ""), statusTag: s3.0, tone: s3.1, mechanism: "提升黄金在官方储备中的比重有助于夯实本币国际信用底座，降低外部汇率与制裁扰动。", linkedAssetId: "dxy"),
                    IndexDriverFactor(id: "tips", name: "美债实际收益与资产再平衡", weightPct: 16, liveValueText: pairText("美债10Y", us10, 2, "", "%", "TIPS", tips, 2, "", "%"), statusTag: s4.0, tone: s4.1, mechanism: "外汇储备管理需在美债票息收益与黄金长期保值安全之间进行跨周期动态平衡。", linkedAssetId: "realYield")
                ]
            )

        // MARK: 5. 加密资产与海外权益（美股 / 欧洲 / 印度 / 港股离岸）

        case .btc:
            let s1 = evalStatus(gli) { $0 >= 50 ? ("流动性顺风", 1) : ("抽水逆风", -1) }
            let s2 = evalStatus(tips) { $0 <= 2.0 ? ("宽松友好", 1) : ("高实息压制", -1) }
            let s3 = evalStatus(vix) { $0 < 18 ? ("低波风偏顺风", 1) : ($0 >= 24 ? ("恐慌抛压", -1) : ("中性", 0)) }
            let s4 = evalStatus(dxy) { $0 <= 102 ? ("弱美元顺风", 1) : ("强美元牵制", -1) }
            return makeReport(
                name: name, category: "7×24 全球高弹性加密资产",
                summary: "受「美元净流动性与 GLI（38%）」及「美债 10Y 实际利率 TIPS（26%）」影响最大，是全球过剩美元流动性最敏锐的前沿晴雨表。",
                selfId: k,
                factors: [
                    IndexDriverFactor(id: "netLiq", name: "美元净流动性与 GLI（全球水龙头）", weightPct: 38, liveValueText: pairText("净流动性", netLiq, 2, "$", "T", "GLI", gli, 1, "", ""), statusTag: s1.0, tone: s1.1, mechanism: "比特币无传统现金流估值锚，对 Fed−TGA−RRP 全球过剩美元流动性极度敏感，常领先科技股拐头。", linkedAssetId: "netLiq"),
                    IndexDriverFactor(id: "tips", name: "美债 10Y TIPS 与美联储利率周期", weightPct: 26, liveValueText: pairText("TIPS", tips, 2, "", "%", "Fed", fedRate, 2, "", "%"), statusTag: s2.0, tone: s2.1, mechanism: "实际利率下行降低无息资产机会成本并刺激现货 ETF 资金净流入，高实息则压制投机风险偏好。", linkedAssetId: "realYield"),
                    IndexDriverFactor(id: "nasdaq", name: "纳斯达克 100 与全球风险偏好（VIX）", weightPct: 20, liveValueText: fmtOpt(vix, digits: 1, prefix: "VIX "), statusTag: s3.0, tone: s3.1, mechanism: "机构化与 ETF 普及后比特币与纳指风险偏好高度共振，低 VIX 时期更易承接趋势性增量买盘。", linkedAssetId: "nasdaq"),
                    IndexDriverFactor(id: "dxy", name: "美元指数 DXY 与主权信用对冲", weightPct: 16, liveValueText: pairText("DXY", dxy, 1, "", "", "美债", debt, 1, "$", "T"), statusTag: s4.0, tone: s4.1, mechanism: "美元走弱叠加美国高主权债务背景，会强化比特币“数字黄金”与抗法币稀释配置逻辑。", linkedAssetId: "dxy")
                ]
            )

        case .usEquity:
            let s1 = evalStatus(gli) { $0 >= 50 ? ("流动性顺风", 1) : ("抽水逆风", -1) }
            let s2 = evalStatus(tips) { $0 <= 2.1 ? ("温和可控", 1) : ("高压贴现", -1) }
            let s3 = evalStatus(vix) { $0 < 18 ? ("低波风险偏好", 1) : ($0 >= 24 ? ("恐慌警戒", -1) : ("中性", 0)) }
            let s4 = evalStatus(dxy) { $0 <= 103 ? ("有利汇兑", 1) : ("汇兑逆风", -1) }
            return makeReport(
                name: name, category: "美股核心权益基准",
                summary: "受「美元净流动性与 GLI（36%）」及「美债 10Y 实际利率 TIPS（30%）」影响最大，属于典型的全球美元水龙头与盈利回购资产。",
                selfId: k,
                factors: [
                    IndexDriverFactor(id: "netLiq", name: "美元净流动性（Fed−TGA−RRP）", weightPct: 36, liveValueText: pairText("净流动性", netLiq, 2, "$", "T", "GLI", gli, 1, "", ""), statusTag: s1.0, tone: s1.1, mechanism: "华尔街核心水龙头：美联储资产负债表与财政部 TGA 释放直接推升美股风险偏好与估值上限。", linkedAssetId: "netLiq"),
                    IndexDriverFactor(id: "tips", name: "美债 10Y TIPS 与美联储利率路径", weightPct: 30, liveValueText: fmtOpt(tips, digits: 2, prefix: "TIPS ", suffix: "%"), statusTag: s2.0, tone: s2.1, mechanism: "10Y 实际利率突破 2.5%+ 将显著抬升科技巨头远期现金流折现门槛，压制估值扩张。", linkedAssetId: "realYield"),
                    IndexDriverFactor(id: "vix", name: "VIX 波动率与高收益信用债 HYG", weightPct: 18, liveValueText: pairText("VIX", vix, 1, "", "", "HYG", hyg, 2, "$", ""), statusTag: s3.0, tone: s3.1, mechanism: "低 VIX 叠加 HYG 信用利差稳定说明企业融资顺畅无违约风险，利于被动资金与回购持续推升。", linkedAssetId: "vix"),
                    IndexDriverFactor(id: "dxy", name: "美元指数 DXY 与跨国盈利折算", weightPct: 16, liveValueText: fmtOpt(dxy, digits: 1, prefix: "DXY "), statusTag: s4.0, tone: s4.1, mechanism: "标普与纳指科技巨头大量营收来自海外，过强美元会拖累美元口径 EPS 折算增速。", linkedAssetId: "dxy")
                ]
            )

        case .europeEquity:
            let s1 = evalStatus(gli) { $0 >= 50 ? ("宽松顺风", 1) : ("高利率牵制", -1) }
            let s2 = evalStatus(eurusd) { $0 <= 1.09 ? ("偏弱欧元利出口", 1) : ("强欧元压汇兑", -1) }
            let s3 = evalStatus(brent) { $0 <= 78 ? ("能源成本缓和", 1) : ($0 >= 88 ? ("高能源成本承压", -1) : ("中性", 0)) }
            let s4 = evalStatus(vix) { $0 < 18 ? ("全球风偏平稳", 1) : ($0 >= 24 ? ("风险回避", -1) : ("中性", 0)) }
            return makeReport(
                name: name, category: "欧洲发达市场出口权益",
                summary: "受「欧美利率与全球流动性 GLI（34%）」「欧元汇率出口竞争力（26%）」及「欧洲能源成本与工业周期（22%）」主导。",
                selfId: k,
                factors: [
                    IndexDriverFactor(id: "rates", name: "全球流动性 GLI 与欧美利率周期", weightPct: 34, liveValueText: pairText("GLI", gli, 1, "", "", "美债10Y", us10, 2, "", "%"), statusTag: s1.0, tone: s1.1, mechanism: "欧央行与美联储的货币宽松节奏直接决定欧洲蓝筹估值折现率与外资配置意愿。", linkedAssetId: "us10"),
                    IndexDriverFactor(id: "eur", name: "欧元/美元汇率与出口盈利", weightPct: 26, liveValueText: fmtOpt(eurusd, digits: 4, prefix: "EUR/USD "), statusTag: s2.0, tone: s2.1, mechanism: "德国 DAX 工业、汽车与化工龙头高度依赖全球出口，温和偏弱的欧元显著增厚海外营收折算。", linkedAssetId: "eurusd"),
                    IndexDriverFactor(id: "energy", name: "欧洲能源成本与全球工业景气", weightPct: 22, liveValueText: pairText("布油", brent, 2, "$", "", "铜", copper, 0, "$", "/t"), statusTag: s3.0, tone: s3.1, mechanism: "欧洲制造业对油气成本与中美工业补库极为敏感，能源回落叠加全球制造扩张最利好盈利修复。", linkedAssetId: "brent"),
                    IndexDriverFactor(id: "vix", name: "全球风险偏好与美股联动", weightPct: 18, liveValueText: pairText("VIX", vix, 1, "", "", "标普500", sp500, 0, "", ""), statusTag: s4.0, tone: s4.1, mechanism: "跨国权益资金以美股风偏为锚，低波环境下欧美成熟股市往往呈现高度正向联动。", linkedAssetId: "usINX")
                ]
            )

        case .indiaEquity:
            let s1 = evalStatus(dxy) { $0 <= 101 ? ("弱美元利好外资", 1) : ($0 >= 103 ? ("强美元抽离外资", -1) : ("中性", 0)) }
            let s2 = evalStatus(brent) { $0 <= 78 ? ("低油价强顺风", 1) : ($0 >= 88 ? ("高油价增逆差", -1) : ("温和", 0)) }
            let s3 = evalStatus(tips) { $0 <= 2.0 ? ("估值压力可控", 1) : ("高实息压估值", -1) }
            let s4 = evalStatus(vix) { $0 < 18 ? ("风偏友好", 1) : ($0 >= 24 ? ("避险撤离", -1) : ("中性", 0)) }
            return makeReport(
                name: name, category: "高成长新兴市场权益",
                summary: "受「美元指数与外资新兴市场流向（34%）」及「国际原油输入性成本（26%）」影响最大；高估值特征使其对美债实际利率亦高度敏感。",
                selfId: k,
                factors: [
                    IndexDriverFactor(id: "dxy", name: "美元指数 DXY 与外资流向", weightPct: 34, liveValueText: pairText("DXY", dxy, 1, "", "", "GLI", gli, 1, "", ""), statusTag: s1.0, tone: s1.1, mechanism: "强美元常引发国际资金从新兴市场回流美元资产，美元走弱则显著改善印度卢比与外资净流入。", linkedAssetId: "dxy"),
                    IndexDriverFactor(id: "brent", name: "国际原油价格与输入性通胀", weightPct: 26, liveValueText: pairText("布油", brent, 2, "$", "", "WTI", oil, 2, "$", ""), statusTag: s2.0, tone: s2.1, mechanism: "印度是原油净进口大国，油价低位显著减轻贸易逆差与通胀压力，为印度央行货币政策留出空间。", linkedAssetId: "brent"),
                    IndexDriverFactor(id: "tips", name: "美债 10Y 实际利率与估值约束", weightPct: 22, liveValueText: pairText("TIPS", tips, 2, "", "%", "美债10Y", us10, 2, "", "%"), statusTag: s3.0, tone: s3.1, mechanism: "印度股市长期估值中枢偏贵，美债实际利率抬升会直接压缩高成长新兴市场的估值溢价。", linkedAssetId: "realYield"),
                    IndexDriverFactor(id: "vix", name: "全球风险偏好与供应链景气", weightPct: 18, liveValueText: fmtOpt(vix, digits: 1, prefix: "VIX "), statusTag: s4.0, tone: s4.1, mechanism: "全球低波风险偏好叠加制造业转移投资预期，是支撑新兴市场高增速定价的重要外部条件。", linkedAssetId: "vix")
                ]
            )

        case .hkOffshoreCN:
            let s1: (String, Int) = {
                guard let g = gli, let t = tips else { return ("数据待同步", 0) }
                return (g >= 50 && t < 2.2) ? ("离岸顺风", 1) : ("分母承压", -1)
            }()
            let s2 = evalStatus(sb20) { $0 >= 150 ? ("内资强承接", 1) : ($0 >= 0 ? ("温和流入", 0) : ("净流出", -1)) }
            let s3 = evalStatus(dxy) { $0 <= 102 ? ("汇兑顺风", 1) : ("强美元压制", -1) }
            let s4 = evalStatus(cli) { $0 >= 52 ? ("基本面托底", 1) : ("温和修复", 0) }
            let sbLink = (k == "hkhsi") ? "hkHSTECH" : "hkHSI"
            return makeReport(
                name: name, category: "港股与离岸中国资产",
                summary: "受「全球美元流动性 GLI & 美债 TIPS（36%）」与「南向港股通资金净流入（26%）」双轮影响最大（分子看中国、分母看美国）。",
                selfId: k,
                factors: [
                    IndexDriverFactor(id: "tips", name: "全球美元流动性 GLI 与 10Y TIPS", weightPct: 36, liveValueText: pairText("GLI", gli, 1, "", "", "TIPS", tips, 2, "", "%"), statusTag: s1.0, tone: s1.1, mechanism: "港股实行联系汇率制，外资定价分母直接绑定美债实际利率与美元全球流动性！", linkedAssetId: "realYield"),
                    IndexDriverFactor(id: "sb", name: "南向港股通 20 日净流入", weightPct: 26, liveValueText: sb20.map { fsigned($0, digits: 0, suffix: " 亿HKD") } ?? "暂无实时数据", statusTag: s2.0, tone: s2.1, mechanism: "南向资金已成为港股核心边际定价力量，持续大幅净买入显著封杀离岸资产下行空间。", linkedAssetId: sbLink),
                    IndexDriverFactor(id: "cnh", name: "离岸人民币汇率与美元指数", weightPct: 20, liveValueText: pairText("CNH", cnh, 4, "", "", "DXY", dxy, 1, "", ""), statusTag: s3.0, tone: s3.1, mechanism: "离岸中资企业盈利以人民币计价、港币/美元交易，汇率企稳升值直接触发外资回流。", linkedAssetId: "usdcnh"),
                    IndexDriverFactor(id: "cli", name: "中国内需盈利与互联网回购", weightPct: 18, liveValueText: pairText("CLI", cli, 1, "", "", "PMI", pmi, 1, "", ""), statusTag: s4.0, tone: s4.1, mechanism: "国内宏观景气修复与头部互联网/央国企高额回购分红构成分子端盈利底。", linkedAssetId: "cli")
                ]
            )

        // MARK: 6. A 股宽基与细分行业策略

        case .aShareSmallCap:
            let s1 = evalStatus(turnYi) { $0 >= 13000 ? ("强顺风", 1) : ($0 >= 9000 ? ("中性", 0) : ("缩量逆风", -1)) }
            let s2 = evalStatus(cli) { $0 >= 52 ? ("宽松顺风", 1) : ("偏紧承压", -1) }
            let s3 = evalStatus(marginYi) { $0 >= 18000 ? ("活跃顺风", 1) : ("中性", 0) }
            let s4 = evalStatus(erp) { $0 >= 5.5 ? ("底部安全垫", 1) : ("中性", 0) }
            return makeReport(
                name: name, category: "A 股小微盘高弹性宽基",
                summary: "受「两市成交额与小微盘流动性（38%）」及「中国流动性 CLI（26%）」影响最大，属于典型活跃流动性与风险偏好驱动型指数。",
                selfId: k,
                factors: [
                    IndexDriverFactor(id: "turn", name: "两市成交额与小微盘流动性", weightPct: 38, liveValueText: fmtOpt(turnYi, digits: 0, suffix: " 亿元"), statusTag: s1.0, tone: s1.1, mechanism: "小微盘与北证 50 弹性极度依赖活跃增量成交额与量化/活跃资金流动性，放量万亿以上时超额收益最显著。", linkedAssetId: "sh000001"),
                    IndexDriverFactor(id: "cli", name: "中国货币流动性 CLI", weightPct: 26, liveValueText: fmtOpt(cli, digits: 1, suffix: " 分"), statusTag: s2.0, tone: s2.1, mechanism: "国内广义流动性（M1/M2 与利率）决定小盘估值扩张上限与题材持续性。", linkedAssetId: "cli"),
                    IndexDriverFactor(id: "margin", name: "两融杠杆风险偏好", weightPct: 20, liveValueText: fmtOpt(marginYi, digits: 0, suffix: " 亿"), statusTag: s3.0, tone: s3.1, mechanism: "高风偏杠杆资金是专精特新与中小盘主题行情的直接推手。", linkedAssetId: "margin"),
                    IndexDriverFactor(id: "erp", name: "A 股整体股债性价比 ERP", weightPct: 16, liveValueText: fmtOpt(erp, digits: 2, suffix: "%"), statusTag: s4.0, tone: s4.1, mechanism: "全市场 ERP 处高位时跌无可跌，小盘高弹性品种往往率先爆发估值修复。", linkedAssetId: "hs300Erp")
                ]
            )

        case .aShareBroker:
            let s1 = evalStatus(turnYi) { $0 >= 13000 ? ("业绩爆发", 1) : ($0 >= 9500 ? ("稳健", 0) : ("低迷逆风", -1)) }
            let s2 = evalStatus(marginYi) { $0 >= 18000 ? ("顺风", 1) : ("中性", 0) }
            let s3 = evalStatus(cli) { $0 >= 52 ? ("顺风", 1) : ("偏紧", -1) }
            let s4 = evalStatus(erp) { $0 >= 5.5 ? ("高赔率", 1) : ("中性", 0) }
            return makeReport(
                name: name, category: "A 股强周期非银行业",
                summary: "受「A 股两市日成交额（45%）」与「两融杠杆规模（25%）」影响最大，成交量持续放大即是最强右侧信号。",
                selfId: k,
                factors: [
                    IndexDriverFactor(id: "turn", name: "A 股两市日成交额", weightPct: 45, liveValueText: fmtOpt(turnYi, digits: 0, suffix: " 亿"), statusTag: s1.0, tone: s1.1, mechanism: "经纪佣金与两融利息直接挂钩两市成交量，是券商盈利与估值的第一核心命门。", linkedAssetId: "sh000001"),
                    IndexDriverFactor(id: "margin", name: "融资融券杠杆规模", weightPct: 25, liveValueText: fmtOpt(marginYi, digits: 0, suffix: " 亿"), statusTag: s2.0, tone: s2.1, mechanism: "两融余额扩张直接增厚券商信用业务净收入，并放大市场贝塔情绪。", linkedAssetId: "margin"),
                    IndexDriverFactor(id: "cli", name: "中国流动性 CLI 与资本市场政策", weightPct: 18, liveValueText: fmtOpt(cli, digits: 1, suffix: " 分"), statusTag: s3.0, tone: s3.1, mechanism: "降准降息与资本市场并购重组政策往往成为券商脉冲行情的催化剂。", linkedAssetId: "cli"),
                    IndexDriverFactor(id: "hs300", name: "权益牛熊趋势与自营弹性", weightPct: 12, liveValueText: fmtOpt(erp, digits: 2, prefix: "ERP ", suffix: "%"), statusTag: s4.0, tone: s4.1, mechanism: "市场转牛时券商自营权益投资收益成倍放大，呈现极强戴维斯双击。", linkedAssetId: "hs300")
                ]
            )

        case .aShareRealEstate:
            let s1 = evalStatus(cn10) { $0 <= 2.0 ? ("低利率减负顺风", 1) : ("高利率承压", -1) }
            let s2 = evalStatus(cli) { $0 >= 52 ? ("流动性改善", 1) : ("信用偏紧", -1) }
            let s3 = evalStatus(pmi) { $0 >= 50 ? ("内需企稳", 1) : ("销售待修复", -1) }
            let s4 = evalStatus(erp) { $0 >= 5.5 ? ("低位赔率保护", 1) : ("中性", 0) }
            return makeReport(
                name: name, category: "A 股强政策与信用周期地产",
                summary: "受「房贷与无风险利率（LPR / 中债 10Y，38%）」及「中国宽信用与 M1 活化度（28%）」影响最大，强依赖政策与销售拐点驱动 PB 修复。",
                selfId: k,
                factors: [
                    IndexDriverFactor(id: "rate", name: "国内房贷利率与中债 10Y（LPR）", weightPct: 38, liveValueText: pairText("LPR5Y", lpr5y, 2, "", "%", "中债10Y", cn10, 2, "", "%"), statusTag: s1.0, tone: s1.1, mechanism: "5 年期 LPR 与国债利率下行直接降低居民按揭月供压力与房企债务滚续成本。", linkedAssetId: "bondCn10"),
                    IndexDriverFactor(id: "cli", name: "广义信用与货币活化（CLI / M1）", weightPct: 28, liveValueText: pairText("CLI", cli, 1, "", "", "M1", m1, 1, "", "%"), statusTag: s2.0, tone: s2.1, mechanism: "M1 增速与居民中长期信贷回暖是二手及新房销售止跌回稳最领先的货币信号。", linkedAssetId: "cli"),
                    IndexDriverFactor(id: "policy", name: "内需景气与稳地产政策催化", weightPct: 20, liveValueText: fmtOpt(pmi, digits: 1, prefix: "PMI "), statusTag: s3.0, tone: s3.1, mechanism: "地产属强政策博弈板块，收储去库、融资白名单与核心城市限购松绑主导估值脉冲。", linkedAssetId: "hs300"),
                    IndexDriverFactor(id: "erp", name: "市场风险偏好与低 PB 弹性", weightPct: 14, liveValueText: pairText("ERP", erp, 2, "", "%", "成交", turnYi, 0, "", "亿"), statusTag: s4.0, tone: s4.1, mechanism: "盈利出清阶段 PE 失真，低 PB 叠加成交放量时更易出现政策驱动的估值修复行情。", linkedAssetId: "hs300Erp")
                ]
            )

        case .aShareCoal:
            let s1 = evalStatus(cn10) { $0 <= 2.2 ? ("低利率红利顺风", 1) : ("利率抬升承压", -1) }
            let s2 = evalStatus(pmi) { $0 >= 50 ? ("工业用电扩张", 1) : ("需求偏弱", -1) }
            let s3 = evalStatus(oil) { $0 >= 75 ? ("能源比价支撑", 1) : ("能源回落压制", -1) }
            let s4 = evalStatus(turnYi) { $0 < 12000 ? ("防御风格占优", 1) : ("成长资金分流", 0) }
            return makeReport(
                name: name, category: "高股息国内能源周期行业",
                summary: "受「中国 10Y 国债利率与高股息替代价值（34%）」及「国内工业用电与制造景气（28%）」影响最大，兼具资源周期与红利防御双重属性。",
                selfId: k,
                factors: [
                    IndexDriverFactor(id: "cn10", name: "中国 10Y 国债利率与高股息溢价", weightPct: 34, liveValueText: fmtOpt(cn10, digits: 2, prefix: "中债10Y ", suffix: "%"), statusTag: s1.0, tone: s1.1, mechanism: "煤炭龙头自由现金流充沛且分红率高，低利率时代受险资等红利长线资金持续增配。", linkedAssetId: "bondCn10"),
                    IndexDriverFactor(id: "pmi", name: "国内工业用电与制造业景气（PMI / PPI）", weightPct: 28, liveValueText: pairText("PMI", pmi, 1, "", "", "PPI", ppi, 1, "", "%"), statusTag: s2.0, tone: s2.1, mechanism: "动力煤与焦煤需求锚定国内火电负荷、钢铁冶炼与工业开工率，决定煤价中枢。", linkedAssetId: "cli"),
                    IndexDriverFactor(id: "oil", name: "国际能源价格比价联动（原油）", weightPct: 22, liveValueText: pairText("WTI", oil, 2, "$", "", "布油", brent, 2, "$", ""), statusTag: s3.0, tone: s3.1, mechanism: "国际油气与海运煤价高位运行从化工替代与进口成本端支撑国内煤价底部。", linkedAssetId: "oil"),
                    IndexDriverFactor(id: "style", name: "市场风格切换（红利防御 vs 成长）", weightPct: 16, liveValueText: fmtOpt(turnYi, digits: 0, prefix: "两市成交 ", suffix: " 亿"), statusTag: s4.0, tone: s4.1, mechanism: "存量震荡期高息煤炭防御优势显著，而在高风偏放量成长牛市中易出现阶段性分流。", linkedAssetId: "sh000922")
                ]
            )

        case .aShareNonFerrous:
            let s1 = evalStatus(copper) { $0 >= 9500 ? ("金属景气顺风", 1) : ("金属震荡", 0) }
            let s2 = evalStatus(dxy) { $0 <= 101 ? ("弱美元强顺风", 1) : ("强美元牵制", -1) }
            let s3 = evalStatus(pmi) { $0 >= 50 ? ("补库需求扩张", 1) : ("弱需求", -1) }
            let s4 = evalStatus(tips) { $0 <= 2.0 ? ("宽松重估顺风", 1) : ("高实息压制", -1) }
            return makeReport(
                name: name, category: "A 股顺周期金属资源行业",
                summary: "受「国际铜金金属价格周期（34%）」与「美元指数 DXY 全球定价（28%）」影响最大，兼受制造业补库与再通胀预期牵引。",
                selfId: k,
                factors: [
                    IndexDriverFactor(id: "metal", name: "国际铜金主力期货价格", weightPct: 34, liveValueText: pairText("铜", copper, 0, "$", "/t", "黄金", gold, 0, "$", ""), statusTag: s1.0, tone: s1.1, mechanism: "铜、金、铝等大宗金属价格直接决定矿企吨毛利与业绩弹性，是有色板块最硬核的盈利锚。", linkedAssetId: "copper"),
                    IndexDriverFactor(id: "dxy", name: "美元指数 DXY 全球定价", weightPct: 28, liveValueText: fmtOpt(dxy, digits: 2, prefix: "DXY "), statusTag: s2.0, tone: s2.1, mechanism: "国际有色金属以美元计价，美元走弱直接推升金属价格并催化资源龙头估值重估。", linkedAssetId: "dxy"),
                    IndexDriverFactor(id: "pmi", name: "全球与中国制造业补库（PMI / 铜金比）", weightPct: 22, liveValueText: pairText("中国PMI", pmi, 1, "", "", "铜金比", cgRatio, 2, "", ""), statusTag: s3.0, tone: s3.1, mechanism: "制造业补库、新能源电网与算力基建需求驱动工业金属量价齐升。", linkedAssetId: "copperGoldRatio"),
                    IndexDriverFactor(id: "tips", name: "美债 10Y 实际利率与通胀预期", weightPct: 16, liveValueText: pairText("TIPS", tips, 2, "", "%", "通胀", be, 2, "", "%"), statusTag: s4.0, tone: s4.1, mechanism: "实际利率回落叠加上游再通胀预期，常触发黄金与工业金属板块共振行情。", linkedAssetId: "realYield")
                ]
            )

        case .aShareNewEnergyEnv:
            let s1: (String, Int) = {
                guard let c = cli, let t = turnYi else { return ("数据待同步", 0) }
                return (c >= 52 && t >= 11000) ? ("充裕顺风", 1) : ("存量博弈", 0)
            }()
            let s2 = evalStatus(tips) { $0 <= 2.0 ? ("贴现顺风", 1) : ("高利率压估值", -1) }
            let s3 = evalStatus(pmi) { $0 >= 50 ? ("排产景气改善", 1) : ("产能消化中", 0) }
            let s4 = evalStatus(marginYi) { $0 >= 18000 ? ("成长风偏活跃", 1) : ("中性", 0) }
            return makeReport(
                name: name, category: "新能源与绿色制造赛道",
                summary: "受「中国流动性 CLI 与成长风险偏好（34%）」及「美债实际利率 TIPS（28%）」影响最大，同时高度依赖行业产能出清与排产景气拐点。",
                selfId: k,
                factors: [
                    IndexDriverFactor(id: "cli", name: "中国流动性 CLI 与两市成交", weightPct: 34, liveValueText: pairText("CLI", cli, 1, "", "", "成交", turnYi, 0, "", "亿"), statusTag: s1.0, tone: s1.1, mechanism: "新能源与环保设备属重资产成长赛道，需要国内宽松流动性与活跃成交支撑估值修复。", linkedAssetId: "cli"),
                    IndexDriverFactor(id: "tips", name: "美债 10Y TIPS 与海外融资利率", weightPct: 28, liveValueText: pairText("TIPS", tips, 2, "", "%", "GLI", gli, 0, "", ""), statusTag: s2.0, tone: s2.1, mechanism: "海外无风险利率下行既改善成长股折现分母，也直接降低全球光储与电车项目的融资成本。", linkedAssetId: "realYield"),
                    IndexDriverFactor(id: "cycle", name: "制造业排产景气与上游材料（PMI / 铜）", weightPct: 20, liveValueText: pairText("PMI", pmi, 1, "", "", "铜", copper, 0, "$", "/t"), statusTag: s3.0, tone: s3.1, mechanism: "电池、整车与电力设备盈利高度受制于产能供给侧出清、渗透率及上游金属材料价格。", linkedAssetId: "copper"),
                    IndexDriverFactor(id: "margin", name: "两融风险偏好与创业板联动", weightPct: 18, liveValueText: fmtOpt(marginYi, digits: 0, prefix: "两融 ", suffix: " 亿"), statusTag: s4.0, tone: s4.1, mechanism: "与创业板指高度共振，供给侧反内卷政策与高风偏杠杆资金常共同催化左侧反转。", linkedAssetId: "margin")
                ]
            )

        case .aShareDividendBank:
            let s1 = evalStatus(cn10) { $0 <= 2.2 ? ("低利率强顺风", 1) : ("利率抬升承压", -1) }
            let s2 = evalStatus(cn10) { $0 <= 2.2 ? ("高利差保护", 1) : ("中性", 0) }
            let s3 = evalStatus(pmi) { $0 < 50.5 ? ("防御占优", 1) : ("成长分流", 0) }
            let s4 = evalStatus(cli) { $0 >= 50 ? ("友好", 1) : ("中性", 0) }
            return makeReport(
                name: name, category: "红利高股息防御策略",
                summary: "受「中国 10Y 无风险国债利率（40%）」与「股息率相对国债超额利差（25%）」影响最大，利率下行与弱复苏期防御属性最突出。",
                selfId: k,
                factors: [
                    IndexDriverFactor(id: "cn10", name: "中国 10Y 无风险国债利率", weightPct: 40, liveValueText: fmtOpt(cn10, digits: 2, suffix: "%"), statusTag: s1.0, tone: s1.1, mechanism: "高股息红利本质是“含权永续债”，中债 10Y 收益率越低，4%+ 股息的替代吸引力越强。", linkedAssetId: "bondCn10"),
                    IndexDriverFactor(id: "erp", name: "股息率相对国债超额利差", weightPct: 25, liveValueText: pairText("中债10Y", cn10, 2, "", "%", "ERP", erp, 2, "", "%"), statusTag: s2.0, tone: s2.1, mechanism: "险资、社保等长线绝对收益资金紧盯股息率与国债利差，高利差构成坚实配置买盘底。", linkedAssetId: "hs300Erp"),
                    IndexDriverFactor(id: "pmi", name: "宏观风险偏好（逆向防御）", weightPct: 20, liveValueText: fmtOpt(pmi, digits: 1, prefix: "PMI "), statusTag: s3.0, tone: s3.1, mechanism: "经济弱复苏或市场避险期红利超额显著；高风偏全面牛市阶段则可能阶段性跑输弹性成长。", linkedAssetId: "sh000001"),
                    IndexDriverFactor(id: "cli", name: "国内宽货币流动性 CLI", weightPct: 15, liveValueText: fmtOpt(cli, digits: 1, suffix: " 分"), statusTag: s4.0, tone: s4.1, mechanism: "低资金成本推动银行理财与稳健配置资金持续增配低波红利与国有大行底座。", linkedAssetId: "cli")
                ]
            )

        case .aShareDefense:
            let s1: (String, Int) = {
                guard let c = cli, let t = turnYi else { return ("数据待同步", 0) }
                return (c >= 52 && t >= 11000) ? ("风偏充裕顺风", 1) : ("存量博弈", 0)
            }()
            let s2 = evalStatus(vix) { $0 >= 20 ? ("地缘/避险催化", 1) : ("事件常态", 0) }
            let s3 = evalStatus(marginYi) { $0 >= 18000 ? ("杠杆风偏活跃", 1) : ("中性", 0) }
            let s4 = evalStatus(tips) { $0 <= 2.0 ? ("贴现友好", 1) : ("高估值约束", -1) }
            return makeReport(
                name: name, category: "A 股国防军工成长赛道",
                summary: "受「国内流动性 CLI 与两市成交（34%）」及「地缘局势与国防订单周期（26%）」影响最大，属典型高弹性主题成长与事件驱动板块。",
                selfId: k,
                factors: [
                    IndexDriverFactor(id: "cli", name: "国内流动性 CLI 与市场成交活跃度", weightPct: 34, liveValueText: pairText("CLI", cli, 1, "", "", "成交", turnYi, 0, "", "亿"), statusTag: s1.0, tone: s1.1, mechanism: "军工板块估值弹性高、换手充分，放量与宽松国内流动性是趋势行情启动的首要前提。", linkedAssetId: "cli"),
                    IndexDriverFactor(id: "geopol", name: "地缘局势催化与国防预算周期", weightPct: 26, liveValueText: pairText("VIX", vix, 1, "", "", "黄金", gold, 0, "$", ""), statusTag: s2.0, tone: s2.1, mechanism: "国际地缘紧张度升级、军贸订单落地与五年规划装备采购节奏直接催化板块风险偏好与业绩预期。", linkedAssetId: "vix"),
                    IndexDriverFactor(id: "margin", name: "两融风险偏好与高贝塔资金", weightPct: 22, liveValueText: fmtOpt(marginYi, digits: 0, prefix: "两融 ", suffix: " 亿"), statusTag: s3.0, tone: s3.1, mechanism: "活跃杠杆资金与主题轮动资金是推动军工脉冲行情和估值扩张的重要边际力量。", linkedAssetId: "margin"),
                    IndexDriverFactor(id: "tips", name: "无风险贴现率与成长估值边界", weightPct: 18, liveValueText: pairText("TIPS", tips, 2, "", "%", "中债10Y", cn10, 2, "", "%"), statusTag: s4.0, tone: s4.1, mechanism: "军工长周期订单属性使其估值中枢偏高，利率下行更利于高 PE 成长资产维持估值溢价。", linkedAssetId: "realYield")
                ]
            )

        case .aShareTechGrowth:
            let s1 = evalStatus(tips) { $0 <= 2.0 ? ("贴现顺风", 1) : ("高利率杀估值", -1) }
            let s2: (String, Int) = {
                guard let c = cli, let t = turnYi else { return ("数据待同步", 0) }
                return (c >= 52 && t >= 11000) ? ("充裕顺风", 1) : ("存量博弈", 0)
            }()
            let s3 = evalStatus(gli) { $0 >= 50 ? ("景气共振", 1) : ("海外承压", -1) }
            let s4 = evalStatus(marginYi) { $0 >= 18000 ? ("风偏高涨", 1) : ("中性", 0) }
            return makeReport(
                name: name, category: "A 股科技与高弹性成长",
                summary: "受「美债 10Y 实际利率与全球流动性 GLI（32%）」及「国内流动性 CLI 与两市成交额（28%）」双分母影响最大，兼受海外 AI 产业链映射。",
                selfId: k,
                factors: [
                    IndexDriverFactor(id: "tips", name: "美债 10Y TIPS 实际利率与全球 GLI", weightPct: 32, liveValueText: pairText("TIPS", tips, 2, "", "%", "GLI", gli, 0, "", ""), statusTag: s1.0, tone: s1.1, mechanism: "高估值长久期成长股对无风险贴现率最敏感，TIPS 实际利率下行直接打开估值天花板。", linkedAssetId: "realYield"),
                    IndexDriverFactor(id: "cli", name: "中国流动性 CLI 与两市成交", weightPct: 28, liveValueText: pairText("CLI", cli, 1, "", "", "成交", turnYi, 0, "", "亿"), statusTag: s2.0, tone: s2.1, mechanism: "科技成长极需充裕成交量与国内宽松流动性支撑高换手与产业主题轮动。", linkedAssetId: "cli"),
                    IndexDriverFactor(id: "nasdaq", name: "全球 AI / 科技产业链映射", weightPct: 22, liveValueText: pairText("GLI", gli, 1, "", "", "VIX", vix, 1, "", ""), statusTag: s3.0, tone: s3.1, mechanism: "海外算力、半导体周期与纳指 100 趋势直接向 A 股硬科技链条传导景气与估值预期。", linkedAssetId: "nasdaq"),
                    IndexDriverFactor(id: "margin", name: "两融风险偏好与产业政策", weightPct: 18, liveValueText: fmtOpt(marginYi, digits: 0, prefix: "两融 ", suffix: " 亿"), statusTag: s4.0, tone: s4.1, mechanism: "自主可控、国产替代政策与高风偏杠杆资金共同决定阶段弹性上限。", linkedAssetId: "margin")
                ]
            )

        case .aShareConsumerMed:
            let s1 = evalStatus(pmi) { $0 >= 50 ? ("温和复苏", 1) : ("需求偏弱", -1) }
            let s2 = evalStatus(tips) { $0 <= 2.1 ? ("外资友好", 1) : ("折现压制", -1) }
            let s3 = evalStatus(cli) { $0 >= 52 ? ("宽松友好", 1) : ("中性", 0) }
            let s4 = evalStatus(erp) { $0 >= 5.5 ? ("高性价比", 1) : ("中性", 0) }
            let demandLive = [
                pmi.map { "PMI \(fnum($0, digits: 1))" },
                retailYoy.map { "社零 \(fnum($0, digits: 1))%" },
                cpi.map { "CPI \(fnum($0, digits: 1))%" }
            ].compactMap { $0 }.joined(separator: " · ")
            return makeReport(
                name: name, category: "消费与医药内需赛道",
                summary: "受「中国内需景气周期（34%）」与「美债实际利率/外资重仓流向（26%）」影响最大，盈利复苏与利率见顶共振时弹性最佳。",
                selfId: k,
                factors: [
                    IndexDriverFactor(id: "pmi", name: "中国内需景气（PMI / 社零 / CPI）", weightPct: 34, liveValueText: demandLive.isEmpty ? "暂无实时数据" : demandLive, statusTag: s1.0, tone: s1.1, mechanism: "居民收入预期、社零消费增速与温和 CPI 直接决定必选/可选消费及医疗服务盈利弹性。", linkedAssetId: "hs300"),
                    IndexDriverFactor(id: "tips", name: "美债实际利率与外资重仓流向", weightPct: 26, liveValueText: fmtOpt(tips, digits: 2, prefix: "TIPS ", suffix: "%"), statusTag: s2.0, tone: s2.1, mechanism: "白酒、家电与创新医药是外资传统核心重仓，美债长端利率下行触发全球长线资金回流增配。", linkedAssetId: "realYield"),
                    IndexDriverFactor(id: "cli", name: "国内流动性 CLI 与资金轮动", weightPct: 22, liveValueText: fmtOpt(cli, digits: 1, suffix: " 分"), statusTag: s3.0, tone: s3.1, mechanism: "国内宽松货币环境有助于核心消费医药资产估值向历史中枢修复。", linkedAssetId: "cli"),
                    IndexDriverFactor(id: "erp", name: "股债性价比 ERP 安全边际", weightPct: 18, liveValueText: fmtOpt(erp, digits: 2, prefix: "ERP ", suffix: "%"), statusTag: s4.0, tone: s4.1, mechanism: "高 ROE 消费医药跌至低分位叠加高 ERP 时，中长期赔率与分红护城河极具吸引力。", linkedAssetId: "hs300Erp")
                ]
            )

        case .aShareBroadCore:
            let s1 = evalStatus(cli) { $0 >= 52 ? ("宽松顺风", 1) : ("偏紧承压", -1) }
            let s2 = evalStatus(erp) { $0 >= 5.5 ? ("极高性价比", 1) : ($0 >= 4.5 ? ("中性", 0) : ("偏贵", -1)) }
            let s3: (String, Int) = {
                guard pmi != nil || turnYi != nil else { return ("数据待同步", 0) }
                let ok = (pmi ?? 0) >= 50 || (turnYi ?? 0) >= 12000
                return ok ? ("景气支撑", 1) : ("待修复", -1)
            }()
            let s4 = evalStatus(usCnSpread) { $0 >= -1.5 ? ("外部缓释", 1) : ("外部制约", -1) }
            let macroLink = (k == "hs300" || k == "sh000300") ? "margin" : "hs300"
            return makeReport(
                name: name, category: "A 股核心宽基指数",
                summary: "受「中国流动性 CLI（32%）」与「沪深 300 股债性价比 ERP（26%）」影响最大，呈现流动性与盈利周期双核驱动。",
                selfId: k,
                factors: [
                    IndexDriverFactor(id: "cli", name: "中国流动性 CLI（货币+信贷）", weightPct: 32, liveValueText: fmtOpt(cli, digits: 1, suffix: " 分"), statusTag: s1.0, tone: s1.1, mechanism: "国内 M1/M2 活化度、中债利率与宽基 ETF 增量申购构成 A 股核心宽基的定价主轴。", linkedAssetId: "cli"),
                    IndexDriverFactor(id: "erp", name: "沪深 300 股债性价比 ERP", weightPct: 26, liveValueText: fmtOpt(erp, digits: 2, suffix: "%"), statusTag: s2.0, tone: s2.1, mechanism: "盈利收益率减去中债 10Y 的超额风险溢价，精准刻画大盘中长期底部赔率。", linkedAssetId: "hs300Erp"),
                    IndexDriverFactor(id: "pmi", name: "国内宏观盈利周期（PMI / 成交）", weightPct: 24, liveValueText: pairText("PMI", pmi, 1, "", "", "成交", turnYi, 0, "", "亿"), statusTag: s3.0, tone: s3.1, mechanism: "制造业 PMI 扩张与两市成交放量直接驱动蓝筹企业盈利预期上修。", linkedAssetId: macroLink),
                    IndexDriverFactor(id: "cnh", name: "中美利差与人民币汇率", weightPct: 18, liveValueText: pairText("中美利差", usCnSpread, 2, "", "%", "CNH", cnh, 3, "", ""), statusTag: s4.0, tone: s4.1, mechanism: "强美元与中美利差深度倒挂制约外资回流与国内宽货币空间，汇率企稳则是重要顺风。", linkedAssetId: "usCnSpread")
                ]
            )

        case .globalMacroGeneric:
            let s1 = evalStatus(gli) { $0 >= 50 ? ("全球宽松", 1) : ("全球偏紧", -1) }
            let s2 = evalStatus(us10) { $0 <= 4.0 ? ("利率温和", 1) : ("高利率约束", -1) }
            let s3 = evalStatus(dxy) { $0 <= 101 ? ("弱美元顺风", 1) : ("强美元牵制", -1) }
            let s4 = evalStatus(vix) { $0 < 18 ? ("风险偏好平稳", 1) : ($0 >= 24 ? ("避险升温", -1) : ("中性", 0)) }
            return makeReport(
                name: name, category: "跨市场宏观指标",
                summary: "受「全球流动性 GLI（32%）」与「美债 10Y 无风险利率（28%）」影响最大，同时随美元周期与全球风险偏好波动。",
                selfId: k,
                factors: [
                    IndexDriverFactor(id: "gli", name: "全球流动性 GLI 与美元水位", weightPct: 32, liveValueText: pairText("GLI", gli, 1, "", "", "净流动性", netLiq, 2, "$", "T"), statusTag: s1.0, tone: s1.1, mechanism: "全球央行资产负债表与美元基础流动性决定跨市场资产定价总水位。", linkedAssetId: "gli"),
                    IndexDriverFactor(id: "us10", name: "美国 10Y 无风险基准利率", weightPct: 28, liveValueText: pairText("美债10Y", us10, 2, "", "%", "TIPS", tips, 2, "", "%"), statusTag: s2.0, tone: s2.1, mechanism: "10Y 美债与实际利率作为全球资产贴现之锚，主导大类资产估值波动。", linkedAssetId: "us10"),
                    IndexDriverFactor(id: "dxy", name: "美元指数 DXY 周期", weightPct: 22, liveValueText: fmtOpt(dxy, digits: 2, prefix: "DXY "), statusTag: s3.0, tone: s3.1, mechanism: "美元强弱通过跨境资本流动与计价效应传导至绝大多数国际金融资产。", linkedAssetId: "dxy"),
                    IndexDriverFactor(id: "vix", name: "全球风险偏好与波动率（VIX）", weightPct: 18, liveValueText: fmtOpt(vix, digits: 1, prefix: "VIX "), statusTag: s4.0, tone: s4.1, mechanism: "VIX 反映全球机构风险预算扩张或收缩节奏，决定顺周期与避险资产强弱切换。", linkedAssetId: "vix")
                ]
            )
        }
    }
}
