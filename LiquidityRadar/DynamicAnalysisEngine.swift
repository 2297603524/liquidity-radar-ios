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

        let kind = AssetDriverEngine.classify(codeOrId: dest.id, name: dest.title)
        let isMacroIndicator: Bool = {
            switch kind {
            case .us10, .realYield, .usSpread, .breakeven, .vix, .netLiq, .gli, .debt,
                 .bondCn10, .usCnSpread, .cli, .hs300Erp, .margin,
                 .goldSilverRatio, .copperGoldRatio, .copperLme, .copperShfe, .goldReserve,
                 .globalMacroGeneric:
                return true
            default:
                return false
            }
        }()

        if let d = snapshot {
            let gli = d.liquidityV2.gli.score
            let cli = d.liquidityV2.cli.score
            let us10 = d.usMacro.us10.series.last?.value
            let tips = d.usMacro.realYield.series.last?.value
            let be = d.usMacro.breakeven.series.last?.value
            let usSpread = d.usMacro.usSpread.series.last?.value
            let debt = d.usMacro.debt.series.last?.value
            let fedRate = d.fed.series.last?.value
            let netLiq = d.netLiquidity.latest
            let cn10 = d.cnMacro.bondCn10.series.last?.value
            let usCnSpread = d.cnMacro.usCnSpread?.series.last?.value
            let erp = d.cnMacro.hs300Erp?.series.last?.value
            let dxy = d.markets.dxy.series.last?.value
            let cnh = d.markets.usdcnh.series.last?.value
            let eurusd = d.markets.extraSeries?["eurusd"]?.series.last?.value
            let vix = d.markets.vix.series.last?.value
            let oil = d.markets.oil.series.last?.value
            let brent = d.markets.extraSeries?["brent"]?.series.last?.value
            let copper = d.markets.copper.series.last?.value
            let upR = d.capital.breadth.upRatio
            let turnYi = d.capital.breadth.turnoverYi
            let pmi = d.cnEconomy?.pmiMfg.last?.value
            let cpi = d.cnEconomy?.cpiYoy.last?.value

            switch kind {
            case .aShareBroadCore, .aShareSmallCap, .aShareBroker, .aShareDividendBank,
                 .aShareRealEstate, .aShareCoal, .aShareNonFerrous, .aShareNewEnergyEnv,
                 .aShareDefense, .aShareTechGrowth, .aShareConsumerMed:
                if cli >= 52 { score += 12; tailwinds.append("中国流动性 CLI \(Fmt.num(cli, digits: 1)) 处于偏宽区间，货币环境友好") }
                else { score -= 8; headwinds.append("中国流动性 CLI \(Fmt.num(cli, digits: 1)) 仍偏谨慎") }
                if let erp = erp {
                    if erp >= 5.5 { score += 14; tailwinds.append("沪深300 股债 ERP \(Fmt.num(erp, digits: 2))% 位于高性价比配置带") }
                    else if erp < 4.0 { score -= 10; headwinds.append("股债性价比 ERP 回落至 \(Fmt.num(erp, digits: 2))%，权益安全垫收窄") }
                }
                if turnYi >= 12000 { score += 10; tailwinds.append("两市成交放量至 \(Fmt.num(turnYi, digits: 0)) 亿元，涨跌宽度 \(Fmt.num(upR, digits: 1))%") }
                else { headwinds.append("两市成交 \(Fmt.num(turnYi, digits: 0)) 亿，留意存量博弈节奏") }
                if let pmi = pmi {
                    if pmi >= 50 { score += 6; tailwinds.append("官方制造业 PMI \(Fmt.num(pmi, digits: 1)) 站上荣枯线") }
                    else { headwinds.append("制造业 PMI \(Fmt.num(pmi, digits: 1)) 仍待需求端进一步修复") }
                }

            case .hkOffshoreCN:
                if d.capital.southbound.sum20Yi > 150 { score += 14; tailwinds.append("南向资金近 20 日净流入 +\(Fmt.num(d.capital.southbound.sum20Yi, digits: 0)) 亿港元强势托底") }
                if cli >= 50 { score += 10; tailwinds.append("国内 CLI \(Fmt.num(cli, digits: 1)) 支撑中资基本面预期") }
                if let tips = tips, tips >= 2.0 { score -= 10; headwinds.append("美债 10Y 实际利率 \(Fmt.num(tips, digits: 2))% 仍压制离岸分母估值") }
                if let dxy = dxy, dxy >= 103 { score -= 8; headwinds.append("美元指数 \(Fmt.num(dxy, digits: 1)) 偏强掣肘外资回流") }

            case .usEquity, .europeEquity, .indiaEquity, .btc, .hyg:
                if gli >= 50 { score += 12; tailwinds.append("全球流动性 GLI \(Fmt.num(gli, digits: 1)) 提供估值顺风") }
                else { score -= 10; headwinds.append("全球流动性 GLI \(Fmt.num(gli, digits: 1)) 偏紧，高估值对利率敏感") }
                if let vix = vix {
                    if vix < 18 { score += 8; tailwinds.append("VIX 恐慌指数 \(Fmt.num(vix, digits: 1)) 处于低波风险偏好区间") }
                    else if vix >= 24 { score -= 12; headwinds.append("VIX 飙升至 \(Fmt.num(vix, digits: 1))，短期风险溢价抬升") }
                }
                if let tips = tips {
                    if tips >= 2.1 { score -= 10; headwinds.append("10Y TIPS 实际利率 \(Fmt.num(tips, digits: 2))% 构成估值阻力") }
                    else { score += 8; tailwinds.append("10Y TIPS 实际利率 \(Fmt.num(tips, digits: 2))% 压力可控") }
                }

            case .tlt:
                if let us10 = us10 {
                    if us10 <= 4.0 { score += 14; tailwinds.append("美债 10Y 收益率回落至 \(Fmt.num(us10, digits: 2))%，长久期资本利得顺风") }
                    else if us10 >= 4.5 { score -= 12; headwinds.append("美债 10Y 高企于 \(Fmt.num(us10, digits: 2))%，高久期债券持续承压") }
                }
                if let be = be {
                    if be <= 2.1 { score += 8; tailwinds.append("10Y 通胀预期 \(Fmt.num(be, digits: 2))% 温和可控，利好降息定价") }
                    else if be >= 2.4 { score -= 8; headwinds.append("10Y 通胀预期抬升至 \(Fmt.num(be, digits: 2))%，侵蚀长债票息吸引力") }
                }
                if let vix = vix, vix >= 22 { score += 8; tailwinds.append("VIX 升至 \(Fmt.num(vix, digits: 1))，避险资金回流长端美债") }
                if let debt = debt, debt >= 36 { headwinds.append("美国联邦国债达 $\(Fmt.num(debt, digits: 1))T，发债供给抬升长端期限溢价") }

            case .gold, .silver:
                if let dxy = dxy {
                    if dxy < 101 { score += 12; tailwinds.append("美元指数回落至 \(Fmt.num(dxy, digits: 1)) 利好美元计价贵金属") }
                    else { score -= 6; headwinds.append("美元指数 \(Fmt.num(dxy, digits: 1)) 对名义金银价形成边际牵制") }
                }
                if let tips = tips {
                    if tips >= 2.0 { headwinds.append("美债 10Y 实际利率 \(Fmt.num(tips, digits: 2))% 抬高无息资产机会成本") }
                    else { score += 12; tailwinds.append("实际利率回落至 \(Fmt.num(tips, digits: 2))% 驱动贵金属重估") }
                }
                if let debt = debt {
                    tailwinds.append("美国联邦国债达 $\(Fmt.num(debt, digits: 1))T，主权信用对冲与央行购金构筑长期底仓")
                }

            case .crudeOil, .natgas, .copper:
                if let dxy = dxy {
                    if dxy < 101 { score += 10; tailwinds.append("美元指数 \(Fmt.num(dxy, digits: 1)) 偏弱，利好美元计价大宗商品") }
                    else { score -= 6; headwinds.append("强美元（DXY \(Fmt.num(dxy, digits: 1))）抬高非美进口采购成本") }
                }
                if let pmi = pmi {
                    if pmi >= 50 { score += 10; tailwinds.append("中国制造业 PMI \(Fmt.num(pmi, digits: 1)) 处扩张区间，支撑工业能源需求") }
                    else { score -= 6; headwinds.append("中国制造业 PMI \(Fmt.num(pmi, digits: 1)) 偏弱，制约顺周期补库力度") }
                }
                if let be = be, be >= 2.2 { score += 6; tailwinds.append("美国 10Y 通胀预期 \(Fmt.num(be, digits: 2))% 支撑再通胀定价") }

            case .dxy:
                if let us10 = us10 {
                    if us10 >= 4.2 { score += 12; tailwinds.append("美债 10Y 收益率维持 \(Fmt.num(us10, digits: 2))% 高位，利差优势支撑美元") }
                    else if us10 <= 3.5 { score -= 10; headwinds.append("美债 10Y 回落至 \(Fmt.num(us10, digits: 2))%，美元利差支撑减弱") }
                }
                if let tips = tips {
                    if tips >= 2.0 { score += 10; tailwinds.append("10Y TIPS 实际利率 \(Fmt.num(tips, digits: 2))% 偏高，增强美元真实收益吸引力") }
                    else if tips <= 1.2 { score -= 8; headwinds.append("实际利率回落至 \(Fmt.num(tips, digits: 2))%，削弱美元强势基础") }
                }
                if let eurusd = eurusd {
                    if eurusd <= 1.07 { score += 8; tailwinds.append("欧元/美元走弱至 \(Fmt.num(eurusd, digits: 4))（占篮子 57.6%），直接托举 DXY") }
                    else if eurusd >= 1.12 { score -= 8; headwinds.append("欧元走强至 \(Fmt.num(eurusd, digits: 4))，压制美元指数上行空间") }
                }
                if let vix = vix, vix >= 22 { score += 6; tailwinds.append("VIX 升至 \(Fmt.num(vix, digits: 1))，全球避险需求回流美元") }

            case .usdcnh:
                if let dxy = dxy {
                    if dxy >= 103 { score += 10; tailwinds.append("美元指数 \(Fmt.num(dxy, digits: 1)) 偏强，对 USD/CNH 形成上行推力") }
                    else if dxy <= 100 { score -= 10; headwinds.append("美元指数回落至 \(Fmt.num(dxy, digits: 1))，利好人民币走强（压低 USD/CNH）") }
                }
                if let sp = usCnSpread {
                    if sp <= -2.0 { score += 8; tailwinds.append("中美 10Y 利差倒挂 \(Fmt.num(sp, digits: 2))%，套息端施压人民币") }
                    else { headwinds.append("中美利差倒挂收窄至 \(Fmt.num(sp, digits: 2))%，贬值压力缓释") }
                }
                if let pmi = pmi, pmi >= 50 { score -= 6; headwinds.append("中国制造业 PMI \(Fmt.num(pmi, digits: 1)) 改善，基本面支撑人民币企稳") }

            case .jpy:
                if let us10 = us10 {
                    if us10 >= 4.2 { score += 12; tailwinds.append("美债 10Y \(Fmt.num(us10, digits: 2))% 维持高美日利差，套息资金推升 USD/JPY") }
                    else { score -= 8; headwinds.append("美债收益率回落收窄美日利差，制约 USD/JPY 上行") }
                }
                if let vix = vix {
                    if vix >= 22 { score -= 10; headwinds.append("VIX 升至 \(Fmt.num(vix, digits: 1))，警惕套息平仓引发日元急升") }
                    else if vix < 16 { score += 6; tailwinds.append("低 VIX（\(Fmt.num(vix, digits: 1))）环境利于日元套息交易延续") }
                }

            case .eurusd, .gbpusd, .audusd:
                if let dxy = dxy {
                    if dxy <= 100 { score += 12; tailwinds.append("美元指数回落至 \(Fmt.num(dxy, digits: 1))，释放非美货币反弹空间") }
                    else if dxy >= 103 { score -= 10; headwinds.append("强美元（DXY \(Fmt.num(dxy, digits: 1))）直接压制非美汇率表现") }
                }
                if let us10 = us10, us10 >= 4.3 { score -= 8; headwinds.append("美债 10Y 高企于 \(Fmt.num(us10, digits: 2))%，利差端偏向美元") }
                if kind == .audusd, let copper = copper {
                    tailwinds.append("工业金属锚 COMEX 铜 $\(Fmt.num(copper, digits: 0))/t，主导商品货币贸易条件")
                } else if kind == .eurusd, let brent = brent, brent >= 85 {
                    headwinds.append("布伦特原油 $\(Fmt.num(brent, digits: 1)) 偏高，抬升欧洲能源进口成本")
                } else if let vix = vix, vix < 18 {
                    score += 6; tailwinds.append("低 VIX（\(Fmt.num(vix, digits: 1))）支持顺周期外币风险偏好")
                }

            case .us10, .realYield, .usSpread, .breakeven, .vix, .netLiq, .gli, .debt:
                if let fedRate = fedRate {
                    tailwinds.append("美联储政策利率基准 \(Fmt.num(fedRate, digits: 2))%，当前全球流动性 GLI \(Fmt.num(gli, digits: 1)) 分")
                }
                if let netLiq = netLiq, kind != .netLiq {
                    if netLiq >= 5.8 { tailwinds.append("美元净流动性 $\(Fmt.num(netLiq, digits: 2))T 处于相对宽裕区间") }
                    else { headwinds.append("美元净流动性 $\(Fmt.num(netLiq, digits: 2))T 偏紧，制约风险资产扩张") }
                }
                if let tips = tips, kind != .realYield {
                    if tips >= 2.2 { headwinds.append("10Y TIPS 实际利率 \(Fmt.num(tips, digits: 2))% 维持高位紧缩") }
                    else { tailwinds.append("10Y TIPS 实际利率 \(Fmt.num(tips, digits: 2))% 处于相对温和区间") }
                }
                if let oil = oil, kind == .breakeven {
                    tailwinds.append("WTI 原油 $\(Fmt.num(oil, digits: 2)) 与大宗能源价格直接牵引长期通胀预期")
                }

            case .bondCn10, .usCnSpread, .cli, .hs300Erp, .margin:
                if let cn10 = cn10, kind != .bondCn10 {
                    tailwinds.append("中国 10Y 国债收益率 \(Fmt.num(cn10, digits: 2))%（国内无风险定价基准）")
                }
                if let pmi = pmi {
                    if pmi >= 50 { tailwinds.append("官方制造业 PMI \(Fmt.num(pmi, digits: 1)) 站上荣枯线，经济动能企稳") }
                    else { headwinds.append("制造业 PMI \(Fmt.num(pmi, digits: 1)) 偏弱，宽货币托底需求仍在") }
                }
                if let cpi = cpi, kind == .bondCn10 {
                    tailwinds.append("国内 CPI 同比 \(Fmt.num(cpi, digits: 1))% 处于温和低通胀带，支撑低利率环境")
                }
                if let cnh = cnh, kind != .usdcnh {
                    if cnh >= 7.2 { headwinds.append("离岸人民币 \(Fmt.num(cnh, digits: 4)) 偏弱，对国内利率与外资形成边际制约") }
                    else { tailwinds.append("离岸人民币 \(Fmt.num(cnh, digits: 4)) 相对平稳，外部政策空间友好") }
                }

            case .goldSilverRatio, .copperGoldRatio, .copperLme, .copperShfe, .goldReserve, .globalMacroGeneric:
                if let dxy = dxy {
                    tailwinds.append("外部计价锚 DXY \(Fmt.num(dxy, digits: 2))，全球流动性 GLI \(Fmt.num(gli, digits: 1)) 分")
                }
                if let pmi = pmi {
                    if pmi >= 50 { tailwinds.append("中国制造业 PMI \(Fmt.num(pmi, digits: 1)) 处于扩张区间，工业补库偏暖") }
                    else { headwinds.append("中国制造业 PMI \(Fmt.num(pmi, digits: 1)) 弱于荣枯线，实体需求仍在磨底") }
                }
            }
        }

        // 技术面与极值均值回归补充（避免与上方重复，且仅在非百分比利率序列时按均线趋势加减分）
        if dest.unit != "%" {
            if ma60Dev > 1.5 { score += 8; tailwinds.append("趋势站稳 60 日线（乖离 +\(Fmt.num(ma60Dev, digits: 1))%，20日\(Fmt.signed(ret20, digits: 1, suffix: "%"))），RSI \(Fmt.num(rsi14, digits: 1))") }
            else if ma60Dev < -3.0 { score -= 6; headwinds.append("位于 60 日线下方 \(Fmt.num(ma60Dev, digits: 1))%（20日\(Fmt.signed(ret20, digits: 1, suffix: "%"))），观察企稳信号") }
            if pct1Y <= 22 { score += 8; tailwinds.append("近 1 年分位仅 \(Fmt.num(pct1Y, digits: 0))%（Z-Score \(Fmt.signed(zScore, digits: 2, suffix: "σ"))），处阶段低位区") }
            else if pct1Y >= 85 { headwinds.append("近 1 年分位达 \(Fmt.num(pct1Y, digits: 0))%（Z-Score \(Fmt.signed(zScore, digits: 2, suffix: "σ"))），处阶段高位极值区") }
        }

        score = min(max(score, 15), 95)
        let (label, tone): (String, Int) = {
            if isMacroIndicator {
                if score >= 66 { return ("宏观读数偏高/扩张", 1) }
                if score <= 40 { return ("宏观读数偏紧/回落", -1) }
                return ("宏观信号中性均衡", 0)
            }
            if score >= 66 { return ("宏观与趋势共振顺风", 1) }
            if score <= 40 { return ("逆风压制谨慎防守", -1) }
            return ("多空因子交织震荡", 0)
        }()
        let advice: String = {
            if isMacroIndicator {
                return "宏观信号解读：该指标属跨资产定价锚或结构观测指标（非直接权益建仓标的），建议结合下方「核心驱动归因」跟踪其对股市、债券、黄金与汇率的传导方向。"
            }
            if score >= 68 { return "配置建议：宏观与动量形成正向共振，回调至 60 日线附近具备较高胜率，适合维持标准偏多仓位。" }
            if score <= 42 { return "配置建议：宏观逆风与趋势承压并存，宜控制敞口、以防御/观察为主，静待利率或流动性拐点确认。" }
            return "配置建议：多空力量均衡，宜采用分批节奏或高抛低吸波段策略，切忌情绪化追涨杀跌。"
        }()
        let verdict = "\(dest.title) 最新 \(Fmt.num(last, digits: dest.digits))\(dest.unit)，处于近 1 年 \(Fmt.num(pct1Y, digits: 1))% 分位（全历史 \(Fmt.num(pctAll, digits: 1))%，Z-Score \(Fmt.signed(zScore, digits: 2, suffix: "σ"))），"
            + "距 52 周高点回撤 \(Fmt.num(dd52, digits: 1))%。当前正向/支撑因子 \(tailwinds.count) 项、制约/反向因子 \(headwinds.count) 项，整体定性为「\(label)」。"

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

    // MARK: 5. 全市场核心驱动归因引擎（「受什么影响最大？」· 委托 AssetDriverEngine 全 61 跨资产 + 57 估值指数精准覆盖）
    static func analyzeIndexDrivers(codeOrId: String, name: String, snapshot: V5Snapshot?) -> IndexDriverReport {
        AssetDriverEngine.analyze(codeOrId: codeOrId, name: name, snapshot: snapshot)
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
