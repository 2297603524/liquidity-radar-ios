import Foundation
import SQLite3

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

// MARK: - SQLite3 离线全量查询扩展（零延迟直读 5,504 只 A 股档案 + 7 大市场表）

extension UniverseDB {

    func fetchCNStockProfile(symbolOrCode: String) -> CNStockRichProfile? {
        lock.lock(); defer { lock.unlock() }
        guard let db = db else { return nil }
        let cleanCode = symbolOrCode
            .replacingOccurrences(of: "sh", with: "")
            .replacingOccurrences(of: "sz", with: "")
            .replacingOccurrences(of: "bj", with: "")
        var stmt: OpaquePointer?
        var out: CNStockRichProfile? = nil
        let sql = "SELECT code,symbol,trade_market,industry,report_date,revenue_yi,rev_yoy,net_profit_yi,profit_yoy,roe,gross_margin,eps,bvps,debt_ratio,holder_num,holder_chg_pct,avg_hold_wan,holder_date,margin_bal_yi,margin_net_wan,div_plan,div_date FROM stocks_cn_profile WHERE code = ? OR symbol = ? LIMIT 1"
        if sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK {
            sqlite3_bind_text(stmt, 1, cleanCode, -1, transient)
            sqlite3_bind_text(stmt, 2, symbolOrCode, -1, transient)
            if sqlite3_step(stmt) == SQLITE_ROW {
                out = CNStockRichProfile(
                    code: colText(stmt, 0), symbol: colText(stmt, 1),
                    tradeMarket: colText(stmt, 2), industry: colText(stmt, 3), reportDate: colText(stmt, 4),
                    revenueYi: sqlite3_column_double(stmt, 5), revYoy: sqlite3_column_double(stmt, 6),
                    netProfitYi: sqlite3_column_double(stmt, 7), profitYoy: sqlite3_column_double(stmt, 8),
                    roe: sqlite3_column_double(stmt, 9), grossMargin: sqlite3_column_double(stmt, 10),
                    eps: sqlite3_column_double(stmt, 11), bvps: sqlite3_column_double(stmt, 12),
                    debtRatio: sqlite3_column_double(stmt, 13),
                    holderNum: Int(sqlite3_column_int(stmt, 14)), holderChgPct: sqlite3_column_double(stmt, 15),
                    avgHoldWan: sqlite3_column_double(stmt, 16), holderDate: colText(stmt, 17),
                    marginBalYi: sqlite3_column_double(stmt, 18), marginNetWan: sqlite3_column_double(stmt, 19),
                    divPlan: colText(stmt, 20), divDate: colText(stmt, 21)
                )
            }
            sqlite3_finalize(stmt)
        }
        return out
    }

    func fetchAShareZTPool(poolType: String) -> [AShareZTPoolItem] {
        lock.lock(); defer { lock.unlock() }
        guard let db = db else { return [] }
        var out: [AShareZTPoolItem] = []
        var stmt: OpaquePointer?
        let sql = "SELECT id,pool_type,trade_date,symbol,code,name,price,chg_pct,amount_yi,float_mv_yi,turnover,lbc,zbc,seal_yi,first_time,industry,stat_text FROM a_share_zt_pool WHERE pool_type = ? ORDER BY lbc DESC, seal_yi DESC, amount_yi DESC"
        if sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK {
            sqlite3_bind_text(stmt, 1, poolType, -1, transient)
            while sqlite3_step(stmt) == SQLITE_ROW {
                out.append(AShareZTPoolItem(
                    id: colText(stmt, 0), poolType: colText(stmt, 1), tradeDate: colText(stmt, 2),
                    symbol: colText(stmt, 3), code: colText(stmt, 4), name: colText(stmt, 5),
                    price: sqlite3_column_double(stmt, 6), chgPct: sqlite3_column_double(stmt, 7),
                    amountYi: sqlite3_column_double(stmt, 8), floatMvYi: sqlite3_column_double(stmt, 9),
                    turnover: sqlite3_column_double(stmt, 10),
                    lbc: Int(sqlite3_column_int(stmt, 11)), zbc: Int(sqlite3_column_int(stmt, 12)),
                    sealYi: sqlite3_column_double(stmt, 13), firstTime: colText(stmt, 14),
                    industry: colText(stmt, 15), statText: colText(stmt, 16)
                ))
            }
            sqlite3_finalize(stmt)
        }
        return out
    }

    func fetchAShareMarginTop(byBalance: Bool = false) -> [AShareMarginItem] {
        lock.lock(); defer { lock.unlock() }
        guard let db = db else { return [] }
        var out: [AShareMarginItem] = []
        var stmt: OpaquePointer?
        let order = byBalance ? "rz_bal_yi DESC" : "rz_net_wan DESC"
        let sql = "SELECT code,symbol,name,trade_date,price,chg_pct,rz_bal_yi,rz_net_wan,rq_vol_wan FROM a_share_margin_top ORDER BY \(order) LIMIT 80"
        if sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK {
            while sqlite3_step(stmt) == SQLITE_ROW {
                out.append(AShareMarginItem(
                    code: colText(stmt, 0), symbol: colText(stmt, 1), name: colText(stmt, 2),
                    tradeDate: colText(stmt, 3), price: sqlite3_column_double(stmt, 4),
                    chgPct: sqlite3_column_double(stmt, 5), rzBalYi: sqlite3_column_double(stmt, 6),
                    rzNetWan: sqlite3_column_double(stmt, 7), rqVolWan: sqlite3_column_double(stmt, 8)
                ))
            }
            sqlite3_finalize(stmt)
        }
        return out
    }

    func fetchAShareEarningsForecast() -> [AShareEarningsForecastItem] {
        lock.lock(); defer { lock.unlock() }
        guard let db = db else { return [] }
        var out: [AShareEarningsForecastItem] = []
        var stmt: OpaquePointer?
        if sqlite3_prepare_v2(db, "SELECT id,symbol,code,name,report_date,notice_date,predict_type,amp_lower,amp_upper,content FROM a_share_earnings_forecast ORDER BY notice_date DESC, amp_upper DESC", -1, &stmt, nil) == SQLITE_OK {
            while sqlite3_step(stmt) == SQLITE_ROW {
                out.append(AShareEarningsForecastItem(
                    id: colText(stmt, 0), symbol: colText(stmt, 1), code: colText(stmt, 2),
                    name: colText(stmt, 3), reportDate: colText(stmt, 4), noticeDate: colText(stmt, 5),
                    predictType: colText(stmt, 6), ampLower: sqlite3_column_double(stmt, 7),
                    ampUpper: sqlite3_column_double(stmt, 8), content: colText(stmt, 9)
                ))
            }
            sqlite3_finalize(stmt)
        }
        return out
    }

    func fetchAShareDividends() -> [AShareDividendItem] {
        lock.lock(); defer { lock.unlock() }
        guard let db = db else { return [] }
        var out: [AShareDividendItem] = []
        var stmt: OpaquePointer?
        if sqlite3_prepare_v2(db, "SELECT id,symbol,code,name,report_date,ex_date,progress,plan_text FROM a_share_dividends ORDER BY ex_date DESC", -1, &stmt, nil) == SQLITE_OK {
            while sqlite3_step(stmt) == SQLITE_ROW {
                out.append(AShareDividendItem(
                    id: colText(stmt, 0), symbol: colText(stmt, 1), code: colText(stmt, 2),
                    name: colText(stmt, 3), reportDate: colText(stmt, 4), exDate: colText(stmt, 5),
                    progress: colText(stmt, 6), planText: colText(stmt, 7)
                ))
            }
            sqlite3_finalize(stmt)
        }
        return out
    }

    func fetchAShareUnlock() -> [AShareUnlockItem] {
        lock.lock(); defer { lock.unlock() }
        guard let db = db else { return [] }
        var out: [AShareUnlockItem] = []
        var stmt: OpaquePointer?
        if sqlite3_prepare_v2(db, "SELECT id,symbol,code,name,free_date,share_type,free_shares_wan,total_ratio_pct,lift_mv_yi FROM a_share_unlock ORDER BY free_date DESC, lift_mv_yi DESC", -1, &stmt, nil) == SQLITE_OK {
            while sqlite3_step(stmt) == SQLITE_ROW {
                out.append(AShareUnlockItem(
                    id: colText(stmt, 0), symbol: colText(stmt, 1), code: colText(stmt, 2),
                    name: colText(stmt, 3), freeDate: colText(stmt, 4), shareType: colText(stmt, 5),
                    freeSharesWan: sqlite3_column_double(stmt, 6), totalRatioPct: sqlite3_column_double(stmt, 7),
                    liftMvYi: sqlite3_column_double(stmt, 8)
                ))
            }
            sqlite3_finalize(stmt)
        }
        return out
    }

    func fetchAShareIPO() -> [AShareIPOItem] {
        lock.lock(); defer { lock.unlock() }
        guard let db = db else { return [] }
        var out: [AShareIPOItem] = []
        var stmt: OpaquePointer?
        if sqlite3_prepare_v2(db, "SELECT code,symbol,name,apply_date,listing_date,market,issue_price,pe_issue FROM a_share_ipo ORDER BY apply_date DESC", -1, &stmt, nil) == SQLITE_OK {
            while sqlite3_step(stmt) == SQLITE_ROW {
                out.append(AShareIPOItem(
                    code: colText(stmt, 0), symbol: colText(stmt, 1), name: colText(stmt, 2),
                    applyDate: colText(stmt, 3), listingDate: colText(stmt, 4), market: colText(stmt, 5),
                    issuePrice: sqlite3_column_double(stmt, 6), peIssue: sqlite3_column_double(stmt, 7)
                ))
            }
            sqlite3_finalize(stmt)
        }
        return out
    }

    func fetchAShareHolderChg(concentratedOnly: Bool = true) -> [AShareHolderChgItem] {
        lock.lock(); defer { lock.unlock() }
        guard let db = db else { return [] }
        var out: [AShareHolderChgItem] = []
        var stmt: OpaquePointer?
        let sql = concentratedOnly
            ? "SELECT code,symbol,name,end_date,holder_num,chg_pct,avg_hold_wan FROM a_share_holder_chg WHERE chg_pct < 0 ORDER BY chg_pct ASC"
            : "SELECT code,symbol,name,end_date,holder_num,chg_pct,avg_hold_wan FROM a_share_holder_chg WHERE chg_pct >= 0 ORDER BY chg_pct DESC"
        if sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK {
            while sqlite3_step(stmt) == SQLITE_ROW {
                out.append(AShareHolderChgItem(
                    code: colText(stmt, 0), symbol: colText(stmt, 1), name: colText(stmt, 2),
                    endDate: colText(stmt, 3), holderNum: Int(sqlite3_column_int(stmt, 4)),
                    chgPct: sqlite3_column_double(stmt, 5), avgHoldWan: sqlite3_column_double(stmt, 6)
                ))
            }
            sqlite3_finalize(stmt)
        }
        return out
    }

    /// 离线秒读单只 A 股近 8 个报告期完整历史财报（断网也 0ms 秒开）
    func fetchOfflineFinancialHistory(symbolOrCode: String) -> [CNQuarterFinancial] {
        lock.lock(); defer { lock.unlock() }
        guard let db = db else { return [] }
        let clean = symbolOrCode.lowercased()
            .replacingOccurrences(of: "sh", with: "")
            .replacingOccurrences(of: "sz", with: "")
            .replacingOccurrences(of: "bj", with: "")
        var out: [CNQuarterFinancial] = []
        var stmt: OpaquePointer?
        let sql = "SELECT period_label,revenue_yi,rev_yoy,net_profit_yi,profit_yoy,roe,gross_margin,eps,bvps,debt_ratio FROM stock_financials_history WHERE code = ? ORDER BY report_date DESC LIMIT 12"
        if sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK {
            sqlite3_bind_text(stmt, 1, clean, -1, transient)
            while sqlite3_step(stmt) == SQLITE_ROW {
                let rev = sqlite3_column_double(stmt, 1)
                let prof = sqlite3_column_double(stmt, 3)
                let nm = rev > 0.001 ? (prof / rev * 100.0) : 0
                out.append(CNQuarterFinancial(
                    period: colText(stmt, 0), revYi: rev, revYoy: sqlite3_column_double(stmt, 2),
                    profitYi: prof, profitYoy: sqlite3_column_double(stmt, 4),
                    roe: sqlite3_column_double(stmt, 5), grossMargin: sqlite3_column_double(stmt, 6),
                    netMargin: nm, debtRatio: sqlite3_column_double(stmt, 9),
                    eps: sqlite3_column_double(stmt, 7), bvps: sqlite3_column_double(stmt, 8), ocfPerShare: 0
                ))
            }
            sqlite3_finalize(stmt)
        }
        return out
    }

    /// 离线秒读单只 A 股多期股东户数与筹码集中度历史
    func fetchOfflineHolderHistory(symbolOrCode: String) -> [CNHolderCountPoint] {
        lock.lock(); defer { lock.unlock() }
        guard let db = db else { return [] }
        let clean = symbolOrCode.lowercased()
            .replacingOccurrences(of: "sh", with: "")
            .replacingOccurrences(of: "sz", with: "")
            .replacingOccurrences(of: "bj", with: "")
        var out: [CNHolderCountPoint] = []
        var stmt: OpaquePointer?
        let sql = "SELECT end_date,holder_num,chg_pct,avg_hold_wan FROM stock_holder_history WHERE code = ? ORDER BY end_date DESC LIMIT 10"
        if sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK {
            sqlite3_bind_text(stmt, 1, clean, -1, transient)
            while sqlite3_step(stmt) == SQLITE_ROW {
                out.append(CNHolderCountPoint(
                    date: colText(stmt, 0), count: Int(sqlite3_column_int(stmt, 1)),
                    chgPct: sqlite3_column_double(stmt, 2), avgHoldAmtWan: sqlite3_column_double(stmt, 3)
                ))
            }
            sqlite3_finalize(stmt)
        }
        return out
    }

    /// 离线秒读单只 A 股近 5 年历年分红派息方案
    func fetchOfflineDividendHistory(symbolOrCode: String) -> [CNBonusHistory] {
        lock.lock(); defer { lock.unlock() }
        guard let db = db else { return [] }
        let clean = symbolOrCode.lowercased()
            .replacingOccurrences(of: "sh", with: "")
            .replacingOccurrences(of: "sz", with: "")
            .replacingOccurrences(of: "bj", with: "")
        var out: [CNBonusHistory] = []
        var stmt: OpaquePointer?
        let sql = "SELECT notice_date,plan_text,ex_date,progress FROM stock_dividend_history WHERE code = ? ORDER BY report_date DESC LIMIT 10"
        if sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK {
            sqlite3_bind_text(stmt, 1, clean, -1, transient)
            while sqlite3_step(stmt) == SQLITE_ROW {
                out.append(CNBonusHistory(
                    noticeDate: colText(stmt, 0), plan: colText(stmt, 1),
                    exDate: colText(stmt, 2), progress: colText(stmt, 3)
                ))
            }
            sqlite3_finalize(stmt)
        }
        return out
    }
}

// MARK: - 实时个股 F10 + 五档盘口 + 分时 + 资金流 + 公告研报 9 路并发引擎

enum AShareF10Engine {
    private static let session: URLSession = {
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 8
        cfg.timeoutIntervalForResource = 12
        return URLSession(configuration: cfg)
    }()

    private static func num(_ v: Any?) -> Double {
        if let d = v as? Double { return d }
        if let n = v as? NSNumber { return n.doubleValue }
        if let s = v as? String { return Double(s) ?? 0 }
        return 0
    }

    private static func req(_ urlStr: String, referer: String = "https://emweb.securities.eastmoney.com/") -> URLRequest? {
        guard let u = URL(string: urlStr) else { return nil }
        var r = URLRequest(url: u)
        r.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15", forHTTPHeaderField: "User-Agent")
        r.setValue(referer, forHTTPHeaderField: "Referer")
        return r
    }

    private static func cnSymbol(_ code: String) -> String {
        if code.hasPrefix("6") || code.hasPrefix("5") || code.hasPrefix("11") { return "sh\(code)" }
        if code.hasPrefix("4") || code.hasPrefix("8") || code.hasPrefix("92") { return "bj\(code)" }
        return "sz\(code)"
    }

    /// 一次性并发拉取单只 A 股的 9 路实时全景数据（五档盘口 / 分时 / 资金流 / F10财报 / 股东 / 题材主营 / 分红 / 公告 / 研报）
    static func fetchFullStockData(symbol: String) async -> CNStockF10Bundle {
        let lowSym = symbol.lowercased()
        let upSym = lowSym.uppercased() // SH600519 / SZ000001 / BJ...
        let code = lowSym
            .replacingOccurrences(of: "sh", with: "")
            .replacingOccurrences(of: "sz", with: "")
            .replacingOccurrences(of: "bj", with: "")

        async let tOrder = fetchOrderBook(symbol: lowSym)
        async let tMin = fetchMinuteSeries(symbol: lowSym)
        async let tFlow = fetchCapitalFlow(symbol: lowSym)
        async let tFin = fetchFinanceAnalysis(emCode: upSym)
        async let tHold = fetchShareholders(emCode: upSym)
        async let tProf = fetchProfileAndConception(emCode: upSym)
        async let tBonus = fetchBonusHistory(emCode: upSym)
        async let tAnn = fetchAnnouncements(code: code)
        async let tRep = fetchResearchReports(code: code)

        var bundle = CNStockF10Bundle()
        bundle.orderBook = await tOrder
        let minRes = await tMin
        bundle.minuteDate = minRes.date
        bundle.minutes = minRes.points
        bundle.capitalFlows = await tFlow
        bundle.financials = await tFin
        let holdRes = await tHold
        bundle.freeHolders = holdRes.holders
        bundle.freeHolderDate = holdRes.date
        bundle.holderTrend = holdRes.trend
        let profRes = await tProf
        bundle.orgName = profRes.orgName
        bundle.industryPath = profRes.industry
        bundle.province = profRes.province
        bundle.chairman = profRes.chairman
        bundle.concepts = profRes.concepts
        bundle.coreThemes = profRes.themes
        bundle.segments = profRes.segments
        bundle.bonuses = await tBonus
        bundle.announcements = await tAnn
        bundle.reports = await tRep
        return bundle
    }

    // 1. 腾讯实时五档买卖盘口
    static func fetchOrderBook(symbol: String) async -> CNOrderBookSnapshot? {
        guard let r = req("https://qt.gtimg.cn/q=\(symbol)", referer: "https://gu.qq.com/"),
              let (data, _) = try? await session.data(for: r) else { return nil }
        let gbkEnc = String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue)))
        let text = String(data: data, encoding: gbkEnc) ?? String(data: data, encoding: .utf8) ?? ""
        guard let q1 = text.firstIndex(of: "\""), let q2 = text.lastIndex(of: "\""), q1 < q2 else { return nil }
        let parts = text[text.index(after: q1)..<q2].split(separator: "~", omittingEmptySubsequences: false).map(String.init)
        guard parts.count >= 48, parts[2] == String(symbol.suffix(6)),
              let stamp = QuoteClock.parse(parts[30]), stamp.timeIntervalSinceNow <= 120,
              let px = Double(parts[3]), px.isFinite, px > 0,
              let change = Double(parts[32]), change.isFinite else { return nil }
        let bids: [CNOrderLevel] = [
            CNOrderLevel(id: 1, label: "买一", price: Double(parts[9]) ?? 0, lots: Int(parts[10]) ?? 0),
            CNOrderLevel(id: 2, label: "买二", price: Double(parts[11]) ?? 0, lots: Int(parts[12]) ?? 0),
            CNOrderLevel(id: 3, label: "买三", price: Double(parts[13]) ?? 0, lots: Int(parts[14]) ?? 0),
            CNOrderLevel(id: 4, label: "买四", price: Double(parts[15]) ?? 0, lots: Int(parts[16]) ?? 0),
            CNOrderLevel(id: 5, label: "买五", price: Double(parts[17]) ?? 0, lots: Int(parts[18]) ?? 0),
        ]
        let asks: [CNOrderLevel] = [
            CNOrderLevel(id: 5, label: "卖五", price: Double(parts[27]) ?? 0, lots: Int(parts[28]) ?? 0),
            CNOrderLevel(id: 4, label: "卖四", price: Double(parts[25]) ?? 0, lots: Int(parts[26]) ?? 0),
            CNOrderLevel(id: 3, label: "卖三", price: Double(parts[23]) ?? 0, lots: Int(parts[24]) ?? 0),
            CNOrderLevel(id: 2, label: "卖二", price: Double(parts[21]) ?? 0, lots: Int(parts[22]) ?? 0),
            CNOrderLevel(id: 1, label: "卖一", price: Double(parts[19]) ?? 0, lots: Int(parts[20]) ?? 0),
        ]
        return CNOrderBookSnapshot(
            updatedAt: stamp, price: px, prevClose: Double(parts[4]) ?? px, open: Double(parts[5]) ?? px,
            high: Double(parts[33]) ?? px, low: Double(parts[34]) ?? px,
            pct: change,
            outerVol: Int(parts[7]) ?? 0, innerVol: Int(parts[8]) ?? 0,
            turnoverPct: Double(parts[38]) ?? 0,
            amplitudePct: Double(parts[43]) ?? 0,
            volRatio: parts.count > 49 ? (Double(parts[49]) ?? 0) : 0,
            peTTM: Double(parts[39]) ?? 0, pb: Double(parts[46]) ?? 0,
            asks: asks, bids: bids
        )
    }

    // 2. 腾讯今日 1 分钟分时走势
    static func fetchMinuteSeries(symbol: String) async -> (date: String, points: [CNMinutePoint]) {
        guard let r = req("https://web.ifzq.gtimg.cn/appstock/app/minute/query?code=\(symbol)", referer: "https://gu.qq.com/"),
              let (data, _) = try? await session.data(for: r),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let node = (root["data"] as? [String: Any])?[symbol] as? [String: Any],
              let dObj = node["data"] as? [String: Any],
              let arr = dObj["data"] as? [String] else { return ("", []) }
        let rawDay = (dObj["date"] as? String) ?? ""
        let dt = QuoteClock.parse(rawDay).map { FastDateFmt.ymdShanghai($0) } ?? ""
        guard dt <= FastDateFmt.ymdShanghai() else { return ("", []) }
        var pts: [CNMinutePoint] = []
        var prevCumVol = 0.0
        var cumAmt = 0.0
        for (idx, line) in arr.enumerated() {
            let cols = line.split(separator: " ")
            guard cols.count >= 3, let px = Double(cols[1]), px > 0 else { continue }
            let cumVol = Double(cols[2]) ?? prevCumVol
            let deltaVol = max(0, cumVol - prevCumVol)
            prevCumVol = cumVol
            let amt = cols.count >= 4 ? (Double(cols[3]) ?? 0) : 0
            if amt > 0 { cumAmt = amt } else { cumAmt += px * deltaVol * 100.0 }
            let avg = (cumVol > 0 && cumAmt > 0) ? (cumAmt / (cumVol * 100.0)) : px
            let tRaw = String(cols[0])
            let tFmt = tRaw.count == 4 ? "\(tRaw.prefix(2)):\(tRaw.suffix(2))" : tRaw
            pts.append(CNMinutePoint(id: idx, time: tFmt, price: px, avgPrice: avg > 0 ? avg : px, volume: deltaVol))
        }
        return (dt, pts)
    }

    // 3. 新浪近 10 日个股大单资金流向
    static func fetchCapitalFlow(symbol: String) async -> [CNStockCapitalFlowDay] {
        guard let r = req("https://vip.stock.finance.sina.com.cn/quotes_service/api/json_v2.php/MoneyFlow.ssl_qsfx_lscjfb?page=1&num=10&sort=opendate&asc=0&daima=\(symbol)", referer: "https://finance.sina.com.cn/"),
              let (data, _) = try? await session.data(for: r),
              let arr = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { return [] }
        return arr.compactMap { row in
            guard let dt = row["opendate"] as? String else { return nil }
            return CNStockCapitalFlowDay(
                date: dt,
                close: num(row["trade"]),
                pct: num(row["changeratio"]) * 100.0,
                netWan: num(row["netamount"]) / 10000.0,
                superWan: num(row["r0_net"]) / 10000.0,
                largeWan: num(row["r1_net"]) / 10000.0,
                medWan: num(row["r2_net"]) / 10000.0,
                smallWan: num(row["r3_net"]) / 10000.0,
                mainRatioPct: num(row["ratioamount"]) * 100.0
            )
        }
    }

    // 4. 东财 F10 多季度主要财务指标
    static func fetchFinanceAnalysis(emCode: String) async -> [CNQuarterFinancial] {
        guard let r = req("https://emweb.securities.eastmoney.com/PC_HSF10/NewFinanceAnalysis/ZYZBAjaxNew?type=0&code=\(emCode)"),
              let (data, _) = try? await session.data(for: r),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let rows = root["data"] as? [[String: Any]] else { return [] }
        return rows.prefix(10).compactMap { row in
            guard let p = row["REPORT_DATE_NAME"] as? String else { return nil }
            return CNQuarterFinancial(
                period: p,
                revYi: num(row["TOTALOPERATEREVE"]) / 1e8,
                revYoy: num(row["TOTALOPERATEREVETZ"]),
                profitYi: num(row["PARENTNETPROFIT"]) / 1e8,
                profitYoy: num(row["PARENTNETPROFITTZ"]),
                roe: num(row["ROEJQ"]),
                grossMargin: num(row["XSMLL"]),
                netMargin: num(row["XSJLL"]),
                debtRatio: num(row["ZCFZL"]),
                eps: num(row["EPSJB"]),
                bvps: num(row["BPS"]),
                ocfPerShare: num(row["MGJYXJJE"])
            )
        }
    }

    // 5. 东财 F10 十大流通股东 + 股东户数趋势
    static func fetchShareholders(emCode: String) async -> (holders: [CNFreeHolder], date: String, trend: [CNHolderCountPoint]) {
        guard let r = req("https://emweb.securities.eastmoney.com/PC_HSF10/ShareholderResearch/PageAjax?code=\(emCode)"),
              let (data, _) = try? await session.data(for: r),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return ([], "", []) }
        let sdlt = (root["sdltgd"] as? [[String: Any]]) ?? []
        let firstDate = String(((sdlt.first?["END_DATE"] as? String) ?? "").prefix(10))
        let holders: [CNFreeHolder] = sdlt.prefix(10).map { row in
            CNFreeHolder(
                rank: Int(num(row["HOLDER_RANK"])),
                name: (row["HOLDER_NAME"] as? String) ?? "",
                holderType: (row["HOLDER_TYPE"] as? String) ?? "",
                ratioPct: num(row["FREE_HOLDNUM_RATIO"]),
                changeTag: (row["HOLD_NUM_CHANGE"] as? String) ?? "不变"
            )
        }
        let gdrs = (root["gdrs"] as? [[String: Any]]) ?? []
        let trend: [CNHolderCountPoint] = gdrs.prefix(8).compactMap { row in
            guard let dt = row["END_DATE"] as? String else { return nil }
            return CNHolderCountPoint(
                date: String(dt.prefix(10)),
                count: Int(num(row["HOLDER_TOTAL_NUM"])),
                chgPct: num(row["TOTAL_NUM_RATIO"]),
                avgHoldAmtWan: num(row["AVG_HOLD_AMT"]) / 10000.0
            )
        }
        return (holders, firstDate, trend)
    }

    private static func fetchJSON(_ urlStr: String, referer: String = "https://emweb.securities.eastmoney.com/") async -> [String: Any]? {
        guard let r = req(urlStr, referer: referer),
              let (data, _) = try? await session.data(for: r),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        return root
    }

    // 6. 东财 F10 公司概况 + 所属概念 + 主营业务构成
    static func fetchProfileAndConception(emCode: String) async -> (orgName: String, industry: String, province: String, chairman: String, concepts: [String], themes: [(String, String)], segments: [CNBusinessSegment]) {
        async let cRoot = fetchJSON("https://emweb.securities.eastmoney.com/PC_HSF10/CompanySurvey/PageAjax?code=\(emCode)")
        async let kRoot = fetchJSON("https://emweb.securities.eastmoney.com/PC_HSF10/CoreConception/PageAjax?code=\(emCode)")
        async let bRoot = fetchJSON("https://emweb.securities.eastmoney.com/PC_HSF10/BusinessAnalysis/PageAjax?code=\(emCode)")

        var orgName = "", industry = "", province = "", chairman = ""
        if let root = await cRoot,
           let jb = (root["jbzl"] as? [[String: Any]])?.first {
            orgName = (jb["ORG_NAME"] as? String) ?? ""
            industry = (jb["EM2016"] as? String) ?? ""
            province = (jb["PROVINCE"] as? String) ?? ""
            chairman = (jb["CHAIRMAN"] as? String) ?? ""
        }

        var concepts: [String] = []
        var themes: [(String, String)] = []
        if let root = await kRoot {
            if let ssbk = root["ssbk"] as? [[String: Any]] {
                concepts = ssbk.compactMap { $0["BOARD_NAME"] as? String }.prefix(18).map { $0 }
            }
            if let hxtc = root["hxtc"] as? [[String: Any]] {
                themes = hxtc.prefix(5).compactMap { row in
                    guard let k = row["KEY_CLASSIFACTION"] as? String, let v = row["KEY_POINT"] as? String else { return nil }
                    return (k, String(v.prefix(160)))
                }
            }
        }

        var segments: [CNBusinessSegment] = []
        if let root = await bRoot,
           let zy = root["zygcfx"] as? [[String: Any]] {
            // 优先取按产品分类 (MAINOP_TYPE == "2") 的最新报告期
            let latestDt = (zy.first?["REPORT_DATE"] as? String) ?? ""
            let filtered = zy.filter { ($0["REPORT_DATE"] as? String) == latestDt && (($0["MAINOP_TYPE"] as? String) == "2") }
            let useRows = filtered.isEmpty ? zy.filter { ($0["REPORT_DATE"] as? String) == latestDt } : filtered
            segments = useRows.prefix(6).compactMap { row in
                guard let name = row["ITEM_NAME"] as? String else { return nil }
                return CNBusinessSegment(name: name, revYi: num(row["MAIN_BUSINESS_INCOME"]) / 1e8, ratioPct: num(row["MBI_RATIO"]) * 100.0)
            }
        }
        return (orgName, industry, province, chairman, concepts, themes, segments)
    }

    // 7. 东财 F10 历年分红派息方案
    static func fetchBonusHistory(emCode: String) async -> [CNBonusHistory] {
        guard let r = req("https://emweb.securities.eastmoney.com/PC_HSF10/BonusFinancing/PageAjax?code=\(emCode)"),
              let (data, _) = try? await session.data(for: r),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let rows = root["fhyx"] as? [[String: Any]] else { return [] }
        return rows.prefix(8).compactMap { row in
            guard let plan = row["IMPL_PLAN_PROFILE"] as? String, !plan.isEmpty else { return nil }
            return CNBonusHistory(
                noticeDate: String(((row["NOTICE_DATE"] as? String) ?? "").prefix(10)),
                plan: plan,
                exDate: String(((row["EX_DIVIDEND_DATE"] as? String) ?? "").prefix(10)),
                progress: (row["ASSIGN_PROGRESS"] as? String) ?? ""
            )
        }
    }

    // 8. 最新公司公告
    static func fetchAnnouncements(code: String) async -> [CNAnnouncementItem] {
        guard let r = req("https://np-anotice-stock.eastmoney.com/api/security/ann?sr=-1&page_size=15&page_index=1&ann_type=A&client_source=web&stock_list=\(code)", referer: "https://data.eastmoney.com/"),
              let (data, _) = try? await session.data(for: r),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let list = (root["data"] as? [String: Any])?["list"] as? [[String: Any]] else { return [] }
        return list.compactMap { row in
            guard let title = row["title"] as? String else { return nil }
            let dt = String(((row["notice_date"] as? String) ?? "").prefix(10))
            let cols = (row["columns"] as? [[String: Any]])?.first
            let cat = (cols?["column_name"] as? String) ?? "公司公告"
            let id = (row["art_code"] as? String) ?? "\(dt)_\(title.prefix(12))"
            return CNAnnouncementItem(id: id, title: title, date: dt, category: cat)
        }
    }

    // 9. 最新券商研报与盈利预测
    static func fetchResearchReports(code: String) async -> [CNResearchReportItem] {
        // GC-033: 动态生成近 2 年研报起止日期，避免硬编码 2027-12-31 到期失效
        let endDt = FastDateFmt.ymdShanghai(Date())
        let beginDt = Calendar.current.date(byAdding: .year, value: -2, to: Date()).map { FastDateFmt.ymdShanghai($0) } ?? "2024-01-01"
        guard let r = req("https://reportapi.eastmoney.com/report/list?industryCode=*&pageSize=12&industry=*&rating=&ratingChange=&beginTime=\(beginDt)&endTime=\(endDt)&pageNo=1&fields=&qType=0&orgCode=&code=\(code)&rcode=", referer: "https://data.eastmoney.com/"),
              let (data, _) = try? await session.data(for: r),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let list = root["data"] as? [[String: Any]] else { return [] }
        return list.enumerated().compactMap { idx, row in
            guard let title = row["title"] as? String else { return nil }
            let dt = String(((row["publishDate"] as? String) ?? "").prefix(10))
            let org = (row["orgSName"] as? String) ?? "券商研究"
            let rating = (row["emRatingName"] as? String) ?? "评级"
            let e1 = (row["predictThisYearEps"] as? String).flatMap(Double.init).map { String(format: "%.2f", $0) } ?? "--"
            let e2 = (row["predictNextYearEps"] as? String).flatMap(Double.init).map { String(format: "%.2f", $0) } ?? "--"
            return CNResearchReportItem(id: "\(idx)_\(dt)_\(org)", title: title, date: dt, org: org, rating: rating, epsThisYear: e1, epsNextYear: e2)
        }
    }

    // 实时刷新今日涨停池 / 炸板池 / 跌停池（东财 push2ex）
    static func fetchLiveZTPools() async -> (zt: [AShareZTPoolItem], zb: [AShareZTPoolItem], dt: [AShareZTPoolItem]) {
        var candidateDates: [String] = []
        // GC-019: 回溯窗口扩大至 12 个自然日，覆盖春节/国庆 7-10 天长假（命中首个有效交易日即提前返回）
        for offset in 0..<12 {
            if let d = Calendar.current.date(byAdding: .day, value: -offset, to: Date()) {
                candidateDates.append(FastDateFmt.ymdCompactShanghai(d))
            }
        }
        let dates = candidateDates
        @Sendable func fetchOne(ptype: String, ep: String, sort: String) async -> [AShareZTPoolItem] {
            for ds in dates {
                if Task.isCancelled { return [] }
                guard let r = req("https://push2ex.eastmoney.com/\(ep)?ut=7eea3edcaed734bea9cbfc24409ed989&dpt=wz.ztzt&Pageindex=0&pagesize=80&sort=\(sort)&date=\(ds)", referer: "https://quote.eastmoney.com/"),
                      let (data, _) = try? await session.data(for: r),
                      let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                      let dObj = root["data"] as? [String: Any],
                      let pool = dObj["pool"] as? [[String: Any]], !pool.isEmpty else { continue }
                let qd = "\(dObj["qdate"] ?? ds)"
                let qfmt = qd.count == 8 ? "\(qd.prefix(4))-\(qd.dropFirst(4).prefix(2))-\(qd.suffix(2))" : qd
                return pool.map { item in
                    let code = "\(item["c"] ?? "")"
                    let fbt = String(format: "%06d", Int(num(item["fbt"])))
                    let ft = fbt == "000000" ? "--:--" : "\(fbt.prefix(2)):\(fbt.dropFirst(2).prefix(2))"
                    let zttj = item["zttj"] as? [String: Any]
                    let stxt = zttj != nil ? "\(Int(num(zttj?["days"])))天\(Int(num(zttj?["ct"])))板" : ""
                    return AShareZTPoolItem(
                        id: "\(ptype)_\(code)_\(qfmt)", poolType: ptype, tradeDate: qfmt,
                        symbol: cnSymbol(code), code: code, name: "\(item["n"] ?? "")",
                        price: num(item["p"]) / 1000.0, chgPct: num(item["zdp"]),
                        amountYi: num(item["amount"]) / 1e8, floatMvYi: num(item["ltsz"]) / 1e8,
                        turnover: num(item["hs"]), lbc: max(1, Int(num(item["lbc"]))),
                        zbc: Int(num(item["zbc"])), sealYi: num(item["fund"]) / 1e8,
                        firstTime: ft, industry: "\(item["hybk"] ?? "")", statText: stxt
                    )
                }
            }
            return []
        }
        async let zt = fetchOne(ptype: "ZT", ep: "getTopicZTPool", sort: "lbc%3Adesc")
        async let zb = fetchOne(ptype: "ZB", ep: "getTopicZBPool", sort: "amount%3Adesc")
        async let dt = fetchOne(ptype: "DT", ep: "getTopicDTPool", sort: "fund%3Adesc")
        return await (zt, zb, dt)
    }

    // 实时直连东财：两融个股净买入 & 余额 Top 80（自动回溯最近 6 个自然日，周末/节假日永不落空）
    static func fetchLiveMarginTop(byBalance: Bool = false) async -> [AShareMarginItem] {
        let sortCol = byBalance ? "RZYE" : "RZJME"
        for offset in 0..<6 {
            if Task.isCancelled { return [] }
            guard let d = Calendar.current.date(byAdding: .day, value: -offset, to: Date()) else { continue }
            let ds = FastDateFmt.ymdShanghai(d)
            let url = "https://datacenter-web.eastmoney.com/api/data/v1/get?reportName=RPTA_WEB_RZRQ_GGMX&columns=SCODE,SECNAME,DATE,SPJ,ZDF,RZYE,RZJME,RQYL&pageSize=80&sortColumns=\(sortCol)&sortTypes=-1&filter=(DATE=%27\(ds)%27)"
            guard let root = await fetchJSON(url, referer: "https://data.eastmoney.com/"),
                  let rows = (root["result"] as? [String: Any])?["data"] as? [[String: Any]], !rows.isEmpty else { continue }
            let items: [AShareMarginItem] = rows.compactMap { r in
                guard let code = r["SCODE"] as? String, let name = r["SECNAME"] as? String else { return nil }
                // 仅保留 A 股个股（6/0/3/4/8/92 开头）
                guard code.hasPrefix("6") || code.hasPrefix("0") || code.hasPrefix("3") || code.hasPrefix("4") || code.hasPrefix("8") || code.hasPrefix("92") else { return nil }
                return AShareMarginItem(
                    code: code, symbol: cnSymbol(code), name: name, tradeDate: ds,
                    price: num(r["SPJ"]), chgPct: num(r["ZDF"]),
                    rzBalYi: num(r["RZYE"]) / 1e8, rzNetWan: num(r["RZJME"]) / 10000.0,
                    rqVolWan: num(r["RQYL"]) / 10000.0
                )
            }
            if !items.isEmpty { return items }
        }
        return []
    }

    // 实时直连东财：最新业绩预告 Top 100
    static func fetchLiveEarningsForecast() async -> [AShareEarningsForecastItem] {
        let url = "https://datacenter-web.eastmoney.com/api/data/v1/get?reportName=RPT_PUBLIC_OP_NEWPREDICT&columns=SECURITY_CODE,SECURITY_NAME_ABBR,REPORT_DATE,NOTICE_DATE,PREDICT_TYPE,PREDICT_CONTENT,ADD_AMP_LOWER,ADD_AMP_UPPER&pageSize=120&sortColumns=NOTICE_DATE,ADD_AMP_UPPER&sortTypes=-1,-1"
        guard let root = await fetchJSON(url, referer: "https://data.eastmoney.com/"),
              let rows = (root["result"] as? [String: Any])?["data"] as? [[String: Any]] else { return [] }
        var seen = Set<String>()
        var out: [AShareEarningsForecastItem] = []
        for r in rows {
            guard let code = r["SECURITY_CODE"] as? String, let name = r["SECURITY_NAME_ABBR"] as? String else { continue }
            if !seen.insert(code).inserted { continue }
            let rd = String(((r["REPORT_DATE"] as? String) ?? "").prefix(10))
            let nd = String(((r["NOTICE_DATE"] as? String) ?? "").prefix(10))
            out.append(AShareEarningsForecastItem(
                id: "\(code)_\(rd)", symbol: cnSymbol(code), code: code, name: name,
                reportDate: rd, noticeDate: nd,
                predictType: (r["PREDICT_TYPE"] as? String) ?? "",
                ampLower: num(r["ADD_AMP_LOWER"]), ampUpper: num(r["ADD_AMP_UPPER"]),
                content: String(((r["PREDICT_CONTENT"] as? String) ?? "").prefix(140))
            ))
            if out.count >= 100 { break }
        }
        return out
    }

    // 实时直连东财：最新股东户数大幅集中 / 派发榜
    static func fetchLiveHolderChg() async -> (conc: [AShareHolderChgItem], disp: [AShareHolderChgItem]) {
        let url = "https://datacenter-web.eastmoney.com/api/data/v1/get?reportName=RPT_HOLDERNUM_DET&columns=SECURITY_CODE,SECURITY_NAME_ABBR,END_DATE,HOLDER_NUM,HOLDER_NUM_RATIO,AVG_MARKET_CAP&pageSize=300&sortColumns=END_DATE,SECURITY_CODE&sortTypes=-1,1"
        guard let root = await fetchJSON(url, referer: "https://data.eastmoney.com/"),
              let rows = (root["result"] as? [String: Any])?["data"] as? [[String: Any]] else { return ([], []) }
        var seen = Set<String>()
        var all: [AShareHolderChgItem] = []
        for r in rows {
            guard let code = r["SECURITY_CODE"] as? String, let name = r["SECURITY_NAME_ABBR"] as? String else { continue }
            if !seen.insert(code).inserted { continue }
            let cnt = Int(num(r["HOLDER_NUM"]))
            let chg = num(r["HOLDER_NUM_RATIO"])
            guard cnt > 1000 && chg > -80 && chg < 300 else { continue }
            all.append(AShareHolderChgItem(
                code: code, symbol: cnSymbol(code), name: name,
                endDate: String(((r["END_DATE"] as? String) ?? "").prefix(10)),
                holderNum: cnt, chgPct: chg, avgHoldWan: num(r["AVG_MARKET_CAP"]) / 10000.0
            ))
        }
        let conc = all.filter { $0.chgPct < 0 }.sorted { $0.chgPct < $1.chgPct }.prefix(50).map { $0 }
        let disp = all.filter { $0.chgPct >= 0 }.sorted { $0.chgPct > $1.chgPct }.prefix(40).map { $0 }
        return (conc, disp)
    }

    // 实时直连东财：最新分红送转方案 Top 100
    static func fetchLiveDividends() async -> [AShareDividendItem] {
        let url = "https://datacenter-web.eastmoney.com/api/data/v1/get?reportName=RPT_SHAREBONUS_DET&columns=SECURITY_CODE,SECURITY_NAME_ABBR,REPORT_DATE,EX_DIVIDEND_DATE,PLAN_NOTICE_DATE,ASSIGN_PROGRESS,IMPL_PLAN_PROFILE&pageSize=150&sortColumns=PLAN_NOTICE_DATE,SECURITY_CODE&sortTypes=-1,1"
        guard let root = await fetchJSON(url, referer: "https://data.eastmoney.com/"),
              let rows = (root["result"] as? [String: Any])?["data"] as? [[String: Any]] else { return [] }
        var seen = Set<String>()
        var out: [AShareDividendItem] = []
        for r in rows {
            guard let code = r["SECURITY_CODE"] as? String, let name = r["SECURITY_NAME_ABBR"] as? String,
                  let plan = r["IMPL_PLAN_PROFILE"] as? String, !plan.trimmingCharacters(in: .whitespaces).isEmpty else { continue }
            if !seen.insert(code).inserted { continue }
            let rd = String(((r["REPORT_DATE"] as? String) ?? "").prefix(10))
            let ex = String(((r["EX_DIVIDEND_DATE"] as? String) ?? (r["PLAN_NOTICE_DATE"] as? String) ?? "").prefix(10))
            out.append(AShareDividendItem(
                id: "\(code)_\(rd)", symbol: cnSymbol(code), code: code, name: name,
                reportDate: rd, exDate: ex, progress: (r["ASSIGN_PROGRESS"] as? String) ?? "", planText: String(plan.prefix(80))
            ))
            if out.count >= 100 { break }
        }
        return out
    }

    // 实时直连东财：最新与未来限售股解禁压力榜 Top 80
    static func fetchLiveUnlock() async -> [AShareUnlockItem] {
        let url = "https://datacenter-web.eastmoney.com/api/data/v1/get?reportName=RPT_LIFT_STAGE&columns=SECURITY_CODE,SECURITY_NAME_ABBR,FREE_DATE,FREE_SHARES_TYPE,CURRENT_FREE_SHARES,TOTAL_RATIO,LIFT_MARKET_CAP&pageSize=90&sortColumns=FREE_DATE,LIFT_MARKET_CAP&sortTypes=-1,-1"
        guard let root = await fetchJSON(url, referer: "https://data.eastmoney.com/"),
              let rows = (root["result"] as? [String: Any])?["data"] as? [[String: Any]] else { return [] }
        return rows.enumerated().compactMap { idx, r in
            guard let code = r["SECURITY_CODE"] as? String, let name = r["SECURITY_NAME_ABBR"] as? String else { return nil }
            let fd = String(((r["FREE_DATE"] as? String) ?? "").prefix(10))
            return AShareUnlockItem(
                id: "ul_\(idx)_\(code)_\(fd)", symbol: cnSymbol(code), code: code, name: name,
                freeDate: fd, shareType: String(((r["FREE_SHARES_TYPE"] as? String) ?? "").prefix(24)),
                freeSharesWan: num(r["CURRENT_FREE_SHARES"]) / 10000.0,
                totalRatioPct: num(r["TOTAL_RATIO"]) * 100.0, liftMvYi: num(r["LIFT_MARKET_CAP"]) / 1e8
            )
        }
    }

    // 实时直连东财：最新新股申购与上市 IPO 日历 Top 50
    static func fetchLiveIPO() async -> [AShareIPOItem] {
        let url = "https://datacenter-web.eastmoney.com/api/data/v1/get?reportName=RPTA_APP_IPOAPPLY&columns=SECURITY_CODE,SECURITY_NAME,APPLY_DATE,LISTING_DATE,TRADE_MARKET,ISSUE_PRICE,AFTER_ISSUE_PE&pageSize=50&sortColumns=APPLY_DATE&sortTypes=-1"
        guard let root = await fetchJSON(url, referer: "https://data.eastmoney.com/"),
              let rows = (root["result"] as? [String: Any])?["data"] as? [[String: Any]] else { return [] }
        return rows.compactMap { r in
            guard let code = r["SECURITY_CODE"] as? String, let name = r["SECURITY_NAME"] as? String else { return nil }
            let listRaw = (r["LISTING_DATE"] as? String) ?? ""
            return AShareIPOItem(
                code: code, symbol: cnSymbol(code), name: name,
                applyDate: String(((r["APPLY_DATE"] as? String) ?? "").prefix(10)),
                listingDate: listRaw.isEmpty ? "待定" : String(listRaw.prefix(10)),
                market: ((r["TRADE_MARKET"] as? String) ?? "").replacingOccurrences(of: "证券交易所", with: ""),
                issuePrice: num(r["ISSUE_PRICE"]), peIssue: num(r["AFTER_ISSUE_PE"])
            )
        }
    }

    // 实时云端拉取全球 12 大央行最新政策利率与 10Y 国债收益率 JSON（由 GitHub Actions 每日自动刷新）
    static func fetchLiveCentralBanks() async -> [CentralBankItem] {
        let urls = [
            "https://cdn.jsdelivr.net/gh/2297603524/liquidity-radar-ios@main/LiquidityRadar/Resources/central_banks_live.json?t=\(Int(Date().timeIntervalSince1970))",
            "https://raw.githubusercontent.com/2297603524/liquidity-radar-ios/main/LiquidityRadar/Resources/central_banks_live.json?t=\(Int(Date().timeIntervalSince1970))"
        ]
        for u in urls {
            guard let r = req(u, referer: "https://github.com/"),
                  let (data, resp) = try? await session.data(for: r),
                  let http = resp as? HTTPURLResponse, http.statusCode == 200,
                  let arr = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]], !arr.isEmpty else { continue }
            let parsed: [CentralBankItem] = arr.compactMap { row in
                guard let id = row["id"] as? String, let reg = row["region"] as? String, let name = row["bankName"] as? String else { return nil }
                return CentralBankItem(
                    id: id, region: reg, bankName: name,
                    policyRate: num(row["policyRate"]), yield10y: num(row["yield10y"]),
                    stance: (row["stance"] as? String) ?? "",
                    linkedSymbol: (row["linkedSymbol"] as? String) ?? "TLT",
                    commentary: (row["commentary"] as? String) ?? ""
                )
            }
            if !parsed.isEmpty { return parsed }
        }
        return []
    }
}
