import Foundation

// MARK: - 观潮机构级指数估值与智能定投引擎（核心主流指数精准画像 × 多维估值温度 × 博格收益拆解 × 个性化定投作战方案）

enum IndexTopGroup: String, CaseIterable, Identifiable {
    case all = "全部"
    case broad = "宽基指数"
    case sector = "行业主题"
    case strategy = "红利策略"
    case overseas = "港股海外"

    var id: String { rawValue }
}

enum IndexAssetCategory: String, CaseIterable, Identifiable {
    case all = "全部"
    case broad = "宽基蓝筹"
    case tech = "科技成长"
    case consumerMed = "消费医药"
    case dividend = "红利价值"
    case cyclical = "周期金融"
    case hkOverseas = "港股出海"
    case global = "全球海外"

    var id: String { rawValue }

    var topGroup: IndexTopGroup {
        switch self {
        case .all: return .all
        case .broad: return .broad
        case .tech, .consumerMed, .cyclical: return .sector
        case .dividend: return .strategy
        case .hkOverseas, .global: return .overseas
        }
    }
}

enum ValuationMethod: String {
    case peErp = "PE-ERP 盈利收益率锚"
    case pbRoe = "PB-ROE 强周期锚"
    case divSpread = "高股息利差双锚"
    case growthPePb = "成长 PE+PB 双核锚"

    var shortName: String {
        switch self {
        case .peErp:      return "PE-ERP锚"
        case .pbRoe:      return "PB-ROE锚"
        case .divSpread:  return "股息利差锚"
        case .growthPePb: return "成长双核锚"
        }
    }

    var rationale: String {
        switch self {
        case .peErp:
            return "宽基盈利稳定、成分分散，最适合以市盈率分位叠加盈利收益率（1/PE）相对无风险国债的股债风险溢价（ERP）定价。"
        case .pbRoe:
            return "金融/地产/资源等强周期行业盈利波动极大（低谷期 PE 失真甚至亏损），必须以市净率 PB 分位结合 ROE 盈利修复能力为核心锚。"
        case .divSpread:
            return "高股息红利策略类似“含权永续债”，除 PE/PB 历史分位外，必须重点考量股息率相对 10 年期国债的现金流超额利差。"
        case .growthPePb:
            return "科技、医药与高景气消费成长赛道需平衡 PE 历史分位与 PB 安全边际，同时核验高 ROE 与估值回归空间，避免估值陷阱。"
        }
    }
}

enum RiskRateAnchor: String {
    case cn10y = "中债10Y"
    case us10y = "美债10Y"
    case hkBlend = "美中10Y双锚"
}

enum DCARiskProfile: String, CaseIterable, Identifiable {
    case conservative = "稳健保守"
    case balanced = "均衡标准"
    case aggressive = "积极进取"

    var id: String { rawValue }

    var multScale: Double {
        switch self {
        case .conservative: return 0.78
        case .balanced:     return 1.00
        case .aggressive:   return 1.25
        }
    }

    var maxSingleWeightPct: Double {
        switch self {
        case .conservative: return 15
        case .balanced:     return 25
        case .aggressive:   return 35
        }
    }
}

enum DCAFrequency: String, CaseIterable, Identifiable {
    case weekly = "每周"
    case biweekly = "双周"
    case monthly = "每月"

    var id: String { rawValue }

    var periodsPerMonth: Double {
        switch self {
        case .weekly:   return 52.0 / 12.0
        case .biweekly: return 26.0 / 12.0
        case .monthly:  return 1.0
        }
    }
}

enum DCATempStage: Int, CaseIterable, Identifiable {
    case freezing = 0    // < 15°
    case deepLow = 1     // 15 - 30°
    case mildLow = 2     // 30 - 45°
    case fair = 3        // 45 - 65°
    case elevated = 4    // 65 - 80°
    case overheated = 5  // >= 80°

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .freezing:   return "极寒冰点"
        case .deepLow:    return "深度低估"
        case .mildLow:    return "偏低配置"
        case .fair:       return "合理中枢"
        case .elevated:   return "偏高警戒"
        case .overheated: return "过热泡沫"
        }
    }

    var rangeText: String {
        switch self {
        case .freezing:   return "<15°"
        case .deepLow:    return "15°–30°"
        case .mildLow:    return "30°–45°"
        case .fair:       return "45°–65°"
        case .elevated:   return "65°–80°"
        case .overheated: return "≥80°"
        }
    }

    var baseMultiplier: Double {
        switch self {
        case .freezing:   return 2.2
        case .deepLow:    return 1.6
        case .mildLow:    return 1.2
        case .fair:       return 0.9
        case .elevated:   return 0.4
        case .overheated: return 0.0
        }
    }

    /// 语义色调：2=极绿, 1=绿, 0=金/中性, -1=橙/红警戒, -2=深红
    var tone: Int {
        switch self {
        case .freezing:   return 2
        case .deepLow:    return 1
        case .mildLow:    return 1
        case .fair:       return 0
        case .elevated:   return -1
        case .overheated: return -2
        }
    }

    static func from(temperature: Double) -> DCATempStage {
        if temperature < 15 { return .freezing }
        if temperature < 30 { return .deepLow }
        if temperature < 45 { return .mildLow }
        if temperature < 65 { return .fair }
        if temperature < 80 { return .elevated }
        return .overheated
    }
}

struct OTCIndexFundInfo: Identifiable, Hashable {
    var id: String { code }
    let code: String
    let name: String
    let tag: String
}

struct IndexValuationProfile {
    let code: String
    let category: IndexAssetCategory
    let method: ValuationMethod
    let riskAnchor: RiskRateAnchor
    let volatilityTier: String     // 低波 / 中波 / 高波 / 极高波
    let cycleNote: String          // 指数结构与盈利特征简评
    let etfCodes: [String]         // 核验过的场内 ETF 代码（100% 精准跟踪，绝不混入错配指数）
    let primaryEtfSymbol: String?  // 用于真实历史行情回测的主力 ETF symbol（如 sh510300）
    var otcFunds: [OTCIndexFundInfo] = []
}

struct ValuationBandStats {
    let metricName: String
    let sampleCount: Int
    let spanYears: Double
    let current: Double
    let mean: Double
    let stdDev: Double
    let zScore: Double
    let minVal: Double
    let maxVal: Double
    let p10: Double
    let p20: Double
    let p30: Double
    let p50: Double
    let p70: Double
    let p80: Double
    let p90: Double
    let upsideToMedianPct: Double
    let downsideToP15Pct: Double
    let riskRewardRatio: Double
}

struct BogleReturnDecomposition {
    let dividendYieldPct: Double
    let earningsGrowthPct: Double
    let valuationReversionPct: Double
    let totalExpectedPct: Double
    let retentionRatio: Double
    let reversionHorizonYears: Int
    let explanation: String
}

struct ValuationDimensionScore: Identifiable {
    let id: String
    let title: String
    let score: Int      // 0..100
    let tag: String
    let detail: String
}

struct DCADisciplineTier: Identifiable {
    let id: Int
    let stage: DCATempStage
    let tempRangeLabel: String
    let peTriggerText: String
    let pbTriggerText: String
    let multiplier: Double
    let actionTitle: String
    let actionDetail: String
    let takeProfitPct: Int
    let isCurrent: Bool
}

struct PersonalizedDCAPlan {
    let baseMonthlyBudget: Double
    let frequency: DCAFrequency
    let riskProfile: DCARiskProfile
    let recommendedMultiplier: Double
    let monthlySuggestedAmount: Double
    let perPeriodAmount: Double
    let annualProjectedBudget: Double
    let suggestedMaxWeightPct: Double
    let cashReserveSuggestionPct: Double
    let actionHeadline: String
    let executionChecklist: [String]
    let takeProfitPlan: String
    let riskAlerts: [String]
}

struct ComprehensiveValuationReport {
    let item: EvaItem
    let profile: IndexValuationProfile
    let temperature: Double             // 0..100 综合估值温度
    let stage: DCATempStage
    let hasPeDistortion: Bool           // PE <= 0 亏损或极端失真
    let divergenceAlert: String?        // PE vs PB 背离提示
    let riskFreeRate: Double
    let riskFreeLabel: String
    let liquidityScore: Double
    let liquidityLabel: String
    let earningsYield: Double           // 100 / PE
    let indexERP: Double                // earningsYield - riskFreeRate
    let divSpread: Double               // div - riskFreeRate
    let pbPerRoe: Double?               // PB / (ROE/10)，越低越具性价比
    let grahamNumberHint: String        // 格雷厄姆安全边际评估
    let bogle: BogleReturnDecomposition
    let peBand: ValuationBandStats?
    let pbBand: ValuationBandStats?
    let dimensions: [ValuationDimensionScore]
    let totalScore: Int                 // 0..100 综合投资吸引力评分
    let baseMultiplier: Double
    let dcaLabel: String
    let verdict: String
    let disciplineTiers: [DCADisciplineTier]
    let riskWarnings: [String]
}

struct MarketValuationPulse {
    let avgTemperature: Double
    let medianPePct: Double
    let freezingCount: Int
    let lowCount: Int
    let fairCount: Int
    let highCount: Int
    let marketStageLabel: String
    let marketAdvice: String
    let avgERP: Double
}

struct DCAPortfolioSlot: Identifiable {
    let id: String
    let roleTitle: String          // 核心宽基 / 红利防御 / 弹性成长 / 港股海外
    let roleSubtitle: String
    let report: ComprehensiveValuationReport
    let weightPct: Double          // 建议占比（合计 100%）
    let monthlyAmount: Double      // 按总预算折算的月投金额
    let reason: String
}

struct RecommendedDCAPortfolio {
    let totalMonthlyBudget: Double
    let slots: [DCAPortfolioSlot]
    let blendedTemp: Double
    let blendedExpectedReturn: Double
    let blendedDivYield: Double
    let cashBufferAdvice: String
}

// MARK: - 引擎主体

enum ValuationDCAEngine {

    // MARK: 1. 核心主流指数画像注册表（剔除冷门定制 Smart Beta，经 SQLite funds_cn 100% 核验主力 ETF）

    /// 剔除的蛋卷冷门/定制重复策略指数（与 baseline.json 及每日 CI 刷新保持一致）
    static let excludedCodes: Set<String> = [
        "SZ399550",   // 央视50
        "CSI931142",  // 东证竞争
        "SH000170",   // 50AH优选
        "CSI931157",  // 红利成长LV
        "CSI930740",  // 300红利LV
        "SPACEVCP",   // 标普价值
        "SPCQVCP",    // 标普质量
        "SZ399701",   // 基本面60
        "SZ399702",   // 基本面120
        "CSI930782",  // 500低波
        "SZ399812",   // 养老产业
        "HKHSSCNE",   // 新经济
        "HSFML25",    // 香港大盘
        "SPHCMSHP"    // 香港中小
    ]

    static func profile(for item: EvaItem) -> IndexValuationProfile {
        if let exact = profileRegistry[item.code.uppercased()] {
            return exact
        }
        // 兜底规则推导（适配未来新增指数）
        let n = item.name
        if n.contains("红利") || n.contains("价值") || n.contains("低波") || n.contains("基本面") {
            return IndexValuationProfile(code: item.code, category: .dividend, method: .divSpread, riskAnchor: .cn10y, volatilityTier: "低波", cycleNote: "高股息/价值风格指数，现金流回报占比高，宜结合股息率利差与 PB 分位评估。", etfCodes: [], primaryEtfSymbol: nil)
        }
        if n.contains("银行") || n.contains("地产") || n.contains("证券") || n.contains("煤炭") || n.contains("环保") {
            return IndexValuationProfile(code: item.code, category: .cyclical, method: .pbRoe, riskAnchor: .cn10y, volatilityTier: "高波", cycleNote: "周期/金融强相关性板块，盈利随宏观景气大幅波动，估值锚应以 PB-ROE 为主。", etfCodes: [], primaryEtfSymbol: nil)
        }
        if n.contains("恒生") || n.contains("香港") || n.contains("国企") || n.contains("中概") || n.contains("互联") || n.contains("新经济") {
            return IndexValuationProfile(code: item.code, category: .hkOverseas, method: .peErp, riskAnchor: .hkBlend, volatilityTier: "高波", cycleNote: "离岸中国资产，同时受美债无风险利率估值折现与中国盈利周期双重驱动。", etfCodes: [], primaryEtfSymbol: nil)
        }
        if n.contains("标普") || n.contains("纳指") || n.contains("德国") || n.contains("印度") {
            return IndexValuationProfile(code: item.code, category: .global, method: .peErp, riskAnchor: .us10y, volatilityTier: "中波", cycleNote: "海外发达/新兴市场核心基准，需锚定美债 10Y 利率并关注 QDII 场内溢价与汇率波动。", etfCodes: [], primaryEtfSymbol: nil)
        }
        if n.contains("医药") || n.contains("医疗") || n.contains("消费") || n.contains("食品") || n.contains("白酒") || n.contains("养老") {
            return IndexValuationProfile(code: item.code, category: .consumerMed, method: .growthPePb, riskAnchor: .cn10y, volatilityTier: "中波", cycleNote: "内需刚性与品牌护城河赛道，ROE 中枢较高，适合 PE 分位与盈利质量共振布局。", etfCodes: [], primaryEtfSymbol: nil)
        }
        if n.contains("科技") || n.contains("科创") || n.contains("创业") || n.contains("电子") || n.contains("信息") || n.contains("5G") || n.contains("TMT") || n.contains("新能源") || n.contains("传媒") || n.contains("军工") {
            return IndexValuationProfile(code: item.code, category: .tech, method: .growthPePb, riskAnchor: .cn10y, volatilityTier: "极高波", cycleNote: "高弹性成长赛道，景气周期与利率敏感度高，适合拉长定投周期并严格分批止盈。", etfCodes: [], primaryEtfSymbol: nil)
        }
        return IndexValuationProfile(code: item.code, category: .broad, method: .peErp, riskAnchor: .cn10y, volatilityTier: "中波", cycleNote: "核心宽基代表，适合作为长期权益底仓与核心定投压舱石。", etfCodes: [], primaryEtfSymbol: nil)
    }

    private static let profileRegistry: [String: IndexValuationProfile] = [
        // 1. 宽基蓝筹（18 只全主流 A 股核心宽基：上证/沪深300/中证A500/中证A50/上证50/深证成指/创业板/科创50/科创100/北证50/中证500/中证1000/中证2000/国证2000/深证100/上证180/中证100/国证A指）
        "SH000001": IndexValuationProfile(code: "SH000001", category: .broad, method: .peErp, riskAnchor: .cn10y, volatilityTier: "中波", cycleNote: "上交所全市场综合大盘晴雨表，银行/央国企/资源权重高，股息与低估值防御属性显著。", etfCodes: ["510760", "510210", "530060"], primaryEtfSymbol: "sh510210"),
        "SH000300": IndexValuationProfile(code: "SH000300", category: .broad, method: .peErp, riskAnchor: .cn10y, volatilityTier: "中波", cycleNote: "A 股核心 300 龙头压舱石，金融+消费+科技均衡覆盖，机构定价效率最高，最适合作为底仓核心定投。", etfCodes: ["510300", "510330", "510310", "159919"], primaryEtfSymbol: "sh510300"),
        "SH000510": IndexValuationProfile(code: "SH000510", category: .broad, method: .peErp, riskAnchor: .cn10y, volatilityTier: "中波", cycleNote: "新一代 A 股核心宽基标杆，按行业均衡精选 500 只细分龙头，新质生产力权重高于沪深 300。", etfCodes: ["563360", "159338", "512050"], primaryEtfSymbol: "sh563360"),
        "CSI930050": IndexValuationProfile(code: "CSI930050", category: .broad, method: .peErp, riskAnchor: .cn10y, volatilityTier: "中波", cycleNote: "跨沪深各行业精选 50 只核心龙头（中国版“漂亮50”），盈利质量与行业均衡度显著优于上证 50。", etfCodes: ["159595", "560350", "563080"], primaryEtfSymbol: "sz159595"),
        "SH000016": IndexValuationProfile(code: "SH000016", category: .broad, method: .peErp, riskAnchor: .cn10y, volatilityTier: "中波", cycleNote: "沪市超大盘 50 蓝筹，金融/白酒/央国企权重高，盈利韧性与分红率强，偏向价值蓝筹风格。", etfCodes: ["510050", "510710"], primaryEtfSymbol: "sh510050"),
        "SZ399001": IndexValuationProfile(code: "SZ399001", category: .broad, method: .peErp, riskAnchor: .cn10y, volatilityTier: "高波", cycleNote: "深交所 500 只代表股，制造业与消费科技占比高，对国内景气复苏敏感。", etfCodes: ["159903"], primaryEtfSymbol: "sz159903"),
        "SZ399006": IndexValuationProfile(code: "SZ399006", category: .broad, method: .growthPePb, riskAnchor: .cn10y, volatilityTier: "极高波", cycleNote: "A 股成长宽基旗帜（新能源+医药+TMT），盈利弹性与估值波动均极大，是定投“微笑曲线”典型标的。", etfCodes: ["159915"], primaryEtfSymbol: "sz159915"),
        "SH000688": IndexValuationProfile(code: "SH000688", category: .broad, method: .growthPePb, riskAnchor: .cn10y, volatilityTier: "极高波", cycleNote: "科创板核心 50 硬科技宽基（半导体与国产替代先锋），研发投入大导致 PE/PB 易背离，须结合 PB 分位与产业周期。", etfCodes: ["588000", "588080", "588060", "588050"], primaryEtfSymbol: "sh588000"),
        "SH000698": IndexValuationProfile(code: "SH000698", category: .broad, method: .growthPePb, riskAnchor: .cn10y, volatilityTier: "极高波", cycleNote: "科创板中等市值硬科技与创新药 100 强宽基，比科创 50 行业更分散、弹性更高，适合宽幅左侧定投。", etfCodes: ["588220", "588800", "588030"], primaryEtfSymbol: "sh588220"),
        "BJ899050": IndexValuationProfile(
            code: "BJ899050", category: .broad, method: .growthPePb, riskAnchor: .cn10y, volatilityTier: "极高波",
            cycleNote: "北交所专精特新核心 50 强宽基，30% 涨跌幅机制下弹性极大，对市场成交额与小微盘流动性极度敏感。下方列出可核对的场外指数基金。",
            etfCodes: [], primaryEtfSymbol: nil,
            otcFunds: [
                OTCIndexFundInfo(code: "017512", name: "广发北证50成份指数A", tag: "场外指数基金"),
                OTCIndexFundInfo(code: "017515", name: "易方达北证50成份指数A", tag: "场外指数基金"),
                OTCIndexFundInfo(code: "017525", name: "华夏北证50成份指数A", tag: "场外指数基金"),
                OTCIndexFundInfo(code: "017521", name: "富国北证50成份指数A", tag: "场外指数基金")
            ]
        ),
        "SH000905": IndexValuationProfile(code: "SH000905", category: .broad, method: .peErp, riskAnchor: .cn10y, volatilityTier: "高波", cycleNote: "中盘成长与高端制造代表，牛市与流动性宽松阶段弹性显著优于沪深 300，适合宽幅定投收割微笑曲线。", etfCodes: ["510500", "512500"], primaryEtfSymbol: "sh510500"),
        "SH000852": IndexValuationProfile(code: "SH000852", category: .broad, method: .growthPePb, riskAnchor: .cn10y, volatilityTier: "极高波", cycleNote: "小盘专精特新与微盘成长阵营，波动剧烈但极端低估期向上赔率极高，需严控单品种仓位上限。", etfCodes: ["512100", "560010"], primaryEtfSymbol: "sh512100"),
        "CSI932000": IndexValuationProfile(code: "CSI932000", category: .broad, method: .growthPePb, riskAnchor: .cn10y, volatilityTier: "极高波", cycleNote: "中证系列小微盘 2000 股核心基准，对国内活跃流动性与风险偏好高度敏感，严守仓位上限与止盈纪律。", etfCodes: ["563300", "159531", "562660"], primaryEtfSymbol: "sh563300"),
        "SZ399303": IndexValuationProfile(code: "SZ399303", category: .broad, method: .growthPePb, riskAnchor: .cn10y, volatilityTier: "极高波", cycleNote: "覆盖 2000 只小微盘成长股，是 A 股活跃流动性与风险偏好最敏锐的风向标。", etfCodes: ["159628"], primaryEtfSymbol: "sz159628"),
        "SZ399330": IndexValuationProfile(code: "SZ399330", category: .broad, method: .growthPePb, riskAnchor: .cn10y, volatilityTier: "高波", cycleNote: "深市核心 100 创新蓝筹（宁德/美的/五粮液/比亚迪等），新经济含金量高、ROE 突出。", etfCodes: ["159901", "159576"], primaryEtfSymbol: "sz159901"),
        "SH000010": IndexValuationProfile(code: "SH000010", category: .broad, method: .peErp, riskAnchor: .cn10y, volatilityTier: "中波", cycleNote: "沪市核心大中盘 180 标的，行业较上证 50 更分散，兼顾央企蓝筹与制造龙头。", etfCodes: ["510180", "530580"], primaryEtfSymbol: "sh510180"),
        "SH000903": IndexValuationProfile(code: "SH000903", category: .broad, method: .peErp, riskAnchor: .cn10y, volatilityTier: "中波", cycleNote: "跨沪深两市的核心 100 行业龙头（中证 A100），ROE 质量优于普通宽基。", etfCodes: ["560380", "561200", "512910"], primaryEtfSymbol: "sh512910"),
        "SZ399317": IndexValuationProfile(code: "SZ399317", category: .broad, method: .peErp, riskAnchor: .cn10y, volatilityTier: "中波", cycleNote: "覆盖全 A 股 5000+ 公司的全市场温度计，最真实反映 A 股整体估值水位。", etfCodes: [], primaryEtfSymbol: nil),

        // 2. 科技成长
        "CSI931087": IndexValuationProfile(code: "CSI931087", category: .tech, method: .growthPePb, riskAnchor: .cn10y, volatilityTier: "极高波", cycleNote: "跨电子/计算机/通信/生物科技 50 龙头，高 ROE 科技资产集合，顺周期与 AI 催化弹性强。", etfCodes: ["515000"], primaryEtfSymbol: "sh515000"),
        "CSI930652": IndexValuationProfile(code: "CSI930652", category: .tech, method: .growthPePb, riskAnchor: .cn10y, volatilityTier: "极高波", cycleNote: "消费电子与半导体核心赛道，具明显 3–4 年库存与创新周期，景气底部定投胜率高。", etfCodes: ["159997"], primaryEtfSymbol: "sz159997"),
        "SH000993": IndexValuationProfile(code: "SH000993", category: .tech, method: .growthPePb, riskAnchor: .cn10y, volatilityTier: "极高波", cycleNote: "全市场软硬件信息技术全景覆盖，对流动性与风险偏好高度敏感。", etfCodes: ["159939"], primaryEtfSymbol: "sz159939"),
        "CSI931079": IndexValuationProfile(code: "CSI931079", category: .tech, method: .growthPePb, riskAnchor: .cn10y, volatilityTier: "极高波", cycleNote: "光模块、算力基建与通信设备主力军，业绩受全球 AI 资本开支周期驱动。", etfCodes: ["515050"], primaryEtfSymbol: "sh515050"),
        "SZ399610": IndexValuationProfile(code: "SZ399610", category: .tech, method: .growthPePb, riskAnchor: .cn10y, volatilityTier: "极高波", cycleNote: "深市科技媒体通信 50 强，高弹性成长风格，忌在拥挤度高点一次性重仓。", etfCodes: [], primaryEtfSymbol: nil),
        "SZ399417": IndexValuationProfile(code: "SZ399417", category: .tech, method: .growthPePb, riskAnchor: .cn10y, volatilityTier: "极高波", cycleNote: "电池、整车与上游锂电材料全链条，产能出清阶段估值压至低位，适合左侧分批定投。", etfCodes: [], primaryEtfSymbol: nil),
        "SZ399971": IndexValuationProfile(code: "SZ399971", category: .tech, method: .growthPePb, riskAnchor: .cn10y, volatilityTier: "极高波", cycleNote: "游戏、影视、广告与 AI 应用内容端，主题波动大，需严格设定止盈线落袋为安。", etfCodes: ["512980"], primaryEtfSymbol: "sh512980"),
        "SZ399967": IndexValuationProfile(code: "SZ399967", category: .tech, method: .growthPePb, riskAnchor: .cn10y, volatilityTier: "极高波", cycleNote: "航空航天与国防装备核心，订单具计划属性、高 PE 低股息特征明显，更宜看 PE 分位与 PB 底部。", etfCodes: ["512660"], primaryEtfSymbol: "sh512660"),

        // 3. 消费医药
        "SZ399997": IndexValuationProfile(code: "SZ399997", category: .consumerMed, method: .growthPePb, riskAnchor: .cn10y, volatilityTier: "高波", cycleNote: "极高 ROE 与强现金流商业模式，股息率已显著抬升，适合在估值低估区长周期分批收集。", etfCodes: ["161725"], primaryEtfSymbol: "sz161725"),
        "SH000932": IndexValuationProfile(code: "SH000932", category: .consumerMed, method: .growthPePb, riskAnchor: .cn10y, volatilityTier: "中波", cycleNote: "必选消费龙头（白酒/乳品/调味品/农牧），长牛基因深厚，估值回归中枢确定性较高。", etfCodes: ["159928"], primaryEtfSymbol: "sz159928"),
        "SZ399396": IndexValuationProfile(code: "SZ399396", category: .consumerMed, method: .growthPePb, riskAnchor: .cn10y, volatilityTier: "中波", cycleNote: "高 ROE 食品饮料细分龙头，现金流充沛且分红率提升，具备攻守兼备属性。", etfCodes: [], primaryEtfSymbol: nil),
        "CSIH30094": IndexValuationProfile(code: "CSIH30094", category: .consumerMed, method: .divSpread, riskAnchor: .cn10y, volatilityTier: "中波", cycleNote: "“消费护城河 + 高股息”双因子叠加，历史 ROE 与股息率均居前列，极佳的稳健定投标的。", etfCodes: ["501089"], primaryEtfSymbol: "sh501089"),
        "SH000989": IndexValuationProfile(code: "SH000989", category: .consumerMed, method: .peErp, riskAnchor: .cn10y, volatilityTier: "中波", cycleNote: "家电、汽车与耐用消费龙头，现金流好、出海能力强，顺经济复苏周期表现突出。", etfCodes: ["159936"], primaryEtfSymbol: "sz159936"),
        "SZ399989": IndexValuationProfile(code: "SZ399989", category: .consumerMed, method: .growthPePb, riskAnchor: .cn10y, volatilityTier: "高波", cycleNote: "医疗器械与 CXO 医疗服务核心，历经深度出清后估值处历史低位，适合长周期逆向定投。", etfCodes: ["512170"], primaryEtfSymbol: "sh512170"),
        "SH000991": IndexValuationProfile(code: "SH000991", category: .consumerMed, method: .growthPePb, riskAnchor: .cn10y, volatilityTier: "高波", cycleNote: "全市场医药卫生宽基（化学药/中药/器械/创新药），老龄化长期刚需赛道。", etfCodes: ["159938"], primaryEtfSymbol: "sz159938"),
        "SH000978": IndexValuationProfile(code: "SH000978", category: .consumerMed, method: .growthPePb, riskAnchor: .cn10y, volatilityTier: "高波", cycleNote: "等权重 100 只医药股，中小盘创新药暴露更高，反转阶段弹性大于市值加权医药指数。", etfCodes: [], primaryEtfSymbol: nil),

        // 4. 红利价值（保留核心主流红利与价值标杆）
        "SH000922": IndexValuationProfile(code: "SH000922", category: .dividend, method: .divSpread, riskAnchor: .cn10y, volatilityTier: "低波", cycleNote: "全市场高股息标杆 100 股，低利率时代“类债现金牛”，重点盯防股息率-中债10Y利差与拥挤度。", etfCodes: ["515180", "515080"], primaryEtfSymbol: "sh515180"),
        "SH000015": IndexValuationProfile(code: "SH000015", category: .dividend, method: .divSpread, riskAnchor: .cn10y, volatilityTier: "低波", cycleNote: "沪市 50 只高股息央国企大盘股，银行/煤炭/交运权重集中，防御底仓属性极强。", etfCodes: ["510880"], primaryEtfSymbol: "sh510880"),
        "CSIH30269": IndexValuationProfile(code: "CSIH30269", category: .dividend, method: .divSpread, riskAnchor: .cn10y, volatilityTier: "低波", cycleNote: "高股息 + 低波动双 Smart Beta 策略，历史夏普比率优异，熊市抗跌能力出众。", etfCodes: ["512890"], primaryEtfSymbol: "sh512890"),
        "CSPSADRP": IndexValuationProfile(code: "CSPSADRP", category: .dividend, method: .divSpread, riskAnchor: .cn10y, volatilityTier: "低波", cycleNote: "标普中国 A 股红利机会指数，自带盈利增速与股息率双过滤，历年分红再投资复利强劲。", etfCodes: [], primaryEtfSymbol: nil),
        "SZ399324": IndexValuationProfile(
            code: "SZ399324", category: .dividend, method: .divSpread, riskAnchor: .cn10y, volatilityTier: "中波",
            cycleNote: "深市高分红消费+制造核心白马（美的/格力/五粮液等），兼具高 ROE 与高股息，区别于银行周期红利。",
            etfCodes: [], primaryEtfSymbol: nil,
            otcFunds: [
                OTCIndexFundInfo(code: "481012", name: "工银深证红利ETF联接A", tag: "场外深证红利")
            ]
        ),
        "SH000919": IndexValuationProfile(code: "SH000919", category: .dividend, method: .divSpread, riskAnchor: .cn10y, volatilityTier: "低波", cycleNote: "沪深 300 深度价值 100 股（低 PE/PB/高股息），低估稳健配置底座。", etfCodes: ["562320", "560330"], primaryEtfSymbol: "sh562320"),
        "SH000925": IndexValuationProfile(code: "SH000925", category: .dividend, method: .divSpread, riskAnchor: .cn10y, volatilityTier: "低波", cycleNote: "按营收/现金流/净资产/分红四大基本面加权，天然实现“低买高卖”的再平衡机制。", etfCodes: ["512750"], primaryEtfSymbol: "sh512750"),

        // 5. 周期金融
        "SZ399986": IndexValuationProfile(code: "SZ399986", category: .cyclical, method: .pbRoe, riskAnchor: .cn10y, volatilityTier: "低波", cycleNote: "国有大行与股份行集合，低 PB 高分红防御主力；估值须重点看 PB 与股息利差，而非单纯 PE 分位。", etfCodes: ["512800", "516310", "515020"], primaryEtfSymbol: "sh512800"),
        "SZ399975": IndexValuationProfile(code: "SZ399975", category: .cyclical, method: .pbRoe, riskAnchor: .cn10y, volatilityTier: "极高波", cycleNote: "典型“牛市旗手”强周期品种，低迷期 PB 逼近 1.0x 具备极强安全垫，脉冲行情务必果断分批止盈！", etfCodes: ["512880", "512000"], primaryEtfSymbol: "sh512880"),
        "SZ399393": IndexValuationProfile(code: "SZ399393", category: .cyclical, method: .pbRoe, riskAnchor: .cn10y, volatilityTier: "极高波", cycleNote: "深度出清周期行业，因行业盈利承压导致 PE 失真/为负，严禁按 PE 低分位盲目倍投，须以 PB 与政策/销售拐点为锚！", etfCodes: [], primaryEtfSymbol: nil),
        "SZ399998": IndexValuationProfile(code: "SZ399998", category: .cyclical, method: .pbRoe, riskAnchor: .cn10y, volatilityTier: "高波", cycleNote: "高分红资源周期板块，煤价景气高位时易出现“低 PE 陷阱”，须结合 PB 分位与股息率双重把关。", etfCodes: ["515220"], primaryEtfSymbol: "sh515220"),
        "SH000819": IndexValuationProfile(code: "SH000819", category: .cyclical, method: .pbRoe, riskAnchor: .cn10y, volatilityTier: "高波", cycleNote: "铜、黄金、铝、稀土等核心资源巨头，强顺周期品种，受美元指数、全球补库与大宗商品价格主导。", etfCodes: ["159876"], primaryEtfSymbol: "sz159876"),
        "SH000827": IndexValuationProfile(code: "SH000827", category: .cyclical, method: .pbRoe, riskAnchor: .cn10y, volatilityTier: "高波", cycleNote: "新能源电力设备与环保公用混合，产能周期特征明显，宜在 PB 底部区耐心定投。", etfCodes: ["512580"], primaryEtfSymbol: "sh512580"),

        // 6. 港股出海
        "HKHSI": IndexValuationProfile(code: "HKHSI", category: .hkOverseas, method: .peErp, riskAnchor: .hkBlend, volatilityTier: "高波", cycleNote: "香港核心蓝筹基准（金融+互联网龙头），估值长期处全球洼地，受美联储降息与南向资金共振催化。", etfCodes: ["159920"], primaryEtfSymbol: "sz159920"),
        "HKHSCEI": IndexValuationProfile(code: "HKHSCEI", category: .hkOverseas, method: .peErp, riskAnchor: .hkBlend, volatilityTier: "高波", cycleNote: "在港上市中国核心企业代表，互联网与央国企双轮驱动，对国内盈利预期修复敏感。", etfCodes: ["510900", "159954"], primaryEtfSymbol: "sh510900"),
        "HKHSTECH": IndexValuationProfile(code: "HKHSTECH", category: .hkOverseas, method: .growthPePb, riskAnchor: .hkBlend, volatilityTier: "极高波", cycleNote: "港股 30 大科技互联网龙头，波动率极大但盈利回购强劲，是跨市场高赔率定投利器。", etfCodes: ["513180", "513130"], primaryEtfSymbol: "sh513180"),
        "CSIH30533": IndexValuationProfile(code: "CSIH30533", category: .hkOverseas, method: .growthPePb, riskAnchor: .hkBlend, volatilityTier: "极高波", cycleNote: "高度集中腾讯/阿里/拼多多/美团等海外中国互联网巨头，估值已接近深度价值水平。", etfCodes: ["513050"], primaryEtfSymbol: "sh513050"),
        "CSIH11136": IndexValuationProfile(code: "CSIH11136", category: .hkOverseas, method: .growthPePb, riskAnchor: .hkBlend, volatilityTier: "极高波", cycleNote: "覆盖港美两地中国互联网龙头，与中概互联 50 高度重叠，注意组合去重避免重复暴露。", etfCodes: ["164906"], primaryEtfSymbol: "sz164906"),
        "CSI716567": IndexValuationProfile(code: "CSI716567", category: .hkOverseas, method: .peErp, riskAnchor: .hkBlend, volatilityTier: "中波", cycleNote: "外资配置中国 A 股的核心基准，与沪深 300 高度相关，对北向资金流向敏感。", etfCodes: [], primaryEtfSymbol: nil),

        // 7. 全球海外
        "SP500": IndexValuationProfile(code: "SP500", category: .global, method: .peErp, riskAnchor: .us10y, volatilityTier: "中波", cycleNote: "全球核心权益压舱石，极高 ROE (20%+) 与强回购支撑长期复利；对标美债 10Y 利率，需关注场内 QDII 溢价率。", etfCodes: ["513500", "513650"], primaryEtfSymbol: "sh513500"),
        "NDX": IndexValuationProfile(code: "NDX", category: .global, method: .growthPePb, riskAnchor: .us10y, volatilityTier: "高波", cycleNote: "全球 AI 与科技巨头超级引擎（ROE ~29%），长周期复利极强，适合作为跨国分散的核心定投腿，切忌追高溢价。", etfCodes: ["159941", "513100", "159513"], primaryEtfSymbol: "sh513100"),
        "GDAXI": IndexValuationProfile(code: "GDAXI", category: .global, method: .peErp, riskAnchor: .us10y, volatilityTier: "中波", cycleNote: "欧洲高端工业与出口巨头全收益基准（已含股息再投资），与 A 股低相关性，具备良好组合分散价值。", etfCodes: ["513030"], primaryEtfSymbol: "sh513030"),
        "935600": IndexValuationProfile(code: "935600", category: .global, method: .growthPePb, riskAnchor: .us10y, volatilityTier: "高波", cycleNote: "高成长新兴市场代表，但长期估值中枢偏贵（PE 35x+），切忌高位重仓追涨，宜等待显著回调或极小仓位定投。", etfCodes: [], primaryEtfSymbol: nil)
    ]

    // MARK: 2. 实时解析场内对应 ETF（零延迟直读 341MB SQLite funds_cn）

    static func resolveETFs(for item: EvaItem) -> [CNFundItem] {
        let prof = profile(for: item)
        var results: [CNFundItem] = []
        var seen = Set<String>()
        for code in prof.etfCodes {
            let hits = UniverseDB.shared.queryCNFunds(query: code, limit: 3)
            if let exact = hits.first(where: { $0.code == code }), !seen.contains(exact.code) {
                seen.insert(exact.code)
                results.append(exact)
            }
        }
        return results
    }

    // MARK: 3. 单指数全维深度估值分析（带高速线程安全缓存，滚动/点击零重复计算）

    private static let cacheLock = NSLock()
    private static var reportCache: [String: ComprehensiveValuationReport] = [:]
    private static var allReportsCache: (key: String, value: [ComprehensiveValuationReport])? = nil
    private static var pulseCache: (key: String, value: MarketValuationPulse)? = nil
    private static var portfolioCache: (key: String, value: RecommendedDCAPortfolio)? = nil

    static func analyzeAll(eva: EvaPack, snapshot: V5Snapshot?) -> [ComprehensiveValuationReport] {
        let cn10 = snapshot?.cnMacro.bondCn10.series.last?.value ?? 1.75
        let us10 = snapshot?.usMacro.us10.series.last?.value ?? 4.25
        let cli = snapshot?.liquidityV2.cli.score ?? 55.0
        let gli = snapshot?.liquidityV2.gli.score ?? 52.0
        let key = "\(eva.date)|\(eva.items.hashValue)|\(snapshot?.liquidityV2.cli.score ?? 0)|\(snapshot?.liquidityV2.gli.score ?? 0)|\(snapshot?.usMacro.us10.series.last?.value ?? 0)|\(Int((cn10 * 100).rounded()))|\(Int((us10 * 100).rounded()))|\(Int(cli.rounded()))|\(Int(gli.rounded()))"
        cacheLock.lock()
        if let hit = allReportsCache, hit.key == key {
            cacheLock.unlock()
            return hit.value
        }
        cacheLock.unlock()

        let list = eva.items.map { analyze(item: $0, snapshot: snapshot) }
        cacheLock.lock()
        allReportsCache = (key, list)
        cacheLock.unlock()
        return list
    }

    static func analyze(item: EvaItem, snapshot: V5Snapshot?) -> ComprehensiveValuationReport {
        let cn10 = snapshot?.cnMacro.bondCn10.series.last?.value ?? 1.75
        let us10 = snapshot?.usMacro.us10.series.last?.value ?? 4.25
        let cli = snapshot?.liquidityV2.cli.score ?? 55.0
        let gli = snapshot?.liquidityV2.gli.score ?? 52.0
        let cacheKey = "\(snapshot?.eva.date ?? "")|\(item.hashValue)|\(item.code)|\(Int((item.pe * 100).rounded()))|\(Int((item.pb * 100).rounded()))|\(Int((cn10 * 100).rounded()))|\(Int((us10 * 100).rounded()))|\(Int(cli.rounded()))|\(Int(gli.rounded()))"
        cacheLock.lock()
        if let hit = reportCache[cacheKey] {
            cacheLock.unlock()
            return hit
        }
        cacheLock.unlock()

        let prof = profile(for: item)

        // 1) 精确匹配该指数所属市场的无风险利率锚与流动性锚
        let (rf, rfLabel, liqScore, liqLabel): (Double, String, Double, String) = {
            switch prof.riskAnchor {
            case .cn10y:   return (cn10, "中债10Y", cli, "中国 CLI")
            case .us10y:   return (us10, "美债10Y", gli, "全球 GLI")
            case .hkBlend: return (us10 * 0.6 + cn10 * 0.4, "美中10Y双锚", gli * 0.55 + cli * 0.45, "全球/中国双流动性")
            }
        }()

        // 2) 检测 PE 亏损/异常失真 与 PE-PB 严重背离
        let hasPeDistortion = item.pe <= 0.01 || item.pe > 250
        let pePctSafe = hasPeDistortion ? item.pbPct : item.pePct
        let pbPctSafe = item.pb > 0 ? item.pbPct : pePctSafe

        let ey = (!hasPeDistortion && item.pe > 0) ? (100.0 / item.pe) : 0.0
        let erp = ey - rf
        let divSpread = item.div - rf
        let pbPerRoe: Double? = (item.pb > 0 && item.roe >= 2.0) ? (item.pb / (item.roe / 10.0)) : nil

        // ERP 折算温度（ERP 越高越便宜，温度越低）：CN 常见 ERP 区间 [1%, 8%]，US 常见 [-0.5%, 4.5%]
        let erpTemp: Double = {
            if hasPeDistortion { return max(35.0, pbPctSafe) }
            let lowBench = prof.riskAnchor == .us10y ? 3.5 : 6.8
            let highBench = prof.riskAnchor == .us10y ? -0.5 : 1.5
            let ratio = (lowBench - erp) / max(0.5, lowBench - highBench)
            return min(98.0, max(5.0, ratio * 100.0))
        }()

        // 股息利差折算温度（股息率越显著跑赢无风险利率，温度越低）
        let divTemp: Double = {
            // divSpread >= +2.5% -> ~15°; divSpread == 0% -> ~55°; divSpread <= -2.0% -> ~85°
            let t = 55.0 - divSpread * 16.0
            return min(95.0, max(10.0, t))
        }()

        // 3) 按指数专属估值方法论计算 0–100° 综合估值温度
        var temp: Double
        if hasPeDistortion {
            // 亏损/负盈利指数以 PB 为绝对主锚，并设置底线避免被误判为无风险极寒黄金坑
            temp = max(24.0, min(95.0, 0.78 * pbPctSafe + 0.22 * divTemp))
        } else {
            switch prof.method {
            case .pbRoe:
                temp = 0.60 * pbPctSafe + 0.18 * pePctSafe + 0.22 * divTemp
            case .divSpread:
                temp = 0.34 * pePctSafe + 0.28 * pbPctSafe + 0.38 * divTemp
            case .growthPePb:
                temp = 0.54 * pePctSafe + 0.28 * pbPctSafe + 0.18 * erpTemp
            case .peErp:
                temp = 0.46 * pePctSafe + 0.26 * pbPctSafe + 0.28 * erpTemp
            }
        }
        temp = min(99.0, max(1.0, (temp * 10).rounded() / 10))
        let stage = DCATempStage.from(temperature: temp)

        // 背离提示
        let divergenceAlert: String? = {
            if hasPeDistortion {
                return "PE 失真预警：当前指数盈利承压（PE=\(Fmt.num(item.pe, digits: 2))，ROE=\(Fmt.num(item.roe, digits: 1))%），常规 PE 分位失效，系统已自动切换至 PB-ROE 估值锚（PB \(Fmt.num(item.pb, digits: 2))x，分位 \(Fmt.num(item.pbPct, digits: 1))%）并限制加仓倍数。"
            }
            let gap = item.pbPct - item.pePct
            if gap >= 32 {
                return "PE / PB 显著背离：PE 分位仅 \(Fmt.num(item.pePct, digits: 1))%，但 PB 分位高达 \(Fmt.num(item.pbPct, digits: 1))%（差值 +\(Fmt.num(gap, digits: 0))%）。通常源于 ROE 处阶段高点或高景气轻资产溢价，需防范盈利增速回落带来的“低 PE 陷阱”。"
            }
            if gap <= -32 {
                return "PE / PB 显著背离：PB 分位仅 \(Fmt.num(item.pbPct, digits: 1))%，而 PE 分位达 \(Fmt.num(item.pePct, digits: 1))%。说明当前净资产估值处于历史底部，但短期盈利承压拉高了 PE，一旦盈利周期反转具备较强戴维斯双击弹性。"
            }
            return nil
        }()

        // 4) 10 年历史 PE / PB 通道精密统计带
        let peSeries = snapshot?.eva.peHist[item.code] ?? []
        let pbSeries = snapshot?.eva.pbHist[item.code] ?? []
        let peBand = (!hasPeDistortion && peSeries.count >= 20) ? computeBandStats(metricName: "PE-TTM", series: peSeries, current: item.pe) : nil
        let pbBand = (item.pb > 0 && pbSeries.count >= 20) ? computeBandStats(metricName: "PB", series: pbSeries, current: item.pb) : nil

        // 5) 博格公式预期年化收益三因子拆解
        let bogle = computeBogleDecomposition(item: item, prof: prof, temperature: temp, hasPeDistortion: hasPeDistortion, peBand: peBand, pbBand: pbBand)

        // 6) 四维机构量化打分
        let valScore = Int(min(98, max(8, (100.0 - temp).rounded())))
        let qualityScore: Int = {
            if hasPeDistortion { return 25 }
            var s = 45.0
            if item.roe >= 18 { s += 38 }
            else if item.roe >= 13 { s += 28 }
            else if item.roe >= 9.5 { s += 16 }
            else if item.roe < 6 { s -= 16 }
            if let ratio = pbPerRoe {
                if ratio <= 1.2 { s += 14 }
                else if ratio <= 1.8 { s += 7 }
                else if ratio >= 3.2 { s -= 12 }
            }
            return Int(min(98, max(15, s.rounded())))
        }()
        let cashScore: Int = {
            var s = 48.0 + divSpread * 16.0
            if item.div >= 4.0 { s += 10 }
            else if item.div < 1.0 { s -= 10 }
            return Int(min(96, max(18, s.rounded())))
        }()
        let liqDimScore = Int(min(95, max(15, liqScore.rounded())))

        let dimensions: [ValuationDimensionScore] = [
            ValuationDimensionScore(
                id: "val", title: "估值安全边际", score: valScore,
                tag: stage.title,
                detail: "综合温度 \(Fmt.num(temp, digits: 1))°（PE分位 \(Fmt.num(item.pePct, digits: 1))% / PB分位 \(Fmt.num(item.pbPct, digits: 1))%）"
            ),
            ValuationDimensionScore(
                id: "qual", title: "盈利质量 PB-ROE", score: qualityScore,
                tag: item.roe >= 14 ? "卓越护城河" : (item.roe >= 9.5 ? "稳健盈利" : "盈利偏弱"),
                detail: "ROE \(Fmt.num(item.roe, digits: 1))%\(pbPerRoe.map { " · PB/ROE系数 \(Fmt.num($0, digits: 2))" } ?? "")"
            ),
            ValuationDimensionScore(
                id: "cash", title: "股息现金流保护", score: cashScore,
                tag: divSpread >= 1.5 ? "高息超额" : (divSpread >= 0 ? "跑赢国债" : "成长留存"),
                detail: "股息 \(Fmt.num(item.div, digits: 2))% vs \(rfLabel) \(Fmt.num(rf, digits: 2))%（\(Fmt.signed(divSpread, digits: 2, suffix: "%"))）"
            ),
            ValuationDimensionScore(
                id: "liq", title: "宏观流动性顺风", score: liqDimScore,
                tag: liqScore >= 60 ? "流动性宽松" : (liqScore <= 42 ? "流动性偏紧" : "中性平衡"),
                detail: "\(liqLabel) 读数 \(Fmt.num(liqScore, digits: 1)) / 100"
            )
        ]

        let totalScore = Int((Double(valScore) * 0.42 + Double(qualityScore) * 0.24 + Double(cashScore) * 0.16 + Double(liqDimScore) * 0.18).rounded())

        // 7) 综合定投基准倍率（考虑温度 + PE 失真修正 + 流动性微调）
        var baseMult = stage.baseMultiplier
        if hasPeDistortion {
            baseMult = min(baseMult, 0.8) // 亏损失真指数禁止重仓倍投
        } else if prof.method == .divSpread && divSpread >= 2.0 && stage == .overheated {
            // 高股息且现金流显著跑赢国债时，高估区改为极小额/持有收息，而非恐慌清仓
            baseMult = 0.2
        }
        // 宏观流动性温和修正（±0.1x）
        if baseMult >= 0.8 {
            if liqScore >= 65 { baseMult = min(2.5, baseMult + 0.1) }
            else if liqScore <= 38 { baseMult = max(0.5, baseMult - 0.1) }
        }
        baseMult = (baseMult * 10).rounded() / 10

        let dcaLabel: String = {
            if hasPeDistortion { return "PE失真警戒 · 仅建议 ≤\(Fmt.num(baseMult, digits: 1))x 观察仓/等待盈利拐点" }
            switch stage {
            case .freezing:   return "极寒冰点黄金坑 · 建议 \(Fmt.num(baseMult, digits: 1))x 重仓加速收集"
            case .deepLow:    return "深度低估配置区 · 建议 \(Fmt.num(baseMult, digits: 1))x 逢跌倍投"
            case .mildLow:    return "偏低舒适建仓区 · 建议 \(Fmt.num(baseMult, digits: 1))x 稳步加仓"
            case .fair:       return "合理估值中枢 · 建议 \(Fmt.num(baseMult, digits: 1))x 纪律定投"
            case .elevated:   return "偏高警戒震荡区 · 建议缩量至 \(Fmt.num(baseMult, digits: 1))x 或暂停新增"
            case .overheated: return baseMult > 0 ? "历史高位拥挤区 · 仅持仓吃息/分批落袋 20%-30%" : "过热泡沫区 · 建议暂停定投并执行分批止盈"
            }
        }()

        // 格雷厄姆安全边际评语
        let grahamHint: String = {
            if hasPeDistortion { return "盈利为负，不适用格雷厄姆盈利收益率法，改以 PB 破净安全边际观察" }
            if ey >= 10.0 && ey >= rf * 2.0 {
                return "符合格雷厄姆严苛低估标准（盈利收益率 \(Fmt.num(ey, digits: 1))% ≥ 10% 且 ≥ 2倍无风险利率）"
            }
            if ey >= rf * 2.0 {
                return "满足 2 倍无风险利率标准（盈利收益率 \(Fmt.num(ey, digits: 1))% vs 2×\(rfLabel) \(Fmt.num(rf * 2, digits: 1))%）"
            }
            if erp >= 2.5 {
                return "具备合理股债风险溢价（ERP \(Fmt.signed(erp, digits: 2, suffix: "%"))），安全边际中性偏正面"
            }
            return "盈利收益率相对无风险利率溢价偏薄（ERP \(Fmt.signed(erp, digits: 2, suffix: "%"))），须依靠业绩高增长消化估值"
        }()

        // 8) 6 档全周期买-持-卖纪律阶梯
        let tiers = buildDisciplineTiers(item: item, currentStage: stage, peBand: peBand, pbBand: pbBand, hasPeDistortion: hasPeDistortion)

        // 9) 定制化风险提示清单
        let warnings = buildRiskWarnings(item: item, prof: prof, temperature: temp, hasPeDistortion: hasPeDistortion, divSpread: divSpread, liqScore: liqScore, erp: erp)

        // 10) 综合深度研判结论
        let verdict: String = {
            var parts: [String] = []
            parts.append("\(item.name) 归属「\(prof.category.rawValue)」，适用「\(prof.method.rawValue)」，当前综合估值温度 \(Fmt.num(temp, digits: 1))°（\(stage.title)），综合吸引力 \(totalScore) 分。")
            if !hasPeDistortion {
                parts.append("盈利收益率 \(Fmt.num(ey, digits: 2))%，锚定 \(rfLabel)（\(Fmt.num(rf, digits: 2))%）享有 \(Fmt.signed(erp, digits: 2, suffix: "%")) 专属 ERP；股息率 \(Fmt.num(item.div, digits: 2))%\(divSpread > 0 ? "，现金分红已直接跑赢国债 +\(Fmt.num(divSpread, digits: 2))%" : "")。")
            } else {
                parts.append("当前行业盈利受损导致 PE 失真，已自动切换 PB（\(Fmt.num(item.pb, digits: 2))x，历史 \(Fmt.num(item.pbPct, digits: 1))% 分位）为核心安全边际标尺。")
            }
            parts.append("博格公式测算未来 3–5 年隐含年化回报约 \(Fmt.num(bogle.totalExpectedPct, digits: 1))%（股息 \(Fmt.num(bogle.dividendYieldPct, digits: 1))% + 内生增长 \(Fmt.num(bogle.earningsGrowthPct, digits: 1))% + 估值回归 \(Fmt.signed(bogle.valuationReversionPct, digits: 1, suffix: "%"))）。")
            return parts.joined(separator: "")
        }()

        let built = ComprehensiveValuationReport(
            item: item, profile: prof, temperature: temp, stage: stage,
            hasPeDistortion: hasPeDistortion, divergenceAlert: divergenceAlert,
            riskFreeRate: rf, riskFreeLabel: rfLabel, liquidityScore: liqScore, liquidityLabel: liqLabel,
            earningsYield: ey, indexERP: erp, divSpread: divSpread, pbPerRoe: pbPerRoe,
            grahamNumberHint: grahamHint, bogle: bogle, peBand: peBand, pbBand: pbBand,
            dimensions: dimensions, totalScore: totalScore, baseMultiplier: baseMult,
            dcaLabel: dcaLabel, verdict: verdict, disciplineTiers: tiers, riskWarnings: warnings
        )
        cacheLock.lock()
        if reportCache.count > 256 { reportCache.removeAll(keepingCapacity: true) }
        reportCache[cacheKey] = built
        cacheLock.unlock()
        return built
    }

    // MARK: 4. 个性化定投执行方案生成器（支持用户实时调节预算 / 频率 / 风险偏好）

    static func computePlan(
        report: ComprehensiveValuationReport,
        baseMonthlyBudget: Double,
        frequency: DCAFrequency,
        riskProfile: DCARiskProfile
    ) -> PersonalizedDCAPlan {
        // 风险偏好对倍率的非线性调制：低估区进取放大，高估区稳健更快降速
        var mult = report.baseMultiplier
        if report.stage == .freezing || report.stage == .deepLow || report.stage == .mildLow {
            mult = min(2.8, (mult * riskProfile.multScale * 10).rounded() / 10)
        } else if report.stage == .elevated {
            mult = riskProfile == .conservative ? max(0.0, mult - 0.2) : mult
        }
        if report.hasPeDistortion {
            mult = min(mult, riskProfile == .aggressive ? 0.8 : 0.5)
        }

        let monthlyAmt = (baseMonthlyBudget * mult * 100).rounded() / 100
        let perPeriod = (monthlyAmt * 100 / frequency.periodsPerMonth).rounded() / 100
        let annualProj = monthlyAmt * 12.0

        // 单指数建议最大仓位上限（结合波动率分级）
        var maxWeight = riskProfile.maxSingleWeightPct
        switch report.profile.volatilityTier {
        case "极高波": maxWeight = min(maxWeight, 15)
        case "高波":   maxWeight = min(maxWeight, 20)
        case "低波":   maxWeight = min(40, maxWeight + 5)
        default: break
        }
        if report.hasPeDistortion { maxWeight = min(maxWeight, 8) }

        // 现金安全垫建议
        let cashReserve: Double = {
            switch report.stage {
            case .freezing:   return 10
            case .deepLow:    return 15
            case .mildLow:    return 25
            case .fair:       return 35
            case .elevated:   return 55
            case .overheated: return 75
            }
        }()

        let headline: String = {
            if monthlyAmt <= 0 {
                return "当前暂停新增定投（¥0/\(frequency.rawValue)），保留底仓并按纪律执行分批止盈"
            }
            return "建议本期投入 ¥\(Fmt.num(monthlyAmt, digits: 0))/月（折合 \(frequency.rawValue) ¥\(Fmt.num(perPeriod, digits: 0)) · \(Fmt.num(mult, digits: 1))× 倍率）"
        }()

        var checklist: [String] = []
        if monthlyAmt > 0 {
            checklist.append("扣款节奏：每\(frequency == .monthly ? "月固定发薪日后 1–2 个交易日" : (frequency == .biweekly ? "双周固定周三/周四" : "周四"))核对计划金额 ¥\(Fmt.num(perPeriod, digits: 0))，需自行确认成交。")
        } else {
            checklist.append("暂停加仓：当前温度 \(Fmt.num(report.temperature, digits: 1))° 已处高位，停止向该指数追加增量资金，转入短债/货基等待下轮周期。")
        }
        checklist.append("仓位红线：「\(report.item.name)」属\(report.profile.volatilityTier)资产，建议占总权益仓位上限 ≤ \(Int(maxWeight))%，剩余资金预留约 \(Int(cashReserve))% 现金安全垫应对黑天鹅。")
        if let pb = report.peBand {
            checklist.append("关键锚点：历史 PE 中位数 \(Fmt.num(pb.p50, digits: 1))x，30% 低估线 \(Fmt.num(pb.p30, digits: 1))x，70% 警戒线 \(Fmt.num(pb.p70, digits: 1))x；跌破 \(Fmt.num(pb.p20, digits: 1))x 可启用备用金加倍抄底。")
        } else {
            checklist.append("关键锚点：持续跟踪 PE（当前 \(Fmt.num(report.item.pe, digits: 1))x）与 PB（当前 \(Fmt.num(report.item.pb, digits: 2))x）分位变化，每月重估一次定投倍率。")
        }
        if report.profile.category == .global || report.profile.category == .hkOverseas {
            checklist.append("跨境纪律：买入场内 QDII ETF 前务必核对场内折溢价率，溢价超过 2% 时改用场外联接基金定投，避免白白损耗溢价。")
        } else {
            checklist.append("工具优先：优先选择日成交额 ≥ 1 亿元、费率 0.15%–0.20% 的头部宽基/行业场内 ETF，或 0 申购费 C/A 类场外联接基金。")
        }

        let takeProfitPlan: String = {
            if let peB = report.peBand {
                return "三段式止盈纪律：① 估值温度升至 65°–75°（约 PE \(Fmt.num(peB.p70, digits: 1))x）停止新增扣款；② 突破 75°–85°（约 PE \(Fmt.num(peB.p80, digits: 1))x）或持有收益率 ≥ 35% 时，每月分批赎回 20% 锁定利润；③ 突破 85°（约 PE \(Fmt.num(peB.p90, digits: 1))x）保留 ≤ 20% 趋势底仓，其余全部落袋转入红利/短债。"
            }
            return "三段式止盈纪律：① 综合估值温度升至 65° 以上停止加仓；② 温度进入 75°–85° 或定投累计盈利超 30%–40% 时，按月分批兑现 20%–25% 仓位；③ 温度超 85° 泡沫区坚决止盈落袋，绝不坐过山车。"
        }()

        return PersonalizedDCAPlan(
            baseMonthlyBudget: baseMonthlyBudget,
            frequency: frequency,
            riskProfile: riskProfile,
            recommendedMultiplier: mult,
            monthlySuggestedAmount: monthlyAmt,
            perPeriodAmount: perPeriod,
            annualProjectedBudget: annualProj,
            suggestedMaxWeightPct: maxWeight,
            cashReserveSuggestionPct: cashReserve,
            actionHeadline: headline,
            executionChecklist: checklist,
            takeProfitPlan: takeProfitPlan,
            riskAlerts: report.riskWarnings
        )
    }

    // MARK: 5. 全市场 63 指数估值体检 + 今日四象限黄金定投组合生成器

    static func buildMarketPulse(eva: EvaPack, snapshot: V5Snapshot?) -> MarketValuationPulse {
        let pKey = "\(eva.date)|\(eva.items.hashValue)|\(snapshot?.liquidityV2.cli.score ?? 0)|\(snapshot?.liquidityV2.gli.score ?? 0)|\(snapshot?.usMacro.us10.series.last?.value ?? 0)|\(Int((snapshot?.cnMacro.bondCn10.series.last?.value ?? 1.75) * 100))"
        cacheLock.lock()
        if let hit = pulseCache, hit.key == pKey {
            cacheLock.unlock()
            return hit.value
        }
        cacheLock.unlock()

        let reports = analyzeAll(eva: eva, snapshot: snapshot)
        guard !reports.isEmpty else {
            return MarketValuationPulse(avgTemperature: 50, medianPePct: 50, freezingCount: 0, lowCount: 0, fairCount: 0, highCount: 0, marketStageLabel: "数据加载中", marketAdvice: "", avgERP: 0)
        }
        let avgTemp = reports.map(\.temperature).reduce(0, +) / Double(reports.count)
        let sortedPe = reports.filter { !$0.hasPeDistortion }.map { $0.item.pePct }.sorted()
        let medPe = sortedPe.isEmpty ? 50.0 : sortedPe[sortedPe.count / 2]
        let validErps = reports.filter { !$0.hasPeDistortion }.map(\.indexERP)
        let avgErp = validErps.isEmpty ? 0.0 : validErps.reduce(0, +) / Double(validErps.count)

        let freezing = reports.filter { $0.stage == .freezing }.count
        let low = reports.filter { $0.stage == .freezing || $0.stage == .deepLow || $0.stage == .mildLow }.count
        let fair = reports.filter { $0.stage == .fair }.count
        let high = reports.filter { $0.stage == .elevated || $0.stage == .overheated }.count

        let (label, advice): (String, String) = {
            if avgTemp < 30 {
                return ("全市场底部击球区", "\(reports.count) 只指数中 \(low) 只处偏低/低估区，赔率显著占优，建议启用 1.5x–2.0x 加速收集优质宽基与成长龙头。")
            }
            if avgTemp < 45 {
                return ("结构性低估窗口", "全市场均温 \(Fmt.num(avgTemp, digits: 1))°，存在大量错杀洼地与高股息安全垫，适合按“核心宽基+红利+成长+海外”四象限稳步定投。")
            }
            if avgTemp < 62 {
                return ("温和分化中枢期", "市场整体估值合理（均温 \(Fmt.num(avgTemp, digits: 1))°），切忌追涨高估拥挤赛道，应聚焦低估 30° 以下细分方向定投。")
            }
            return ("局部过热防守期", "全市场估值均温升至 \(Fmt.num(avgTemp, digits: 1))°，\(high) 只指数进入偏高/过热区，建议收紧新增定投并对高估标的执行分批止盈。")
        }()

        let result = MarketValuationPulse(
            avgTemperature: avgTemp, medianPePct: medPe,
            freezingCount: freezing, lowCount: low, fairCount: fair, highCount: high,
            marketStageLabel: label, marketAdvice: advice, avgERP: avgErp
        )
        cacheLock.lock()
        pulseCache = (pKey, result)
        cacheLock.unlock()
        return result
    }

    static func buildRecommendedPortfolio(eva: EvaPack, snapshot: V5Snapshot?, totalMonthlyBudget: Double = 5000) -> RecommendedDCAPortfolio {
        let cn10 = snapshot?.cnMacro.bondCn10.series.last?.value ?? 1.75
        let us10 = snapshot?.usMacro.us10.series.last?.value ?? 4.25
        let pKey = "\(eva.date)|\(eva.items.hashValue)|\(snapshot?.liquidityV2.cli.score ?? 0)|\(snapshot?.liquidityV2.gli.score ?? 0)|\(snapshot?.usMacro.us10.series.last?.value ?? 0)|\(Int((cn10 * 100).rounded()))|\(Int((us10 * 100).rounded()))|\(Int(totalMonthlyBudget.rounded()))"
        cacheLock.lock()
        if let hit = portfolioCache, hit.key == pKey {
            cacheLock.unlock()
            return hit.value
        }
        cacheLock.unlock()

        let allReports = analyzeAll(eva: eva, snapshot: snapshot)
        // 严格剔除 PE=0 亏损失真指数
        let healthy = allReports.filter { !$0.hasPeDistortion && $0.item.roe >= 5.0 }

        func pickBest(categories: [IndexAssetCategory], preferDiv: Bool = false) -> ComprehensiveValuationReport? {
            let pool = healthy.filter { categories.contains($0.profile.category) }
            guard !pool.isEmpty else { return nil }
            return pool.max { a, b in
                let scoreA = Double(a.totalScore) + (preferDiv ? a.item.div * 5.0 : 0) - max(0, a.temperature - 65) * 0.8
                let scoreB = Double(b.totalScore) + (preferDiv ? b.item.div * 5.0 : 0) - max(0, b.temperature - 65) * 0.8
                return scoreA < scoreB
            }
        }

        var chosen: [(role: String, sub: String, weight: Double, rep: ComprehensiveValuationReport, reason: String)] = []
        var usedCodes = Set<String>()

        if let broad = pickBest(categories: [.broad]) {
            usedCodes.insert(broad.item.code)
            chosen.append(("核心宽基", "组合压舱石", 35, broad, "综合温度 \(Fmt.num(broad.temperature, digits: 0))° · 吸引力 \(broad.totalScore)分 · 隐含年化 \(Fmt.num(broad.bogle.totalExpectedPct, digits: 1))%"))
        }
        if let div = healthy.filter({ !usedCodes.contains($0.item.code) && ($0.profile.category == .dividend || $0.item.div >= 3.2) }).max(by: {
            (Double($0.totalScore) + $0.item.div * 6.0) < (Double($1.totalScore) + $1.item.div * 6.0)
        }) {
            usedCodes.insert(div.item.code)
            chosen.append(("红利/现金流", "低波防御盾", 25, div, "股息 \(Fmt.num(div.item.div, digits: 2))% · ROE \(Fmt.num(div.item.roe, digits: 1))% · 稳健现金流打底"))
        }
        if let growth = healthy.filter({ !usedCodes.contains($0.item.code) && ($0.profile.category == .tech || $0.profile.category == .consumerMed) }).max(by: { $0.totalScore < $1.totalScore }) {
            usedCodes.insert(growth.item.code)
            chosen.append(("弹性成长", "超额收益矛", 20, growth, "温度 \(Fmt.num(growth.temperature, digits: 0))° · PE分位 \(Fmt.num(growth.item.pePct, digits: 1))% · 高赔率微笑曲线"))
        }
        if let overseas = healthy.filter({ !usedCodes.contains($0.item.code) && ($0.profile.category == .hkOverseas || $0.profile.category == .global) }).max(by: { $0.totalScore < $1.totalScore }) {
            usedCodes.insert(overseas.item.code)
            chosen.append(("港股/海外", "跨市场分散", 20, overseas, "跨币种低相关分散 · 温度 \(Fmt.num(overseas.temperature, digits: 0))° · ROE \(Fmt.num(overseas.item.roe, digits: 1))%"))
        }

        let totalW = max(1.0, chosen.map { $0.weight }.reduce(0, +))
        var cumulative = 0.0
        var allocated = 0.0
        let slots: [DCAPortfolioSlot] = chosen.map { c in
            let normW = c.weight / totalW * 100.0
            cumulative += c.weight
            let target = floor(totalMonthlyBudget * cumulative / totalW + 1e-8)
            let increment = target - allocated
            allocated = target
            return DCAPortfolioSlot(
                id: c.rep.item.code,
                roleTitle: c.role,
                roleSubtitle: c.sub,
                report: c.rep,
                weightPct: normW,
                monthlyAmount: increment,
                reason: c.reason
            )
        }

        let blendedTemp = slots.reduce(0.0) { $0 + $1.report.temperature * ($1.weightPct / 100.0) }
        let blendedRet = slots.reduce(0.0) { $0 + $1.report.bogle.totalExpectedPct * ($1.weightPct / 100.0) }
        let blendedDiv = slots.reduce(0.0) { $0 + $1.report.item.div * ($1.weightPct / 100.0) }

        let cashAdvice = blendedTemp < 35
            ? "组合加权温度仅 \(Fmt.num(blendedTemp, digits: 1))°，处于高胜率左侧布局窗口，可按 100%–130% 预算执行并保留 15% 备用金。"
            : (blendedTemp < 55
                ? "组合加权温度 \(Fmt.num(blendedTemp, digits: 1))°，估值均衡且跨资产分散良好，按月标准执行并每季度再平衡。"
                : "组合加权温度偏高（\(Fmt.num(blendedTemp, digits: 1))°），建议缩减月投入至 60%–80%，多余资金留存短债/货基。")

        let builtPortfolio = RecommendedDCAPortfolio(
            totalMonthlyBudget: totalMonthlyBudget,
            slots: slots,
            blendedTemp: blendedTemp,
            blendedExpectedReturn: blendedRet,
            blendedDivYield: blendedDiv,
            cashBufferAdvice: cashAdvice
        )
        cacheLock.lock()
        portfolioCache = (pKey, builtPortfolio)
        cacheLock.unlock()
        return builtPortfolio
    }

    // MARK: 6. 精确统计与数学辅助（纯数学、无副作用、零强解包）

    static func computeBandStats(metricName: String, series: [TimePoint], current: Double) -> ValuationBandStats? {
        let valid = series.filter { $0.value > 0 }
        guard valid.count >= 20, current > 0 else { return nil }
        let vals = valid.map(\.value)
        let sorted = vals.sorted()
        let n = Double(vals.count)
        let mean = vals.reduce(0, +) / n
        let variance = vals.reduce(0.0) { $0 + ($1 - mean) * ($1 - mean) } / max(1.0, n - 1.0)
        let sd = sqrt(variance)
        let z = sd > 1e-6 ? (current - mean) / sd : 0.0

        func q(_ p: Double) -> Double {
            let pos = Double(sorted.count - 1) * p
            let lo = Int(floor(pos)), hi = Int(ceil(pos))
            return sorted[lo] + (sorted[hi] - sorted[lo]) * (pos - Double(lo))
        }

        let p10 = q(0.10), p15 = q(0.15), p20 = q(0.20), p30 = q(0.30)
        let p50 = q(0.50), p70 = q(0.70), p80 = q(0.80), p90 = q(0.90)
        let upside = (p50 / current - 1.0) * 100.0
        let downside = (p15 / current - 1.0) * 100.0
        let rr: Double = {
            if upside <= 0 { return 0.0 }
            let riskDenom = max(5.0, abs(min(0.0, downside)))
            return (upside / riskDenom * 100).rounded() / 100
        }()

        let spanYears: Double = {
            guard let first = valid.first?.date, let last = valid.last?.date else { return 5.0 }
            return max(1.0, last.timeIntervalSince(first) / (86400.0 * 365.25))
        }()

        return ValuationBandStats(
            metricName: metricName, sampleCount: valid.count, spanYears: spanYears,
            current: current, mean: mean, stdDev: sd, zScore: z,
            minVal: sorted.first ?? current, maxVal: sorted.last ?? current,
            p10: p10, p20: p20, p30: p30, p50: p50, p70: p70, p80: p80, p90: p90,
            upsideToMedianPct: upside, downsideToP15Pct: downside, riskRewardRatio: rr
        )
    }

    private static func computeBogleDecomposition(
        item: EvaItem,
        prof: IndexValuationProfile,
        temperature: Double,
        hasPeDistortion: Bool,
        peBand: ValuationBandStats?,
        pbBand: ValuationBandStats?
    ) -> BogleReturnDecomposition {
        let horizon = 4 // 4 年周期均值回归假设
        let divY = max(0.0, item.div)

        // 估算分红派息率与留存收益率：payout ≈ div * PE / 100
        let payoutEst: Double = {
            if hasPeDistortion || item.pe <= 0 { return 0.30 }
            return min(0.75, max(0.10, (item.div * item.pe) / 100.0))
        }()
        let retention = 1.0 - payoutEst
        // 内生盈利增速 g ≈ ROE × 留存率 × 周期折算系数（防止高 ROE 永续线性外推）
        let rawG = hasPeDistortion ? 2.5 : (item.roe * retention * 0.72)
        let growthG = min(11.5, max(1.5, rawG))

        // 估值均值回归年化弹性：优先采用 10 年中位数真实比率，其次按温度偏离中枢估算
        let revAnnual: Double = {
            if !hasPeDistortion, let band = peBand, band.current > 0 {
                let ratio = band.p50 / band.current
                let clamped = min(1.85, max(0.55, ratio))
                return (pow(clamped, 1.0 / Double(horizon)) - 1.0) * 100.0
            }
            if let band = pbBand, band.current > 0 {
                let ratio = band.p50 / band.current
                let clamped = min(1.75, max(0.60, ratio))
                return (pow(clamped, 1.0 / Double(horizon)) - 1.0) * 100.0
            }
            return (50.0 - temperature) * 0.11
        }()
        let revClamped = min(10.0, max(-8.0, revAnnual))
        let total = min(22.0, max(1.5, divY + growthG + revClamped))

        let exp = "基于约翰·博格预期收益公式（未来 \(horizon) 年均值回归假设）：初始股息率 \(Fmt.num(divY, digits: 2))% + 留存盈利内生复利 \(Fmt.num(growthG, digits: 1))%（留存率约 \(Int(retention * 100))% × ROE \(Fmt.num(item.roe, digits: 1))% 保守折算） + 估值向历史中枢回归年化弹性 \(Fmt.signed(revClamped, digits: 1, suffix: "%"))。"

        return BogleReturnDecomposition(
            dividendYieldPct: divY,
            earningsGrowthPct: growthG,
            valuationReversionPct: revClamped,
            totalExpectedPct: total,
            retentionRatio: retention,
            reversionHorizonYears: horizon,
            explanation: exp
        )
    }

    private static func buildDisciplineTiers(
        item: EvaItem,
        currentStage: DCATempStage,
        peBand: ValuationBandStats?,
        pbBand: ValuationBandStats?,
        hasPeDistortion: Bool
    ) -> [DCADisciplineTier] {
        func peText(lo: Double?, hi: Double?) -> String {
            if hasPeDistortion { return "PE失真(看PB)" }
            guard let b = peBand else {
                if let h = hi, lo == nil { return "PE分位 <\(Int(h))%" }
                if let l = lo, hi == nil { return "PE分位 ≥\(Int(l))%" }
                return "PE分位 \(Int(lo ?? 0))–\(Int(hi ?? 100))%"
            }
            let mapVal: (Double) -> Double = { p in
                switch Int(p) {
                case 15: return (b.p10 + b.p20) / 2.0
                case 30: return b.p30
                case 45: return (b.p30 + b.p50) / 2.0
                case 65: return (b.p50 + b.p70) / 2.0
                case 80: return b.p80
                default: return b.p50
                }
            }
            if let h = hi, lo == nil { return "PE ≤ \(Fmt.num(mapVal(h), digits: 1))x" }
            if let l = lo, hi == nil { return "PE ≥ \(Fmt.num(mapVal(l), digits: 1))x" }
            return "\(Fmt.num(mapVal(lo ?? 0), digits: 1))–\(Fmt.num(mapVal(hi ?? 100), digits: 1))x"
        }

        func pbText(lo: Double?, hi: Double?) -> String {
            guard let b = pbBand else {
                if let h = hi, lo == nil { return "PB分位 <\(Int(h))%" }
                if let l = lo, hi == nil { return "PB分位 ≥\(Int(l))%" }
                return "PB分位 \(Int(lo ?? 0))–\(Int(hi ?? 100))%"
            }
            let mapVal: (Double) -> Double = { p in
                switch Int(p) {
                case 15: return (b.p10 + b.p20) / 2.0
                case 30: return b.p30
                case 45: return (b.p30 + b.p50) / 2.0
                case 65: return (b.p50 + b.p70) / 2.0
                case 80: return b.p80
                default: return b.p50
                }
            }
            if let h = hi, lo == nil { return "PB ≤ \(Fmt.num(mapVal(h), digits: 2))x" }
            if let l = lo, hi == nil { return "PB ≥ \(Fmt.num(mapVal(l), digits: 2))x" }
            return "\(Fmt.num(mapVal(lo ?? 0), digits: 2))–\(Fmt.num(mapVal(hi ?? 100), digits: 2))x"
        }

        let specs: [(DCATempStage, Double?, Double?, Double, String, String, Int)] = [
            (.freezing,   nil, 15,  hasPeDistortion ? 0.8 : 2.2, "黄金坑重仓倍投", "启用预留安全垫，每期 2.2× 加速收集低价筹码", 0),
            (.deepLow,    15,  30,  hasPeDistortion ? 0.6 : 1.6, "深度低估加倍投", "胜率与赔率共振区，执行 1.6× 越跌越买", 0),
            (.mildLow,    30,  45,  hasPeDistortion ? 0.5 : 1.2, "舒适低估稳步投", "安全边际充足，执行 1.2× 稳定建仓", 0),
            (.fair,       45,  65,  0.9, "合理中枢纪律投", "估值回归中轨，保持 0.9×–1.0× 常规节奏", 0),
            (.elevated,   65,  80,  0.4, "偏高缩量 / 备止盈", "缩减定投至 0.4× 或暂停新增，盈利超 30% 可先落袋 15%", 15),
            (.overheated, 80,  nil, 0.0, "暂停加仓 · 分批止盈", "严禁高位追买！每月分批止盈 25%–30% 转入短债/低估标的", 30)
        ]

        return specs.enumerated().map { idx, s in
            DCADisciplineTier(
                id: idx,
                stage: s.0,
                tempRangeLabel: s.0.rangeText,
                peTriggerText: peText(lo: s.1, hi: s.2),
                pbTriggerText: pbText(lo: s.1, hi: s.2),
                multiplier: s.3,
                actionTitle: s.4,
                actionDetail: s.5,
                takeProfitPct: s.6,
                isCurrent: s.0 == currentStage
            )
        }
    }

    private static func buildRiskWarnings(
        item: EvaItem,
        prof: IndexValuationProfile,
        temperature: Double,
        hasPeDistortion: Bool,
        divSpread: Double,
        liqScore: Double,
        erp: Double
    ) -> [String] {
        var list: [String] = []
        if hasPeDistortion {
            list.append("盈利失真红线：指数当前 PE 异常/亏损，切勿误将 0% PE 分位当成便宜筹码，需先确认行业营收与现金流止跌企稳。")
        }
        if abs(item.pbPct - item.pePct) >= 32 && !hasPeDistortion {
            list.append("估值结构背离：PE 分位（\(Fmt.num(item.pePct, digits: 0))%）与 PB 分位（\(Fmt.num(item.pbPct, digits: 0))%）差距过大，须结合 ROE 周期判断是“高景气顶峰”还是“盈利底部”。")
        }
        if prof.volatilityTier == "极高波" {
            list.append("高波动回撤约束：该指数历史上常见 35%–55% 级别回撤，单品种定投周期至少预留 3–5 年，且严禁加杠杆或满仓单押。")
        }
        if prof.category == .global || prof.category == .hkOverseas {
            list.append("汇率与场内溢价风险：跨境 ETF 同时暴露汇率波动与美债利率折现风险，下单前务必检查场内 IOPV 折溢价率（溢价 >2% 改用场外联接）。")
        }
        if prof.method == .pbRoe && !hasPeDistortion {
            list.append("周期顶底反直觉法则：强周期板块往往在景气最高点呈现“极低 PE”、在景气冰点呈现“极高 PE”，定投须以 PB 分位与产能出清节奏为准。")
        }
        if temperature >= 72 {
            list.append("高位拥挤回撤警告：当前综合估值温度 \(Fmt.num(temperature, digits: 1))° 已处历史高位区，新增资金盈亏比偏低，严守止盈纪律比盲目死拿更重要。")
        }
        if liqScore <= 42 {
            list.append("宏观流动性偏紧：当前对应市场流动性读数偏低（\(Fmt.num(liqScore, digits: 1))），估值修复可能耗时较长，建议拉长单笔扣款间隔。")
        }
        if list.count < 2 {
            list.append("定投纪律底线：再低的估值也可能在极端情绪下继续下跌 15%–25%，切忌在低估初期一把梭哈打光子弹，务必分 12–24 期平滑建仓。")
        }
        return Array(list.prefix(4))
    }

    // MARK: 7. 专业级资金加权年化收益率（XIRR）求解器（区间扩展 + 二分法）

    /// cashFlows: [(日期间隔天数, 现金流金额)]，投入为负数，期末总资产/赎回为正数
    static func solveXIRR(cashFlows: [(days: Double, amount: Double)]) -> Double? {
        guard cashFlows.count >= 2 else { return nil }
        let hasNeg = cashFlows.contains { $0.amount < 0 }
        let hasPos = cashFlows.contains { $0.amount > 0 }
        guard hasNeg && hasPos, cashFlows.allSatisfy({ $0.days.isFinite && $0.amount.isFinite }),
              let origin = cashFlows.first(where: { $0.amount != 0 })?.days,
              cashFlows.contains(where: { $0.amount != 0 && $0.days != origin }) else { return nil }

        func npv(_ r: Double) -> Double {
            var sum = 0.0
            for cf in cashFlows {
                let t = (cf.days - origin) / 365.25
                sum += cf.amount / pow(1.0 + r, t)
            }
            return sum
        }

        var lo = -0.85, hi = 3.0
        var fLo = npv(lo), fHi = npv(hi)
        for _ in 0..<10 where fLo * fHi > 0 {
            lo = (1 + lo) / 2 - 1
            hi = hi * 2
            fLo = npv(lo)
            fHi = npv(hi)
        }
        guard fLo.isFinite, fHi.isFinite, fLo * fHi <= 0 else { return nil }

        var mid = 0.0
        for _ in 0..<56 {
            mid = (lo + hi) * 0.5
            let fMid = npv(mid)
            guard fMid.isFinite else { return nil }
            if fMid == 0 || hi - lo < 1e-10 { break }
            if fLo * fMid <= 0 {
                hi = mid
            } else {
                lo = mid
            }
        }
        return mid * 100.0
    }

    // MARK: 8. 任意起投日期滚动定投胜率矩阵（1年 / 2年 / 3年 / 5年真实历史分布）

    struct DCARollingHorizonStat: Identifiable {
        let months: Int
        let sampleCount: Int
        let winRatePct: Double
        let medianReturnPct: Double
        let medianXIRR: Double?
        let p25ReturnPct: Double
        let p75ReturnPct: Double
        let worstReturnPct: Double
        var id: Int { months }
        var label: String { "滚动 \(months / 12) 年" }
    }

    static func computeRollingWinRates(
        points: [(dateStr: String, date: Date, price: Double)],
        monthlyHorizons: [Int] = [12, 24, 36, 60]
    ) -> [DCARollingHorizonStat] {
        guard points.count >= 13, points.allSatisfy({ $0.price > 0 && $0.price.isFinite }) else { return [] }
        let n = points.count
        // 滚动区间不能跨缺失月份，收益计算复用倒数前缀和。
        var gaps = Array(repeating: 0, count: n)
        var priorMonth: Int?
        for i in points.indices {
            guard let month = PlanCalendar.period(points[i].dateStr, frequency: "每月") else { return [] }
            if let priorMonth { gaps[i] = gaps[i - 1] + (month == priorMonth + 1 ? 0 : 1) }
            priorMonth = month
        }
        var invPrefix = [Double](repeating: 0.0, count: n + 1)
        for i in 0..<n {
            invPrefix[i + 1] = invPrefix[i] + 1.0 / max(1e-6, points[i].price)
        }
        var out: [DCARollingHorizonStat] = []
        for h in monthlyHorizons {
            guard h > 0, n > h else { continue }
            var rets: [Double] = []
            rets.reserveCapacity(n - h)
            var xirrs: [Double] = []
            for start in 0..<(n - h) {
                let end = start + h
                let startDate = points[start].date
                let elapsed = points[end].date.timeIntervalSince(startDate) / 86400
                guard gaps[end] == gaps[start], elapsed > 0 else { continue }
                let finalValue = (invPrefix[end] - invPrefix[start]) * points[end].price
                rets.append((finalValue / Double(h) - 1) * 100)
                var flows: [(days: Double, amount: Double)] = []
                for j in start..<end {
                    flows.append((points[j].date.timeIntervalSince(startDate) / 86400, -1))
                }
                flows.append((elapsed, finalValue))
                if let rate = solveXIRR(cashFlows: flows) { xirrs.append(rate) }
            }
            rets.sort()
            xirrs.sort()
            guard !rets.isEmpty else { continue }
            let wins = rets.filter { $0 > 0 }.count
            func q(_ arr: [Double], _ p: Double) -> Double {
                let pos = Double(arr.count - 1) * p
                let lo = Int(floor(pos)), hi = Int(ceil(pos))
                return arr[lo] + (arr[hi] - arr[lo]) * (pos - Double(lo))
            }
            out.append(DCARollingHorizonStat(
                months: h,
                sampleCount: rets.count,
                winRatePct: Double(wins) / Double(rets.count) * 100.0,
                medianReturnPct: q(rets, 0.50),
                medianXIRR: xirrs.isEmpty ? nil : q(xirrs, 0.50),
                p25ReturnPct: q(rets, 0.25),
                p75ReturnPct: q(rets, 0.75),
                worstReturnPct: rets.first ?? 0.0
            ))
        }
        return out
    }

    // MARK: 9. 全 7 种定投策略无未来函数回测引擎（后台线程运行，含股息再投资与实盘费率）

    struct DCAStrategyPKRow: Identifiable {
        let modeId: Int
        let title: String
        let totalRet: Double
        let xirr: Double?
        let maxDD: Double
        let finalValue: Double
        let invested: Double
        let cashPool: Double
        let costAdvPct: Double
        var id: Int { modeId }
    }

    static func estimateAnnualDivYield(forCode code: String, eva: EvaPack?) -> Double {
        if let it = eva?.items.first(where: { $0.code.caseInsensitiveCompare(code) == .orderedSame }), it.div > 0 {
            return min(8.0, it.div)
        }
        return 1.8
    }

    struct ValuationObservation {
        let value: Double
        let rank: Double?
    }

    /// 按原始估值日期计算历史分位，再对齐成交样本。月度数据次月才可用，重复引用不增加样本数。
    /// 树状数组只加入当时可见的观测，7 个策略共享计算结果。并列值使用中秩。
    static func valuationHistory(_ history: [TimePoint], on dates: [String]) -> [ValuationObservation?] {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0) ?? .current
        var unique: [String: Double] = [:]
        for point in history where point.dateStr.count == 7 || point.dateStr.count == 10 {
            let day = point.dateStr.count == 7 ? point.dateStr + "-01" : point.dateStr
            guard PlanCalendar.period(day, frequency: "每月") != nil else { continue }
            let key = point.dateStr.count == 7 ? point.dateStr + "-32" : point.dateStr
            unique[key] = point.value
        }
        let keys = unique.keys.sorted()
        let values = Set(unique.values.filter { $0.isFinite && $0 > 0 }).sorted()
        var positions: [Double: Int] = [:]
        for (i, value) in values.enumerated() { positions[value] = i + 1 }
        var tree = Array(repeating: 0, count: values.count + 1)
        func count(_ index: Int) -> Int {
            var i = index, sum = 0
            while i > 0 { sum += tree[i]; i &= i - 1 }
            return sum
        }
        var cursor = 0, total = 0
        var last: ValuationObservation?
        var validThrough = Date.distantPast
        return dates.map { day -> ValuationObservation? in
            while cursor < keys.count && keys[cursor] <= day {
                let key = keys[cursor]
                cursor += 1
                guard let value = unique[key], let position = positions[value] else { last = nil; continue }
                var i = position
                while i < tree.count { tree[i] += 1; i += i & (-i) }
                total += 1
                let rank = 50.0 * Double(count(position - 1) + count(position)) / Double(total)
                last = ValuationObservation(value: value, rank: total >= 6 ? rank : nil)
                let monthly = key.hasSuffix("-32")
                let stamp = DateParse.parse(monthly ? String(key.prefix(7)) + "-01" : key)
                let monthEnd = monthly ? (cal.range(of: .day, in: .month, for: stamp)?.count ?? 28) - 1 : 0
                validThrough = stamp.addingTimeInterval(Double(45 + monthEnd) * 86400)
            }
            return last != nil && DateParse.parse(day) <= validThrough ? last : nil
        }
    }

    static func computeDCARun(
        fullPoints: [(dateStr: String, date: Date, price: Double)],
        allPEHistory: [ValuationObservation?],
        allPBHistory: [ValuationObservation?],
        startIndex: Int,
        modeId: Int,
        periodsPerYear: Double,
        perPeriodAmount: Double,
        lowMultiplier: Double,
        takeProfitPct: Double,
        targetProfitPct: Double = 25.0,
        includeDividend: Bool,
        annualDivYieldPct: Double,
        feeRate: Double,
        isMonthlyFreq: Bool,
        isBiweeklyFreq: Bool
    ) -> (
        normalInvested: Double, normalValue: Double, normalRet: Double, normalXIRR: Double?, normalMaxDD: Double, normalWinRate: Double,
        smartInvested: Double, smartValue: Double, smartCashPool: Double, smartRet: Double, smartXIRR: Double?, smartMaxDD: Double, smartWinRate: Double,
        lumpSumRet: Double, lumpSumMaxDD: Double, costAdvPct: Double,
        lowInv: Double, midInv: Double, highInv: Double, tpEvents: Int,
        valuationPeriods: Int, priceFallbackPeriods: Int, warmupPeriods: Int,
        cNorm: [TimePoint], cSmart: [TimePoint], cLump: [TimePoint], yearlyRows: [DCAYearRow],
        priceCurve: [TimePoint], normCostCurve: [TimePoint], smartCostCurve: [TimePoint],
        maxFloatingLossYuan: Double, maxUnderwaterPeriods: Int, peakPeriodAmount: Double, peakYearAmount: Double, smartSharpe: Double?
    )? {
        guard fullPoints.indices.contains(startIndex), (0...6).contains(modeId),
              periodsPerYear.isFinite, (1...366).contains(periodsPerYear), perPeriodAmount.isFinite,
              perPeriodAmount > 0, (0..<1).contains(feeRate),
              (0...100).contains(annualDivYieldPct), lowMultiplier.isFinite, lowMultiplier > 0,
              takeProfitPct.isFinite, targetProfitPct.isFinite,
              fullPoints.allSatisfy({ $0.price.isFinite && $0.price > 0 }),
              fullPoints.indices.dropFirst().allSatisfy({ fullPoints[$0].date > fullPoints[$0-1].date }) else { return nil }
        let activeCount = fullPoints.count - startIndex
        guard activeCount >= 6 else { return nil }
        let allPrices = fullPoints.map(\.price)

        var normShares = 0.0, normInv = 0.0
        var smartShares = 0.0, smartInv = 0.0, smartCash = 0.0
        var normUnits = 0.0, normUnitNav = 1.0
        var smartUnits = 0.0, smartUnitNav = 1.0
        var valuationPeriods = 0, priceFallbackPeriods = 0, warmupPeriods = 0
        var lowInv = 0.0, midInv = 0.0, highInv = 0.0
        var tpEvents = 0
        var normWins = 0, smartWins = 0
        var normPeakNav = 1.0, normMaxDD = 0.0
        var smartPeakNav = 1.0, smartMaxDD = 0.0
        var lumpPeakNav = 1.0, lumpMaxDD = 0.0
        var maxFloatingLossYuan = 0.0
        var curUnderwaterPeriods = 0, maxUnderwaterPeriods = 0
        var peakPeriodAmount = 0.0, peakYearAmount = 0.0, recentContributions = 0.0
        var firstRecentFlow = 0
        var cycleBasis = 0.0, smartBookCost = 0.0
        var investedPeriods = 0
        var smartPeriodNavRets: [Double] = []
        var prevSmartUnitNav = 1.0
        var normCF: [(days: Double, amount: Double)] = []
        var smartCF: [(days: Double, amount: Double)] = []
        var cNorm: [TimePoint] = [], cSmart: [TimePoint] = [], cLump: [TimePoint] = []
        var cPrice: [TimePoint] = [], cNormCost: [TimePoint] = [], cSmartCost: [TimePoint] = []
        var byYear: [String: (normInv: Double, normVal: Double, smartInv: Double, smartVal: Double, tempSum: Double, tempCnt: Int, cash: Double)] = [:]

        let startDate = fullPoints[startIndex].date
        let startPrice = max(0.0001, fullPoints[startIndex].price)
        var previousDays = 0.0
        let maWindow = max(12, Int(round(periodsPerYear)))
        let divRate = includeDividend ? (annualDivYieldPct / 100.0) : 0.0
        let feeMult = max(0.0, 1.0 - feeRate)

        for globalIdx in startIndex..<fullPoints.count {
            let pt = fullPoints[globalIdx]
            let px = pt.price
            let daysSinceStart = max(0.0, pt.date.timeIntervalSince(startDate) / 86400.0)
            let dtDays = max(0.0, daysSinceStart - previousDays)

            // 仅用上一采样日及更早的信号，避免同一收盘价同时产生信号和成交。
            let signal = max(0, globalIdx - 1)
            let signalPx = allPrices[signal]
            let tempPct: Double
            let pe = globalIdx > 0 && signal < allPEHistory.count ? allPEHistory[signal] : nil
            let pb = globalIdx > 0 && signal < allPBHistory.count ? allPBHistory[signal] : nil
            let peVal = pe?.value ?? 0
            if let pePct = pe?.rank {
                valuationPeriods += 1
                tempPct = 0.65 * pePct + 0.35 * (pb?.rank ?? pePct)
            } else if let pbPct = pb?.rank {
                valuationPeriods += 1
                tempPct = pbPct
            } else {
                let winStart = max(0, signal - maWindow * 3 + 1)
                var score = 0.0
                let len = signal - winStart + 1
                for k in winStart...signal {
                    if allPrices[k] < signalPx { score += 1 }
                    else if allPrices[k] == signalPx { score += 0.5 }
                }
                if len < 6 {
                    warmupPeriods += 1
                    tempPct = 50
                } else {
                    priceFallbackPeriods += 1
                    tempPct = score / Double(len) * 100.0
                }
            }

            let signalShares = smartShares
            // 2) 可选股息再投资，决策只使用上一期份额
            // 未投入现金按零收益处理
            if divRate > 0 && dtDays > 0 {
                let g = pow(1.0 + divRate, dtDays / 365.0)
                if normShares > 0 { normShares *= g }
                if smartShares > 0 { smartShares *= g }
            }
            previousDays = daysSinceStart
            if normUnits > 0 { normUnitNav = (normShares * px) / normUnits }
            if smartUnits > 0 { smartUnitNav = (smartShares * px + smartCash) / smartUnits }

            // 3) 普通等额定投
            normInv += perPeriodAmount
            normShares += (perPeriodAmount * feeMult) / px
            normUnits += perPeriodAmount / max(normUnitNav, 1e-6)
            normCF.append((daysSinceStart, -perPeriodAmount))

            // 4) 7 大机构智能定投策略决策
            let stepIdx = globalIdx - startIndex
            var mult = 1.0
            switch modeId {
            case 0: // 估值温度倍投
                if tempPct < 15 { mult = lowMultiplier }
                else if tempPct < 30 { mult = (1.0 + lowMultiplier) * 0.5 }
                else if tempPct < 70 { mult = 1.0 }
                else if tempPct < 80 { mult = 0.4 }
                else { mult = 0.0 }
            case 1: // 倍投 + 止盈轮动
                if tempPct < 15 { mult = lowMultiplier }
                else if tempPct < 30 { mult = (1.0 + lowMultiplier) * 0.5 }
                else if tempPct < 65 { mult = 1.0 }
                else if tempPct < takeProfitPct { mult = 0.35 }
                else {
                    mult = 0.0
                    let redeemRatio = isMonthlyFreq ? 0.20 : (isBiweeklyFreq ? 0.12 : 0.06)
                    if smartShares > 0 {
                        let rs = smartShares * redeemRatio
                        smartBookCost *= max(0, 1 - rs / smartShares)
                        smartShares -= rs
                        smartCash += rs * px * feeMult
                        tpEvents += 1
                    }
                }
                if tempPct < 35 && smartCash > 100 {
                    let redeploy = smartCash * (isMonthlyFreq ? 0.35 : 0.18)
                    smartCash -= redeploy
                    smartBookCost += redeploy
                    cycleBasis += redeploy
                    smartShares += (redeploy * feeMult) / px
                }
            case 2: // 格雷厄姆盈利收益率法
                if globalIdx > 0 && peVal > 0 {
                    let ey = 100.0 / peVal
                    if ey >= 10.0 { mult = lowMultiplier }
                    else if ey >= 8.0 { mult = 1.25 }
                    else if ey >= 6.4 { mult = 0.75 }
                    else {
                        mult = 0.0
                        if smartShares > 0 {
                            let rs = smartShares * (isMonthlyFreq ? 0.15 : 0.05)
                            smartBookCost *= max(0, 1 - rs / smartShares)
                            smartShares -= rs
                            smartCash += rs * px * feeMult
                            tpEvents += 1
                        }
                    }
                } else {
                    if tempPct < 25 { mult = lowMultiplier }
                    else if tempPct < 60 { mult = 1.0 }
                    else if tempPct < 80 { mult = 0.5 }
                    else { mult = 0.0 }
                }
            case 3: // 估值 × 年线双核
                let maStart = max(0, signal - maWindow + 1)
                var maSum = 0.0
                for k in maStart...signal { maSum += allPrices[k] }
                let maVal = maSum / Double(max(1, signal - maStart + 1))
                let devPct = maVal > 0 ? ((signalPx / maVal - 1.0) * 100.0) : 0
                if tempPct < 30 {
                    mult = lowMultiplier + (devPct <= -8.0 ? 0.5 : 0.0)
                } else if tempPct < 70 {
                    mult = devPct <= -10.0 ? 1.3 : 1.0
                } else {
                    mult = devPct >= 20.0 ? 0.0 : 0.35
                }
            case 4: // 价值平均法 (Value Averaging)
                let rate = pow(1.08, 1.0 / periodsPerYear) - 1
                let targetVal = perPeriodAmount * (pow(1 + rate, Double(stepIdx + 1)) - 1) / rate
                let gap = targetVal - signalShares * signalPx
                let maxCap = perPeriodAmount * lowMultiplier
                if gap >= 0 {
                    mult = min(maxCap, gap) / perPeriodAmount
                } else if gap < -perPeriodAmount * 0.5 && smartShares > 0 {
                    mult = 0.0
                    let rs = min(signalShares * 0.25, -gap * 0.45 / signalPx)
                    let trimAmt = rs * px
                    smartBookCost *= max(0, 1 - rs / smartShares)
                    smartShares -= rs
                    smartCash += trimAmt * feeMult
                    tpEvents += 1
                } else {
                    mult = 0.0
                }
            case 6: // 目标收益止盈循环（Target Profit Reset）
                let curHoldRet = cycleBasis > 0 ? ((signalShares * signalPx / cycleBasis - 1.0) * 100.0) : 0.0
                let cashBeforeSale = smartCash
                if smartShares > 0 && stepIdx >= 6 && curHoldRet >= max(10.0, targetProfitPct) && signalShares * signalPx > perPeriodAmount * 3 {
                    let rs = smartShares * 0.80
                    smartBookCost *= max(0, 1 - rs / smartShares)
                    smartShares -= rs
                    cycleBasis = smartShares * px
                    smartCash += rs * px * feeMult
                    tpEvents += 1
                    mult = tempPct < 35 ? 1.2 : 0.5
                } else if tempPct < 25 {
                    mult = lowMultiplier
                } else if tempPct < 65 {
                    mult = 1.0
                } else {
                    mult = 0.6
                }
                if tempPct < 30 && cashBeforeSale > perPeriodAmount * 2 {
                    let redeploy = cashBeforeSale * (isMonthlyFreq ? 0.25 : 0.12)
                    smartCash -= redeploy
                    smartBookCost += redeploy
                    cycleBasis += redeploy
                    smartShares += (redeploy * feeMult) / px
                }
            default: // 5: 回撤阶梯微笑补仓（无PE依赖，适合所有标的）
                let winStart = max(0, signal - maWindow * 2 + 1)
                var peakP = signalPx
                for k in winStart...signal where allPrices[k] > peakP { peakP = allPrices[k] }
                let dd = peakP > 0 ? ((signalPx / peakP - 1.0) * 100.0) : 0.0
                if dd <= -28.0 { mult = lowMultiplier }
                else if dd <= -18.0 { mult = (1.0 + lowMultiplier) * 0.5 }
                else if dd <= -8.0 { mult = 1.15 }
                else if dd >= -2.0 && tempPct >= 75 { mult = 0.3 }
                else { mult = 1.0 }
            }

            let amt = max(0.0, perPeriodAmount * mult)
            if amt > peakPeriodAmount { peakPeriodAmount = amt }
            if amt > 0 {
                smartInv += amt
                smartBookCost += amt
                cycleBasis += amt
                smartShares += (amt * feeMult) / px
                smartUnits += amt / max(smartUnitNav, 1e-6)
                smartCF.append((daysSinceStart, -amt))
                recentContributions += amt
                while firstRecentFlow < smartCF.count && daysSinceStart - smartCF[firstRecentFlow].days >= 365 {
                    recentContributions += smartCF[firstRecentFlow].amount
                    firstRecentFlow += 1
                }
                peakYearAmount = max(peakYearAmount, recentContributions)
                if tempPct < 30 { lowInv += amt }
                else if tempPct < 70 { midInv += amt }
                else { highInv += amt }
            }

            let nVal = normShares * px
            let sVal = smartShares * px + smartCash
            let nRet = normInv > 0 ? (nVal / normInv - 1.0) * 100.0 : 0
            let sRet = smartInv > 0 ? (sVal / smartInv - 1.0) * 100.0 : 0
            let divFactor = divRate > 0 ? pow(1.0 + divRate, daysSinceStart / 365.0) : 1.0
            let lRet = ((px * divFactor * feeMult) / startPrice - 1.0) * 100.0
            if nRet > 0 { normWins += 1 }
            if smartInv > 0 { investedPeriods += 1 }
            if sRet > 0 { smartWins += 1 }

            let floatDiffYuan = sVal - smartInv
            if floatDiffYuan < maxFloatingLossYuan { maxFloatingLossYuan = floatDiffYuan }
            if floatDiffYuan < 0 {
                curUnderwaterPeriods += 1
                if curUnderwaterPeriods > maxUnderwaterPeriods { maxUnderwaterPeriods = curUnderwaterPeriods }
            } else {
                curUnderwaterPeriods = 0
            }

            let nNav = normUnits > 0 ? (nVal / normUnits) : 1.0
            let sNav = smartUnits > 0 ? (sVal / smartUnits) : 1.0
            if stepIdx > 0 && smartUnits > 0 && prevSmartUnitNav > 1e-6 {
                smartPeriodNavRets.append(sNav / prevSmartUnitNav - 1.0)
            }
            prevSmartUnitNav = sNav
            let lNav = (px * divFactor * feeMult) / startPrice
            if nNav > normPeakNav { normPeakNav = nNav }
            if sNav > smartPeakNav { smartPeakNav = sNav }
            if lNav > lumpPeakNav { lumpPeakNav = lNav }
            if normPeakNav > 0 { normMaxDD = min(normMaxDD, (nNav / normPeakNav - 1.0) * 100.0) }
            if smartPeakNav > 0 { smartMaxDD = min(smartMaxDD, (sNav / smartPeakNav - 1.0) * 100.0) }
            if lumpPeakNav > 0 { lumpMaxDD = min(lumpMaxDD, (lNav / lumpPeakNav - 1.0) * 100.0) }

            cNorm.append(TimePoint(dateStr: pt.dateStr, value: (nRet * 10).rounded() / 10))
            cSmart.append(TimePoint(dateStr: pt.dateStr, value: (sRet * 10).rounded() / 10))
            cLump.append(TimePoint(dateStr: pt.dateStr, value: (lRet * 10).rounded() / 10))

            // 真实微笑曲线：归一化市价 vs 普通定投持仓均价 vs 智能定投持仓均价（以起投价为 100）
            let normCostPx = normShares > 0 ? (normInv / normShares) : px
            let smartCostPx = smartShares > 0 ? max(0.0001, smartBookCost / smartShares) : px
            cPrice.append(TimePoint(dateStr: pt.dateStr, value: (px / startPrice * 1000.0).rounded() / 10.0))
            cNormCost.append(TimePoint(dateStr: pt.dateStr, value: (normCostPx / startPrice * 1000.0).rounded() / 10.0))
            cSmartCost.append(TimePoint(dateStr: pt.dateStr, value: (smartCostPx / startPrice * 1000.0).rounded() / 10.0))

            let yr = String(pt.dateStr.prefix(4))
            let prev = byYear[yr]
            byYear[yr] = (normInv, nVal, smartInv, sVal, (prev?.tempSum ?? 0) + tempPct, (prev?.tempCnt ?? 0) + 1, smartCash)
        }

        guard normInv > 0, smartInv > 0, let lastPt = fullPoints.last else { return nil }
        let finalDays = lastPt.date.timeIntervalSince(startDate) / 86400.0
        let nValFinal = normShares * lastPt.price
        let sValFinal = smartShares * lastPt.price + smartCash
        normCF.append((finalDays, nValFinal))
        smartCF.append((finalDays, sValFinal))

        let normAvgCost = normShares > 0 ? (normInv / normShares) : lastPt.price
        let smartAvgCost = smartShares > 0 ? (smartBookCost / smartShares) : lastPt.price
        let costAdv = normAvgCost > 0 ? ((1.0 - smartAvgCost / normAvgCost) * 100.0) : 0

        let smartSharpe: Double? = {
            guard smartPeriodNavRets.count >= 6 else { return nil }
            let rfP = 0.02 / periodsPerYear
            let meanR = smartPeriodNavRets.reduce(0, +) / Double(smartPeriodNavRets.count)
            let varR = smartPeriodNavRets.reduce(0.0) { $0 + ($1 - meanR) * ($1 - meanR) } / Double(smartPeriodNavRets.count)
            let sd = sqrt(varR)
            return sd > 1e-8 ? ((meanR - rfP) / sd) * sqrt(periodsPerYear) : nil
        }()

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
        let finalDivFactor = divRate > 0 ? pow(1.0 + divRate, finalDays / 365.0) : 1.0

        return (
            normInv, nValFinal, (nValFinal / normInv - 1.0) * 100.0, solveXIRR(cashFlows: normCF), normMaxDD, Double(normWins) / Double(activeCount) * 100.0,
            smartInv, sValFinal, smartCash, (sValFinal / smartInv - 1.0) * 100.0, solveXIRR(cashFlows: smartCF), smartMaxDD, Double(smartWins) / Double(max(1, investedPeriods)) * 100.0,
            ((lastPt.price * finalDivFactor * feeMult) / startPrice - 1.0) * 100.0, lumpMaxDD, costAdv,
            lowInv, midInv, highInv, tpEvents, valuationPeriods, priceFallbackPeriods, warmupPeriods,
            cNorm.renderSampled(maxPoints: 180), cSmart.renderSampled(maxPoints: 180), cLump.renderSampled(maxPoints: 180), yearlyList,
            cPrice.renderSampled(maxPoints: 160), cNormCost.renderSampled(maxPoints: 160), cSmartCost.renderSampled(maxPoints: 160),
            maxFloatingLossYuan, maxUnderwaterPeriods, peakPeriodAmount, peakYearAmount, smartSharpe
        )
    }

    // MARK: 10. 多指数四象限组合联合定投回测引擎（支持年度动态再平衡 vs 单宽基基准对比）

    struct PortfolioDCALegSummary: Identifiable {
        let code: String
        let name: String
        let targetWeightPct: Double
        let endWeightPct: Double
        let finalValue: Double
        let investedShare: Double
        var id: String { code }
    }

    struct PortfolioDCAResult {
        let periods: Int
        let dateRangeText: String
        let invested: Double
        let finalValue: Double
        let totalRet: Double
        let xirr: Double?
        let maxDD: Double
        let sharpe: Double?
        let benchRet: Double
        let benchXIRR: Double?
        let benchMaxDD: Double
        let ddReductionPct: Double
        let rebalanceCount: Int
        let curvePort: [TimePoint]
        let curveBench: [TimePoint]
        let legSummaries: [PortfolioDCALegSummary]
    }

    static func computePortfolioDCARun(
        legs: [(code: String, name: String, weight: Double, divYieldPct: Double, points: [(dateStr: String, date: Date, price: Double)])],
        perPeriodAmount: Double,
        rebalanceAnnual: Bool,
        includeDividend: Bool,
        feeRate: Double
    ) -> PortfolioDCAResult? {
        let validLegs = legs.filter { $0.weight > 0.001 && $0.points.count >= 12 }
        guard validLegs.count >= 2, validLegs.count == legs.count, perPeriodAmount > 0, (0..<1).contains(feeRate) else { return nil }
        let wSum = validLegs.map(\.weight).reduce(0, +)
        guard wSum > 0, wSum.isFinite, perPeriodAmount.isFinite,
              validLegs.allSatisfy({ (0...100).contains($0.divYieldPct) }) else { return nil }
        let normW = validLegs.map { $0.weight / wSum }

        // 按年月 YYYY-MM 对齐公共交易月份
        var legMaps: [[String: (dateStr: String, date: Date, price: Double)]] = []
        var commonYMs: Set<String>? = nil
        for leg in validLegs {
            var mp: [String: (String, Date, Double)] = [:]
            for pt in leg.points where pt.price > 0 && pt.price.isFinite {
                guard PlanCalendar.period(pt.dateStr, frequency: "每月") != nil else { continue }
                let ym = String(pt.dateStr.prefix(7))
                if let prior = mp[ym], prior.1 >= pt.date { continue }
                mp[ym] = pt
            }
            legMaps.append(mp)
            let ks = Set(mp.keys)
            commonYMs = commonYMs.map { $0.intersection(ks) } ?? ks
        }
        guard let ymSet = commonYMs, ymSet.count >= 12 else { return nil }
        // 仅使用截至最后共同月份的连续数据，避免把缺失的数月算作一期收益。
        var suffix: [String] = []
        var next: Int?
        for ym in ymSet.sorted().reversed() {
            guard let month = PlanCalendar.period(ym + "-01", frequency: "每月") else { return nil }
            if let next, next != month + 1 { break }
            suffix.append(ym)
            next = month
        }
        guard suffix.count >= 12 else { return nil }
        let sortedYMs = Array(suffix.reversed())
        guard let firstYM = sortedYMs.first, let startPt0 = legMaps[0][firstYM] else { return nil }

        let k = validLegs.count
        var shares = Array(repeating: 0.0, count: k)
        var benchShares = 0.0
        var invested = 0.0
        var portUnits = 0.0, portUnitNav = 1.0
        var benchUnits = 0.0, benchUnitNav = 1.0
        var portPeak = 1.0, portMaxDD = 0.0
        var benchPeak = 1.0, benchMaxDD = 0.0
        var prevDays = 0.0
        var rebalanceCount = 0
        var portCF: [(days: Double, amount: Double)] = []
        var benchCF: [(days: Double, amount: Double)] = []
        var cPort: [TimePoint] = []
        var cBench: [TimePoint] = []
        var periodNavRets: [Double] = []
        var prevPortNav = 1.0
        let feeMult = max(0.0, 1.0 - feeRate)

        for (idx, ym) in sortedYMs.enumerated() {
            guard let refPt = legMaps[0][ym] else { return nil }
            let days = max(0.0, refPt.date.timeIntervalSince(startPt0.date) / 86400.0)
            let dtDays = max(0.0, days - prevDays)
            prevDays = days

            // 股息再投资滚存
            if includeDividend && dtDays > 0 {
                for j in 0..<k where shares[j] > 0 {
                    shares[j] *= pow(1.0 + max(0, validLegs[j].divYieldPct) / 100.0, dtDays / 365.0)
                }
                if benchShares > 0 {
                    benchShares *= pow(1.0 + max(0, validLegs[0].divYieldPct) / 100.0, dtDays / 365.0)
                }
            }

            // 估值现有资产
            var curVals = Array(repeating: 0.0, count: k)
            var totalVal = 0.0
            for j in 0..<k {
                let px = legMaps[j][ym]?.price ?? 0
                curVals[j] = shares[j] * px
                totalVal += curVals[j]
            }
            if portUnits > 0 { portUnitNav = totalVal / portUnits }
            let benchPx = refPt.price
            if benchUnits > 0 { benchUnitNav = (benchShares * benchPx) / benchUnits }

            // 每月新投入按目标权重分配
            invested += perPeriodAmount
            for j in 0..<k {
                if let px = legMaps[j][ym]?.price, px > 0 {
                    let legAmt = perPeriodAmount * normW[j]
                    shares[j] += (legAmt * feeMult) / px
                    curVals[j] = shares[j] * px
                }
            }
            portUnits += perPeriodAmount / max(portUnitNav, 1e-6)
            benchShares += (perPeriodAmount * feeMult) / benchPx
            benchUnits += perPeriodAmount / max(benchUnitNav, 1e-6)
            portCF.append((days, -perPeriodAmount))
            benchCF.append((days, -perPeriodAmount))

            // 年度自动再平衡（每年第 12 期检查偏离，恢复目标权重）
            if rebalanceAnnual && (idx + 1) % 12 == 0,
               let targets = PlanCalendar.rebalance(curVals, weights: normW, fee: feeRate) {
                for j in 0..<k {
                    guard let px = legMaps[j][ym]?.price, px > 0 else { return nil }
                    shares[j] = targets[j] / px
                }
                rebalanceCount += 1
            }

            var endTot = 0.0
            for j in 0..<k { endTot += shares[j] * (legMaps[j][ym]?.price ?? 0) }
            let endBench = benchShares * benchPx
            let pRet = invested > 0 ? (endTot / invested - 1.0) * 100.0 : 0.0
            let bRet = invested > 0 ? (endBench / invested - 1.0) * 100.0 : 0.0
            let pNav = portUnits > 0 ? (endTot / portUnits) : 1.0
            let bNav = benchUnits > 0 ? (endBench / benchUnits) : 1.0
            if idx > 0 && prevPortNav > 1e-6 { periodNavRets.append(pNav / prevPortNav - 1.0) }
            prevPortNav = pNav
            if pNav > portPeak { portPeak = pNav }
            if bNav > benchPeak { benchPeak = bNav }
            portMaxDD = min(portMaxDD, (pNav / portPeak - 1.0) * 100.0)
            benchMaxDD = min(benchMaxDD, (bNav / benchPeak - 1.0) * 100.0)

            cPort.append(TimePoint(dateStr: refPt.dateStr, value: (pRet * 10).rounded() / 10))
            cBench.append(TimePoint(dateStr: refPt.dateStr, value: (bRet * 10).rounded() / 10))
        }

        guard let lastYM = sortedYMs.last, let lastRef = legMaps[0][lastYM], invested > 0 else { return nil }
        let finalDays = lastRef.date.timeIntervalSince(startPt0.date) / 86400.0
        var finalLegVals: [Double] = []
        var finalTotal = 0.0
        for j in 0..<k {
            let v = shares[j] * (legMaps[j][lastYM]?.price ?? 0)
            finalLegVals.append(v)
            finalTotal += v
        }
        let finalBench = benchShares * lastRef.price
        portCF.append((finalDays, finalTotal))
        benchCF.append((finalDays, finalBench))

        let sharpe: Double? = {
            guard periodNavRets.count >= 6 else { return nil }
            let rfM = 0.02 / 12.0
            let meanR = periodNavRets.reduce(0, +) / Double(periodNavRets.count)
            let varR = periodNavRets.reduce(0.0) { $0 + ($1 - meanR) * ($1 - meanR) } / Double(periodNavRets.count)
            let sd = sqrt(varR)
            return sd > 1e-8 ? ((meanR - rfM) / sd) * sqrt(12.0) : nil
        }()

        let summaries: [PortfolioDCALegSummary] = (0..<k).map { j in
            PortfolioDCALegSummary(
                code: validLegs[j].code,
                name: validLegs[j].name,
                targetWeightPct: normW[j] * 100.0,
                endWeightPct: finalTotal > 0 ? (finalLegVals[j] / finalTotal * 100.0) : 0.0,
                finalValue: finalLegVals[j],
                investedShare: invested * normW[j]
            )
        }
        let firstDate = startPt0.dateStr
        let lastDate = lastRef.dateStr
        return PortfolioDCAResult(
            periods: sortedYMs.count,
            dateRangeText: "\(firstDate) → \(lastDate)",
            invested: invested,
            finalValue: finalTotal,
            totalRet: (finalTotal / invested - 1.0) * 100.0,
            xirr: solveXIRR(cashFlows: portCF),
            maxDD: portMaxDD,
            sharpe: sharpe,
            benchRet: (finalBench / invested - 1.0) * 100.0,
            benchXIRR: solveXIRR(cashFlows: benchCF),
            benchMaxDD: benchMaxDD,
            ddReductionPct: abs(benchMaxDD) - abs(portMaxDD),
            rebalanceCount: rebalanceCount,
            curvePort: cPort.renderSampled(maxPoints: 180),
            curveBench: cBench.renderSampled(maxPoints: 180),
            legSummaries: summaries
        )
    }
}
