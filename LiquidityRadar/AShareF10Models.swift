import Foundation

// MARK: - 观潮 v9.1 A股全市场 & 5,504只个股全维数据模型 + F10 实时并行引擎

// 1. 离线 SQLite 全市场 5,504 只 A 股富档案（财报 + 负债 + 股东筹码 + 两融 + 分红）
struct CNStockRichProfile: Hashable {
    let code: String
    let symbol: String
    let tradeMarket: String
    let industry: String
    let reportDate: String
    let revenueYi: Double
    let revYoy: Double
    let netProfitYi: Double
    let profitYoy: Double
    let roe: Double
    let grossMargin: Double
    let eps: Double
    let bvps: Double
    let debtRatio: Double
    let holderNum: Int
    let holderChgPct: Double
    let avgHoldWan: Double
    let holderDate: String
    let marginBalYi: Double
    let marginNetWan: Double
    let divPlan: String
    let divDate: String
}

// 2. 离线 + 实时 A 股 7 大全市场机构数据表模型
struct AShareZTPoolItem: Identifiable, Hashable, Codable {
    let id: String
    let poolType: String   // ZT / ZB / DT
    let tradeDate: String
    let symbol: String
    let code: String
    let name: String
    let price: Double
    let chgPct: Double
    let amountYi: Double
    let floatMvYi: Double
    let turnover: Double
    let lbc: Int           // 连板天数
    let zbc: Int           // 炸板次数
    let sealYi: Double     // 封板资金(亿)
    let firstTime: String
    let industry: String
    let statText: String   // 几天几板
}

struct AShareMarginItem: Identifiable, Hashable, Codable {
    var id: String { code }
    let code: String
    let symbol: String
    let name: String
    let tradeDate: String
    let price: Double
    let chgPct: Double
    let rzBalYi: Double
    let rzNetWan: Double
    let rqVolWan: Double
}

struct AShareEarningsForecastItem: Identifiable, Hashable, Codable {
    let id: String
    let symbol: String
    let code: String
    let name: String
    let reportDate: String
    let noticeDate: String
    let predictType: String
    let ampLower: Double
    let ampUpper: Double
    let content: String
}

struct AShareDividendItem: Identifiable, Hashable, Codable {
    let id: String
    let symbol: String
    let code: String
    let name: String
    let reportDate: String
    let exDate: String
    let progress: String
    let planText: String
}

struct AShareUnlockItem: Identifiable, Hashable, Codable {
    let id: String
    let symbol: String
    let code: String
    let name: String
    let freeDate: String
    let shareType: String
    let freeSharesWan: Double
    let totalRatioPct: Double
    let liftMvYi: Double
}

struct AShareIPOItem: Identifiable, Hashable, Codable {
    var id: String { code }
    let code: String
    let symbol: String
    let name: String
    let applyDate: String
    let listingDate: String
    let market: String
    let issuePrice: Double
    let peIssue: Double
}

struct AShareHolderChgItem: Identifiable, Hashable, Codable {
    var id: String { code }
    let code: String
    let symbol: String
    let name: String
    let endDate: String
    let holderNum: Int
    let chgPct: Double
    let avgHoldWan: Double
}

// 3. 个股实时五档盘口 / 分时 / 资金流 / F10 财报 / 股东 / 题材 / 公告 / 研报模型
struct CNOrderLevel: Identifiable, Hashable {
    let id: Int
    let label: String
    let price: Double
    let lots: Int
}

struct CNOrderBookSnapshot: Hashable {
    let updatedAt: Date
    let price: Double
    let prevClose: Double
    let open: Double
    let high: Double
    let low: Double
    let pct: Double
    let outerVol: Int     // 外盘(手)
    let innerVol: Int     // 内盘(手)
    let turnoverPct: Double
    let amplitudePct: Double
    let volRatio: Double
    let peTTM: Double
    let pb: Double
    let asks: [CNOrderLevel] // 卖五 → 卖一
    let bids: [CNOrderLevel] // 买一 → 买五

    var weibiPct: Double {
        let b = Double(bids.reduce(0) { $0 + $1.lots })
        let a = Double(asks.reduce(0) { $0 + $1.lots })
        guard (b + a) > 0 else { return 0 }
        return ((b - a) / (b + a)) * 100.0
    }
}

struct CNMinutePoint: Identifiable, Hashable {
    let id: Int
    let time: String
    let price: Double
    let avgPrice: Double
    let volume: Double
}

struct CNStockCapitalFlowDay: Identifiable, Hashable {
    var id: String { date }
    let date: String
    let close: Double
    let pct: Double
    let netWan: Double
    let superWan: Double
    let largeWan: Double
    let medWan: Double
    let smallWan: Double
    let mainRatioPct: Double
}

struct CNQuarterFinancial: Identifiable, Hashable {
    var id: String { period }
    let period: String
    let revYi: Double
    let revYoy: Double
    let profitYi: Double
    let profitYoy: Double
    let roe: Double
    let grossMargin: Double
    let netMargin: Double
    let debtRatio: Double
    let eps: Double
    let bvps: Double
    let ocfPerShare: Double
}

struct CNFreeHolder: Identifiable, Hashable {
    var id: String { "\(rank)_\(name)" }
    let rank: Int
    let name: String
    let holderType: String
    let ratioPct: Double
    let changeTag: String
}

struct CNHolderCountPoint: Identifiable, Hashable {
    var id: String { date }
    let date: String
    let count: Int
    let chgPct: Double
    let avgHoldAmtWan: Double
}

struct CNBusinessSegment: Identifiable, Hashable {
    var id: String { name }
    let name: String
    let revYi: Double
    let ratioPct: Double
}

struct CNBonusHistory: Identifiable, Hashable {
    var id: String { "\(noticeDate)_\(plan)" }
    let noticeDate: String
    let plan: String
    let exDate: String
    let progress: String
}

struct CNAnnouncementItem: Identifiable, Hashable {
    let id: String
    let title: String
    let date: String
    let category: String
}

struct CNResearchReportItem: Identifiable, Hashable {
    let id: String
    let title: String
    let date: String
    let org: String
    let rating: String
    let epsThisYear: String
    let epsNextYear: String
}

struct CNStockF10Bundle {
    var orderBook: CNOrderBookSnapshot?
    var minuteDate: String = ""
    var minutes: [CNMinutePoint] = []
    var capitalFlows: [CNStockCapitalFlowDay] = []
    var financials: [CNQuarterFinancial] = []
    var freeHolders: [CNFreeHolder] = []
    var freeHolderDate: String = ""
    var holderTrend: [CNHolderCountPoint] = []
    var orgName: String = ""
    var industryPath: String = ""
    var province: String = ""
    var chairman: String = ""
    var concepts: [String] = []
    var coreThemes: [(String, String)] = []
    var segments: [CNBusinessSegment] = []
    var bonuses: [CNBonusHistory] = []
    var announcements: [CNAnnouncementItem] = []
    var reports: [CNResearchReportItem] = []
}

