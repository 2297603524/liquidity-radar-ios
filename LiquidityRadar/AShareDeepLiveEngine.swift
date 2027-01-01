import Foundation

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

    // 1. 实时可转债活跃榜（新浪实时价 + 东财实时转股条款双源校验，无有效转股价绝不拼装虚假溢价率）
    static func fetchLiveCBonds() async -> [AShareCBondItem] {
        guard let u = URL(string: "https://vip.stock.finance.sina.com.cn/quotes_service/api/json_v2.php/Market_Center.getHQNodeDataSimple?page=1&num=120&sort=amount&asc=0&node=hskzz_z") else { return [] }
        var r = URLRequest(url: u)
        r.setValue("Mozilla/5.0", forHTTPHeaderField: "User-Agent")
        r.setValue("https://finance.sina.com.cn/", forHTTPHeaderField: "Referer")
        let sinaReq = r

        async let sinaTask: Data? = try? await session.data(for: sinaReq).0
        async let emTermsTask = getEMRows("https://datacenter-web.eastmoney.com/api/data/v1/get?reportName=RPT_BOND_CB_LIST&columns=SECURITY_CODE,CONVERT_STOCK_CODE,SECURITY_SHORT_NAME,RATING,TRANSFER_PRICE,TRANSFER_VALUE,TRANSFER_PREMIUM_RATIO,ACTUAL_ISSUE_SCALE,EXPIRE_DATE&pageSize=500&sortColumns=LISTING_DATE&sortTypes=-1")

        guard let data = await sinaTask else { return [] }
        let emRows = await emTermsTask
        var emMap: [String: [String: Any]] = [:]
        emMap.reserveCapacity(emRows.count)
        for row in emRows {
            if let c = row["SECURITY_CODE"] as? String, !c.isEmpty {
                emMap[c] = row
            }
        }

        // GC-018: 新浪接口可能返回 GBK/GB18030 字节，优先 UTF-8 失败时回退 GB18030 转码后再解析 JSON
        let gbkEnc = String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue)))
        let utf8Data: Data
        if String(data: data, encoding: .utf8) != nil {
            utf8Data = data
        } else if let decoded = String(data: data, encoding: gbkEnc), let converted = decoded.data(using: .utf8) {
            utf8Data = converted
        } else {
            return []
        }
        guard let arr = try? JSONSerialization.jsonObject(with: utf8Data) as? [[String: Any]], !arr.isEmpty else { return [] }
        let offlineMap = Dictionary(UniverseDB.shared.fetchAShareCBonds(sortBy: "amtDesc").map { ($0.code, $0) }, uniquingKeysWith: { _, new in new })
        return arr.compactMap { row in
            guard let code = row["code"] as? String, let name = row["name"] as? String else { return nil }
            let px = num(row["trade"])
            guard px > 0 else { return nil }
            let base = offlineMap[code]
            let em = emMap[code]
            let stockCode = (em?["CONVERT_STOCK_CODE"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? base?.stockCode ?? ""
            let stockName = (em?["SECURITY_SHORT_NAME"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? base?.stockName ?? ""
            let stockSymbol = stockCode.isEmpty ? (base?.stockSymbol ?? "") : cnSymbol(stockCode)
            let emConvPx = num(em?["TRANSFER_PRICE"])
            let convPrice = emConvPx > 0.01 ? emConvPx : (base?.convPrice ?? 0)
            let emRating = (em?["RATING"] as? String) ?? ""
            let rating = !emRating.isEmpty ? emRating : ((base?.rating.isEmpty == false) ? (base?.rating ?? "--") : "--")
            let emExpire = String(((em?["EXPIRE_DATE"] as? String) ?? "").prefix(10))
            let expireDate = !emExpire.isEmpty ? emExpire : (base?.expireDate ?? "")
            let emIssue = num(em?["ACTUAL_ISSUE_SCALE"])
            let issueYi = emIssue > 0 ? emIssue : (base?.issueYi ?? 0)

            // 严格要求 convPrice > 0 且存在对应正股实时/同日快照价或东财实时转股价值，否则标记条款缺失（绝不沿用旧值或伪造100%）
            var cval: Double = 0
            if convPrice > 0.01 {
                let emCval = num(em?["TRANSFER_VALUE"])
                if emCval > 0.01 {
                    cval = emCval
                } else if !stockCode.isEmpty,
                          let snap = UniverseDB.shared.fetchCNStockPriceSnapshot(symbolOrCode: stockCode),
                          snap.price > 0 {
                    cval = ((100.0 / convPrice) * snap.price * 100.0).rounded() / 100.0
                }
            }
            let hasValidConv = convPrice > 0.01 && cval > 0.01
            let prem = hasValidConv ? (((px / cval - 1.0) * 100.0) * 100.0).rounded() / 100.0 : -999.0
            let dlow = hasValidConv ? ((px + prem) * 100.0).rounded() / 100.0 : 999.0
            return AShareCBondItem(
                code: code, symbol: (row["symbol"] as? String) ?? cnSymbol(code), name: name,
                price: px, chgPct: num(row["changepercent"]), amountYi: num(row["amount"]) / 1e8,
                stockCode: stockCode, stockSymbol: stockSymbol, stockName: stockName,
                rating: rating, convPrice: convPrice, convValue: cval,
                premiumPct: prem, doubleLow: dlow, issueYi: issueYi, expireDate: expireDate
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


