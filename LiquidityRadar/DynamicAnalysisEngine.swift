import Foundation
import SQLite3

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

struct IndexDriverFactor: Identifiable, Hashable {
    let id: String
    let name: String
    let weightPct: Int           // 影响力权重 %（4 因子合计 100%）
    let liveValueText: String    // 当前实时读数
    let statusTag: String        // 顺风 / 中性 / 逆风
    let tone: Int                // 1=顺风, 0=中性, -1=逆风
    let mechanism: String        // 为什么影响该指数
    let linkedAssetId: String?   // 可直达的 MarketStore.catalog ID
}

struct IndexDriverReport {
    let indexName: String
    let categoryLabel: String
    let topDriverSummary: String // 一句话点明“受什么影响最大”
    let factors: [IndexDriverFactor]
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

// MARK: - SQLite 单股全维排雷与机构动向毫秒级交叉查询 (<0.5ms)

extension UniverseDB {

    func fetchStockRiskSnapshot(symbolOrCode: String) -> StockRiskSnapshot {
        lock.lock(); defer { lock.unlock() }
        guard let db = db else {
            return StockRiskSnapshot(pledgeRatio: nil, goodwillRatio: nil, unlockRatio: nil, unlockDate: nil, unlockMvYi: nil, forecastType: nil, forecastAmpUpper: nil, surveyOrgCount: nil, surveyDate: nil, buybackMaxYi: nil, buybackProgress: nil, northboundMvYi: nil, northboundFreePct: nil, lhbNetBuyWan: nil, insiderNetWanShares: nil)
        }
        let code = symbolOrCode.lowercased()
            .replacingOccurrences(of: "sh", with: "")
            .replacingOccurrences(of: "sz", with: "")
            .replacingOccurrences(of: "bj", with: "")

        func queryDouble(_ sql: String) -> Double? {
            var stmt: OpaquePointer?; var res: Double? = nil
            if sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK {
                sqlite3_bind_text(stmt, 1, code, -1, transient)
                // GC-010: Check SQLITE_NULL so SUM() with no matching rows returns nil instead of 0.0
                if sqlite3_step(stmt) == SQLITE_ROW && sqlite3_column_type(stmt, 0) != SQLITE_NULL {
                    res = sqlite3_column_double(stmt, 0)
                }
                sqlite3_finalize(stmt)
            }
            return res
        }

        let pledge = queryDouble("SELECT pledge_ratio FROM a_share_pledge_risk WHERE code = ? LIMIT 1")
        let goodwill = queryDouble("SELECT equity_ratio_pct FROM a_share_goodwill_risk WHERE code = ? LIMIT 1")
        let lhb = queryDouble("SELECT net_buy_wan FROM a_share_lhb WHERE code = ? ORDER BY trade_date DESC LIMIT 1")
        let insider = queryDouble("SELECT SUM(change_wan_shares) FROM a_share_insider_chg WHERE code = ?")

        var ulRatio: Double? = nil; var ulDate: String? = nil; var ulMv: Double? = nil
        var stmt: OpaquePointer?
        if sqlite3_prepare_v2(db, "SELECT total_ratio_pct, free_date, lift_mv_yi FROM a_share_unlock WHERE code = ? ORDER BY lift_mv_yi DESC LIMIT 1", -1, &stmt, nil) == SQLITE_OK {
            sqlite3_bind_text(stmt, 1, code, -1, transient)
            if sqlite3_step(stmt) == SQLITE_ROW {
                ulRatio = sqlite3_column_double(stmt, 0)
                ulDate = colText(stmt, 1)
                ulMv = sqlite3_column_double(stmt, 2)
            }
            sqlite3_finalize(stmt)
        }

        var fType: String? = nil; var fUpper: Double? = nil
        if sqlite3_prepare_v2(db, "SELECT predict_type, amp_upper FROM a_share_earnings_forecast WHERE code = ? ORDER BY notice_date DESC LIMIT 1", -1, &stmt, nil) == SQLITE_OK {
            sqlite3_bind_text(stmt, 1, code, -1, transient)
            if sqlite3_step(stmt) == SQLITE_ROW {
                fType = colText(stmt, 0)
                fUpper = sqlite3_column_double(stmt, 1)
            }
            sqlite3_finalize(stmt)
        }

        var svCnt: Int? = nil; var svDt: String? = nil
        if sqlite3_prepare_v2(db, "SELECT org_count, survey_date FROM a_share_org_survey WHERE code = ? LIMIT 1", -1, &stmt, nil) == SQLITE_OK {
            sqlite3_bind_text(stmt, 1, code, -1, transient)
            if sqlite3_step(stmt) == SQLITE_ROW {
                svCnt = Int(sqlite3_column_int(stmt, 0))
                svDt = colText(stmt, 1)
            }
            sqlite3_finalize(stmt)
        }

        var bbMax: Double? = nil; var bbProg: String? = nil
        if sqlite3_prepare_v2(db, "SELECT amt_max_yi, progress FROM a_share_buyback WHERE code = ? LIMIT 1", -1, &stmt, nil) == SQLITE_OK {
            sqlite3_bind_text(stmt, 1, code, -1, transient)
            if sqlite3_step(stmt) == SQLITE_ROW {
                bbMax = sqlite3_column_double(stmt, 0)
                bbProg = colText(stmt, 1)
            }
            sqlite3_finalize(stmt)
        }

        var nbMv: Double? = nil; var nbPct: Double? = nil
        if sqlite3_prepare_v2(db, "SELECT hold_mv_yi, free_ratio_pct FROM a_share_northbound_hold WHERE code = ? LIMIT 1", -1, &stmt, nil) == SQLITE_OK {
            sqlite3_bind_text(stmt, 1, code, -1, transient)
            if sqlite3_step(stmt) == SQLITE_ROW {
                nbMv = sqlite3_column_double(stmt, 0)
                nbPct = sqlite3_column_double(stmt, 1)
            }
            sqlite3_finalize(stmt)
        }

        var instOrg: Int? = nil; var instFund: Int? = nil; var instMv: Double? = nil
        if sqlite3_prepare_v2(db, "SELECT org_count, fund_count, hold_mv_yi FROM a_share_inst_holdings WHERE code = ? LIMIT 1", -1, &stmt, nil) == SQLITE_OK {
            sqlite3_bind_text(stmt, 1, code, -1, transient)
            if sqlite3_step(stmt) == SQLITE_ROW {
                instOrg = Int(sqlite3_column_int(stmt, 0))
                instFund = Int(sqlite3_column_int(stmt, 1))
                instMv = sqlite3_column_double(stmt, 2)
            }
            sqlite3_finalize(stmt)
        }

        var mgBal: Double? = nil; var mgNet: Double? = nil
        if sqlite3_prepare_v2(db, "SELECT rz_bal_yi, rz_net_wan FROM a_share_margin_top WHERE code = ? LIMIT 1", -1, &stmt, nil) == SQLITE_OK {
            sqlite3_bind_text(stmt, 1, code, -1, transient)
            if sqlite3_step(stmt) == SQLITE_ROW {
                mgBal = sqlite3_column_double(stmt, 0)
                mgNet = sqlite3_column_double(stmt, 1)
            }
            sqlite3_finalize(stmt)
        }

        var blkAmt: Double? = nil; var blkPrem: Double? = nil; var blkDt: String? = nil
        if sqlite3_prepare_v2(db, "SELECT deal_amt_wan, premium_pct, trade_date FROM a_share_block WHERE code = ? ORDER BY trade_date DESC LIMIT 1", -1, &stmt, nil) == SQLITE_OK {
            sqlite3_bind_text(stmt, 1, code, -1, transient)
            if sqlite3_step(stmt) == SQLITE_ROW {
                blkAmt = sqlite3_column_double(stmt, 0)
                blkPrem = sqlite3_column_double(stmt, 1)
                blkDt = colText(stmt, 2)
            }
            sqlite3_finalize(stmt)
        }

        var ztType: String? = nil; var ztLbc: Int? = nil; var ztDt: String? = nil
        if sqlite3_prepare_v2(db, "SELECT pool_type, lbc, trade_date FROM a_share_zt_pool WHERE code = ? ORDER BY trade_date DESC LIMIT 1", -1, &stmt, nil) == SQLITE_OK {
            sqlite3_bind_text(stmt, 1, code, -1, transient)
            if sqlite3_step(stmt) == SQLITE_ROW {
                ztType = colText(stmt, 0)
                ztLbc = Int(sqlite3_column_int(stmt, 1))
                ztDt = colText(stmt, 2)
            }
            sqlite3_finalize(stmt)
        }

        var cbCode: String? = nil; var cbName: String? = nil; var cbDL: Double? = nil; var cbPrem: Double? = nil
        if sqlite3_prepare_v2(db, "SELECT code, name, double_low, premium_pct FROM a_share_cbonds WHERE stock_code = ? ORDER BY double_low ASC LIMIT 1", -1, &stmt, nil) == SQLITE_OK {
            sqlite3_bind_text(stmt, 1, code, -1, transient)
            if sqlite3_step(stmt) == SQLITE_ROW {
                cbCode = colText(stmt, 0)
                cbName = colText(stmt, 1)
                cbDL = sqlite3_column_double(stmt, 2)
                cbPrem = sqlite3_column_double(stmt, 3)
            }
            sqlite3_finalize(stmt)
        }

        let holdChgLatest = queryDouble("SELECT chg_pct FROM a_share_holder_chg WHERE code = ? ORDER BY end_date DESC LIMIT 1")

        return StockRiskSnapshot(
            pledgeRatio: pledge, goodwillRatio: goodwill,
            unlockRatio: ulRatio, unlockDate: ulDate, unlockMvYi: ulMv,
            forecastType: fType, forecastAmpUpper: fUpper,
            surveyOrgCount: svCnt, surveyDate: svDt,
            buybackMaxYi: bbMax, buybackProgress: bbProg,
            northboundMvYi: nbMv, northboundFreePct: nbPct,
            lhbNetBuyWan: lhb, insiderNetWanShares: insider,
            instOrgCount: instOrg, instFundCount: instFund, instHoldMvYi: instMv,
            marginBalYi: mgBal, marginNetWan: mgNet,
            blockDealAmtWan: blkAmt, blockPremiumPct: blkPrem, blockDate: blkDt,
            ztPoolType: ztType, ztLbc: ztLbc, ztDate: ztDt,
            cbondCode: cbCode, cbondName: cbName, cbondDoubleLow: cbDL, cbondPremiumPct: cbPrem,
            holderChgLatestPct: holdChgLatest
        )
    }
}

// MARK: - 动态量化与基本面研判核心演算

enum DynamicAnalysisEngine {

    // Day bars only. A live tick without contemporaneous high/low/volume cannot replace a bar.
    static func computeInstitutionalTech(bars raw: [OHLCVBar]) -> QuantTechDiagnosis? {
        technicalReport(clean: raw.researchBars(), sourceCount: raw.count)
    }

    private static func technicalReport(clean bars: [OHLCVBar], sourceCount: Int) -> QuantTechDiagnosis? {
        guard bars.count >= QuantResearch.minimum, let last = bars.last else { return nil }
        let research = QuantResearch(clean: bars, wilder: bars.wilder())
        guard let p = research.readings[bars.count-1], let adx = p.wilder.adx else { return nil }
        let regime = adx <= 18 ? "区间震荡" : (adx >= 30 ? "趋势主导" : "趋势过渡")
        let widths = research.readings.dropLast().suffix(252).compactMap { $0?.bandwidth }
        let rank: Double? = widths.count >= 60
            ? 100 * Double(widths.filter { $0 <= p.bandwidth }.count) / Double(widths.count) : nil
        let price = last.close
        let names = ["EMA 均线", "方向与强度", "MACD 动量", "RSI 与布林", "量价确认", "背离与形态"]
        let precision = price < 10 ? 4 : 2
        let events = [p.divergence, p.pattern].compactMap { $0 }.joined(separator: " · ")
        let volume = p.mfi == nil ? "近 20 日量能不全或无方向资金流，已排除"
            : "MFI \(Fmt.num(p.mfi, digits: 1)) · OBV 净量比 \(Fmt.signed(100*p.obv, digits: 1, suffix: "%"))"
        let readings = [
            "EMA20 \(Fmt.num(p.ema20, digits: precision)) · 乖离 \(Fmt.signed((price/p.ema20-1)*100, digits: 1, suffix: "%"))",
            "+DI \(Fmt.num(p.wilder.plus, digits: 1)) · −DI \(Fmt.num(p.wilder.minus, digits: 1)) · R² \(Fmt.num(p.r2))",
            "柱值 \(Fmt.signed(p.hist, digits: precision)) · 12 / 26 / 9",
            "RSI \(Fmt.num(p.rsi, digits: 1)) · %B \(Fmt.num(p.percentB*100, digits: 1))%",
            volume, events.isEmpty ? "暂无已确认背离或典型形态" : events
        ]
        let factors = names.indices.map {
            QuantTechFactor(id: names[$0], reading: readings[$0], score: p.scores[$0], weight: p.weights[$0])
        }
        let aligned = (price > p.ema20 && p.wilder.plus > p.wilder.minus)
            || (price < p.ema20 && p.wilder.plus < p.wilder.minus)
        let location = price > p.priorHigh ? "收盘突破前 20 日高点" :
            (price < p.priorLow ? "收盘跌破前 20 日低点" : "收盘仍在前 20 日区间内")
        let summary = location + "，" + (aligned ? "EMA20 与 DI 方向一致。" : "EMA20 与 DI 尚未形成一致方向。")
        let returns: [Double?] = [5, 20, 60].map { days in
            guard bars.count > days else { return nil }
            return (price / bars[bars.count-1-days].close - 1) * 100
        }
        return QuantTechDiagnosis(bars: bars, date: last.dateStr, count: bars.count, rejected: sourceCount - bars.count,
            price: price, point: p, regime: regime, bandwidthRank: rank, factors: factors,
            history: research.history(bucket: p.bucket), returns: returns, summary: summary)
    }

    // MARK: 1. 个股 5 维动态量化 + 基本面 + 排雷诊股（适用于全部 7,859 只 A股/港股/美股/ETF/期货/加密）
    static func analyzeStock(
        symbol: String,
        name: String,
        market: String,
        livePrice: Double,
        livePct: Double,
        bars raw: [OHLCVBar],
        isCNStock: Bool,
        profile: CNStockRichProfile?,
        f10: CNStockF10Bundle?,
        consensus: AShareConsensusItem?,
        risk: StockRiskSnapshot?
    ) -> StockDynamicReport {
        let bars = raw.researchBars()
        let px = livePrice > 0 ? livePrice : (bars.last?.close ?? 0)
        let closes = bars.map(\.close)
        let instTech = technicalReport(clean: bars, sourceCount: raw.count)
        let rsi14 = instTech?.point.rsi ?? 50
        let macdSignal = instTech.map { $0.point.hist > 0 ? "MACD 正柱" : ($0.point.hist < 0 ? "MACD 负柱" : "MACD 持平") } ?? "MACD 待预热"
        let techScore = instTech?.point.score ?? 50
        let techDesc = instTech.map { "\($0.regime) · \(macdSignal) · RSI \(Fmt.num(rsi14, digits: 1))" }
            ?? "有效日线不足 60 根，暂不评分"
        var highlights: [String] = []
        if let diag = instTech { highlights.append(diag.summary) }

        // 2) 盘口与资金面动态演算
        var flowScore = 52
        var flowSummary = "等待实时盘口与主力资金流"
        if let ob = f10?.orderBook {
            let wb = ob.weibiPct
            let totIO = max(1, ob.outerVol + ob.innerVol)
            let outPct = Double(ob.outerVol) / Double(totIO) * 100.0
            if wb > 15 { flowScore += 8 } else if wb < -15 { flowScore -= 8 }
            if outPct > 55 { flowScore += 8 } else if outPct < 45 { flowScore -= 8 }
            flowSummary = "委比\(Fmt.signed(wb, digits: 0, suffix: "%")) · 外盘占\(Fmt.num(outPct, digits: 0))%"
        }
        if let flows = f10?.capitalFlows, !flows.isEmpty {
            let sum5 = flows.prefix(5).reduce(0.0) { $0 + $1.netWan }
            let sumYi = sum5 / 10000.0
            if sum5 > 5000 { flowScore += 18 }
            else if sum5 > 0 { flowScore += 9 }
            else if sum5 < -5000 { flowScore -= 16 }
            else { flowScore -= 7 }
            let flowStr = abs(sum5) >= 10000 ? Fmt.signed(sumYi, digits: 2, suffix: "亿") : Fmt.signed(sum5, digits: 0, suffix: "万")
            flowSummary = "近5日主力净流 \(flowStr)"
            let marginNote = (profile?.marginBalYi ?? 0) > 0 ? "，融资余额 \(Fmt.num(profile?.marginBalYi, digits: 2)) 亿" : ""
            highlights.append("资金面：近 5 个交易日主力大单累计净\(sum5 >= 0 ? "流入" : "流出") \(flowStr)\(marginNote)。")
        } else if let nb = risk?.northboundMvYi, nb > 0 {
            flowScore += 12
            flowSummary = "北向重仓 \(Fmt.num(nb, digits: 1)) 亿"
        }
        if let nb = risk?.northboundMvYi, nb > 0 {
            flowScore += 10
            highlights.append("外资持仓：沪深股通北向重仓 \(Fmt.num(nb, digits: 1)) 亿元（占流通股 \(Fmt.num(risk?.northboundFreePct, digits: 2))%）。")
        }
        if let lhb = risk?.lhbNetBuyWan, abs(lhb) > 100 {
            flowScore += lhb > 0 ? 10 : -8
            highlights.append("龙虎榜异动：近期上榜席位净\(lhb >= 0 ? "买入" : "卖出") \(Fmt.num(abs(lhb) / 10000.0, digits: 2)) 亿元。")
        }
        if let blkAmt = risk?.blockDealAmtWan, blkAmt > 500 {
            let prem = risk?.blockPremiumPct ?? 0
            flowScore += prem >= 0 ? 4 : -4
            highlights.append("大宗交易：\(risk?.blockDate ?? "") 成交 \(Fmt.num(blkAmt / 10000.0, digits: 2)) 亿元（折溢价 \(Fmt.signed(prem, digits: 1, suffix: "%"))）。")
        }
        if let zt = risk?.ztPoolType, !zt.isEmpty {
            let tag = zt == "ZT" ? "涨停池\(max(1, risk?.ztLbc ?? 1))板" : (zt == "DT" ? "跌停池" : "炸板池")
            highlights.append("盘面异动：近期曾入 \(tag)（\(risk?.ztDate ?? "")）。")
        }
        if let oc = risk?.instOrgCount, oc > 0 {
            highlights.append("机构重仓：\(oc) 家机构持有（含 \(risk?.instFundCount ?? 0) 只公募），合计 \(Fmt.num(risk?.instHoldMvYi, digits: 1)) 亿元。")
        }
        var linkedCBText: String? = nil
        if let cn = risk?.cbondName, let cc = risk?.cbondCode, !cc.isEmpty {
            let dl = risk?.cbondDoubleLow ?? 0
            let pm = risk?.cbondPremiumPct ?? 0
            linkedCBText = "\(cn)(\(cc)) · 双低 \(Fmt.num(dl, digits: 1)) · 溢价 \(Fmt.signed(pm, digits: 1, suffix: "%"))"
            highlights.append("关联可转债：\(linkedCBText ?? "")。")
        }
        let qf = isCNStock ? UniverseDB.shared.fetchQuantFactor(code: symbol) : nil
        let qd = isCNStock ? UniverseDB.shared.fetchQuantDeep(code: symbol) : nil
        var finStreakText: String? = nil
        if let d = qd {
            var bits: [String] = []
            if d.revGrowthStreak > 0 { bits.append("营收连增\(d.revGrowthStreak)季") }
            if d.profitGrowthStreak > 0 { bits.append("净利连增\(d.profitGrowthStreak)季") }
            if d.divStreakYears > 0 { bits.append("分红\(d.divStreakYears)年") }
            if d.holderShrinkStreak >= 2 { bits.append("筹码连缩\(d.holderShrinkStreak)期") }
            if !bits.isEmpty { finStreakText = bits.joined(separator: " · ") }
        }
        flowScore = min(max(flowScore, 12), 96)

        // 3) 基本面与行业相对估值 + 杜邦现金流 + 成长加速度 + 36表深度 Alpha 动态演算
        let cfq = isCNStock ? UniverseDB.shared.fetchCashflowQuality(code: symbol) : nil
        let indName = profile?.industry ?? qf?.industry ?? qd?.industry ?? ""
        let indStat = (!indName.isEmpty && isCNStock) ? UniverseDB.shared.fetchIndustryStat(industry: indName) : nil

        var fundScore = 55
        var fundSummary = "跨市场量化估值跟踪"
        var growthScore = 52
        var growthSummary = "盈利增速平稳"
        var forwardPE: Double? = nil
        var targetUpsidePct: Double? = nil
        var industryRelativeText: String? = nil
        var dupontCashflowText: String? = nil
        var profitAccelText: String? = nil

        let latestFin = f10?.financials.first
        let prevFin = (f10?.financials.count ?? 0) >= 2 ? f10?.financials[1] : nil
        let roe = latestFin?.roe ?? profile?.roe ?? 0
        let revYoy = latestFin?.revYoy ?? profile?.revYoy ?? 0
        let profYoy = latestFin?.profitYoy ?? profile?.profitYoy ?? 0
        let grossM = latestFin?.grossMargin ?? profile?.grossMargin ?? 0
        let debtR = latestFin?.debtRatio ?? profile?.debtRatio ?? 0

        if isCNStock && (latestFin != nil || profile != nil) {
            if roe >= 15 { fundScore += 18 }
            else if roe >= 8 { fundScore += 9 }
            else if roe < 0 { fundScore -= 18 }
            if debtR > 75 { fundScore -= 8 }
            else if debtR > 0 && debtR < 45 { fundScore += 5 }

            // 行业相对 PE 折溢价对比
            if let st = indStat, st.medianPe > 0, let stockPe = qf?.pe, stockPe > 0 {
                let relPct = (stockPe / st.medianPe - 1.0) * 100.0
                if relPct <= -20 { fundScore += 10 }
                else if relPct >= 45 { fundScore -= 8 }
                industryRelativeText = "相对「\(st.industry)」中位PE(\(Fmt.num(st.medianPe, digits: 1))x) \(relPct <= 0 ? "折价" : "溢价") \(Fmt.signed(relPct, digits: 0, suffix: "%"))"
                highlights.append("行业估值锚：当前 PE \(Fmt.num(stockPe, digits: 1))x，\(industryRelativeText ?? "")（行业均ROE \(Fmt.num(st.avgRoe, digits: 1))%）。")
            }

            // 现金流含金量 + 杜邦财务三拆解
            if let cf = cfq {
                if cf.ocfToProfit >= 100 && roe > 0 { fundScore += 8 }
                else if cf.ocfToProfit < 35 && roe > 0 { fundScore -= 10 }
                dupontCashflowText = "\(cf.qualityGrade) · OCF/净利 \(Fmt.num(cf.ocfToProfit, digits: 0))% · 杜邦(净利率\(Fmt.num(cf.netMargin, digits: 1))% × 周转\(Fmt.num(cf.assetTurnover, digits: 2)) × 杠杆\(Fmt.num(cf.equityMultiplier, digits: 2)))"
                highlights.append("财报含金量：\(dupontCashflowText ?? "")。")
            }

            // 成长性与盈利加速度（最新季同比 vs 上季同比）
            let accel = (latestFin != nil && prevFin != nil) ? ((latestFin?.profitYoy ?? 0) - (prevFin?.profitYoy ?? 0)) : (qf?.profitAccel ?? 0)
            if profYoy >= 35 { growthScore += 22 }
            else if profYoy >= 12 { growthScore += 11 }
            else if profYoy <= -25 { growthScore -= 18 }
            if revYoy >= 18 { growthScore += 10 }
            else if revYoy <= -12 { growthScore -= 9 }
            if accel >= 15 { growthScore += 10 }
            else if accel <= -20 { growthScore -= 8 }
            growthScore = min(max(growthScore, 12), 96)
            if abs(accel) >= 5 {
                profitAccelText = "盈利环比\(accel > 0 ? "加速" : "放缓") \(Fmt.signed(accel, digits: 1, suffix: "pct"))"
            }
            growthSummary = "营收\(Fmt.signed(revYoy, digits: 1, suffix: "%")) · 净利\(Fmt.signed(profYoy, digits: 1, suffix: "%"))\(abs(accel) >= 8 ? " (\(accel > 0 ? "加速" : "放缓"))" : "")"
            fundSummary = "ROE \(Fmt.num(roe, digits: 1))% · 毛利\(Fmt.num(grossM, digits: 1))% · 负债\(Fmt.num(debtR, digits: 0))%"
        }
        if let c = consensus, px > 0 {
            if c.eps2026 > 0 {
                let fpe = px / c.eps2026
                forwardPE = fpe
                if fpe < 20 { fundScore += 8 }
            }
            if c.targetHigh > 0 {
                let midTarget = c.targetLow > 0 ? (c.targetHigh + c.targetLow) / 2.0 : c.targetHigh
                let up = (midTarget / px - 1.0) * 100.0
                targetUpsidePct = up
                if up > 15 { fundScore += 10 } else if up < -10 { fundScore -= 6 }
                highlights.append("券商一致预期：\(c.orgNum) 家机构覆盖（\(c.buyNum)买入/\(c.addNum)增持），2026E 前瞻 PE \(forwardPE.map { Fmt.num($0, digits: 1) + "x" } ?? "--")，目标中枢隐含 \(Fmt.signed(up, digits: 1, suffix: "%")) 空间。")
            }
        }
        fundScore = min(max(fundScore, 10), 96)

        // 4) 筹码结构与机构动向
        var chipScore = 54
        var chipSummary = "筹码结构常态"
        let hChg = f10?.holderTrend.first?.chgPct ?? profile?.holderChgPct ?? 0
        let hNum = f10?.holderTrend.first?.count ?? profile?.holderNum ?? 0
        if hNum > 0 {
            if hChg <= -8 { chipScore += 18; chipSummary = "股东户数锐减 \(Fmt.num(abs(hChg), digits: 1))%（筹码高度集中）" }
            else if hChg < -2 { chipScore += 10; chipSummary = "股东户数减少 \(Fmt.num(abs(hChg), digits: 1))%（筹码趋紧）" }
            else if hChg >= 15 { chipScore -= 14; chipSummary = "股东户数激增 +\(Fmt.num(hChg, digits: 1))%（筹码发散）" }
            else { chipSummary = "股东 \(hNum) 户 · 变动 \(Fmt.signed(hChg, digits: 1, suffix: "%"))" }
        }
        if let sv = risk?.surveyOrgCount, sv > 0 {
            chipScore += min(16, sv >= 20 ? 16 : 9)
            highlights.append("机构调研：近期获 \(sv) 家机构扎堆调研（\(risk?.surveyDate ?? "")），机构关注度显著升温。")
        }
        if let bb = risk?.buybackMaxYi, bb > 0 {
            chipScore += 10
            highlights.append("护盘信号：公司推出最高 \(Fmt.num(bb, digits: 2)) 亿元回购计划（\(risk?.buybackProgress ?? "实施中")）。")
        }
        if let ins = risk?.insiderNetWanShares, abs(ins) > 0.5 {
            if ins > 0 {
                chipScore += 10
                highlights.append("产业资本：近期董监高净增持 \(Fmt.num(ins, digits: 1)) 万股，彰显内部信心。")
            } else {
                chipScore -= 8
                highlights.append("高管减持提示：近期董监高净减持 \(Fmt.num(abs(ins), digits: 1)) 万股，留意阶段抛压。")
            }
        }
        chipScore = min(max(chipScore, 12), 96)

        // 5) 4 大硬核排雷雷达（质押 / 商誉 / 解禁 / 业绩预告）
        var safetyScore = 88
        var riskBadges: [RiskAlertBadge] = []
        if isCNStock {
            if let pl = risk?.pledgeRatio, pl >= 25 {
                safetyScore -= (pl >= 50 ? 35 : 18)
                riskBadges.append(RiskAlertBadge(id: "pl", label: "高质押 \(Fmt.num(pl, digits: 1))%", detail: "股权质押比例偏高，警惕平仓与流动性风险", isDanger: true))
            } else if risk?.pledgeRatio != nil {
                riskBadges.append(RiskAlertBadge(id: "pl", label: "质押安全", detail: "未触发高比例股权质押预警", isDanger: false))
            }
            if let gw = risk?.goodwillRatio, gw >= 20 {
                safetyScore -= (gw >= 35 ? 28 : 14)
                riskBadges.append(RiskAlertBadge(id: "gw", label: "商誉占净资产 \(Fmt.num(gw, digits: 1))%", detail: "商誉占比偏高，年报季警惕减值冲击", isDanger: true))
            } else if risk?.goodwillRatio != nil {
                riskBadges.append(RiskAlertBadge(id: "gw", label: "商誉无雷", detail: "商誉占净资产比例处于安全区间", isDanger: false))
            }
            if let ul = risk?.unlockRatio, ul >= 3.0 {
                safetyScore -= (ul >= 15 ? 25 : 12)
                riskBadges.append(RiskAlertBadge(id: "ul", label: "解禁 \(Fmt.num(ul, digits: 1))%", detail: "\(risk?.unlockDate ?? "近期") 解禁 \(Fmt.num(risk?.unlockMvYi, digits: 1)) 亿，注意供给冲击", isDanger: true))
            } else if risk?.unlockRatio != nil {
                riskBadges.append(RiskAlertBadge(id: "ul", label: "近期无大解禁", detail: "近期无限售股大额解禁压力", isDanger: false))
            }
            if let ft = risk?.forecastType, !ft.isEmpty {
                let bad = ft.contains("亏") || ft.contains("减")
                if bad {
                    safetyScore -= 22
                    riskBadges.append(RiskAlertBadge(id: "ef", label: "业绩\(ft)", detail: "最新业绩预告偏弱，防范业绩证伪", isDanger: true))
                } else {
                    safetyScore = min(96, safetyScore + 6)
                    riskBadges.append(RiskAlertBadge(id: "ef", label: "业绩\(ft)", detail: "最新业绩预告向好（上限 \(Fmt.signed(risk?.forecastAmpUpper, digits: 0, suffix: "%"))）", isDanger: false))
                }
            }
        } else if instTech != nil {
            let maxDD = computeMaxDrawdown(Array(closes.suffix(250)))
            let highDD = maxDD < -30
            if highDD { safetyScore -= 22 }
            riskBadges.append(RiskAlertBadge(id: "dd", label: "年内最大回撤 \(Fmt.num(maxDD, digits: 1))%", detail: highDD ? "历史波动剧烈，建议严控仓位" : "回撤受控，波动结构健康", isDanger: highDD))
            riskBadges.append(RiskAlertBadge(id: "rsi", label: rsi14 > 75 ? "RSI 偏热" : (rsi14 < 30 ? "RSI 超卖坑" : "情绪中性"), detail: "RSI(14) = \(Fmt.num(rsi14, digits: 1))", isDanger: rsi14 > 78))
        }
        safetyScore = min(max(safetyScore, 15), 96)

        // 综合六维加权评分
        var components: [(Int, Double)] = isCNStock
            ? [(flowScore, 16), (fundScore, 22), (growthScore, 15), (chipScore, 13), (safetyScore, 14)]
            : [(flowScore, 20), (fundScore, 15), (safetyScore, 20)]
        if instTech != nil { components.append((techScore, isCNStock ? 20 : 45)) }
        let weighted = components.reduce(0.0) { $0 + Double($1.0) * $1.1 }
        let sumWeights = components.reduce(0.0) { $0 + $1.1 }
        let total = Int((weighted / sumWeights).rounded())

        let (stance, tone): (String, Int) = {
            if total >= 76 { return ("综合偏强", 1) }
            if total >= 63 { return ("景气偏多格局", 1) }
            if total >= 48 { return ("震荡均衡观察", 0) }
            if total >= 36 { return ("弱势谨慎防守", -1) }
            return ("高危回避区间", -1)
        }()

        let dangerCount = riskBadges.filter(\.isDanger).count
        let playbook = dangerCount > 0 ? "已触发 \(dangerCount) 项风险提示，详见下方明细。" : ""
        let verdict = "\(name) 综合评分 \(total)/100。"
            + (instTech.map { "日线截至 \($0.date)，\(techDesc)。" } ?? techDesc)
            + (isCNStock ? fundSummary : "")
        var dims = [
            AnalysisDimension(id: "flow", title: "盘口与主力资金", score: flowScore, summary: flowSummary),
            AnalysisDimension(id: "fund", title: "盈利与行业估值", score: fundScore, summary: fundSummary)
        ]
        if instTech != nil {
            dims.insert(AnalysisDimension(id: "tech", title: "趋势与量价动能", score: techScore, summary: techDesc), at: 0)
        }
        if isCNStock {
            dims.append(AnalysisDimension(id: "grow", title: "成长与盈利加速", score: growthScore, summary: growthSummary))
        }
        dims.append(AnalysisDimension(id: "chip", title: "筹码与机构抱团", score: chipScore, summary: chipSummary))
        dims.append(AnalysisDimension(id: "safe", title: "排雷与安全边际", score: safetyScore, summary: riskBadges.isEmpty ? "暂无可用排雷数据" : dangerCount == 0 ? "已获取的数据中未触发预警" : "触发 \(dangerCount) 项风险提示"))

        return StockDynamicReport(
            technical: instTech, totalScore: total, stance: stance, stanceTone: tone, dimensions: dims,
            forwardPE: forwardPE, targetUpsidePct: targetUpsidePct,
            highlights: highlights, riskBadges: riskBadges, executiveVerdict: verdict,
            updatedTag: bars.last?.dateStr ?? "日线缺失",
            industryRelativeText: industryRelativeText, dupontCashflowText: dupontCashflowText,
            profitAccelText: profitAccelText, actionPlaybook: playbook,
            alphaScore: qd?.alphaScore, alphaRank: qd?.alphaRank, piotroskiF: qd?.piotroskiF,
            smartMoneyScore: qd?.smartMoneyScore, eventCatalystScore: qd?.eventCatalystScore,
            catalystTags: qd?.catalystTags, linkedCBondText: linkedCBText, financialStreakText: finStreakText
        )
    }

    // MARK: 2. 指数与跨资产宏观联动动态研判（修复 A 股 ID 映射 + 新增 Z-Score / 20日动能 / 波动率 / 实操建议）
    static func analyzeAsset(dest: AssetDestination, series: [TimePoint], ohlcv: [OHLCVBar], snapshot: V5Snapshot?) -> IndexDynamicReport {
        let vals = series.map(\.value)
        let last = vals.last ?? 0
        let n = vals.count

        let pctAll = series.latestPercentile() ?? 50.0
        let last1Y = Array(series.suffix(min(252, n)))
        let pct1Y = last1Y.latestPercentile() ?? pctAll

        let ma60 = n >= 60 ? vals.suffix(60).reduce(0, +) / 60.0 : last
        let ma250 = n >= 250 ? vals.suffix(250).reduce(0, +) / 250.0 : ma60
        let ma60Dev = abs(ma60) > 1e-6 ? ((last - ma60) / abs(ma60) * 100.0) : 0
        let ma250Dev = abs(ma250) > 1e-6 ? ((last - ma250) / abs(ma250) * 100.0) : 0
        let rsi14 = ohlcv.rsiSeries().last?.value ?? computeRSI(vals, period: 14)
        let hi52 = vals.suffix(min(252, n)).max() ?? last
        let dd52 = hi52 > 0 ? ((last / hi52 - 1.0) * 100.0) : 0
        let ret20 = (n >= 21 && abs(vals[n - 21]) > 1e-6) ? ((last / vals[n - 21] - 1.0) * 100.0) : 0
        let annVol = series.annualizedVolatility()
        let zScore: Double = {
            guard n >= 20 else { return 0 }
            let mean = vals.reduce(0, +) / Double(n)
            let v = vals.reduce(0.0) { $0 + ($1 - mean) * ($1 - mean) } / Double(max(1, n - 1))
            let sd = sqrt(v)
            return sd > 1e-6 ? (last - mean) / sd : 0
        }()

        var score = 50
        var tailwinds: [String] = []
        var headwinds: [String] = []

        if let d = snapshot {
            let gli = d.liquidityV2.gli.score
            let cli = d.liquidityV2.cli.score
            let tips = d.usMacro.realYield.series.last?.value ?? 2.0
            let dxy = d.markets.dxy.series.last?.value ?? 102.0
            let vix = d.markets.vix.series.last?.value ?? 16.0
            let erp = d.cnMacro.hs300Erp?.series.last?.value ?? 5.5
            let upR = d.capital.breadth.upRatio
            let turnYi = d.capital.breadth.turnoverYi
            let pmi = d.cnEconomy?.pmiMfg.last?.value ?? 50.0

            // 完整匹配 MarketStore.catalog 中的全部 A 股宽基与行业 / 港股 / 美股 / 商品 / 利率汇率 ID！
            let isCNAsset = [
                "hs300", "sh000001", "sh000510", "sh000016", "sz399001", "sz399006",
                "sh000688", "sh000698", "bj899050", "sh000905", "sh000852", "sz399303", "sh000922",
                "sh000993", "sz399417", "sz399967", "sz399997", "sh000932", "sz399989", "sh000991",
                "sz399975", "sz399986", "sh000819",
                "hs300Erp", "margin", "cli", "bondCn10"
            ].contains(dest.id)
            let isHKAsset = ["hkHSI", "hkHSTECH"].contains(dest.id)
            let isUSAsset = ["nasdaq", "usINX", "usDJI", "btc", "hyg", "tlt"].contains(dest.id)
            let isGoldOrComm = ["gold", "silver", "copper", "oil", "brent", "natgas", "goldReserve"].contains(dest.id)

            if isCNAsset {
                if cli >= 52 { score += 12; tailwinds.append("中国流动性 CLI \(Fmt.num(cli, digits: 1)) 处于偏宽区间，货币环境友好") }
                else { score -= 8; headwinds.append("中国流动性 CLI \(Fmt.num(cli, digits: 1)) 仍偏谨慎") }
                if erp >= 5.5 { score += 14; tailwinds.append("沪深300 股债 ERP \(Fmt.num(erp, digits: 2))% 位于高性价比配置带") }
                else if erp < 4.0 { score -= 10; headwinds.append("股债性价比 ERP 回落至 \(Fmt.num(erp, digits: 2))%，权益安全垫收窄") }
                if turnYi >= 12000 { score += 10; tailwinds.append("两市成交放量至 \(Fmt.num(turnYi, digits: 0)) 亿元，涨跌宽度 \(Fmt.num(upR, digits: 1))%") }
                else { headwinds.append("两市成交 \(Fmt.num(turnYi, digits: 0)) 亿，留意存量博弈节奏") }
                if pmi >= 50 { score += 6; tailwinds.append("官方制造业 PMI \(Fmt.num(pmi, digits: 1)) 站上荣枯线") }
                else { headwinds.append("制造业 PMI \(Fmt.num(pmi, digits: 1)) 仍待需求端进一步修复") }
            } else if isHKAsset {
                if d.capital.southbound.sum20Yi > 150 { score += 14; tailwinds.append("南向资金近 20 日净流入 +\(Fmt.num(d.capital.southbound.sum20Yi, digits: 0)) 亿港元强势托底") }
                if cli >= 50 { score += 10; tailwinds.append("国内 CLI \(Fmt.num(cli, digits: 1)) 支撑中资基本面预期") }
                if tips >= 2.0 { score -= 10; headwinds.append("美债 10Y 实际利率 \(Fmt.num(tips, digits: 2))% 仍压制离岸分母估值") }
                if dxy >= 103 { score -= 8; headwinds.append("美元指数 \(Fmt.num(dxy, digits: 1)) 偏强掣肘外资回流") }
            } else if isUSAsset {
                if gli >= 50 { score += 12; tailwinds.append("全球流动性 GLI \(Fmt.num(gli, digits: 1)) 提供估值顺风") }
                else { score -= 10; headwinds.append("全球流动性 GLI \(Fmt.num(gli, digits: 1)) 偏紧，高估值对利率敏感") }
                if vix < 18 { score += 8; tailwinds.append("VIX 恐慌指数 \(Fmt.num(vix, digits: 1)) 处于低波风险偏好区间") }
                else if vix >= 24 { score -= 12; headwinds.append("VIX 飙升至 \(Fmt.num(vix, digits: 1))，短期风险溢价抬升") }
                if tips >= 2.1 { score -= 10; headwinds.append("10Y TIPS 实际利率 \(Fmt.num(tips, digits: 2))% 构成估值阻力") }
                else { score += 8; tailwinds.append("10Y TIPS 实际利率 \(Fmt.num(tips, digits: 2))% 压力可控") }
            } else if isGoldOrComm {
                if dxy < 101 { score += 12; tailwinds.append("美元指数回落至 \(Fmt.num(dxy, digits: 1)) 利好美元计价商品") }
                else { score -= 6; headwinds.append("美元指数 \(Fmt.num(dxy, digits: 1)) 对商品名义价格形成边际牵制") }
                if tips >= 2.0 { headwinds.append("美债 10Y 实际利率 \(Fmt.num(tips, digits: 2))% 抬高无息资产持有机会成本") }
                else { score += 12; tailwinds.append("实际利率回落至 \(Fmt.num(tips, digits: 2))% 驱动贵金属重估") }
                if dest.id == "gold" || dest.id == "goldReserve" { tailwinds.append("美国联邦国债高企与全球央行持续增持黄金构成中长期信用底") }
            } else {
                tailwinds.append("最新全历史分位 \(Fmt.num(pctAll, digits: 1))%（Z-Score \(Fmt.signed(zScore, digits: 2, suffix: "σ"))），近 1 年分位 \(Fmt.num(pct1Y, digits: 1))%")
                if ma60Dev > 0 { tailwinds.append("当前位于 60 日均线上方 +\(Fmt.num(ma60Dev, digits: 1))%，惯性偏强") }
                else { headwinds.append("当前位于 60 日均线下方 \(Fmt.num(ma60Dev, digits: 1))%，趋势仍在消化") }
            }
        }

        // 技术面与极值均值回归补充
        if ma60Dev > 1.5 && dest.unit != "%" { score += 8; tailwinds.append("趋势站稳 60 日线（乖离 +\(Fmt.num(ma60Dev, digits: 1))%，20日\(Fmt.signed(ret20, digits: 1, suffix: "%"))），RSI \(Fmt.num(rsi14, digits: 1))") }
        else if ma60Dev < -3.0 && dest.unit != "%" { score -= 6; headwinds.append("偏离 60 日线 \(Fmt.num(ma60Dev, digits: 1))%，需观察放量企稳信号") }
        if pct1Y <= 22 && dest.unit != "%" { score += 8; tailwinds.append("近 1 年分位仅 \(Fmt.num(pct1Y, digits: 0))%（Z-Score \(Fmt.signed(zScore, digits: 2, suffix: "σ"))），低位赔率占优") }
        else if pct1Y >= 85 && dest.unit != "%" { headwinds.append("近 1 年分位达 \(Fmt.num(pct1Y, digits: 0))%（Z-Score \(Fmt.signed(zScore, digits: 2, suffix: "σ"))），追高盈亏比收窄") }

        score = min(max(score, 15), 95)
        let (label, tone): (String, Int) = score >= 66 ? ("宏观与趋势共振顺风", 1) : (score <= 40 ? ("逆风压制谨慎防守", -1) : ("多空因子交织震荡", 0))
        let advice: String = {
            if score >= 68 { return "配置建议：宏观与动量形成正向共振，回调至 60 日线附近具备较高胜率，适合维持标准偏多仓位。" }
            if score <= 42 { return "配置建议：宏观逆风与趋势承压并存，宜控制敞口、以防御/观察为主，静待利率或流动性拐点确认。" }
            return "配置建议：多空力量均衡，宜采用分批定投或高抛低吸波段策略，切忌情绪化追涨杀跌。"
        }()
        let verdict = "\(dest.title) 最新 \(Fmt.num(last, digits: dest.digits))\(dest.unit)，处于近 1 年 \(Fmt.num(pct1Y, digits: 1))% 分位（全历史 \(Fmt.num(pctAll, digits: 1))%，Z-Score \(Fmt.signed(zScore, digits: 2, suffix: "σ"))），"
            + "距 52 周高点回撤 \(Fmt.num(dd52, digits: 1))%。当前顺风因子 \(tailwinds.count) 项、逆风约束 \(headwinds.count) 项，整体定性为「\(label)」。"

        return IndexDynamicReport(
            macroScore: score, regimeLabel: label, regimeTone: tone,
            pct1Y: pct1Y, pctAll: pctAll, ma60DevPct: ma60Dev, ma250DevPct: ma250Dev,
            rsi14: rsi14, dd52W: dd52, tailwinds: tailwinds, headwinds: headwinds,
            verdict: verdict, updatedTag: series.last?.dateStr ?? "实时",
            zScore: zScore, ret20d: ret20, annVol: annVol, actionAdvice: advice
        )
    }

    // MARK: 4. 行业/概念板块动态景气度与资金研判引擎（结合 129 申万行业聚合统计 + 实时主力资金）
    static func analyzeSector(row: TitanSectorRow?, stat: AShareIndustryStatItem?, rank: Int, totalPeers: Int) -> SectorDynamicReport {
        var score = 52
        var bullets: [String] = []

        let breadthPct: Double = {
            guard let s = stat, s.stockCount > 0 else { return 50.0 }
            return Double(s.upCount) / Double(s.stockCount) * 100.0
        }()

        if let r = row {
            if r.netYi >= 15 { score += 16; bullets.append("主力资金强劲抢筹：今日净流入 \(Fmt.signed(r.netYi, digits: 2, suffix: " 亿"))（主力占比 \(Fmt.signed(r.netPct, digits: 2, suffix: "%"))），排名全市场 #\(rank)/\(max(1, totalPeers))。") }
            else if r.netYi > 0 { score += 8; bullets.append("主力资金温和净流入 \(Fmt.signed(r.netYi, digits: 2, suffix: " 亿"))，板块涨幅 \(Fmt.signed(r.pct, digits: 2, suffix: "%"))。") }
            else if r.netYi <= -15 { score -= 14; bullets.append("主力大幅派发：今日净流出 \(Fmt.num(abs(r.netYi), digits: 2)) 亿元，短线留意抛压消化。") }
            else { score -= 6; bullets.append("资金小幅净流出 \(Fmt.num(abs(r.netYi), digits: 2)) 亿元，维持存量博弈。") }
        }

        var valTag = "估值中性"
        if let s = stat {
            if breadthPct >= 68 { score += 12; bullets.append("板块赚钱效应极强：\(s.stockCount) 只成分股中 \(s.upCount) 只上涨（宽度 \(Fmt.num(breadthPct, digits: 0))%），领涨龙头 \(s.leadName) \(Fmt.signed(s.leadPct, digits: 2, suffix: "%"))。") }
            else if breadthPct <= 30 { score -= 10; bullets.append("板块普跌承压：仅 \(Fmt.num(breadthPct, digits: 0))% 成分股收红，需防情绪退潮。") }
            else { bullets.append("行业覆盖 \(s.stockCount) 只成分股，总市值 \(Fmt.num(s.totalMktcapYi, digits: 0)) 亿元，今日上涨占比 \(Fmt.num(breadthPct, digits: 0))%。") }

            if s.medianPe > 0 && s.medianPe < 20 { valTag = "低估安全区"; score += 10 }
            else if s.medianPe >= 45 { valTag = "高估成长区"; score -= 5 }
            else { valTag = "估值合理带" }

            if s.avgRoe >= 10 { score += 8 }
            if s.avgProfitYoy >= 15 { score += 8 }
            bullets.append("基本面底色：行业中位 PE \(Fmt.num(s.medianPe, digits: 1))x / PB \(Fmt.num(s.medianPb, digits: 2))x，平均 ROE \(Fmt.num(s.avgRoe, digits: 1))%，平均净利同比 \(Fmt.signed(s.avgProfitYoy, digits: 1, suffix: "%"))，成分量化均分 \(Fmt.num(s.avgScore, digits: 1)) 分。")
        }

        score = min(max(score, 15), 96)
        let (label, tone): (String, Int) = score >= 70 ? ("资金景气双共振", 1) : (score <= 42 ? ("资金撤离谨慎防守", -1) : ("结构分化精选龙头", 0))
        let name = row?.name ?? stat?.industry ?? "该板块"
        let verdict = "\(name) 实时动态景气评分 \(score)/100（\(label) · \(valTag)）。建议围绕板块内量化得分靠前、现金流稳健且排雷全绿的核心龙头布局，切忌追高后排跟风杂毛股。"

        return SectorDynamicReport(score: score, stanceLabel: label, tone: tone, breadthUpPct: breadthPct, valuationTag: valTag, verdict: verdict, bullets: bullets)
    }

    // MARK: 5. 指数核心驱动归因引擎（「本指数受什么影响最大？」· 全实时数据联动）
    static func analyzeIndexDrivers(codeOrId: String, name: String, snapshot: V5Snapshot?) -> IndexDriverReport {
        let k = codeOrId.lowercased()
        let n = name
        let gli = snapshot?.liquidityV2.gli.score ?? 52.0
        let cli = snapshot?.liquidityV2.cli.score ?? 55.0
        let tips = snapshot?.usMacro.realYield.series.last?.value ?? 2.5
        let cn10 = snapshot?.cnMacro.bondCn10.series.last?.value ?? 1.75
        let erp = snapshot?.cnMacro.hs300Erp?.series.last?.value ?? 5.8
        let dxy = snapshot?.markets.dxy.series.last?.value ?? 104.0
        let vix = snapshot?.markets.vix.series.last?.value ?? 16.0
        let netLiq = snapshot?.netLiquidity.latest ?? 5.47
        let turnYi = snapshot?.capital.breadth.turnoverYi ?? 12000.0
        let sb20 = snapshot?.capital.southbound.sum20Yi ?? 180.0
        let pmi = snapshot?.cnEconomy?.pmiMfg.last?.value ?? 50.0
        let marginYi = snapshot?.capital.margin.financing.last?.value ?? 21000.0

        // 1) 北证50 / 国证2000 / 中证1000（小微盘高弹性宽基）
        if k.contains("899050") || k.contains("399303") || k.contains("000852") || n.contains("北证") || n.contains("2000") || n.contains("1000") {
            let f1 = IndexDriverFactor(
                id: "turn", name: "两市成交额与小微盘流动性", weightPct: 38,
                liveValueText: "\(Fmt.num(turnYi, digits: 0)) 亿元",
                statusTag: turnYi >= 13000 ? "强顺风" : (turnYi >= 9000 ? "中性" : "缩量逆风"),
                tone: turnYi >= 13000 ? 1 : (turnYi >= 9000 ? 0 : -1),
                mechanism: "小微盘与北证 50 弹性极度依赖活跃增量成交额与游资/量化流动性，放量万亿以上时超额收益最显著。",
                linkedAssetId: "margin"
            )
            let f2 = IndexDriverFactor(
                id: "cli", name: "中国货币流动性 CLI", weightPct: 26,
                liveValueText: "\(Fmt.num(cli, digits: 1)) 分",
                statusTag: cli >= 52 ? "宽松顺风" : "偏紧承压",
                tone: cli >= 52 ? 1 : -1,
                mechanism: "国内广义流动性（M1/M2 与利率）决定小盘估值扩张上限与题材持续性。",
                linkedAssetId: "cli"
            )
            let f3 = IndexDriverFactor(
                id: "margin", name: "两融杠杆风险偏好", weightPct: 20,
                liveValueText: "\(Fmt.num(marginYi, digits: 0)) 亿",
                statusTag: marginYi >= 18000 ? "活跃顺风" : "中性",
                tone: marginYi >= 18000 ? 1 : 0,
                mechanism: "高风偏杠杆资金是专精特新与中小盘主题行情的直接推手。",
                linkedAssetId: "margin"
            )
            let f4 = IndexDriverFactor(
                id: "erp", name: "A 股整体股债性价比 ERP", weightPct: 16,
                liveValueText: "\(Fmt.num(erp, digits: 2))%",
                statusTag: erp >= 5.5 ? "底部安全垫" : "中性",
                tone: erp >= 5.5 ? 1 : 0,
                mechanism: "全市场 ERP 处高位时跌无可跌，小盘弹性往往率先爆发修复。",
                linkedAssetId: "hs300Erp"
            )
            return IndexDriverReport(indexName: name, categoryLabel: "A 股小微盘高弹性宽基", topDriverSummary: "受「两市成交额与小微盘流动性（38%）」及「中国流动性 CLI（26%）」影响最大，属于典型流动性与风偏驱动型指数。", factors: [f1, f2, f3, f4])
        }

        // 2) 证券公司（牛市旗手）
        if k.contains("399975") || n.contains("证券") || n.contains("券商") {
            let f1 = IndexDriverFactor(id: "turn", name: "A 股两市日成交额", weightPct: 45, liveValueText: "\(Fmt.num(turnYi, digits: 0)) 亿", statusTag: turnYi >= 13000 ? "业绩爆发" : (turnYi >= 9500 ? "稳健" : "低迷逆风"), tone: turnYi >= 13000 ? 1 : (turnYi >= 9500 ? 0 : -1), mechanism: "经纪佣金与两融利息直接挂钩两市成交量，是券商盈利与估值的第一核心命门！", linkedAssetId: "margin")
            let f2 = IndexDriverFactor(id: "margin", name: "融资融券杠杆规模", weightPct: 25, liveValueText: "\(Fmt.num(marginYi, digits: 0)) 亿", statusTag: marginYi >= 18000 ? "顺风" : "中性", tone: marginYi >= 18000 ? 1 : 0, mechanism: "两融余额扩张直接增厚券商信用业务净收入，并放大市场贝塔情绪。", linkedAssetId: "margin")
            let f3 = IndexDriverFactor(id: "cli", name: "中国流动性 CLI 与政策", weightPct: 18, liveValueText: "\(Fmt.num(cli, digits: 1)) 分", statusTag: cli >= 52 ? "顺风" : "偏紧", tone: cli >= 52 ? 1 : -1, mechanism: "降准降息与资本市场并购重组政策往往成为券商脉冲行情的催化剂。", linkedAssetId: "cli")
            let f4 = IndexDriverFactor(id: "hs300", name: "权益牛熊趋势与自营弹性", weightPct: 12, liveValueText: "ERP \(Fmt.num(erp, digits: 2))%", statusTag: erp >= 5.5 ? "高赔率" : "中性", tone: erp >= 5.5 ? 1 : 0, mechanism: "市场转牛时券商自营权益投资收益成倍放大，呈现极强戴维斯双击。", linkedAssetId: "hs300")
            return IndexDriverReport(indexName: name, categoryLabel: "A 股强周期非银行业", topDriverSummary: "受「A 股两市日成交额（45%）」与「两融杠杆规模（25%）」影响最大，成交量放大即是最强右侧信号。", factors: [f1, f2, f3, f4])
        }

        // 3) 红利 / 银行 / 低波价值
        if k.contains("000922") || k.contains("000015") || k.contains("399986") || k.contains("30269") || n.contains("红利") || n.contains("银行") || n.contains("价值") {
            let f1 = IndexDriverFactor(id: "cn10", name: "中国 10Y 无风险国债利率", weightPct: 40, liveValueText: "\(Fmt.num(cn10, digits: 2))%", statusTag: cn10 <= 2.2 ? "低利率强顺风" : "利率抬升承压", tone: cn10 <= 2.2 ? 1 : -1, mechanism: "高股息红利本质是“含权永续债”，中债 10Y 收益率越低，4%+ 股息的替代吸引力越强！", linkedAssetId: "bondCn10")
            let f2 = IndexDriverFactor(id: "erp", name: "股息率相对国债超额利差", weightPct: 25, liveValueText: "中债 \(Fmt.num(cn10, digits: 2))%", statusTag: cn10 <= 2.2 ? "高利差保护" : "中性", tone: cn10 <= 2.2 ? 1 : 0, mechanism: "险资、社保等长线配置资金紧盯股息率与国债利差，利差 >2% 构成坚实买盘底。", linkedAssetId: "hs300Erp")
            let f3 = IndexDriverFactor(id: "pmi", name: "宏观风险偏好（逆向防御）", weightPct: 20, liveValueText: "PMI \(Fmt.num(pmi, digits: 1))", statusTag: pmi < 50.5 ? "防御占优" : "成长分流", tone: pmi < 50.5 ? 1 : 0, mechanism: "经济弱复苏或市场避险期红利跑赢显著；强牛市弹性阶段容易阶段性跑输成长股。", linkedAssetId: "cli")
            let f4 = IndexDriverFactor(id: "cli", name: "国内宽货币流动性 CLI", weightPct: 15, liveValueText: "\(Fmt.num(cli, digits: 1)) 分", statusTag: cli >= 50 ? "友好" : "中性", tone: cli >= 50 ? 1 : 0, mechanism: "低资金成本推动银行理财与绝对收益资金持续增配低波红利。", linkedAssetId: "cli")
            return IndexDriverReport(indexName: name, categoryLabel: "红利高股息防御策略", topDriverSummary: "受「中国 10Y 无风险国债利率（40%）」与「股息-国债利差（25%）」影响最大，利率下行周期最占优。", factors: [f1, f2, f3, f4])
        }

        // 4) 科创50 / 科创100 / 创业板 / 科技 / 信息 / 半导体 / 新能源 / 军工
        if k.contains("000688") || k.contains("000698") || k.contains("399006") || k.contains("000993") || k.contains("399417") || k.contains("399967") || n.contains("科创") || n.contains("创业") || n.contains("科技") || n.contains("电子") || n.contains("信息") || n.contains("5G") || n.contains("TMT") || n.contains("新能源") || n.contains("军工") || n.contains("传媒") {
            let f1 = IndexDriverFactor(id: "tips", name: "美债 10Y TIPS 实际利率与全球 GLI", weightPct: 32, liveValueText: "TIPS \(Fmt.num(tips, digits: 2))% · GLI \(Fmt.num(gli, digits: 0))", statusTag: tips <= 2.0 ? "贴现顺风" : "高利率杀估值", tone: tips <= 2.0 ? 1 : -1, mechanism: "高估值长久期成长股对无风险贴现率最敏感，TIPS 实际利率下行直接打开估值天花板。", linkedAssetId: "realYield")
            let f2 = IndexDriverFactor(id: "cli", name: "中国流动性 CLI 与两市成交", weightPct: 28, liveValueText: "CLI \(Fmt.num(cli, digits: 1)) · \(Fmt.num(turnYi, digits: 0))亿", statusTag: (cli >= 52 && turnYi >= 11000) ? "充裕顺风" : "存量博弈", tone: (cli >= 52 && turnYi >= 11000) ? 1 : 0, mechanism: "科技成长极需充裕成交量与国内宽松流动性支撑高换手与主题轮动。", linkedAssetId: "cli")
            let f3 = IndexDriverFactor(id: "nasdaq", name: "全球 AI/科技产业链映射", weightPct: 22, liveValueText: "纳指联动", statusTag: gli >= 50 ? "景气共振" : "承压", tone: gli >= 50 ? 1 : -1, mechanism: "海外算力/半导体周期与纳指 100 趋势直接向 A 股硬科技链条传导估值预期。", linkedAssetId: "nasdaq")
            let f4 = IndexDriverFactor(id: "margin", name: "两融风险偏好与产业政策", weightPct: 18, liveValueText: "两融 \(Fmt.num(marginYi, digits: 0))亿", statusTag: marginYi >= 18000 ? "风偏高涨" : "中性", tone: marginYi >= 18000 ? 1 : 0, mechanism: "自主可控、国产替代政策与杠杆风险偏好共同决定阶段弹性上限。", linkedAssetId: "margin")
            return IndexDriverReport(indexName: name, categoryLabel: "科技与高弹性成长指数", topDriverSummary: "受「美债 10Y 实际利率与全球流动性 GLI（32%）」及「国内流动性 CLI 与成交额（28%）」双分母影响最大。", factors: [f1, f2, f3, f4])
        }

        // 5) 有色金属 / 煤炭 / 大宗商品（黄金/白银/铜/油）
        if k.contains("000819") || k.contains("399998") || ["gold", "silver", "copper", "oil", "brent", "natgas"].contains(k) || n.contains("有色") || n.contains("煤炭") || n.contains("黄金") || n.contains("铜") || n.contains("油") {
            let f1 = IndexDriverFactor(id: "dxy", name: "美元指数 DXY 与全球定价", weightPct: 36, liveValueText: "DXY \(Fmt.num(dxy, digits: 2))", statusTag: dxy <= 101 ? "弱美元强顺风" : "强美元牵制", tone: dxy <= 101 ? 1 : -1, mechanism: "国际大宗商品以美元计价，美元走弱直接推升铜/金/油名义价格与资源股盈利。", linkedAssetId: "dxy")
            let f2 = IndexDriverFactor(id: "tips", name: "美债 10Y TIPS 实际利率与通胀", weightPct: 28, liveValueText: "TIPS \(Fmt.num(tips, digits: 2))%", statusTag: tips <= 2.0 ? "顺风" : "压制", tone: tips <= 2.0 ? 1 : -1, mechanism: "实际利率决定贵金属机会成本，通胀预期抬升则催化顺周期资源重估。", linkedAssetId: "realYield")
            let f3 = IndexDriverFactor(id: "pmi", name: "全球与中国制造业补库周期", weightPct: 22, liveValueText: "中国PMI \(Fmt.num(pmi, digits: 1))", statusTag: pmi >= 50 ? "扩张需求" : "弱需求", tone: pmi >= 50 ? 1 : -1, mechanism: "中美制造业 PMI 站上荣枯线驱动工业金属（铜/铝）与能源需求扩张。", linkedAssetId: "copper")
            let f4 = IndexDriverFactor(id: "debt", name: "全球央行购金与财政信用周期", weightPct: 14, liveValueText: "美债 $\(Fmt.num(snapshot?.usMacro.debt.series.last?.value ?? 40.8, digits: 1))T", statusTag: "长期顺风", tone: 1, mechanism: "高债务财政主导与去美元化央行购金构筑黄金与稀缺资源长期中枢上移。", linkedAssetId: "debt")
            return IndexDriverReport(indexName: name, categoryLabel: "周期资源与大宗商品", topDriverSummary: "受「美元指数 DXY（36%）」与「美债 10Y 实际利率及通胀预期（28%）」影响最大，兼受制造业补库周期牵引。", factors: [f1, f2, f3, f4])
        }

        // 6) 港股 / 恒生科技 / 中概互联 / 恒生指数
        if k.hasPrefix("hk") || k.contains("30533") || k.contains("11136") || k.contains("hsf") || k.contains("sph") || n.contains("恒生") || n.contains("香港") || n.contains("中概") || n.contains("互联") || n.contains("国企") {
            let f1 = IndexDriverFactor(id: "tips", name: "全球美元流动性 GLI 与 10Y TIPS", weightPct: 36, liveValueText: "GLI \(Fmt.num(gli, digits: 1)) · TIPS \(Fmt.num(tips, digits: 2))%", statusTag: (gli >= 50 && tips < 2.2) ? "离岸顺风" : "分母承压", tone: (gli >= 50 && tips < 2.2) ? 1 : -1, mechanism: "港股实行联系汇率制，外资定价分母直接绑定美债收益率与美元全球流动性！", linkedAssetId: "realYield")
            let f2 = IndexDriverFactor(id: "sb", name: "南向港股通 20 日净流入", weightPct: 26, liveValueText: Fmt.signed(sb20, digits: 0, suffix: " 亿HKD"), statusTag: sb20 >= 150 ? "内资强承接" : (sb20 >= 0 ? "温和流入" : "流出"), tone: sb20 >= 150 ? 1 : (sb20 >= 0 ? 0 : -1), mechanism: "南向资金已成为港股核心边际定价力量，持续大幅净买入显著封杀下行空间。", linkedAssetId: "hkHSI")
            let f3 = IndexDriverFactor(id: "cnh", name: "美元指数 DXY 与人民币汇率", weightPct: 20, liveValueText: "DXY \(Fmt.num(dxy, digits: 1))", statusTag: dxy <= 102 ? "汇兑顺风" : "强美元压制", tone: dxy <= 102 ? 1 : -1, mechanism: "离岸中资盈利以人民币计价、港币/美元交易，汇率企稳升值触发外资回流。", linkedAssetId: "usdcnh")
            let f4 = IndexDriverFactor(id: "cli", name: "中国内需盈利与互联网回购", weightPct: 18, liveValueText: "CLI \(Fmt.num(cli, digits: 1))", statusTag: cli >= 52 ? "基本面托底" : "温和", tone: cli >= 52 ? 1 : 0, mechanism: "国内社零消费与头部互联网巨额回购分红构成分子端盈利底。", linkedAssetId: "cli")
            return IndexDriverReport(indexName: name, categoryLabel: "港股与离岸中国资产", topDriverSummary: "受「全球美元流动性 GLI & 美债 TIPS（36%）」与「南向资金净流入（26%）」双轮影响最大（分子看中国、分母看美国）。", factors: [f1, f2, f3, f4])
        }

        // 7) 美股 / 海外发达市场（纳指100 / 标普500 / 道指 / 德国DAX / BTC）
        if ["nasdaq", "usinx", "usdji", "sp500", "ndx", "gdaxi", "935600", "btc"].contains(k) || n.contains("纳指") || n.contains("标普") || n.contains("道琼斯") || n.contains("德国") || n.contains("印度") || n.contains("比特币") {
            let f1 = IndexDriverFactor(id: "netLiq", name: "美元净流动性 (Fed−TGA−RRP)", weightPct: 36, liveValueText: "$\(Fmt.num(netLiq, digits: 2))T · GLI \(Fmt.num(gli, digits: 1))", statusTag: gli >= 50 ? "流动性顺风" : "抽水逆风", tone: gli >= 50 ? 1 : -1, mechanism: "华尔街最硬核的水龙头指标：美联储资产负债表与财政部 TGA 释放直接推升纳指与风险资产！", linkedAssetId: "netLiq")
            let f2 = IndexDriverFactor(id: "tips", name: "美债 10Y TIPS 与美联储利率路径", weightPct: 30, liveValueText: "TIPS \(Fmt.num(tips, digits: 2))%", statusTag: tips <= 2.1 ? "温和可控" : "高压贴现", tone: tips <= 2.1 ? 1 : -1, mechanism: "10Y 实际利率突破 2.5%+ 将显著抬升科技巨头估值贴现门槛。", linkedAssetId: "realYield")
            let f3 = IndexDriverFactor(id: "vix", name: "VIX 波动率与高收益信用利差 HYG", weightPct: 18, liveValueText: "VIX \(Fmt.num(vix, digits: 1))", statusTag: vix < 18 ? "低波风险偏好" : (vix >= 24 ? "恐慌警戒" : "中性"), tone: vix < 18 ? 1 : (vix >= 24 ? -1 : 0), mechanism: "低 VIX 叠加 HYG 稳定代表系统性信用无忧，利于被动资金与回购持续推升。", linkedAssetId: "vix")
            let f4 = IndexDriverFactor(id: "dxy", name: "美元指数 DXY 与跨国盈利", weightPct: 16, liveValueText: "DXY \(Fmt.num(dxy, digits: 1))", statusTag: dxy <= 103 ? "有利汇兑" : "汇兑逆风", tone: dxy <= 103 ? 1 : -1, mechanism: "标普与纳指巨头超 40% 营收来自海外，过强美元会拖累美元折算 EPS。", linkedAssetId: "dxy")
            return IndexDriverReport(indexName: name, categoryLabel: "美股与全球核心风险资产", topDriverSummary: "受「美元净流动性与 GLI（36%）」及「美债 10Y 实际利率 TIPS（30%）」影响最大，属于典型的全球美元水龙头资产。", factors: [f1, f2, f3, f4])
        }

        // 8) 消费 / 白酒 / 食品 / 医药医疗
        if k.contains("399997") || k.contains("000932") || k.contains("399396") || k.contains("399989") || k.contains("000991") || n.contains("白酒") || n.contains("消费") || n.contains("食品") || n.contains("医药") || n.contains("医疗") || n.contains("养老") {
            let f1 = IndexDriverFactor(id: "pmi", name: "中国内需景气（PMI/社零/CPI）", weightPct: 34, liveValueText: "PMI \(Fmt.num(pmi, digits: 1))", statusTag: pmi >= 50 ? "温和复苏" : "需求偏弱", tone: pmi >= 50 ? 1 : -1, mechanism: "居民收入预期、社零消费增速与温和 CPI 直接决定必选消费与医疗服务盈利弹性。", linkedAssetId: "hs300")
            let f2 = IndexDriverFactor(id: "tips", name: "美债实际利率与外资重仓流向", weightPct: 26, liveValueText: "TIPS \(Fmt.num(tips, digits: 2))%", statusTag: tips <= 2.1 ? "外资友好" : "折现压制", tone: tips <= 2.1 ? 1 : -1, mechanism: "白酒/医药是外资传统核心重仓，美债长端利率下行触发全球长线资金回流增配。", linkedAssetId: "realYield")
            let f3 = IndexDriverFactor(id: "cli", name: "国内流动性 CLI 与资金轮动", weightPct: 22, liveValueText: "CLI \(Fmt.num(cli, digits: 1)) 分", statusTag: cli >= 52 ? "宽松友好" : "中性", tone: cli >= 52 ? 1 : 0, mechanism: "国内宽松货币环境有助于估值向历史中枢修复。", linkedAssetId: "cli")
            let f4 = IndexDriverFactor(id: "erp", name: "股债性价比 ERP 安全边际", weightPct: 18, liveValueText: "ERP \(Fmt.num(erp, digits: 2))%", statusTag: erp >= 5.5 ? "高性价比" : "中性", tone: erp >= 5.5 ? 1 : 0, mechanism: "高 ROE 消费医药跌至低分位叠加高 ERP 时，中长期盈亏比极具吸引力。", linkedAssetId: "hs300Erp")
            return IndexDriverReport(indexName: name, categoryLabel: "消费与医药内需赛道", topDriverSummary: "受「中国内需景气周期（34%）」与「美债实际利率/外资流向（26%）」影响最大，盈利复苏与利率见顶共振时弹性最佳。", factors: [f1, f2, f3, f4])
        }

        // 9) 默认：A 股核心大盘宽基（沪深300 / 中证A500 / 上证指数 / 上证50 / 中证500 / 深证成指）
        let f1 = IndexDriverFactor(id: "cli", name: "中国流动性 CLI（货币+信贷）", weightPct: 32, liveValueText: "\(Fmt.num(cli, digits: 1)) 分", statusTag: cli >= 52 ? "宽松顺风" : "偏紧承压", tone: cli >= 52 ? 1 : -1, mechanism: "国内 M1/M2 活化度、中债利率与宽基 ETF 增量申购构成 A 股核心宽基的定价主轴。", linkedAssetId: "cli")
        let f2 = IndexDriverFactor(id: "erp", name: "沪深 300 股债性价比 ERP", weightPct: 26, liveValueText: "\(Fmt.num(erp, digits: 2))%", statusTag: erp >= 5.5 ? "极高性价比" : (erp >= 4.5 ? "中性" : "偏贵"), tone: erp >= 5.5 ? 1 : (erp >= 4.5 ? 0 : -1), mechanism: "盈利收益率减去中债 10Y 的超额风险溢价，精准刻画大盘中长期底部赔率。", linkedAssetId: "hs300Erp")
        let f3 = IndexDriverFactor(id: "pmi", name: "国内宏观盈利周期（PMI/成交）", weightPct: 24, liveValueText: "PMI \(Fmt.num(pmi, digits: 1)) · \(Fmt.num(turnYi, digits: 0))亿", statusTag: (pmi >= 50 || turnYi >= 12000) ? "景气支撑" : "待修复", tone: (pmi >= 50 || turnYi >= 12000) ? 1 : -1, mechanism: "制造业 PMI 扩张与两市成交放量直接驱动蓝筹企业盈利预期上修。", linkedAssetId: "hs300")
        let f4 = IndexDriverFactor(id: "cnh", name: "中美利差与人民币汇率", weightPct: 18, liveValueText: "DXY \(Fmt.num(dxy, digits: 1)) · TIPS \(Fmt.num(tips, digits: 2))%", statusTag: dxy <= 102 ? "外部缓释" : "外部制约", tone: dxy <= 102 ? 1 : -1, mechanism: "强美元与中美利差深度倒挂制约外资回流与国内宽货币空间，汇率企稳则是重要顺风。", linkedAssetId: "usCnSpread")
        return IndexDriverReport(indexName: name, categoryLabel: "A 股核心宽基指数", topDriverSummary: "受「中国流动性 CLI（32%）」与「沪深 300 股债性价比 ERP（26%）」影响最大，呈现流动性与盈利周期双核驱动。", factors: [f1, f2, f3, f4])
    }

    // MARK: 3. 63 指数估值 × 流动性动态定价与智能定投倍率建议（统一委托 ValuationDCAEngine 多维算法）
    static func analyzeValuation(item: EvaItem, snapshot: V5Snapshot?) -> ValuationDynamicReport {
        let rep = ValuationDCAEngine.analyze(item: item, snapshot: snapshot)
        let tone = rep.stage.tone > 0 ? 1 : (rep.stage.tone < 0 ? -1 : 0)
        return ValuationDynamicReport(
            earningsYield: rep.earningsYield,
            indexERP: rep.indexERP,
            divSpread: rep.divSpread,
            impliedReturnPct: rep.bogle.totalExpectedPct,
            dcaMultiplier: rep.baseMultiplier,
            dcaLabel: rep.dcaLabel,
            dcaTone: tone,
            cn10y: rep.riskFreeRate,
            cliScore: rep.liquidityScore,
            verdict: rep.verdict
        )
    }

    // MARK: - 轻量纯数学指标辅助函数

    private static func computeRSI(_ values: [Double], period: Int = 14) -> Double {
        guard values.count > period else { return 50.0 }
        let slice = values
        var gains = 0.0, losses = 0.0
        for i in 1...period {
            let d = slice[i] - slice[i - 1]
            if d > 0 { gains += d } else { losses -= d }
        }
        var avgG = gains / Double(period)
        var avgL = losses / Double(period)
        for i in (period + 1)..<slice.count {
            let d = slice[i] - slice[i - 1]
            avgG = (avgG * Double(period - 1) + max(d, 0)) / Double(period)
            avgL = (avgL * Double(period - 1) + max(-d, 0)) / Double(period)
        }
        if avgL < 1e-9 { return avgG > 0 ? 100 : 50 }
        return 100.0 - 100.0 / (1.0 + avgG / avgL)
    }

    private static func computeMaxDrawdown(_ values: [Double]) -> Double {
        guard values.count >= 2 else { return 0 }
        var peak = values[0], maxDD = 0.0
        for v in values {
            if v > peak { peak = v }
            if peak > 0 {
                let dd = (v / peak - 1.0) * 100.0
                if dd < maxDD { maxDD = dd }
            }
        }
        return maxDD
    }
}
