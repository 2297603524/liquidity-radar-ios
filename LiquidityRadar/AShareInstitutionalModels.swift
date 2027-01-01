import Foundation

// MARK: - 观潮 v9.5 A 股机构深水区 8 大专项模型 + 离线 SQLite 查询 + 实时直连自动更新引擎

struct AShareCBondItem: Identifiable, Hashable, Codable {
    var id: String { code }
    let code: String
    let symbol: String
    let name: String
    let price: Double
    let chgPct: Double
    let amountYi: Double
    let stockCode: String
    let stockSymbol: String
    let stockName: String
    let rating: String
    let convPrice: Double
    let convValue: Double
    let premiumPct: Double
    let doubleLow: Double
    let issueYi: Double
    let expireDate: String

    var hasValidTerms: Bool {
        convPrice > 0.01 && convValue > 0.01 && premiumPct > -900.0 && doubleLow < 900.0
    }

    func isExpired(referenceDate: String) -> Bool {
        !expireDate.isEmpty && expireDate.count >= 10 && expireDate < referenceDate
    }
}

struct DBQualityAudit {
    let totalCBonds: Int
    let validCBonds: Int
    let expiredCBonds: Int
    let totalInstRows: Int
    let fabricatedInstRows: Int
    let anomalousKlineBars: Int
    let riskCoveredStocks: Int
    let riskUncoveredStocks: Int
    let invalidCashflowRows: Int
    let marginLatestDate: String
    let remediatedAt: String
    var conflictingPrices: Int = 0
    var scanComplete: Bool = false
}

struct AShareOrgSurveyItem: Identifiable, Hashable, Codable {
    var id: String { code }
    let code: String
    let symbol: String
    let name: String
    let surveyDate: String
    let orgCount: Int
    let sampleOrg: String
    let place: String
}

struct AShareBuybackItem: Identifiable, Hashable, Codable {
    var id: String { code }
    let code: String
    let symbol: String
    let name: String
    let noticeDate: String
    let progress: String
    let amtMaxYi: Double
    let amtMinYi: Double
    let priceCap: Double
    let objective: String
}

struct AShareInsiderChgItem: Identifiable, Hashable, Codable {
    let id: String
    let code: String
    let symbol: String
    let name: String
    let changeDate: String
    let personName: String
    let position: String
    let changeWanShares: Double
    let avgPrice: Double
    let amountWan: Double
    let reason: String
}

struct ASharePledgeRiskItem: Identifiable, Hashable, Codable {
    var id: String { code }
    let code: String
    let symbol: String
    let name: String
    let tradeDate: String
    let pledgeRatio: Double
    let dealNum: Int
    let pledgeMvYi: Double
    let industry: String
}

struct AShareGoodwillRiskItem: Identifiable, Hashable, Codable {
    var id: String { code }
    let code: String
    let symbol: String
    let name: String
    let reportDate: String
    let goodwillYi: Double
    let equityRatioPct: Double
}

struct AShareNorthboundItem: Identifiable, Hashable, Codable {
    var id: String { code }
    let code: String
    let symbol: String
    let name: String
    let tradeDate: String
    let price: Double
    let chgPct: Double
    let holdMvYi: Double
    let freeRatioPct: Double
}

struct AShareConsensusItem: Identifiable, Hashable, Codable {
    var id: String { code }
    let code: String
    let symbol: String
    let name: String
    let industry: String
    let orgNum: Int
    let buyNum: Int
    let addNum: Int
    let eps2026: Double
    let eps2027: Double
    let eps2028: Double
    let targetHigh: Double
    let targetLow: Double
}


// MARK: - v11.0 终极 A 股 4 大新增机构级数据表模型与毫秒级 SQLite 查询

struct AShareQuantFactorItem: Identifiable, Hashable {
    var id: String { code }
    let code: String
    let symbol: String
    let name: String
    let industry: String
    let price: Double
    let pct: Double
    let mktcapYi: Double
    let pe: Double
    let pb: Double
    let ma20: Double
    let ma60: Double
    let ma250: Double
    let ret5d: Double
    let ret20d: Double
    let ret60d: Double
    let ret1y: Double
    let rsi14: Double
    let macdHist: Double
    let dd52w: Double
    let volRatio5d: Double
    let annVol: Double
    let sharpe: Double
    let trendState: String
    let roe3yAvg: Double
    let profitAccel: Double
    let peg: Double
    let divYears: Int
    let ocfToProfit: Double
    let upsidePct: Double
    let riskFlags: Int
    let riskSummary: String
    let techScore: Int
    let fundScore: Int
    let valScore: Int
    let growthScore: Int
    let chipScore: Int
    let safetyScore: Int
    let compositeScore: Int
    let strategyTags: String
}

struct AShareIndustryStatItem: Identifiable, Hashable {
    var id: String { industry }
    let industry: String
    let stockCount: Int
    let totalMktcapYi: Double
    let totalAmountYi: Double
    let avgPct: Double
    let upCount: Int
    let medianPe: Double
    let medianPb: Double
    let avgRoe: Double
    let avgProfitYoy: Double
    let avgScore: Double
    let leadCode: String
    let leadName: String
    let leadPct: Double
}

struct AShareInstHoldingItem: Identifiable, Hashable {
    var id: String { code }
    let code: String
    let symbol: String
    let name: String
    let reportDate: String
    let orgCount: Int
    let fundCount: Int
    let holdSharesYi: Double
    let holdMvYi: Double
    let floatRatioPct: Double
    let qoqChgPct: Double
}

struct AShareCashflowQualityItem: Identifiable, Hashable {
    var id: String { code }
    let code: String
    let symbol: String
    let name: String
    let reportDate: String
    let ocfPerShare: Double
    let ocfToProfit: Double
    let netMargin: Double
    let assetTurnover: Double
    let equityMultiplier: Double
    let roe: Double
    let qualityGrade: String
}


// MARK: - v12.0 全 36 表深度量化特征与 A 股全市场宽度体制模型

struct AShareQuantDeepItem: Identifiable, Hashable {
    var id: String { code }
    let code: String
    let symbol: String
    let name: String
    let industry: String
    let piotroskiF: Int
    let revGrowthStreak: Int
    let profitGrowthStreak: Int
    let roeStd: Double
    let gmTrend: Double
    let debtTrend: Double
    let divStreakYears: Int
    let holderChg3qPct: Double
    let holderShrinkStreak: Int
    let mom12_1: Double
    let ret120d: Double
    let pos52w: Double
    let maxDd1y: Double
    let sortino1y: Double
    let calmar1y: Double
    let amihudIlliq: Double
    let vol20d: Double
    let smartMoneyScore: Int
    let eventCatalystScore: Int
    let industryPePct: Double
    let industryRoePct: Double
    let alphaScore: Double
    let alphaRank: Int
    let alphaPct: Double
    let cbondCode: String
    let cbondName: String
    let cbondDoubleLow: Double
    let catalystTags: String
}

struct AShareMarketRegimeDay: Identifiable, Hashable {
    var id: String { dt }
    let dt: String
    let activeCount: Int
    let advCount: Int
    let decCount: Int
    let limitUpEst: Int
    let limitDownEst: Int
    let pctAboveMa20: Double
    let pctAboveMa60: Double
    let pctAboveMa250: Double
    let medianRet1d: Double
    let medianRet20d: Double
    let totalAmountYi: Double
    let regimeTag: String
}


// MARK: - v13.0 全库实证挖掘表：因子 IC / Top-30 策略净值 / 129 行业 RRG 轮动 / 指数同温历史胜率

struct AShareFactorICItem: Identifiable, Hashable {
    var id: String { factorKey }
    let factorKey: String
    let factorName: String
    let category: String
    let sampleMonths: Int
    let rankIC: Double
    let icir: Double
    let icWinRate: Double
    let q1AnnRet: Double
    let q2AnnRet: Double
    let q3AnnRet: Double
    let q4AnnRet: Double
    let q5AnnRet: Double
    let lsSpread: Double
    let lsSharpe: Double
    let verdict: String
}

struct AShareStrategyCurvePoint: Identifiable, Hashable {
    var id: String { dt }
    let dt: String
    let nav: Double
    let benchNav: Double
}

struct AShareStrategySummary: Identifiable, Hashable {
    var id: String { strategyKey }
    let strategyKey: String
    let strategyName: String
    let cagr: Double
    let benchCagr: Double
    let sharpe: Double
    let maxDD: Double
    let winRate: Double
    let descText: String
    let points: [AShareStrategyCurvePoint]
}

struct AShareSectorRotationItem: Identifiable, Hashable {
    var id: String { industry }
    let industry: String
    let stockCount: Int
    let pctAboveMa20: Double
    let pctAboveMa60: Double
    let ret5d: Double
    let ret20d: Double
    let ret60d: Double
    let ret120d: Double
    let rs20d: Double
    let rs60d: Double
    let rsMomentum: Double
    let turnoverPctRank: Double
    let medianPe: Double
    let medianPb: Double
    let avgRoe: Double
    let avgAlpha: Double
    let quadrant: String
    let leadCode: String
    let leadName: String
}

struct IndexValuationStatRow: Identifiable, Hashable {
    var id: String { "\(code)_\(bucketIdx)" }
    let code: String
    let bucketIdx: Int
    let bucketLabel: String
    let sampleDays: Int
    let fwd1yWinRate: Double
    let fwd1yMedian: Double
    let fwd1yMin: Double
    let fwd3yWinRate: Double
    let fwd3yMedian: Double
    let method: String
    let samples3: Int
    let tail10: Double
    let lastDay: String
}


struct RiskObservation {
    let day: String
    let beta, excess, tail, downside, amount, defense: Double
    let net: Double?
}

