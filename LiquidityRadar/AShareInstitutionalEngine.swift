import Foundation
import SQLite3

// MARK: - 观潮 v9.5 A 股机构深水区 8 大专项模型 + 离线 SQLite 查询 + 实时直连自动更新引擎

struct AShareCBondItem: Identifiable, Hashable {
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
}

struct AShareOrgSurveyItem: Identifiable, Hashable {
    var id: String { code }
    let code: String
    let symbol: String
    let name: String
    let surveyDate: String
    let orgCount: Int
    let sampleOrg: String
    let place: String
}

struct AShareBuybackItem: Identifiable, Hashable {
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

struct AShareInsiderChgItem: Identifiable, Hashable {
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

struct ASharePledgeRiskItem: Identifiable, Hashable {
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

struct AShareGoodwillRiskItem: Identifiable, Hashable {
    var id: String { code }
    let code: String
    let symbol: String
    let name: String
    let reportDate: String
    let goodwillYi: Double
    let equityRatioPct: Double
}

struct AShareNorthboundItem: Identifiable, Hashable {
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

struct AShareConsensusItem: Identifiable, Hashable {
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

// MARK: - SQLite3 离线秒读扩展（30 张全量真表）

extension UniverseDB {

    func fetchAShareCBonds(sortBy: String = "doubleLow") -> [AShareCBondItem] {
        lock.lock(); defer { lock.unlock() }
        guard let db = db else { return [] }
        let order: String
        switch sortBy {
        case "premAsc": order = "premium_pct ASC"
        case "pctDesc": order = "chg_pct DESC"
        case "amtDesc": order = "amount_yi DESC"
        default:        order = "double_low ASC"
        }
        var out: [AShareCBondItem] = []
        var stmt: OpaquePointer?
        let sql = "SELECT code,symbol,name,price,chg_pct,amount_yi,stock_code,stock_symbol,stock_name,rating,conv_price,conv_value,premium_pct,double_low,issue_yi,expire_date FROM a_share_cbonds WHERE price > 0 ORDER BY \(order) LIMIT 320"
        if sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK {
            while sqlite3_step(stmt) == SQLITE_ROW {
                out.append(AShareCBondItem(
                    code: colText(stmt, 0), symbol: colText(stmt, 1), name: colText(stmt, 2),
                    price: sqlite3_column_double(stmt, 3), chgPct: sqlite3_column_double(stmt, 4),
                    amountYi: sqlite3_column_double(stmt, 5), stockCode: colText(stmt, 6),
                    stockSymbol: colText(stmt, 7), stockName: colText(stmt, 8), rating: colText(stmt, 9),
                    convPrice: sqlite3_column_double(stmt, 10), convValue: sqlite3_column_double(stmt, 11),
                    premiumPct: sqlite3_column_double(stmt, 12), doubleLow: sqlite3_column_double(stmt, 13),
                    issueYi: sqlite3_column_double(stmt, 14), expireDate: colText(stmt, 15)
                ))
            }
            sqlite3_finalize(stmt)
        }
        return out
    }

    func fetchAShareOrgSurveys() -> [AShareOrgSurveyItem] {
        lock.lock(); defer { lock.unlock() }
        guard let db = db else { return [] }
        var out: [AShareOrgSurveyItem] = []
        var stmt: OpaquePointer?
        if sqlite3_prepare_v2(db, "SELECT code,symbol,name,survey_date,org_count,sample_org,place FROM a_share_org_survey ORDER BY org_count DESC, survey_date DESC", -1, &stmt, nil) == SQLITE_OK {
            while sqlite3_step(stmt) == SQLITE_ROW {
                out.append(AShareOrgSurveyItem(
                    code: colText(stmt, 0), symbol: colText(stmt, 1), name: colText(stmt, 2),
                    surveyDate: colText(stmt, 3), orgCount: Int(sqlite3_column_int(stmt, 4)),
                    sampleOrg: colText(stmt, 5), place: colText(stmt, 6)
                ))
            }
            sqlite3_finalize(stmt)
        }
        return out
    }

    func fetchAShareBuybacks() -> [AShareBuybackItem] {
        lock.lock(); defer { lock.unlock() }
        guard let db = db else { return [] }
        var out: [AShareBuybackItem] = []
        var stmt: OpaquePointer?
        if sqlite3_prepare_v2(db, "SELECT code,symbol,name,notice_date,progress,amt_max_yi,amt_min_yi,price_cap,objective FROM a_share_buyback ORDER BY notice_date DESC, amt_max_yi DESC", -1, &stmt, nil) == SQLITE_OK {
            while sqlite3_step(stmt) == SQLITE_ROW {
                out.append(AShareBuybackItem(
                    code: colText(stmt, 0), symbol: colText(stmt, 1), name: colText(stmt, 2),
                    noticeDate: colText(stmt, 3), progress: colText(stmt, 4),
                    amtMaxYi: sqlite3_column_double(stmt, 5), amtMinYi: sqlite3_column_double(stmt, 6),
                    priceCap: sqlite3_column_double(stmt, 7), objective: colText(stmt, 8)
                ))
            }
            sqlite3_finalize(stmt)
        }
        return out
    }

    func fetchAShareInsiderChg() -> [AShareInsiderChgItem] {
        lock.lock(); defer { lock.unlock() }
        guard let db = db else { return [] }
        var out: [AShareInsiderChgItem] = []
        var stmt: OpaquePointer?
        if sqlite3_prepare_v2(db, "SELECT id,code,symbol,name,change_date,person_name,position,change_wan_shares,avg_price,amount_wan,reason FROM a_share_insider_chg ORDER BY change_date DESC", -1, &stmt, nil) == SQLITE_OK {
            while sqlite3_step(stmt) == SQLITE_ROW {
                out.append(AShareInsiderChgItem(
                    id: colText(stmt, 0), code: colText(stmt, 1), symbol: colText(stmt, 2),
                    name: colText(stmt, 3), changeDate: colText(stmt, 4), personName: colText(stmt, 5),
                    position: colText(stmt, 6), changeWanShares: sqlite3_column_double(stmt, 7),
                    avgPrice: sqlite3_column_double(stmt, 8), amountWan: sqlite3_column_double(stmt, 9),
                    reason: colText(stmt, 10)
                ))
            }
            sqlite3_finalize(stmt)
        }
        return out
    }

    func fetchASharePledgeRisk() -> [ASharePledgeRiskItem] {
        lock.lock(); defer { lock.unlock() }
        guard let db = db else { return [] }
        var out: [ASharePledgeRiskItem] = []
        var stmt: OpaquePointer?
        if sqlite3_prepare_v2(db, "SELECT code,symbol,name,trade_date,pledge_ratio,deal_num,pledge_mv_yi,industry FROM a_share_pledge_risk ORDER BY pledge_ratio DESC", -1, &stmt, nil) == SQLITE_OK {
            while sqlite3_step(stmt) == SQLITE_ROW {
                out.append(ASharePledgeRiskItem(
                    code: colText(stmt, 0), symbol: colText(stmt, 1), name: colText(stmt, 2),
                    tradeDate: colText(stmt, 3), pledgeRatio: sqlite3_column_double(stmt, 4),
                    dealNum: Int(sqlite3_column_int(stmt, 5)), pledgeMvYi: sqlite3_column_double(stmt, 6),
                    industry: colText(stmt, 7)
                ))
            }
            sqlite3_finalize(stmt)
        }
        return out
    }

    func fetchAShareGoodwillRisk() -> [AShareGoodwillRiskItem] {
        lock.lock(); defer { lock.unlock() }
        guard let db = db else { return [] }
        var out: [AShareGoodwillRiskItem] = []
        var stmt: OpaquePointer?
        if sqlite3_prepare_v2(db, "SELECT code,symbol,name,report_date,goodwill_yi,equity_ratio_pct FROM a_share_goodwill_risk ORDER BY equity_ratio_pct DESC", -1, &stmt, nil) == SQLITE_OK {
            while sqlite3_step(stmt) == SQLITE_ROW {
                out.append(AShareGoodwillRiskItem(
                    code: colText(stmt, 0), symbol: colText(stmt, 1), name: colText(stmt, 2),
                    reportDate: colText(stmt, 3), goodwillYi: sqlite3_column_double(stmt, 4),
                    equityRatioPct: sqlite3_column_double(stmt, 5)
                ))
            }
            sqlite3_finalize(stmt)
        }
        return out
    }

    func fetchAShareNorthbound() -> [AShareNorthboundItem] {
        lock.lock(); defer { lock.unlock() }
        guard let db = db else { return [] }
        var out: [AShareNorthboundItem] = []
        var stmt: OpaquePointer?
        if sqlite3_prepare_v2(db, "SELECT code,symbol,name,trade_date,price,chg_pct,hold_mv_yi,free_ratio_pct FROM a_share_northbound_hold ORDER BY hold_mv_yi DESC", -1, &stmt, nil) == SQLITE_OK {
            while sqlite3_step(stmt) == SQLITE_ROW {
                out.append(AShareNorthboundItem(
                    code: colText(stmt, 0), symbol: colText(stmt, 1), name: colText(stmt, 2),
                    tradeDate: colText(stmt, 3), price: sqlite3_column_double(stmt, 4),
                    chgPct: sqlite3_column_double(stmt, 5), holdMvYi: sqlite3_column_double(stmt, 6),
                    freeRatioPct: sqlite3_column_double(stmt, 7)
                ))
            }
            sqlite3_finalize(stmt)
        }
        return out
    }

    func fetchAShareConsensus(limit: Int = 200) -> [AShareConsensusItem] {
        lock.lock(); defer { lock.unlock() }
        guard let db = db else { return [] }
        var out: [AShareConsensusItem] = []
        var stmt: OpaquePointer?
        let sql = "SELECT code,symbol,name,industry,org_num,buy_num,add_num,eps_2026,eps_2027,eps_2028,target_high,target_low FROM a_share_consensus ORDER BY org_num DESC, buy_num DESC LIMIT \(limit)"
        if sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK {
            while sqlite3_step(stmt) == SQLITE_ROW {
                out.append(AShareConsensusItem(
                    code: colText(stmt, 0), symbol: colText(stmt, 1), name: colText(stmt, 2),
                    industry: colText(stmt, 3), orgNum: Int(sqlite3_column_int(stmt, 4)),
                    buyNum: Int(sqlite3_column_int(stmt, 5)), addNum: Int(sqlite3_column_int(stmt, 6)),
                    eps2026: sqlite3_column_double(stmt, 7), eps2027: sqlite3_column_double(stmt, 8),
                    eps2028: sqlite3_column_double(stmt, 9), targetHigh: sqlite3_column_double(stmt, 10),
                    targetLow: sqlite3_column_double(stmt, 11)
                ))
            }
            sqlite3_finalize(stmt)
        }
        return out
    }

    func fetchConsensusForStock(symbolOrCode: String) -> AShareConsensusItem? {
        lock.lock(); defer { lock.unlock() }
        guard let db = db else { return nil }
        let clean = symbolOrCode.lowercased()
            .replacingOccurrences(of: "sh", with: "")
            .replacingOccurrences(of: "sz", with: "")
            .replacingOccurrences(of: "bj", with: "")
        var out: AShareConsensusItem? = nil
        var stmt: OpaquePointer?
        let sql = "SELECT code,symbol,name,industry,org_num,buy_num,add_num,eps_2026,eps_2027,eps_2028,target_high,target_low FROM a_share_consensus WHERE code = ? LIMIT 1"
        if sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK {
            sqlite3_bind_text(stmt, 1, clean, -1, transient)
            if sqlite3_step(stmt) == SQLITE_ROW {
                out = AShareConsensusItem(
                    code: colText(stmt, 0), symbol: colText(stmt, 1), name: colText(stmt, 2),
                    industry: colText(stmt, 3), orgNum: Int(sqlite3_column_int(stmt, 4)),
                    buyNum: Int(sqlite3_column_int(stmt, 5)), addNum: Int(sqlite3_column_int(stmt, 6)),
                    eps2026: sqlite3_column_double(stmt, 7), eps2027: sqlite3_column_double(stmt, 8),
                    eps2028: sqlite3_column_double(stmt, 9), targetHigh: sqlite3_column_double(stmt, 10),
                    targetLow: sqlite3_column_double(stmt, 11)
                )
            }
            sqlite3_finalize(stmt)
        }
        return out
    }
}

// MARK: - 8 大机构深水区榜单实时直连自动刷新引擎（永不过期）

enum AShareDeepLiveEngine {
    private static let session: URLSession = {
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 10
        cfg.timeoutIntervalForResource = 15
        return URLSession(configuration: cfg)
    }()

    private static func num(_ v: Any?) -> Double {
        if let d = v as? Double { return d }
        if let n = v as? NSNumber { return n.doubleValue }
        if let s = v as? String { return Double(s) ?? 0 }
        return 0
    }

    private static func cnSymbol(_ code: String) -> String {
        if code.hasPrefix("6") || code.hasPrefix("5") || code.hasPrefix("11") { return "sh\(code)" }
        if code.hasPrefix("4") || code.hasPrefix("8") || code.hasPrefix("92") { return "bj\(code)" }
        return "sz\(code)"
    }

    private static func getEMRows(_ urlStr: String) async -> [[String: Any]] {
        guard let u = URL(string: urlStr) else { return [] }
        var r = URLRequest(url: u)
        r.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X)", forHTTPHeaderField: "User-Agent")
        r.setValue("https://data.eastmoney.com/", forHTTPHeaderField: "Referer")
        guard let (data, _) = try? await session.data(for: r),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let rows = (root["result"] as? [String: Any])?["data"] as? [[String: Any]] else { return [] }
        return rows
    }

    // 1. 实时可转债活跃榜（新浪实时价 + 离线转股条款叠加）
    static func fetchLiveCBonds() async -> [AShareCBondItem] {
        guard let u = URL(string: "https://vip.stock.finance.sina.com.cn/quotes_service/api/json_v2.php/Market_Center.getHQNodeDataSimple?page=1&num=120&sort=amount&asc=0&node=hskzz_z") else { return [] }
        var r = URLRequest(url: u)
        r.setValue("Mozilla/5.0", forHTTPHeaderField: "User-Agent")
        r.setValue("https://finance.sina.com.cn/", forHTTPHeaderField: "Referer")
        guard let (data, _) = try? await session.data(for: r),
              let arr = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]], !arr.isEmpty else { return [] }
        let offlineMap = Dictionary(uniqueKeysWithValues: UniverseDB.shared.fetchAShareCBonds(sortBy: "amtDesc").map { ($0.code, $0) })
        return arr.compactMap { row in
            guard let code = row["code"] as? String, let name = row["name"] as? String else { return nil }
            let px = num(row["trade"])
            guard px > 0 else { return nil }
            let base = offlineMap[code]
            let cval = base?.convValue ?? 0
            let prem = cval > 0 ? ((px / cval - 1.0) * 100.0) : (base?.premiumPct ?? 0)
            return AShareCBondItem(
                code: code, symbol: (row["symbol"] as? String) ?? cnSymbol(code), name: name,
                price: px, chgPct: num(row["changepercent"]), amountYi: num(row["amount"]) / 1e8,
                stockCode: base?.stockCode ?? "", stockSymbol: base?.stockSymbol ?? "", stockName: base?.stockName ?? "",
                rating: base?.rating ?? "AA-", convPrice: base?.convPrice ?? 0, convValue: cval,
                premiumPct: prem, doubleLow: px + prem, issueYi: base?.issueYi ?? 0, expireDate: base?.expireDate ?? ""
            )
        }
    }

    // 2. 实时机构调研榜
    static func fetchLiveOrgSurveys() async -> [AShareOrgSurveyItem] {
        let rows = await getEMRows("https://datacenter-web.eastmoney.com/api/data/v1/get?reportName=RPT_ORG_SURVEYNEW&columns=SECURITY_CODE,SECURITY_NAME_ABBR,NOTICE_DATE,RECEIVE_START_DATE,RECEIVE_OBJECT,RECEIVE_PLACE&pageSize=400&sortColumns=RECEIVE_START_DATE&sortTypes=-1")
        var agg: [String: (name: String, date: String, orgs: Set<String>, sample: String, place: String)] = [:]
        for r in rows {
            guard let c = r["SECURITY_CODE"] as? String, let nm = r["SECURITY_NAME_ABBR"] as? String else { continue }
            let dt = String((((r["RECEIVE_START_DATE"] as? String) ?? (r["NOTICE_DATE"] as? String)) ?? "").prefix(10))
            let obj = ((r["RECEIVE_OBJECT"] as? String) ?? "").trimmingCharacters(in: .whitespaces)
            let pl = String(((r["RECEIVE_PLACE"] as? String) ?? "").prefix(24))
            var cur = agg[c] ?? (nm, dt, Set<String>(), String(obj.prefix(36)), pl)
            if dt > cur.date { cur.date = dt }
            if !obj.isEmpty { cur.orgs.insert(obj) }
            agg[c] = cur
        }
        return agg.map { c, v in
            AShareOrgSurveyItem(code: c, symbol: cnSymbol(c), name: v.name, surveyDate: v.date, orgCount: max(1, v.orgs.count), sampleOrg: v.sample, place: v.place)
        }.sorted { $0.orgCount != $1.orgCount ? $0.orgCount > $1.orgCount : $0.surveyDate > $1.surveyDate }
    }

    // 3. 实时回购榜
    static func fetchLiveBuybacks() async -> [AShareBuybackItem] {
        let rows = await getEMRows("https://datacenter-web.eastmoney.com/api/data/v1/get?reportName=RPTA_WEB_GETHGLIST_NEW&columns=DIM_SCODE,SECURITYSHORTNAME,DIM_DATE,REPURPROGRESS,REPURAMOUNTLIMIT,REPURAMOUNTLOWER,REPURPRICECAP,REPUROBJECTIVE&pageSize=120&sortColumns=DIM_DATE&sortTypes=-1")
        var seen = Set<String>()
        return rows.compactMap { r in
            guard let c = r["DIM_SCODE"] as? String, let nm = r["SECURITYSHORTNAME"] as? String, seen.insert(c).inserted else { return nil }
            return AShareBuybackItem(
                code: c, symbol: cnSymbol(c), name: nm,
                noticeDate: String(((r["DIM_DATE"] as? String) ?? "").prefix(10)),
                progress: (r["REPURPROGRESS"] as? String) ?? "",
                amtMaxYi: num(r["REPURAMOUNTLIMIT"]) / 1e8, amtMinYi: num(r["REPURAMOUNTLOWER"]) / 1e8,
                priceCap: num(r["REPURPRICECAP"]), objective: String(((r["REPUROBJECTIVE"] as? String) ?? "").prefix(90))
            )
        }
    }

    // 4. 实时高管增减持
    static func fetchLiveInsiderChg() async -> [AShareInsiderChgItem] {
        let rows = await getEMRows("https://datacenter-web.eastmoney.com/api/data/v1/get?reportName=RPT_EXECUTIVE_HOLD_DETAILS&columns=SECURITY_CODE,SECURITY_NAME,CHANGE_DATE,PERSON_NAME,POSITION_NAME,CHANGE_SHARES,AVERAGE_PRICE,CHANGE_AMOUNT,CHANGE_REASON&pageSize=120&sortColumns=CHANGE_DATE&sortTypes=-1")
        return rows.enumerated().compactMap { idx, r in
            guard let c = r["SECURITY_CODE"] as? String, let nm = r["SECURITY_NAME"] as? String else { return nil }
            let dt = String(((r["CHANGE_DATE"] as? String) ?? "").prefix(10))
            let sh = num(r["CHANGE_SHARES"]) / 10000.0
            var amt = num(r["CHANGE_AMOUNT"]) / 10000.0
            if sh < 0 && amt > 0 { amt = -amt }
            return AShareInsiderChgItem(
                id: "ins_\(idx)_\(c)_\(dt)", code: c, symbol: cnSymbol(c), name: nm, changeDate: dt,
                personName: String(((r["PERSON_NAME"] as? String) ?? "").prefix(16)),
                position: String(((r["POSITION_NAME"] as? String) ?? "").prefix(20)),
                changeWanShares: sh, avgPrice: num(r["AVERAGE_PRICE"]), amountWan: amt,
                reason: String(((r["CHANGE_REASON"] as? String) ?? "").prefix(20))
            )
        }
    }

    // 5. 实时股权质押排雷
    static func fetchLivePledgeRisk() async -> [ASharePledgeRiskItem] {
        let rows = await getEMRows("https://datacenter-web.eastmoney.com/api/data/v1/get?reportName=RPT_CSDC_LIST&columns=SECURITY_CODE,SECURITY_NAME_ABBR,TRADE_DATE,PLEDGE_RATIO,PLEDGE_DEAL_NUM,PLEDGE_MARKET_CAP,INDUSTRY&pageSize=120&sortColumns=TRADE_DATE,PLEDGE_RATIO&sortTypes=-1,-1")
        var seen = Set<String>()
        return rows.compactMap { r in
            guard let c = r["SECURITY_CODE"] as? String, let nm = r["SECURITY_NAME_ABBR"] as? String, seen.insert(c).inserted else { return nil }
            return ASharePledgeRiskItem(
                code: c, symbol: cnSymbol(c), name: nm,
                tradeDate: String(((r["TRADE_DATE"] as? String) ?? "").prefix(10)),
                pledgeRatio: num(r["PLEDGE_RATIO"]), dealNum: Int(num(r["PLEDGE_DEAL_NUM"])),
                pledgeMvYi: num(r["PLEDGE_MARKET_CAP"]) / 1e8, industry: (r["INDUSTRY"] as? String) ?? ""
            )
        }
    }

    // 6. 实时商誉排雷
    static func fetchLiveGoodwillRisk() async -> [AShareGoodwillRiskItem] {
        let rows = await getEMRows("https://datacenter-web.eastmoney.com/api/data/v1/get?reportName=RPT_GOODWILL_STOCKDETAILS&columns=SECURITY_CODE,SECURITY_NAME_ABBR,REPORT_DATE,GOODWILL,SUMSHEQUITY_RATIO&pageSize=120&sortColumns=REPORT_DATE,SUMSHEQUITY_RATIO&sortTypes=-1,-1")
        var seen = Set<String>()
        return rows.compactMap { r in
            guard let c = r["SECURITY_CODE"] as? String, let nm = r["SECURITY_NAME_ABBR"] as? String, seen.insert(c).inserted else { return nil }
            return AShareGoodwillRiskItem(
                code: c, symbol: cnSymbol(c), name: nm,
                reportDate: String(((r["REPORT_DATE"] as? String) ?? "").prefix(10)),
                goodwillYi: num(r["GOODWILL"]) / 1e8, equityRatioPct: num(r["SUMSHEQUITY_RATIO"])
            )
        }
    }

    // 7. 实时北向重仓
    static func fetchLiveNorthbound() async -> [AShareNorthboundItem] {
        let rows = await getEMRows("https://datacenter-web.eastmoney.com/api/data/v1/get?reportName=RPT_MUTUAL_HOLDSTOCKNORTH_STA&columns=SECURITY_CODE,SECURITY_NAME,TRADE_DATE,CLOSE_PRICE,CHANGE_RATE,HOLD_MARKET_CAP,FREE_SHARES_RATIO&pageSize=150&sortColumns=TRADE_DATE,HOLD_MARKET_CAP&sortTypes=-1,-1")
        var seen = Set<String>()
        return rows.compactMap { r in
            guard let c = r["SECURITY_CODE"] as? String, let nm = r["SECURITY_NAME"] as? String, seen.insert(c).inserted else { return nil }
            return AShareNorthboundItem(
                code: c, symbol: cnSymbol(c), name: nm,
                tradeDate: String(((r["TRADE_DATE"] as? String) ?? "").prefix(10)),
                price: num(r["CLOSE_PRICE"]), chgPct: num(r["CHANGE_RATE"]),
                holdMvYi: num(r["HOLD_MARKET_CAP"]) / 1e8, freeRatioPct: num(r["FREE_SHARES_RATIO"])
            )
        }
    }

    // 8. 实时券商一致预期榜
    static func fetchLiveConsensus() async -> [AShareConsensusItem] {
        let rows = await getEMRows("https://datacenter-web.eastmoney.com/api/data/v1/get?reportName=RPT_WEB_RESPREDICT&columns=SECURITY_CODE,SECURITY_NAME_ABBR,INDUSTRY_BOARD,RATING_ORG_NUM,RATING_BUY_NUM,RATING_ADD_NUM,EPS2,EPS3,EPS4,DEC_AIMPRICEMAX,DEC_AIMPRICEMIN&pageSize=200&sortColumns=RATING_ORG_NUM&sortTypes=-1")
        return rows.compactMap { r in
            guard let c = r["SECURITY_CODE"] as? String, let nm = r["SECURITY_NAME_ABBR"] as? String else { return nil }
            return AShareConsensusItem(
                code: c, symbol: cnSymbol(c), name: nm, industry: (r["INDUSTRY_BOARD"] as? String) ?? "",
                orgNum: Int(num(r["RATING_ORG_NUM"])), buyNum: Int(num(r["RATING_BUY_NUM"])), addNum: Int(num(r["RATING_ADD_NUM"])),
                eps2026: num(r["EPS2"]), eps2027: num(r["EPS3"]), eps2028: num(r["EPS4"]),
                targetHigh: num(r["DEC_AIMPRICEMAX"]), targetLow: num(r["DEC_AIMPRICEMIN"])
            )
        }
    }
}
