import Foundation

// MARK: - v7.0 OMEGA 全市场金融数据库模型（原生 SQLite3 零延迟直读）

struct CNStockItem: Identifiable, Hashable {
    var id: String { symbol }
    let symbol: String
    let code: String
    let name: String
    let price: Double
    let pct: Double
    let open: Double
    let high: Double
    let low: Double
    let prevClose: Double
    let volume: Double
    let amountYi: Double
    let turnover: Double
    let pe: Double
    let pb: Double
    let mktcapYi: Double
    let nmcYi: Double
}

struct CNFundItem: Identifiable, Hashable {
    var id: String { symbol }
    let symbol: String
    let code: String
    let name: String
    let fundType: String
    let price: Double
    let pct: Double
    let amountYi: Double
    let turnover: Double
    let volume: Double
}

struct UniverseAssetItem: Identifiable, Hashable {
    var id: String { symbol }
    let symbol: String
    let name: String
    let market: String   // CN / ETF / HK / US / FUT
    let sector: String
    let price: Double
    let pct1d: Double
    let chg20d: Double
    let chg60d: Double
    let ytd: Double
    let ret1y: Double
    let ret3y: Double
    let rsi14: Double
    let macdHist: Double
    let dd52w: Double
    let annVol: Double
    let sharpe: Double
    let trendScore: Int
    let signalTag: String
    let barsCount: Int
    let startDate: String
    let endDate: String
}

struct CrisisCaseItem: Identifiable, Hashable {
    let id: String
    let period: String
    let title: String
    let region: String
    let triggerCause: String
    let peakStats: String
    let stocksImpact: String
    let goldImpact: String
    let bondImpact: String
    let fxImpact: String
    let lesson: String
}

struct MacroCalendarEvent: Identifiable, Hashable {
    let id: String
    let region: String
    let title: String
    let schedule: String
    let importance: Int
    let linkedAsset: String
    let description: String
}

struct CentralBankItem: Identifiable, Hashable {
    let id: String
    let region: String
    let bankName: String
    let policyRate: Double
    let yield10y: Double
    let stance: String
    let linkedSymbol: String
    let commentary: String
}

struct LHBStockItem: Identifiable, Hashable {
    let id: String
    let symbol: String
    let code: String
    let name: String
    let tradeDate: String
    let closePrice: Double
    let chgPct: Double
    let netBuyWan: Double
    let reason: String
}

struct BlockTradeItem: Identifiable, Hashable {
    let id: String
    let symbol: String
    let code: String
    let name: String
    let tradeDate: String
    let dealPrice: Double
    let premiumPct: Double
    let dealAmtWan: Double
}

struct UniverseDBStats {
    let stocksCount: Int
    let fundsCount: Int
    let universeCount: Int
    let klineBarsCount: Int
    let crisesCount: Int
    let chaptersCount: Int
    let calendarCount: Int
    let generatedAt: String
}

enum ScreenerPreset: String, CaseIterable, Identifiable {
    case hotAmount = "成交活跃"
    case grahamValue = "深度价值"
    case blueChip = "核心蓝筹"
    case momentum = "强势突破"
    case highTurnover = "高换手"
    case oversold = "超跌掘金"
    case midGrowth = "中盘成长"
    case highROE = "高ROE绩优"
    case highGrowth = "业绩高增"
    case chipConcentrated = "筹码集中"

    var id: String { rawValue }
    var subtitle: String {
        switch self {
        case .hotAmount:        return "全市场成交额居前"
        case .grahamValue:      return "0<PE<15 且 0<PB<1.5"
        case .blueChip:         return "总市值 ≥ 500亿"
        case .momentum:         return "今日涨幅 ≥ +3%"
        case .highTurnover:     return "换手率 ≥ 5%"
        case .oversold:         return "今日回调 ≤ -3.5%"
        case .midGrowth:        return "市值 100–500亿"
        case .highROE:          return "ROE ≥ 12% 盈利龙头"
        case .highGrowth:       return "净利同比 ≥ +30%"
        case .chipConcentrated: return "股东户数锐减 ≥ 5%"
        }
    }
}

enum ScreenerSort: String, CaseIterable, Identifiable {
    case amountDesc = "成交额↓"
    case mktcapDesc = "总市值↓"
    case pctDesc = "涨幅↓"
    case pctAsc = "跌幅↑"
    case peAsc = "PE低→高"
    case pbAsc = "PB低→高"
    case turnoverDesc = "换手率↓"

    var id: String { rawValue }
}

