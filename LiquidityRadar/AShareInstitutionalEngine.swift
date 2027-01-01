import Foundation
import SQLite3

// MARK: - SQLite3 离线秒读扩展（30 张全量真表）

extension UniverseDB {

    func fetchAShareCBonds(sortBy: String = "doubleLow") -> [AShareCBondItem] {
        lock.lock(); defer { lock.unlock() }
        guard let db = db else { return [] }
        let order: String
        switch sortBy {
        case "premAsc": order = "CASE WHEN conv_price > 0 AND conv_value > 0 AND premium_pct > -900 THEN 0 ELSE 1 END ASC, premium_pct ASC"
        case "pctDesc": order = "chg_pct DESC"
        case "amtDesc": order = "amount_yi DESC"
        default:        order = "CASE WHEN conv_price > 0 AND conv_value > 0 AND double_low < 900 THEN 0 ELSE 1 END ASC, double_low ASC"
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


extension UniverseDB {

    private func cleanCode6(_ symbolOrCode: String) -> String {
        symbolOrCode.lowercased()
            .replacingOccurrences(of: "sh", with: "")
            .replacingOccurrences(of: "sz", with: "")
            .replacingOccurrences(of: "bj", with: "")
    }

    private func parseQuantRow(_ stmt: OpaquePointer?) -> AShareQuantFactorItem {
        AShareQuantFactorItem(
            code: colText(stmt, 0), symbol: colText(stmt, 1), name: colText(stmt, 2), industry: colText(stmt, 3),
            price: sqlite3_column_double(stmt, 4), pct: sqlite3_column_double(stmt, 5), mktcapYi: sqlite3_column_double(stmt, 6),
            pe: sqlite3_column_double(stmt, 7), pb: sqlite3_column_double(stmt, 8),
            ma20: sqlite3_column_double(stmt, 9), ma60: sqlite3_column_double(stmt, 10), ma250: sqlite3_column_double(stmt, 11),
            ret5d: sqlite3_column_double(stmt, 12), ret20d: sqlite3_column_double(stmt, 13),
            ret60d: sqlite3_column_double(stmt, 14), ret1y: sqlite3_column_double(stmt, 15),
            rsi14: sqlite3_column_double(stmt, 16), macdHist: sqlite3_column_double(stmt, 17),
            dd52w: sqlite3_column_double(stmt, 18), volRatio5d: sqlite3_column_double(stmt, 19),
            annVol: sqlite3_column_double(stmt, 20), sharpe: sqlite3_column_double(stmt, 21),
            trendState: colText(stmt, 22), roe3yAvg: sqlite3_column_double(stmt, 23),
            profitAccel: sqlite3_column_double(stmt, 24), peg: sqlite3_column_double(stmt, 25),
            divYears: Int(sqlite3_column_int(stmt, 26)), ocfToProfit: sqlite3_column_double(stmt, 27),
            upsidePct: sqlite3_column_double(stmt, 28), riskFlags: Int(sqlite3_column_int(stmt, 29)),
            riskSummary: colText(stmt, 30),
            techScore: Int(sqlite3_column_int(stmt, 31)), fundScore: Int(sqlite3_column_int(stmt, 32)),
            valScore: Int(sqlite3_column_int(stmt, 33)), growthScore: Int(sqlite3_column_int(stmt, 34)),
            chipScore: Int(sqlite3_column_int(stmt, 35)), safetyScore: Int(sqlite3_column_int(stmt, 36)),
            compositeScore: Int(sqlite3_column_int(stmt, 37)), strategyTags: colText(stmt, 38)
        )
    }

    func fetchQuantFactor(code symbolOrCode: String) -> AShareQuantFactorItem? {
        lock.lock(); defer { lock.unlock() }
        guard let db = db else { return nil }
        let code = cleanCode6(symbolOrCode)
        let sql = "SELECT code,symbol,name,industry,price,pct,mktcap_yi,pe,pb,ma20,ma60,ma250,ret5d,ret20d,ret60d,ret1y,rsi14,macd_hist,dd52w,vol_ratio_5d,ann_vol,sharpe,trend_state,roe_3y_avg,profit_accel,peg,div_years,ocf_to_profit,upside_pct,risk_flags,risk_summary,tech_score,fund_score,val_score,growth_score,chip_score,safety_score,composite_score,strategy_tags FROM checked_quant WHERE code = ? LIMIT 1"
        var stmt: OpaquePointer?
        var out: AShareQuantFactorItem? = nil
        if sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK {
            sqlite3_bind_text(stmt, 1, code, -1, transient)
            if sqlite3_step(stmt) == SQLITE_ROW {
                out = parseQuantRow(stmt)
            }
        }
        sqlite3_finalize(stmt)
        return out
    }

    /// 批量读取自选股多因子综合分与排雷摘要（替代逐股 N+1 查询）
    func fetchBatchQuantFactorSummaries(codes: [String]) -> [String: (Int, Int, String, String)] {
        lock.lock(); defer { lock.unlock() }
        guard let db = db else { return [:] }
        let unique = Array(Set(codes.map { cleanCode6($0) }.filter { !$0.isEmpty }))
        guard !unique.isEmpty else { return [:] }
        let placeholders = Array(repeating: "?", count: unique.count).joined(separator: ",")
        let sql = "SELECT code, composite_score, risk_flags, industry, risk_summary FROM checked_quant WHERE code IN (\(placeholders))"
        var stmt: OpaquePointer?
        defer { sqlite3_finalize(stmt) }
        var out: [String: (Int, Int, String, String)] = [:]
        if sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK {
            for (i, code) in unique.enumerated() {
                sqlite3_bind_text(stmt, Int32(i + 1), code, -1, transient)
            }
            while sqlite3_step(stmt) == SQLITE_ROW {
                let code = colText(stmt, 0)
                if !code.isEmpty {
                    out[code] = (
                        Int(sqlite3_column_int(stmt, 1)),
                        Int(sqlite3_column_int(stmt, 2)),
                        colText(stmt, 3),
                        colText(stmt, 4)
                    )
                }
            }
        }
        return out
    }

    /// 批量读取预警所需的量化评分（优先 a_share_quant_deep.alpha_score，回落 checked_quant.composite_score，消除预警循环 N+1）
    func fetchBatchQuantAlertScores(codes: [String]) -> [String: (symbol: String, score: Double)] {
        lock.lock(); defer { lock.unlock() }
        guard let db = db else { return [:] }
        let unique = Array(Set(codes.map { cleanCode6($0) }.filter { !$0.isEmpty }))
        guard !unique.isEmpty else { return [:] }
        let placeholders = Array(repeating: "?", count: unique.count).joined(separator: ",")
        var out: [String: (symbol: String, score: Double)] = [:]

        let sqlFactor = "SELECT code, symbol, composite_score FROM checked_quant WHERE code IN (\(placeholders))"
        var stmtF: OpaquePointer?
        defer { sqlite3_finalize(stmtF) }
        if sqlite3_prepare_v2(db, sqlFactor, -1, &stmtF, nil) == SQLITE_OK {
            for (i, code) in unique.enumerated() {
                sqlite3_bind_text(stmtF, Int32(i + 1), code, -1, transient)
            }
            while sqlite3_step(stmtF) == SQLITE_ROW {
                let code = colText(stmtF, 0)
                if !code.isEmpty {
                    out[code] = (colText(stmtF, 1), Double(sqlite3_column_int(stmtF, 2)))
                }
            }
        }

        let sqlDeep = "SELECT code, symbol, alpha_score FROM a_share_quant_deep WHERE code IN (\(placeholders))"
        var stmtD: OpaquePointer?
        defer { sqlite3_finalize(stmtD) }
        if sqlite3_prepare_v2(db, sqlDeep, -1, &stmtD, nil) == SQLITE_OK {
            for (i, code) in unique.enumerated() {
                sqlite3_bind_text(stmtD, Int32(i + 1), code, -1, transient)
            }
            while sqlite3_step(stmtD) == SQLITE_ROW {
                let code = colText(stmtD, 0)
                if !code.isEmpty {
                    out[code] = (colText(stmtD, 1), sqlite3_column_double(stmtD, 2))
                }
            }
        }
        return out
    }

    func queryQuantAlphaStocks(strategyTag: String = "全部", industry: String = "", query: String = "", sortBy: String = "composite", limit: Int = 80) -> [AShareQuantFactorItem] {
        lock.lock(); defer { lock.unlock() }
        guard let db = db else { return [] }
        var clauses: [String] = ["price > 0"]
        var binds: [String] = []

        if strategyTag != "全部" && !strategyTag.isEmpty {
            clauses.append("strategy_tags LIKE ?")
            binds.append("%\(strategyTag)%")
        }
        if !industry.isEmpty {
            clauses.append("industry LIKE ?")
            binds.append("%\(industry)%")
        }
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if !q.isEmpty {
            clauses.append("(code LIKE ? OR name LIKE ? OR industry LIKE ?)")
            let p = "%\(q)%"
            binds.append(contentsOf: [p, p, p])
        }

        let orderBy: String
        switch sortBy {
        case "growth":   orderBy = "growth_score DESC, profit_accel DESC"
        case "val":      orderBy = "val_score DESC, pe ASC"
        case "upside":   orderBy = "upside_pct DESC, composite_score DESC"
        case "chip":     orderBy = "chip_score DESC, composite_score DESC"
        case "risk":     orderBy = "risk_flags DESC, safety_score ASC"
        case "mktcap":   orderBy = "mktcap_yi DESC"
        default:         orderBy = "composite_score DESC, mktcap_yi DESC"
        }

        let sql = "SELECT code,symbol,name,industry,price,pct,mktcap_yi,pe,pb,ma20,ma60,ma250,ret5d,ret20d,ret60d,ret1y,rsi14,macd_hist,dd52w,vol_ratio_5d,ann_vol,sharpe,trend_state,roe_3y_avg,profit_accel,peg,div_years,ocf_to_profit,upside_pct,risk_flags,risk_summary,tech_score,fund_score,val_score,growth_score,chip_score,safety_score,composite_score,strategy_tags FROM checked_quant WHERE \(clauses.joined(separator: " AND ")) ORDER BY \(orderBy) LIMIT \(limit)"
        var stmt: OpaquePointer?
        var out: [AShareQuantFactorItem] = []
        if sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK {
            for (idx, b) in binds.enumerated() {
                sqlite3_bind_text(stmt, Int32(idx + 1), b, -1, transient)
            }
            while sqlite3_step(stmt) == SQLITE_ROW {
                out.append(parseQuantRow(stmt))
            }
        }
        sqlite3_finalize(stmt)
        return out
    }

    func fetchIndustryStats(query: String = "", sortBy: String = "score", limit: Int = 130) -> [AShareIndustryStatItem] {
        lock.lock(); defer { lock.unlock() }
        guard let db = db else { return [] }
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let whereSql = q.isEmpty ? "" : "WHERE industry LIKE ? OR lead_name LIKE ?"
        let orderSql: String
        switch sortBy {
        case "pct":    orderSql = "avg_pct DESC"
        case "peAsc":  orderSql = "CASE WHEN median_pe > 0 THEN median_pe ELSE 999 END ASC"
        case "roe":    orderSql = "avg_roe DESC"
        case "mktcap": orderSql = "total_mktcap_yi DESC"
        case "amount": orderSql = "total_amount_yi DESC"
        default:       orderSql = "avg_score DESC, total_mktcap_yi DESC"
        }
        let sql = "SELECT industry,stock_count,total_mktcap_yi,total_amount_yi,avg_pct,up_count,median_pe,median_pb,avg_roe,avg_profit_yoy,avg_score,lead_code,lead_name,lead_pct FROM a_share_industry_stats \(whereSql) ORDER BY \(orderSql) LIMIT \(limit)"
        var stmt: OpaquePointer?
        var out: [AShareIndustryStatItem] = []
        if sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK {
            if !q.isEmpty {
                let p = "%\(q)%"
                sqlite3_bind_text(stmt, 1, p, -1, transient)
                sqlite3_bind_text(stmt, 2, p, -1, transient)
            }
            while sqlite3_step(stmt) == SQLITE_ROW {
                out.append(AShareIndustryStatItem(
                    industry: colText(stmt, 0), stockCount: Int(sqlite3_column_int(stmt, 1)),
                    totalMktcapYi: sqlite3_column_double(stmt, 2), totalAmountYi: sqlite3_column_double(stmt, 3),
                    avgPct: sqlite3_column_double(stmt, 4), upCount: Int(sqlite3_column_int(stmt, 5)),
                    medianPe: sqlite3_column_double(stmt, 6), medianPb: sqlite3_column_double(stmt, 7),
                    avgRoe: sqlite3_column_double(stmt, 8), avgProfitYoy: sqlite3_column_double(stmt, 9),
                    avgScore: sqlite3_column_double(stmt, 10), leadCode: colText(stmt, 11),
                    leadName: colText(stmt, 12), leadPct: sqlite3_column_double(stmt, 13)
                ))
            }
        }
        sqlite3_finalize(stmt)
        return out
    }

    /// 新浪 48 行业 / 公募 27 行业 -> 申万 129 二级行业精准映射表（消除点击行业板块详情空映射）
    private static let sinaAndFundToShenwanMap: [String: [String]] = [
        "金融行业": ["银行Ⅱ", "证券Ⅱ", "保险Ⅱ", "多元金融"],
        "金融": ["银行Ⅱ", "证券Ⅱ", "保险Ⅱ", "多元金融"],
        "酿酒行业": ["白酒Ⅱ", "非白酒"],
        "石油行业": ["油气开采Ⅱ", "炼化及贸易", "油服工程"],
        "化石能源": ["油气开采Ⅱ", "炼化及贸易", "煤炭开采", "油服工程"],
        "煤炭行业": ["煤炭开采", "焦炭Ⅱ"],
        "钢铁行业": ["普钢", "特钢Ⅱ", "冶钢原料"],
        "钢铁": ["普钢", "特钢Ⅱ", "冶钢原料"],
        "有色金属": ["工业金属", "贵金属", "能源金属", "小金属", "金属新材料"],
        "化工行业": ["化学制品", "化学原料", "农化制品", "化学纤维", "塑料", "橡胶"],
        "基础化工": ["化学制品", "化学原料", "农化制品", "化学纤维", "塑料", "橡胶"],
        "生物制药": ["化学制药", "生物制品", "中药Ⅱ", "医疗服务", "医药商业"],
        "医药生物": ["化学制药", "生物制品", "中药Ⅱ", "医疗器械", "医疗服务", "医药商业"],
        "电子信息": ["软件开发", "IT服务Ⅱ", "计算机设备", "通信设备", "通信服务"],
        "信息技术": ["软件开发", "IT服务Ⅱ", "计算机设备", "通信设备", "半导体"],
        "电子器件": ["半导体", "元件", "消费电子", "光学光电子", "其他电子Ⅱ"],
        "电子设备": ["半导体", "元件", "消费电子", "光学光电子", "其他电子Ⅱ"],
        "汽车制造": ["乘用车", "汽车零部件", "商用车", "汽车服务"],
        "交运设备": ["乘用车", "商用车", "汽车零部件", "轨交设备Ⅱ", "航海装备Ⅱ", "摩托车及其他"],
        "机械行业": ["通用设备", "专用设备", "自动化设备", "工程机械", "轨交设备Ⅱ"],
        "机械设备": ["通用设备", "专用设备", "自动化设备", "工程机械", "轨交设备Ⅱ"],
        "电力行业": ["电力"],
        "公用事业": ["电力", "燃气Ⅱ", "环境治理"],
        "发电设备": ["电网设备", "光伏设备", "风电设备", "电池", "电机Ⅱ", "其他电源设备Ⅱ"],
        "电气设备": ["电网设备", "光伏设备", "风电设备", "电池", "电机Ⅱ", "其他电源设备Ⅱ"],
        "电器行业": ["白色家电", "黑色家电", "小家电", "厨卫电器", "家电零部件Ⅱ", "照明设备Ⅱ"],
        "家电行业": ["白色家电", "黑色家电", "小家电", "厨卫电器", "家电零部件Ⅱ", "其他家电Ⅱ"],
        "家电": ["白色家电", "黑色家电", "小家电", "厨卫电器", "家电零部件Ⅱ", "其他家电Ⅱ"],
        "农林牧渔": ["养殖业", "饲料", "种植业", "农产品加工", "动物保健Ⅱ", "渔业", "林业Ⅱ", "农业综合Ⅱ"],
        "传媒娱乐": ["游戏Ⅱ", "广告营销", "影视院线", "出版", "数字媒体", "电视广播Ⅱ"],
        "文化传媒": ["游戏Ⅱ", "广告营销", "影视院线", "出版", "数字媒体", "电视广播Ⅱ"],
        "交通运输": ["航运港口", "航空机场", "物流", "铁路公路"],
        "船舶制造": ["航海装备Ⅱ"],
        "飞机制造": ["航空装备Ⅱ", "航天装备Ⅱ"],
        "国防与装备": ["航空装备Ⅱ", "航天装备Ⅱ", "军工电子Ⅱ", "地面兵装Ⅱ", "航海装备Ⅱ"],
        "建筑建材": ["基础建设", "房屋建设Ⅱ", "专业工程", "装修建材", "水泥", "玻璃玻纤", "装修装饰Ⅱ"],
        "建筑": ["基础建设", "房屋建设Ⅱ", "专业工程", "装修装饰Ⅱ", "工程咨询服务Ⅱ"],
        "建材": ["装修建材", "水泥", "玻璃玻纤", "非金属材料Ⅱ"],
        "房地产": ["房地产开发", "房地产服务"],
        "开发区": ["房地产开发", "房地产服务"],
        "食品行业": ["饮料乳品", "食品加工", "调味发酵品Ⅱ", "休闲食品"],
        "食品饮料": ["白酒Ⅱ", "饮料乳品", "食品加工", "调味发酵品Ⅱ", "休闲食品", "非白酒"],
        "商业百货": ["一般零售", "专业连锁Ⅱ", "互联网电商", "旅游零售Ⅱ"],
        "商贸零售": ["一般零售", "专业连锁Ⅱ", "互联网电商", "贸易Ⅱ", "旅游零售Ⅱ"],
        "酒店旅游": ["旅游及景区", "酒店餐饮"],
        "休闲、生活及专业服务": ["旅游及景区", "酒店餐饮", "专业服务", "教育", "体育Ⅱ"],
        "环保行业": ["环境治理", "环保设备Ⅱ"],
        "供水供气": ["燃气Ⅱ", "环境治理", "电力"],
        "公路桥梁": ["铁路公路", "基础建设"],
        "农药化肥": ["农化制品"],
        "化纤行业": ["化学纤维"],
        "塑料制品": ["塑料"],
        "玻璃行业": ["玻璃玻纤"],
        "水泥行业": ["水泥"],
        "造纸行业": ["造纸"],
        "印刷包装": ["包装印刷"],
        "家具行业": ["家居用品"],
        "轻工制造": ["家居用品", "造纸", "包装印刷", "文娱用品"],
        "陶瓷行业": ["装修建材", "非金属材料Ⅱ"],
        "服装鞋类": ["服装家纺", "纺织制造", "饰品"],
        "纺织服装": ["服装家纺", "纺织制造", "饰品"],
        "纺织行业": ["纺织制造", "服装家纺"],
        "纺织机械": ["专用设备", "通用设备"],
        "仪器仪表": ["自动化设备", "通用设备", "专用设备"],
        "摩托车": ["摩托车及其他"],
        "物资外贸": ["贸易Ⅱ", "物流"],
        "互联网": ["互联网电商", "软件开发", "游戏Ⅱ", "数字媒体", "IT服务Ⅱ"],
        "综合行业": ["综合Ⅱ", "综合"],
        "其它行业": ["综合Ⅱ", "综合"]
    ]

    private func resolveShenwanIndustries(for industry: String) -> [String] {
        let trimmed = industry.trimmingCharacters(in: .whitespacesAndNewlines)
        if let mapped = Self.sinaAndFundToShenwanMap[trimmed], !mapped.isEmpty {
            return mapped
        }
        if trimmed.hasSuffix("行业") {
            let core = String(trimmed.dropLast(2))
            if let mapped = Self.sinaAndFundToShenwanMap[core], !mapped.isEmpty {
                return mapped
            }
        }
        return []
    }

    func fetchIndustryStat(industry: String) -> AShareIndustryStatItem? {
        let exact = fetchIndustryStats(query: industry, sortBy: "mktcap", limit: 10)
        if let hit = exact.first(where: { $0.industry == industry }) ?? exact.first {
            return hit
        }
        let aliases = resolveShenwanIndustries(for: industry)
        guard !aliases.isEmpty else { return nil }
        lock.lock(); defer { lock.unlock() }
        guard let db = db else { return nil }
        let placeholders = Array(repeating: "?", count: aliases.count).joined(separator: ",")
        let sql = "SELECT industry,stock_count,total_mktcap_yi,total_amount_yi,avg_pct,up_count,median_pe,median_pb,avg_roe,avg_profit_yoy,avg_score,lead_code,lead_name,lead_pct FROM a_share_industry_stats WHERE industry IN (\(placeholders))"
        var stmt: OpaquePointer?
        defer { sqlite3_finalize(stmt) }
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return nil }
        for (idx, a) in aliases.enumerated() {
            sqlite3_bind_text(stmt, Int32(idx + 1), a, -1, transient)
        }
        var rows: [AShareIndustryStatItem] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            rows.append(AShareIndustryStatItem(
                industry: colText(stmt, 0), stockCount: Int(sqlite3_column_int(stmt, 1)),
                totalMktcapYi: sqlite3_column_double(stmt, 2), totalAmountYi: sqlite3_column_double(stmt, 3),
                avgPct: sqlite3_column_double(stmt, 4), upCount: Int(sqlite3_column_int(stmt, 5)),
                medianPe: sqlite3_column_double(stmt, 6), medianPb: sqlite3_column_double(stmt, 7),
                avgRoe: sqlite3_column_double(stmt, 8), avgProfitYoy: sqlite3_column_double(stmt, 9),
                avgScore: sqlite3_column_double(stmt, 10), leadCode: colText(stmt, 11),
                leadName: colText(stmt, 12), leadPct: sqlite3_column_double(stmt, 13)
            ))
        }
        guard !rows.isEmpty else { return nil }
        if rows.count == 1 { return rows[0] }
        let totalCnt = rows.reduce(0) { $0 + $1.stockCount }
        let denom = Double(max(totalCnt, 1))
        let totalMv = rows.reduce(0.0) { $0 + $1.totalMktcapYi }
        let totalAmt = rows.reduce(0.0) { $0 + $1.totalAmountYi }
        let totalUp = rows.reduce(0) { $0 + $1.upCount }
        let wPct = rows.reduce(0.0) { $0 + $1.avgPct * Double($1.stockCount) } / denom
        let wRoe = rows.reduce(0.0) { $0 + $1.avgRoe * Double($1.stockCount) } / denom
        let wProf = rows.reduce(0.0) { $0 + $1.avgProfitYoy * Double($1.stockCount) } / denom
        let wScore = rows.reduce(0.0) { $0 + $1.avgScore * Double($1.stockCount) } / denom
        let validPe = rows.filter { $0.medianPe > 0 }.sorted { $0.medianPe < $1.medianPe }
        let medPe = validPe.isEmpty ? 0 : validPe[validPe.count / 2].medianPe
        let validPb = rows.filter { $0.medianPb > 0 }.sorted { $0.medianPb < $1.medianPb }
        let medPb = validPb.isEmpty ? 0 : validPb[validPb.count / 2].medianPb
        let topLead = rows.max(by: { $0.leadPct < $1.leadPct }) ?? rows[0]
        return AShareIndustryStatItem(
            industry: industry, stockCount: totalCnt,
            totalMktcapYi: totalMv, totalAmountYi: totalAmt,
            avgPct: wPct, upCount: totalUp,
            medianPe: medPe, medianPb: medPb,
            avgRoe: wRoe, avgProfitYoy: wProf, avgScore: wScore,
            leadCode: topLead.leadCode, leadName: topLead.leadName, leadPct: topLead.leadPct
        )
    }

    func fetchIndustryMembers(industry: String, sortBy: String = "score", limit: Int = 40) -> [AShareQuantFactorItem] {
        let exact = queryQuantAlphaStocks(strategyTag: "全部", industry: industry, sortBy: sortBy, limit: limit)
        if !exact.isEmpty { return exact }
        let aliases = resolveShenwanIndustries(for: industry)
        if !aliases.isEmpty {
            lock.lock(); defer { lock.unlock() }
            guard let db = db else { return [] }
            let placeholders = Array(repeating: "?", count: aliases.count).joined(separator: ",")
            let orderBy: String
            switch sortBy {
            case "growth":   orderBy = "growth_score DESC, profit_accel DESC"
            case "val":      orderBy = "val_score DESC, pe ASC"
            case "upside":   orderBy = "upside_pct DESC, composite_score DESC"
            case "chip":     orderBy = "chip_score DESC, composite_score DESC"
            case "risk":     orderBy = "risk_flags DESC, safety_score ASC"
            case "mktcap":   orderBy = "mktcap_yi DESC"
            default:         orderBy = "composite_score DESC, mktcap_yi DESC"
            }
            let sql = "SELECT code,symbol,name,industry,price,pct,mktcap_yi,pe,pb,ma20,ma60,ma250,ret5d,ret20d,ret60d,ret1y,rsi14,macd_hist,dd52w,vol_ratio_5d,ann_vol,sharpe,trend_state,roe_3y_avg,profit_accel,peg,div_years,ocf_to_profit,upside_pct,risk_flags,risk_summary,tech_score,fund_score,val_score,growth_score,chip_score,safety_score,composite_score,strategy_tags FROM checked_quant WHERE price > 0 AND industry IN (\(placeholders)) ORDER BY \(orderBy) LIMIT \(max(1, min(200, limit)))"
            var stmt: OpaquePointer?
            defer { sqlite3_finalize(stmt) }
            var out: [AShareQuantFactorItem] = []
            if sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK {
                for (idx, a) in aliases.enumerated() {
                    sqlite3_bind_text(stmt, Int32(idx + 1), a, -1, transient)
                }
                while sqlite3_step(stmt) == SQLITE_ROW {
                    out.append(parseQuantRow(stmt))
                }
            }
            if !out.isEmpty { return out }
        }
        let clean = industry.hasSuffix("行业") ? String(industry.dropLast(2)) : industry
        let kw = String(clean.prefix(2))
        return kw.count >= 2 ? queryQuantAlphaStocks(strategyTag: "全部", industry: kw, sortBy: sortBy, limit: limit) : []
    }

    func fetchInstHoldings(query: String = "", limit: Int = 150) -> [AShareInstHoldingItem] {
        lock.lock(); defer { lock.unlock() }
        guard let db = db else { return [] }
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let whereSql = q.isEmpty ? "" : "WHERE code LIKE ? OR name LIKE ?"
        let sql = "SELECT code,symbol,name,report_date,org_count,fund_count,hold_shares_yi,hold_mv_yi,float_ratio_pct,qoq_chg_pct FROM a_share_inst_holdings \(whereSql) ORDER BY org_count DESC, hold_mv_yi DESC LIMIT \(limit)"
        var stmt: OpaquePointer?
        var out: [AShareInstHoldingItem] = []
        if sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK {
            if !q.isEmpty {
                let p = "%\(q)%"
                sqlite3_bind_text(stmt, 1, p, -1, transient)
                sqlite3_bind_text(stmt, 2, p, -1, transient)
            }
            while sqlite3_step(stmt) == SQLITE_ROW {
                out.append(AShareInstHoldingItem(
                    code: colText(stmt, 0), symbol: colText(stmt, 1), name: colText(stmt, 2),
                    reportDate: colText(stmt, 3), orgCount: Int(sqlite3_column_int(stmt, 4)),
                    fundCount: Int(sqlite3_column_int(stmt, 5)), holdSharesYi: sqlite3_column_double(stmt, 6),
                    holdMvYi: sqlite3_column_double(stmt, 7), floatRatioPct: sqlite3_column_double(stmt, 8),
                    qoqChgPct: sqlite3_column_double(stmt, 9)
                ))
            }
        }
        sqlite3_finalize(stmt)
        return out
    }

    func fetchCashflowQuality(code symbolOrCode: String) -> AShareCashflowQualityItem? {
        lock.lock(); defer { lock.unlock() }
        guard let db = db else { return nil }
        let code = cleanCode6(symbolOrCode)
        let sql = "SELECT code,symbol,name,report_date,ocf_per_share,ocf_to_profit,net_margin,asset_turnover,equity_multiplier,roe,quality_grade FROM a_share_cashflow_quality WHERE code = ? LIMIT 1"
        var stmt: OpaquePointer?
        var out: AShareCashflowQualityItem? = nil
        if sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK {
            sqlite3_bind_text(stmt, 1, code, -1, transient)
            if sqlite3_step(stmt) == SQLITE_ROW {
                out = AShareCashflowQualityItem(
                    code: colText(stmt, 0), symbol: colText(stmt, 1), name: colText(stmt, 2),
                    reportDate: colText(stmt, 3), ocfPerShare: sqlite3_column_double(stmt, 4),
                    ocfToProfit: sqlite3_column_double(stmt, 5), netMargin: sqlite3_column_double(stmt, 6),
                    assetTurnover: sqlite3_column_double(stmt, 7), equityMultiplier: sqlite3_column_double(stmt, 8),
                    roe: sqlite3_column_double(stmt, 9), qualityGrade: colText(stmt, 10)
                )
            }
        }
        sqlite3_finalize(stmt)
        return out
    }

    func queryCashflowQualityList(gradeFilter: String = "全部", query: String = "", limit: Int = 120) -> [AShareCashflowQualityItem] {
        lock.lock(); defer { lock.unlock() }
        guard let db = db else { return [] }
        var clauses: [String] = ["1=1"]
        var binds: [String] = []
        if gradeFilter != "全部" {
            clauses.append("quality_grade = ?")
            binds.append(gradeFilter)
        }
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if !q.isEmpty {
            clauses.append("(code LIKE ? OR name LIKE ?)")
            let p = "%\(q)%"
            binds.append(contentsOf: [p, p])
        }
        let orderSql = gradeFilter == "纸面利润预警" ? "ocf_to_profit ASC, roe DESC" : "roe DESC, ocf_to_profit DESC"
        let sql = "SELECT code,symbol,name,report_date,ocf_per_share,ocf_to_profit,net_margin,asset_turnover,equity_multiplier,roe,quality_grade FROM a_share_cashflow_quality WHERE \(clauses.joined(separator: " AND ")) ORDER BY \(orderSql) LIMIT \(limit)"
        var stmt: OpaquePointer?
        var out: [AShareCashflowQualityItem] = []
        if sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK {
            for (idx, b) in binds.enumerated() {
                sqlite3_bind_text(stmt, Int32(idx + 1), b, -1, transient)
            }
            while sqlite3_step(stmt) == SQLITE_ROW {
                out.append(AShareCashflowQualityItem(
                    code: colText(stmt, 0), symbol: colText(stmt, 1), name: colText(stmt, 2),
                    reportDate: colText(stmt, 3), ocfPerShare: sqlite3_column_double(stmt, 4),
                    ocfToProfit: sqlite3_column_double(stmt, 5), netMargin: sqlite3_column_double(stmt, 6),
                    assetTurnover: sqlite3_column_double(stmt, 7), equityMultiplier: sqlite3_column_double(stmt, 8),
                    roe: sqlite3_column_double(stmt, 9), qualityGrade: colText(stmt, 10)
                ))
            }
        }
        sqlite3_finalize(stmt)
        return out
    }

    /// 端侧真实数据质量体检（缓存结果 + 独立只读句柄执行，绝不阻塞主连接锁；正确识别「未覆盖/待补充/待核查」）
    func fetchDataQualityAudit() -> DBQualityAudit {
        lock.lock()
        if let hit = cachedQualityAudit {
            lock.unlock()
            return hit
        }
        let path = currentDatabasePath
        lock.unlock()

        guard let dbPath = path else {
            return DBQualityAudit(totalCBonds: 0, validCBonds: 0, expiredCBonds: 0, totalInstRows: 0, fabricatedInstRows: 0, anomalousKlineBars: 0, riskCoveredStocks: 0, riskUncoveredStocks: 0, invalidCashflowRows: 0, marginLatestDate: "", remediatedAt: "")
        }
        var localDB: OpaquePointer?
        guard sqlite3_open_v2(dbPath, &localDB, SQLITE_OPEN_READONLY, nil) == SQLITE_OK, let conn = localDB else {
            if let p = localDB { sqlite3_close(p) }
            return DBQualityAudit(totalCBonds: 0, validCBonds: 0, expiredCBonds: 0, totalInstRows: 0, fabricatedInstRows: 0, anomalousKlineBars: 0, riskCoveredStocks: 0, riskUncoveredStocks: 0, invalidCashflowRows: 0, marginLatestDate: "", remediatedAt: "")
        }
        defer { sqlite3_close(conn) }

        var scanComplete = true
        func scalarInt(_ sql: String) -> Int {
            var stmt: OpaquePointer?
            defer { sqlite3_finalize(stmt) }
            guard sqlite3_prepare_v2(conn, sql, -1, &stmt, nil) == SQLITE_OK, sqlite3_step(stmt) == SQLITE_ROW else { scanComplete = false; return 0 }
            return Int(sqlite3_column_int(stmt, 0))
        }
        func scalarText(_ sql: String) -> String {
            var stmt: OpaquePointer?
            defer { sqlite3_finalize(stmt) }
            guard sqlite3_prepare_v2(conn, sql, -1, &stmt, nil) == SQLITE_OK, sqlite3_step(stmt) == SQLITE_ROW else { return "" }
            return colText(stmt, 0)
        }
        let today = FastDateFmt.ymdShanghai()
        let totalCB = scalarInt("SELECT COUNT(*) FROM a_share_cbonds")
        let validCB = scalarInt("SELECT COUNT(*) FROM a_share_cbonds WHERE conv_price > 0.01 AND conv_value > 0.01 AND double_low < 900")
        let expiredCB = scalarInt("SELECT COUNT(*) FROM a_share_cbonds WHERE expire_date != '' AND expire_date < '\(today)'")
        let totalInst = scalarInt("SELECT COUNT(*) FROM a_share_inst_holdings")
        let fabInst = scalarInt("SELECT COUNT(*) FROM a_share_inst_holdings WHERE ABS(float_ratio_pct - 8.5) < 0.001")
        let anomKline = scalarInt("SELECT COUNT(*) FROM kline_daily WHERE open < low OR open > high OR close < low OR close > high OR low <= 0 OR high < low OR volume < 0 OR dt > date('now','+8 hours')")
        let conflicts = scalarInt("SELECT COUNT(*) FROM stocks_cn WHERE prev_close>0 AND abs(pct-(price/prev_close-1)*100)>0.05")
        let riskUncov = scalarInt("SELECT COUNT(*) FROM a_share_quant_factors WHERE risk_summary = '' OR risk_summary LIKE '%未覆盖%' OR risk_summary LIKE '%待补充%' OR risk_summary LIKE '%待核查%'")
        let totalQuant = scalarInt("SELECT COUNT(*) FROM a_share_quant_factors")
        let badCF = scalarInt("SELECT COUNT(*) FROM a_share_cashflow_quality WHERE (ocf_per_share < 0 AND ABS(ocf_to_profit - 120) < 0.1) OR (ocf_per_share = 0 AND ABS(ocf_to_profit + 40) < 0.1)")
        let marginDt = scalarText("SELECT MAX(trade_date) FROM a_share_margin_top")
        let remAt = scalarText("SELECT v FROM meta WHERE k = 'db_remediated_at' LIMIT 1")
        let result = DBQualityAudit(
            totalCBonds: totalCB, validCBonds: validCB, expiredCBonds: expiredCB,
            totalInstRows: totalInst, fabricatedInstRows: fabInst, anomalousKlineBars: anomKline,
            riskCoveredStocks: max(0, totalQuant - riskUncov), riskUncoveredStocks: riskUncov,
            invalidCashflowRows: badCF, marginLatestDate: marginDt, remediatedAt: remAt,
            conflictingPrices: conflicts, scanComplete: scanComplete && totalQuant > 0
        )
        lock.lock()
        if currentDatabasePath == dbPath && result.scanComplete {
            cachedQualityAudit = result
        }
        lock.unlock()
        return result
    }
}


extension UniverseDB {

    func fetchQuantDeep(code symbolOrCode: String) -> AShareQuantDeepItem? {
        lock.lock(); defer { lock.unlock() }
        guard let db = db else { return nil }
        let code = symbolOrCode.lowercased()
            .replacingOccurrences(of: "sh", with: "")
            .replacingOccurrences(of: "sz", with: "")
            .replacingOccurrences(of: "bj", with: "")
        let sql = """
        SELECT code,symbol,name,industry,piotroski_f,rev_growth_streak,profit_growth_streak,roe_std,gm_trend,debt_trend,
               div_streak_years,holder_chg_3q_pct,holder_shrink_streak,mom_12_1,ret120d,pos_52w,max_dd_1y,sortino_1y,calmar_1y,
               amihud_illiq,vol_20d,smart_money_score,event_catalyst_score,industry_pe_pct,industry_roe_pct,alpha_score,
               alpha_rank,alpha_pct,cbond_code,cbond_name,cbond_double_low,catalyst_tags
        FROM a_share_quant_deep WHERE code = ? LIMIT 1
        """
        var stmt: OpaquePointer?
        defer { sqlite3_finalize(stmt) }
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return nil }
        sqlite3_bind_text(stmt, 1, code, -1, transient)
        guard sqlite3_step(stmt) == SQLITE_ROW else { return nil }
        return readQuantDeepRow(stmt)
    }

    private func readQuantDeepRow(_ stmt: OpaquePointer?) -> AShareQuantDeepItem {
        AShareQuantDeepItem(
            code: colText(stmt, 0),
            symbol: colText(stmt, 1),
            name: colText(stmt, 2),
            industry: colText(stmt, 3),
            piotroskiF: Int(sqlite3_column_int(stmt, 4)),
            revGrowthStreak: Int(sqlite3_column_int(stmt, 5)),
            profitGrowthStreak: Int(sqlite3_column_int(stmt, 6)),
            roeStd: sqlite3_column_double(stmt, 7),
            gmTrend: sqlite3_column_double(stmt, 8),
            debtTrend: sqlite3_column_double(stmt, 9),
            divStreakYears: Int(sqlite3_column_int(stmt, 10)),
            holderChg3qPct: sqlite3_column_double(stmt, 11),
            holderShrinkStreak: Int(sqlite3_column_int(stmt, 12)),
            mom12_1: sqlite3_column_double(stmt, 13),
            ret120d: sqlite3_column_double(stmt, 14),
            pos52w: sqlite3_column_double(stmt, 15),
            maxDd1y: sqlite3_column_double(stmt, 16),
            sortino1y: sqlite3_column_double(stmt, 17),
            calmar1y: sqlite3_column_double(stmt, 18),
            amihudIlliq: sqlite3_column_double(stmt, 19),
            vol20d: sqlite3_column_double(stmt, 20),
            smartMoneyScore: Int(sqlite3_column_int(stmt, 21)),
            eventCatalystScore: Int(sqlite3_column_int(stmt, 22)),
            industryPePct: sqlite3_column_double(stmt, 23),
            industryRoePct: sqlite3_column_double(stmt, 24),
            alphaScore: sqlite3_column_double(stmt, 25),
            alphaRank: Int(sqlite3_column_int(stmt, 26)),
            alphaPct: sqlite3_column_double(stmt, 27),
            cbondCode: colText(stmt, 28),
            cbondName: colText(stmt, 29),
            cbondDoubleLow: sqlite3_column_double(stmt, 30),
            catalystTags: colText(stmt, 31)
        )
    }

    func queryQuantDeepRadar(
        preset: String = "全维Alpha Top",
        query: String = "",
        minFScore: Int = 0,
        maxIndustryPePct: Double = 100.0,
        minSmartMoney: Int = 0,
        onlySafe: Bool = false,
        sortBy: String = "alpha",
        limit: Int = 80
    ) -> [AShareQuantDeepItem] {
        lock.lock(); defer { lock.unlock() }
        guard let db = db else { return [] }
        var clauses: [String] = ["1=1"]
        var binds: [String] = []

        switch preset {
        case "F-Score≥7质优":
            clauses.append("piotroski_f >= 7")
        case "聪明钱共振":
            clauses.append("smart_money_score >= 65")
        case "连季高增奶牛":
            clauses.append("profit_growth_streak >= 3 AND piotroski_f >= 6")
        case "行业低估高息":
            clauses.append("industry_pe_pct <= 35 AND div_streak_years >= 3")
        case "筹码连缩突破":
            clauses.append("holder_shrink_streak >= 2 AND mom_12_1 > 0")
        case "近期催化异动":
            clauses.append("event_catalyst_score >= 60")
        case "含转债正股":
            clauses.append("cbond_code != ''")
        default:
            break
        }
        if minFScore > 0 { clauses.append("piotroski_f >= \(minFScore)") }
        if maxIndustryPePct < 99.5 { clauses.append("industry_pe_pct <= \(maxIndustryPePct)") }
        if minSmartMoney > 0 { clauses.append("smart_money_score >= \(minSmartMoney)") }
        if onlySafe { clauses.append("catalyst_tags NOT LIKE '%解禁警示%' AND event_catalyst_score >= 45") }

        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if !q.isEmpty {
            clauses.append("(code LIKE ? OR name LIKE ? OR industry LIKE ? OR catalyst_tags LIKE ? OR cbond_name LIKE ?)")
            let p = "%\(q)%"
            binds.append(contentsOf: [p, p, p, p, p])
        }

        let orderSql: String
        switch sortBy {
        case "fscore":   orderSql = "piotroski_f DESC, alpha_score DESC"
        case "smart":    orderSql = "smart_money_score DESC, alpha_score DESC"
        case "catalyst": orderSql = "event_catalyst_score DESC, alpha_score DESC"
        case "mom":      orderSql = "mom_12_1 DESC, alpha_score DESC"
        case "sortino":  orderSql = "sortino_1y DESC, alpha_score DESC"
        case "indPe":    orderSql = "industry_pe_pct ASC, alpha_score DESC"
        case "cbond":    orderSql = "CASE WHEN cbond_double_low > 0 THEN cbond_double_low ELSE 9999 END ASC"
        default:         orderSql = "alpha_score DESC, piotroski_f DESC"
        }

        let sql = """
        SELECT code,symbol,name,industry,piotroski_f,rev_growth_streak,profit_growth_streak,roe_std,gm_trend,debt_trend,
               div_streak_years,holder_chg_3q_pct,holder_shrink_streak,mom_12_1,ret120d,pos_52w,max_dd_1y,sortino_1y,calmar_1y,
               amihud_illiq,vol_20d,smart_money_score,event_catalyst_score,industry_pe_pct,industry_roe_pct,alpha_score,
               alpha_rank,alpha_pct,cbond_code,cbond_name,cbond_double_low,catalyst_tags
        FROM a_share_quant_deep WHERE \(clauses.joined(separator: " AND ")) ORDER BY \(orderSql) LIMIT \(max(1, min(6000, limit)))
        """
        var stmt: OpaquePointer?
        defer { sqlite3_finalize(stmt) }
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return [] }
        for (i, b) in binds.enumerated() {
            sqlite3_bind_text(stmt, Int32(i + 1), b, -1, transient)
        }
        var out: [AShareQuantDeepItem] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            out.append(readQuantDeepRow(stmt))
        }
        return out
    }

    func fetchMarketRegimeHistory(limit: Int = 500) -> [AShareMarketRegimeDay] {
        lock.lock(); defer { lock.unlock() }
        guard let db = db else { return [] }
        let sql = "SELECT dt,active_count,adv_count,dec_count,limit_up_est,limit_down_est,pct_above_ma20,pct_above_ma60,pct_above_ma250,median_ret_1d,median_ret_20d,total_amount_yi,regime_tag FROM a_share_market_regime ORDER BY dt DESC LIMIT \(max(1, min(1500, limit)))"
        var stmt: OpaquePointer?
        defer { sqlite3_finalize(stmt) }
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return [] }
        var out: [AShareMarketRegimeDay] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            out.append(AShareMarketRegimeDay(
                dt: colText(stmt, 0),
                activeCount: Int(sqlite3_column_int(stmt, 1)),
                advCount: Int(sqlite3_column_int(stmt, 2)),
                decCount: Int(sqlite3_column_int(stmt, 3)),
                limitUpEst: Int(sqlite3_column_int(stmt, 4)),
                limitDownEst: Int(sqlite3_column_int(stmt, 5)),
                pctAboveMa20: sqlite3_column_double(stmt, 6),
                pctAboveMa60: sqlite3_column_double(stmt, 7),
                pctAboveMa250: sqlite3_column_double(stmt, 8),
                medianRet1d: sqlite3_column_double(stmt, 9),
                medianRet20d: sqlite3_column_double(stmt, 10),
                totalAmountYi: sqlite3_column_double(stmt, 11),
                regimeTag: colText(stmt, 12)
            ))
        }
        return out
    }
}


extension UniverseDB {

    func fetchFactorICList() -> [AShareFactorICItem] {
        lock.lock(); defer { lock.unlock() }
        guard let db = db else { return [] }
        let sql = "SELECT factor_key,factor_name,category,sample_months,rank_ic,icir,ic_win_rate,q1_ann_ret,q2_ann_ret,q3_ann_ret,q4_ann_ret,q5_ann_ret,ls_spread,ls_sharpe,verdict FROM a_share_factor_ic ORDER BY ABS(icir) DESC"
        var stmt: OpaquePointer?
        defer { sqlite3_finalize(stmt) }
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return [] }
        var out: [AShareFactorICItem] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            out.append(AShareFactorICItem(
                factorKey: colText(stmt, 0),
                factorName: colText(stmt, 1),
                category: colText(stmt, 2),
                sampleMonths: Int(sqlite3_column_int(stmt, 3)),
                rankIC: sqlite3_column_double(stmt, 4),
                icir: sqlite3_column_double(stmt, 5),
                icWinRate: sqlite3_column_double(stmt, 6),
                q1AnnRet: sqlite3_column_double(stmt, 7),
                q2AnnRet: sqlite3_column_double(stmt, 8),
                q3AnnRet: sqlite3_column_double(stmt, 9),
                q4AnnRet: sqlite3_column_double(stmt, 10),
                q5AnnRet: sqlite3_column_double(stmt, 11),
                lsSpread: sqlite3_column_double(stmt, 12),
                lsSharpe: sqlite3_column_double(stmt, 13),
                verdict: colText(stmt, 14)
            ))
        }
        return out
    }

    func fetchStrategyCurves() -> [AShareStrategySummary] {
        lock.lock(); defer { lock.unlock() }
        guard let db = db else { return [] }
        let sql = "SELECT strategy_key,strategy_name,dt,nav,bench_nav,cagr,bench_cagr,sharpe,max_dd,win_rate,desc_text FROM a_share_strategy_curves ORDER BY strategy_key, dt ASC"
        var stmt: OpaquePointer?
        defer { sqlite3_finalize(stmt) }
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return [] }
        var metaMap: [String: (name: String, cagr: Double, benchCagr: Double, sharpe: Double, maxDD: Double, winRate: Double, desc: String)] = [:]
        var ptsMap: [String: [AShareStrategyCurvePoint]] = [:]
        while sqlite3_step(stmt) == SQLITE_ROW {
            let key = colText(stmt, 0)
            if metaMap[key] == nil {
                metaMap[key] = (
                    colText(stmt, 1),
                    sqlite3_column_double(stmt, 5),
                    sqlite3_column_double(stmt, 6),
                    sqlite3_column_double(stmt, 7),
                    sqlite3_column_double(stmt, 8),
                    sqlite3_column_double(stmt, 9),
                    colText(stmt, 10)
                )
            }
            ptsMap[key, default: []].append(AShareStrategyCurvePoint(
                dt: colText(stmt, 2),
                nav: sqlite3_column_double(stmt, 3),
                benchNav: sqlite3_column_double(stmt, 4)
            ))
        }
        return metaMap.compactMap { k, m in
            guard let pts = ptsMap[k], !pts.isEmpty else { return nil }
            return AShareStrategySummary(
                strategyKey: k, strategyName: m.name,
                cagr: m.cagr, benchCagr: m.benchCagr,
                sharpe: m.sharpe, maxDD: m.maxDD, winRate: m.winRate,
                descText: m.desc, points: pts
            )
        }.sorted { $0.cagr > $1.cagr }
    }

    func fetchSectorRotation(query: String = "", quadrant: String = "全部", sortBy: String = "rs60") -> [AShareSectorRotationItem] {
        lock.lock(); defer { lock.unlock() }
        guard let db = db else { return [] }
        var clauses: [String] = ["1=1"]
        var binds: [String] = []
        if quadrant != "全部" && !quadrant.isEmpty {
            clauses.append("quadrant = ?")
            binds.append(quadrant)
        }
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if !q.isEmpty {
            clauses.append("(industry LIKE ? OR lead_name LIKE ?)")
            let p = "%\(q)%"
            binds.append(contentsOf: [p, p])
        }
        let orderSql: String
        switch sortBy {
        case "mom":     orderSql = "rs_momentum DESC"
        case "breadth": orderSql = "pct_above_ma20 DESC"
        case "alpha":   orderSql = "avg_alpha DESC"
        case "peAsc":   orderSql = "CASE WHEN median_pe > 0 THEN median_pe ELSE 9999 END ASC"
        case "crowd":   orderSql = "turnover_pct_rank ASC"
        default:        orderSql = "rs_60d DESC"
        }
        let sql = "SELECT industry,stock_count,pct_above_ma20,pct_above_ma60,ret_5d,ret_20d,ret_60d,ret_120d,rs_20d,rs_60d,rs_momentum,turnover_pct_rank,median_pe,median_pb,avg_roe,avg_alpha,quadrant,lead_code,lead_name FROM a_share_sector_rotation WHERE \(clauses.joined(separator: " AND ")) ORDER BY \(orderSql)"
        var stmt: OpaquePointer?
        defer { sqlite3_finalize(stmt) }
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return [] }
        for (i, b) in binds.enumerated() {
            sqlite3_bind_text(stmt, Int32(i + 1), b, -1, transient)
        }
        var out: [AShareSectorRotationItem] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            out.append(AShareSectorRotationItem(
                industry: colText(stmt, 0),
                stockCount: Int(sqlite3_column_int(stmt, 1)),
                pctAboveMa20: sqlite3_column_double(stmt, 2),
                pctAboveMa60: sqlite3_column_double(stmt, 3),
                ret5d: sqlite3_column_double(stmt, 4),
                ret20d: sqlite3_column_double(stmt, 5),
                ret60d: sqlite3_column_double(stmt, 6),
                ret120d: sqlite3_column_double(stmt, 7),
                rs20d: sqlite3_column_double(stmt, 8),
                rs60d: sqlite3_column_double(stmt, 9),
                rsMomentum: sqlite3_column_double(stmt, 10),
                turnoverPctRank: sqlite3_column_double(stmt, 11),
                medianPe: sqlite3_column_double(stmt, 12),
                medianPb: sqlite3_column_double(stmt, 13),
                avgRoe: sqlite3_column_double(stmt, 14),
                avgAlpha: sqlite3_column_double(stmt, 15),
                quadrant: colText(stmt, 16),
                leadCode: colText(stmt, 17),
                leadName: colText(stmt, 18)
            ))
        }
        return out
    }

    func fetchIndexValuationStats(code: String) -> [IndexValuationStatRow] {
        lock.lock(); defer { lock.unlock() }
        guard let db = db else { return [] }
        let sql = "SELECT code,bucket_idx,bucket_label,sample_days,fwd_1y_win_rate,fwd_1y_median,fwd_1y_min,fwd_3y_win_rate,fwd_3y_median,method,n3,tail10,last_day FROM index_valuation_stats JOIN index_evidence USING(code,bucket_idx) WHERE code = ? ORDER BY bucket_idx ASC"
        var stmt: OpaquePointer?
        defer { sqlite3_finalize(stmt) }
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return [] }
        sqlite3_bind_text(stmt, 1, code.uppercased(), -1, transient)
        var out: [IndexValuationStatRow] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            out.append(IndexValuationStatRow(
                code: colText(stmt, 0),
                bucketIdx: Int(sqlite3_column_int(stmt, 1)),
                bucketLabel: colText(stmt, 2),
                sampleDays: Int(sqlite3_column_int(stmt, 3)),
                fwd1yWinRate: sqlite3_column_double(stmt, 4),
                fwd1yMedian: sqlite3_column_double(stmt, 5),
                fwd1yMin: sqlite3_column_double(stmt, 6),
                fwd3yWinRate: sqlite3_column_double(stmt, 7),
                fwd3yMedian: sqlite3_column_double(stmt, 8), method: colText(stmt, 9),
                samples3: Int(sqlite3_column_int(stmt, 10)), tail10: sqlite3_column_double(stmt, 11), lastDay: colText(stmt, 12)
            ))
        }
        return out
    }
}


extension UniverseDB {
    func riskObservations() -> [String: RiskObservation] {
        lock.lock()
        defer { lock.unlock() }
        guard let db else { return [:] }
        let sql = "SELECT r.code,r.dt,r.beta,r.relative60,r.expected_shortfall,r.downside,r.liquidity_yi,r.defense,CASE WHEN r.flow_pct IS NOT NULL THEN f.net_wan END FROM a_share_risk_lens r LEFT JOIN a_share_flow_daily f ON r.code=f.code AND r.dt=f.dt"
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return [:] }
        defer { sqlite3_finalize(stmt) }
        var rows: [String: RiskObservation] = [:]
        while sqlite3_step(stmt) == SQLITE_ROW {
            rows[colText(stmt, 0)] = RiskObservation(day: colText(stmt, 1),
                beta: sqlite3_column_double(stmt, 2), excess: sqlite3_column_double(stmt, 3),
                tail: sqlite3_column_double(stmt, 4), downside: sqlite3_column_double(stmt, 5),
                amount: sqlite3_column_double(stmt, 6), defense: sqlite3_column_double(stmt, 7),
                net: sqlite3_column_type(stmt, 8) == SQLITE_NULL ? nil : sqlite3_column_double(stmt, 8))
        }
        return rows
    }
}
