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

