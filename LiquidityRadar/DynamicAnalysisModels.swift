import Foundation

// MARK: - 观潮 v9.6 全市场动态量化与基本面智能分析引擎（100% 基于最新实时与 341MB SQLite 真数据动态演算）

struct AnalysisDimension: Identifiable, Hashable {
    let id: String
    let title: String
    let score: Int       // 0...100
    let summary: String
}

struct RiskAlertBadge: Identifiable, Hashable {
    let id: String
    let label: String
    let detail: String
    let isDanger: Bool   // true=红牌高危, false=绿灯安全
}

struct StockRiskSnapshot {
    let pledgeRatio: Double?
    let goodwillRatio: Double?
    let unlockRatio: Double?
    let unlockDate: String?
    let unlockMvYi: Double?
    let forecastType: String?
    let forecastAmpUpper: Double?
    let surveyOrgCount: Int?
    let surveyDate: String?
    let buybackMaxYi: Double?
    let buybackProgress: String?
    let northboundMvYi: Double?
    let northboundFreePct: Double?
    let lhbNetBuyWan: Double?
    let insiderNetWanShares: Double?
    var instOrgCount: Int? = nil
    var instFundCount: Int? = nil
    var instHoldMvYi: Double? = nil
    var marginBalYi: Double? = nil
    var marginNetWan: Double? = nil
    var blockDealAmtWan: Double? = nil
    var blockPremiumPct: Double? = nil
    var blockDate: String? = nil
    var ztPoolType: String? = nil
    var ztLbc: Int? = nil
    var ztDate: String? = nil
    var cbondCode: String? = nil
    var cbondName: String? = nil
    var cbondDoubleLow: Double? = nil
    var cbondPremiumPct: Double? = nil
    var holderChgLatestPct: Double? = nil
}

struct StockDynamicReport {
    let technical: QuantTechDiagnosis?
    let totalScore: Int
    let stance: String
    let stanceTone: Int // 1=多, 0=中, -1=空
    let dimensions: [AnalysisDimension]
    let forwardPE: Double?
    let targetUpsidePct: Double?
    let highlights: [String]
    let riskBadges: [RiskAlertBadge]
    let executiveVerdict: String
    let updatedTag: String
    var industryRelativeText: String? = nil
    var dupontCashflowText: String? = nil
    var profitAccelText: String? = nil
    var actionPlaybook: String = ""
    var alphaScore: Double? = nil
    var alphaRank: Int? = nil
    var piotroskiF: Int? = nil
    var smartMoneyScore: Int? = nil
    var eventCatalystScore: Int? = nil
    var catalystTags: String? = nil
    var linkedCBondText: String? = nil
    var financialStreakText: String? = nil
}

struct IndexDynamicReport {
    let macroScore: Int
    let regimeLabel: String
    let regimeTone: Int
    let pct1Y: Double
    let pctAll: Double
    let ma60DevPct: Double
    let ma250DevPct: Double
    let rsi14: Double
    let dd52W: Double
    let tailwinds: [String]
    let headwinds: [String]
    let verdict: String
    let updatedTag: String
    var zScore: Double = 0
    var ret20d: Double = 0
    var annVol: Double? = nil
    var actionAdvice: String = ""
}

struct SectorDynamicReport {
    let score: Int
    let stanceLabel: String
    let tone: Int
    let breadthUpPct: Double
    let valuationTag: String
    let verdict: String
    let bullets: [String]
}

struct QuantTechFactor: Identifiable {
    let id: String
    let reading: String
    let score: Int
    let weight: Double
    var impact: Double { Double(score - 50) * weight }
}

struct QuantTechDiagnosis {
    let bars: [OHLCVBar]
    let date: String
    let count: Int
    let rejected: Int
    let price: Double
    let point: TechnicalReading
    let regime: String
    let bandwidthRank: Double?
    let factors: [QuantTechFactor]
    let history: SignalHistory
    let returns: [Double?]
    let summary: String
    var riskLine: Double? {
        let line = price - 2 * point.wilder.atr
        return line > 0 && line < price ? line : nil
    }
}

struct ValuationDynamicReport {
    let earningsYield: Double
    let indexERP: Double
    let divSpread: Double
    let impliedReturnPct: Double
    let dcaMultiplier: Double
    let dcaLabel: String
    let dcaTone: Int
    let cn10y: Double
    let cliScore: Double
    let verdict: String
}

