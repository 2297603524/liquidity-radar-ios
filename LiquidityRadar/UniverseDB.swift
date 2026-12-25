import Foundation
import SQLite3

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

    var id: String { rawValue }
    var subtitle: String {
        switch self {
        case .hotAmount:    return "全市场成交额居前"
        case .grahamValue:  return "0<PE<15 且 0<PB<1.5"
        case .blueChip:     return "总市值 ≥ 500亿"
        case .momentum:     return "今日涨幅 ≥ +3%"
        case .highTurnover: return "换手率 ≥ 5%"
        case .oversold:     return "今日回调 ≤ -3.5%"
        case .midGrowth:    return "市值 100–500亿"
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

// MARK: - 原生只读 SQLite3 高速查询引擎

final class UniverseDB {
    static let shared = UniverseDB()

    private var db: OpaquePointer?
    private let lock = NSLock()
    private let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

    private init() {
        openDatabase()
    }

    deinit {
        if let ptr = db { sqlite3_close(ptr) }
    }

    private func openDatabase() {
        guard let url = Bundle.main.url(forResource: "titan_universe", withExtension: "db") else { return }
        var ptr: OpaquePointer?
        if sqlite3_open_v2(url.path, &ptr, SQLITE_OPEN_READONLY | SQLITE_OPEN_FULLMUTEX, nil) == SQLITE_OK {
            db = ptr
        } else if let p = ptr {
            sqlite3_close(p)
        }
    }

    var isAvailable: Bool { db != nil }

    private func colText(_ stmt: OpaquePointer?, _ idx: Int32) -> String {
        guard let c = sqlite3_column_text(stmt, idx) else { return "" }
        return String(cString: c)
    }

    func fetchStats() -> UniverseDBStats {
        lock.lock(); defer { lock.unlock() }
        var map: [String: String] = [:]
        guard let db = db else {
            return UniverseDBStats(stocksCount: 0, fundsCount: 0, universeCount: 0, klineBarsCount: 0, crisesCount: 0, chaptersCount: 0, calendarCount: 0, generatedAt: "")
        }
        var stmt: OpaquePointer?
        if sqlite3_prepare_v2(db, "SELECT k, v FROM meta", -1, &stmt, nil) == SQLITE_OK {
            while sqlite3_step(stmt) == SQLITE_ROW {
                map[colText(stmt, 0)] = colText(stmt, 1)
            }
        }
        sqlite3_finalize(stmt)
        return UniverseDBStats(
            stocksCount: Int(map["stocks_cn_count"] ?? "0") ?? 0,
            fundsCount: Int(map["funds_cn_count"] ?? "0") ?? 0,
            universeCount: Int(map["universe_count"] ?? "0") ?? 0,
            klineBarsCount: Int(map["kline_bars_count"] ?? "0") ?? 0,
            crisesCount: Int(map["crises_count"] ?? "0") ?? 0,
            chaptersCount: Int(map["chapters_count"] ?? "0") ?? 0,
            calendarCount: Int(map["calendar_count"] ?? "0") ?? 0,
            generatedAt: map["generated_at"] ?? ""
        )
    }

    func queryCNStocks(query: String, preset: ScreenerPreset, sort: ScreenerSort, limit: Int = 120) -> [CNStockItem] {
        lock.lock(); defer { lock.unlock() }
        guard let db = db else { return [] }
        var clauses: [String] = ["price > 0"]
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if !q.isEmpty {
            clauses.append("(code LIKE ? OR name LIKE ? OR symbol LIKE ?)")
        }
        switch preset {
        case .hotAmount: break
        case .grahamValue: clauses.append("pe > 0 AND pe <= 15 AND pb > 0 AND pb <= 1.5")
        case .blueChip: clauses.append("mktcap_yi >= 500")
        case .momentum: clauses.append("pct >= 3.0")
        case .highTurnover: clauses.append("turnover >= 5.0")
        case .oversold: clauses.append("pct <= -3.5")
        case .midGrowth: clauses.append("mktcap_yi >= 100 AND mktcap_yi <= 500")
        }
        let orderBy: String
        switch sort {
        case .amountDesc: orderBy = "amount_yi DESC"
        case .mktcapDesc: orderBy = "mktcap_yi DESC"
        case .pctDesc: orderBy = "pct DESC"
        case .pctAsc: orderBy = "pct ASC"
        case .peAsc:
            clauses.append("pe > 0")
            orderBy = "pe ASC"
        case .pbAsc:
            clauses.append("pb > 0")
            orderBy = "pb ASC"
        case .turnoverDesc: orderBy = "turnover DESC"
        }

        let sql = "SELECT symbol,code,name,price,pct,open,high,low,prev_close,volume,amount_yi,turnover,pe,pb,mktcap_yi,nmc_yi FROM stocks_cn WHERE \(clauses.joined(separator: " AND ")) ORDER BY \(orderBy) LIMIT \(limit)"
        var stmt: OpaquePointer?
        var out: [CNStockItem] = []
        if sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK {
            if !q.isEmpty {
                let pat = "%\(q)%"
                sqlite3_bind_text(stmt, 1, pat, -1, transient)
                sqlite3_bind_text(stmt, 2, pat, -1, transient)
                sqlite3_bind_text(stmt, 3, pat, -1, transient)
            }
            while sqlite3_step(stmt) == SQLITE_ROW {
                out.append(CNStockItem(
                    symbol: colText(stmt, 0), code: colText(stmt, 1), name: colText(stmt, 2),
                    price: sqlite3_column_double(stmt, 3), pct: sqlite3_column_double(stmt, 4),
                    open: sqlite3_column_double(stmt, 5), high: sqlite3_column_double(stmt, 6),
                    low: sqlite3_column_double(stmt, 7), prevClose: sqlite3_column_double(stmt, 8),
                    volume: sqlite3_column_double(stmt, 9), amountYi: sqlite3_column_double(stmt, 10),
                    turnover: sqlite3_column_double(stmt, 11), pe: sqlite3_column_double(stmt, 12),
                    pb: sqlite3_column_double(stmt, 13), mktcapYi: sqlite3_column_double(stmt, 14),
                    nmcYi: sqlite3_column_double(stmt, 15)
                ))
            }
        }
        sqlite3_finalize(stmt)
        return out
    }

    func queryCNFunds(query: String, fundType: String = "ALL", limit: Int = 120) -> [CNFundItem] {
        lock.lock(); defer { lock.unlock() }
        guard let db = db else { return [] }
        var clauses: [String] = ["price > 0"]
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if !q.isEmpty { clauses.append("(code LIKE ? OR name LIKE ?)") }
        if fundType != "ALL" { clauses.append("fund_type = '\(fundType == "LOF" ? "LOF" : "ETF")'") }
        let sql = "SELECT symbol,code,name,fund_type,price,pct,amount_yi,turnover,volume FROM funds_cn WHERE \(clauses.joined(separator: " AND ")) ORDER BY amount_yi DESC LIMIT \(limit)"
        var stmt: OpaquePointer?
        var out: [CNFundItem] = []
        if sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK {
            if !q.isEmpty {
                let pat = "%\(q)%"
                sqlite3_bind_text(stmt, 1, pat, -1, transient)
                sqlite3_bind_text(stmt, 2, pat, -1, transient)
            }
            while sqlite3_step(stmt) == SQLITE_ROW {
                out.append(CNFundItem(
                    symbol: colText(stmt, 0), code: colText(stmt, 1), name: colText(stmt, 2),
                    fundType: colText(stmt, 3), price: sqlite3_column_double(stmt, 4),
                    pct: sqlite3_column_double(stmt, 5), amountYi: sqlite3_column_double(stmt, 6),
                    turnover: sqlite3_column_double(stmt, 7), volume: sqlite3_column_double(stmt, 8)
                ))
            }
        }
        sqlite3_finalize(stmt)
        return out
    }

    func queryUniverseAssets(market: String = "ALL", query: String = "", sortBy: String = "trend") -> [UniverseAssetItem] {
        lock.lock(); defer { lock.unlock() }
        guard let db = db else { return [] }
        var clauses: [String] = ["bars_count > 20"]
        if market != "ALL" { clauses.append("market = ?") }
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if !q.isEmpty { clauses.append("(symbol LIKE ? OR name LIKE ? OR sector LIKE ?)") }
        let orderCol: String
        switch sortBy {
        case "ret1y": orderCol = "ret1y DESC"
        case "ret3y": orderCol = "ret3y DESC"
        case "ytd": orderCol = "ytd DESC"
        case "rsiAsc": orderCol = "rsi14 ASC"
        case "sharpe": orderCol = "sharpe DESC"
        case "pct1d": orderCol = "pct1d DESC"
        default: orderCol = "trend_score DESC, ret1y DESC"
        }
        let sql = "SELECT symbol,name,market,sector,price,pct1d,chg20d,chg60d,ytd,ret1y,ret3y,rsi14,macd_hist,dd52w,ann_vol,sharpe,trend_score,signal_tag,bars_count,start_date,end_date FROM universe_assets WHERE \(clauses.joined(separator: " AND ")) ORDER BY \(orderCol)"
        var stmt: OpaquePointer?
        var out: [UniverseAssetItem] = []
        if sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK {
            var bindIdx: Int32 = 1
            if market != "ALL" {
                sqlite3_bind_text(stmt, bindIdx, market, -1, transient); bindIdx += 1
            }
            if !q.isEmpty {
                let pat = "%\(q)%"
                sqlite3_bind_text(stmt, bindIdx, pat, -1, transient); bindIdx += 1
                sqlite3_bind_text(stmt, bindIdx, pat, -1, transient); bindIdx += 1
                sqlite3_bind_text(stmt, bindIdx, pat, -1, transient)
            }
            while sqlite3_step(stmt) == SQLITE_ROW {
                out.append(UniverseAssetItem(
                    symbol: colText(stmt, 0), name: colText(stmt, 1), market: colText(stmt, 2), sector: colText(stmt, 3),
                    price: sqlite3_column_double(stmt, 4), pct1d: sqlite3_column_double(stmt, 5),
                    chg20d: sqlite3_column_double(stmt, 6), chg60d: sqlite3_column_double(stmt, 7),
                    ytd: sqlite3_column_double(stmt, 8), ret1y: sqlite3_column_double(stmt, 9),
                    ret3y: sqlite3_column_double(stmt, 10), rsi14: sqlite3_column_double(stmt, 11),
                    macdHist: sqlite3_column_double(stmt, 12), dd52w: sqlite3_column_double(stmt, 13),
                    annVol: sqlite3_column_double(stmt, 14), sharpe: sqlite3_column_double(stmt, 15),
                    trendScore: Int(sqlite3_column_int(stmt, 16)), signalTag: colText(stmt, 17),
                    barsCount: Int(sqlite3_column_int(stmt, 18)), startDate: colText(stmt, 19), endDate: colText(stmt, 20)
                ))
            }
        }
        sqlite3_finalize(stmt)
        return out
    }

    func fetchKlineBars(symbol: String, limit: Int = 2500) -> [OHLCVBar] {
        lock.lock(); defer { lock.unlock() }
        guard let db = db else { return [] }
        let sql = "SELECT dt, open, high, low, close, volume FROM (SELECT dt, open, high, low, close, volume FROM kline_daily WHERE symbol = ? ORDER BY dt DESC LIMIT ?) ORDER BY dt ASC"
        var stmt: OpaquePointer?
        var out: [OHLCVBar] = []
        if sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK {
            sqlite3_bind_text(stmt, 1, symbol, -1, transient)
            sqlite3_bind_int(stmt, 2, Int32(limit))
            while sqlite3_step(stmt) == SQLITE_ROW {
                out.append(OHLCVBar(
                    dateStr: colText(stmt, 0),
                    open: sqlite3_column_double(stmt, 1),
                    high: sqlite3_column_double(stmt, 2),
                    low: sqlite3_column_double(stmt, 3),
                    close: sqlite3_column_double(stmt, 4),
                    volume: sqlite3_column_double(stmt, 5)
                ))
            }
        }
        sqlite3_finalize(stmt)
        return out
    }

    func fetchCrises() -> [CrisisCaseItem] {
        lock.lock(); defer { lock.unlock() }
        guard let db = db else { return [] }
        var stmt: OpaquePointer?
        var out: [CrisisCaseItem] = []
        if sqlite3_prepare_v2(db, "SELECT id,period,title,region,trigger_cause,peak_stats,stocks_impact,gold_impact,bond_impact,fx_impact,lesson FROM crises ORDER BY id ASC", -1, &stmt, nil) == SQLITE_OK {
            while sqlite3_step(stmt) == SQLITE_ROW {
                out.append(CrisisCaseItem(
                    id: colText(stmt, 0), period: colText(stmt, 1), title: colText(stmt, 2),
                    region: colText(stmt, 3), triggerCause: colText(stmt, 4), peakStats: colText(stmt, 5),
                    stocksImpact: colText(stmt, 6), goldImpact: colText(stmt, 7),
                    bondImpact: colText(stmt, 8), fxImpact: colText(stmt, 9), lesson: colText(stmt, 10)
                ))
            }
        }
        sqlite3_finalize(stmt)
        return out
    }

    func fetchResearchChapters() -> [PlaybookChapter] {
        lock.lock(); defer { lock.unlock() }
        guard let db = db else { return [] }
        var stmt: OpaquePointer?
        var out: [PlaybookChapter] = []
        if sqlite3_prepare_v2(db, "SELECT id,cat,title,summary,key_rule FROM research_chapters ORDER BY id ASC", -1, &stmt, nil) == SQLITE_OK {
            while sqlite3_step(stmt) == SQLITE_ROW {
                out.append(PlaybookChapter(
                    id: colText(stmt, 0), cat: colText(stmt, 1), title: colText(stmt, 2),
                    summary: colText(stmt, 3), keyRule: colText(stmt, 4)
                ))
            }
        }
        sqlite3_finalize(stmt)
        return out
    }

    func fetchMacroCalendar() -> [MacroCalendarEvent] {
        lock.lock(); defer { lock.unlock() }
        guard let db = db else { return [] }
        var stmt: OpaquePointer?
        var out: [MacroCalendarEvent] = []
        if sqlite3_prepare_v2(db, "SELECT id,region,title,schedule,importance,linked_asset,description FROM macro_calendar ORDER BY importance DESC, id ASC", -1, &stmt, nil) == SQLITE_OK {
            while sqlite3_step(stmt) == SQLITE_ROW {
                out.append(MacroCalendarEvent(
                    id: colText(stmt, 0), region: colText(stmt, 1), title: colText(stmt, 2),
                    schedule: colText(stmt, 3), importance: Int(sqlite3_column_int(stmt, 4)),
                    linkedAsset: colText(stmt, 5), description: colText(stmt, 6)
                ))
            }
        }
        sqlite3_finalize(stmt)
        return out
    }

    /// 对未预装离线长历史 K 线的 5,400+ 只 A 股/ETF，实时按需直连拉取最近 360 日真实 OHLCV 日K线
    static func fetchLiveCNKline(symbol: String) async -> [OHLCVBar] {
        guard let url = URL(string: "https://money.finance.sina.com.cn/quotes_service/api/json_v2.php/CN_MarketData.getKLineData?symbol=\(symbol)&scale=240&ma=no&datalen=480") else { return [] }
        var req = URLRequest(url: url)
        req.timeoutInterval = 8
        req.setValue("https://finance.sina.com.cn/", forHTTPHeaderField: "Referer")
        req.setValue("Mozilla/5.0", forHTTPHeaderField: "User-Agent")
        do {
            let (data, _) = try await URLSession.shared.data(for: req)
            guard let arr = try JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { return [] }
            return arr.compactMap { r in
                guard let dt = r["day"] as? String,
                      let o = Double("\(r["open"] ?? "")"),
                      let h = Double("\(r["high"] ?? "")"),
                      let l = Double("\(r["low"] ?? "")"),
                      let c = Double("\(r["close"] ?? "")"), c > 0 else { return nil }
                let v = Double("\(r["volume"] ?? "0")") ?? 0
                return OHLCVBar(dateStr: String(dt.prefix(10)), open: o, high: h, low: l, close: c, volume: v)
            }
        } catch {
            return []
        }
    }
}
