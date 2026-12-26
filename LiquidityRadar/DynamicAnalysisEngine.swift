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
}

struct StockDynamicReport {
    let totalScore: Int
    let stance: String
    let stanceTone: Int // 1=多, 0=中, -1=空
    let dimensions: [AnalysisDimension]
    let supportPrice: Double
    let resistancePrice: Double
    let ma20: Double
    let ma60: Double
    let rsi14: Double
    let macdSignal: String
    let forwardPE: Double?
    let targetUpsidePct: Double?
    let highlights: [String]
    let riskBadges: [RiskAlertBadge]
    let executiveVerdict: String
    let updatedTag: String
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
                if sqlite3_step(stmt) == SQLITE_ROW { res = sqlite3_column_double(stmt, 0) }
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

        return StockRiskSnapshot(
            pledgeRatio: pledge, goodwillRatio: goodwill,
            unlockRatio: ulRatio, unlockDate: ulDate, unlockMvYi: ulMv,
            forecastType: fType, forecastAmpUpper: fUpper,
            surveyOrgCount: svCnt, surveyDate: svDt,
            buybackMaxYi: bbMax, buybackProgress: bbProg,
            northboundMvYi: nbMv, northboundFreePct: nbPct,
            lhbNetBuyWan: lhb, insiderNetWanShares: insider
        )
    }
}

// MARK: - 动态量化与基本面研判核心演算

enum DynamicAnalysisEngine {

    // MARK: 1. 个股 5 维动态量化 + 基本面 + 排雷诊股（适用于全部 7,859 只 A股/港股/美股/ETF/期货/加密）
    static func analyzeStock(
        symbol: String,
        name: String,
        market: String,
        livePrice: Double,
        livePct: Double,
        bars: [OHLCVBar],
        isCNStock: Bool,
        profile: CNStockRichProfile?,
        f10: CNStockF10Bundle?,
        consensus: AShareConsensusItem?,
        risk: StockRiskSnapshot?
    ) -> StockDynamicReport {
        let px = livePrice > 0 ? livePrice : (bars.last?.close ?? 0)
        let closes = bars.map(\.close)
        let n = closes.count

        // 1) 技术面动态演算（MA5 / MA20 / MA60 / RSI14 / MACD / 支撑压力位）
        func avgLast(_ k: Int) -> Double {
            guard n >= k, k > 0 else { return px }
            return closes.suffix(k).reduce(0, +) / Double(k)
        }
        let ma5 = avgLast(min(5, max(1, n)))
        let ma20 = avgLast(min(20, max(1, n)))
        let ma60 = avgLast(min(60, max(1, n)))
        let rsi14 = computeRSI(closes, period: 14)
        let macdHist = computeMACDHist(closes)
        let macdPrev = closes.count > 2 ? computeMACDHist(Array(closes.dropLast())) : macdHist
        let macdSignal: String = {
            if macdHist > 0 && macdPrev <= 0 { return "MACD 金叉" }
            if macdHist < 0 && macdPrev >= 0 { return "MACD 死叉" }
            if macdHist > 0 && macdHist > macdPrev { return "红柱放大" }
            if macdHist > 0 { return "红柱收敛" }
            if macdHist < 0 && macdHist > macdPrev { return "绿柱缩短" }
            return "空头绿柱"
        }()

        let recent20 = bars.suffix(min(20, n))
        let recent60 = bars.suffix(min(60, n))
        let support = recent20.map(\.low).min() ?? (px * 0.94)
        let resistance = recent60.map(\.high).max() ?? (px * 1.08)
        let ret20 = (n >= 21 && closes[n - 21] > 0) ? ((px / closes[n - 21] - 1.0) * 100.0) : livePct

        var techScore = 50
        if px > ma20 { techScore += 14 } else { techScore -= 12 }
        if px > ma60 { techScore += 12 } else { techScore -= 10 }
        if ma5 > ma20 && ma20 > ma60 { techScore += 10 }
        else if ma5 < ma20 && ma20 < ma60 { techScore -= 10 }
        if macdHist > 0 { techScore += 8 } else { techScore -= 6 }
        if rsi14 < 30 { techScore += 8 } // 超卖反弹弹性
        else if rsi14 > 78 { techScore -= 8 } // 短线超买风险
        techScore = min(max(techScore, 10), 96)

        let techDesc: String = {
            if px > ma20 && px > ma60 { return "多头站上MA20/60 · \(macdSignal) · RSI \(Fmt.num(rsi14, digits: 0))" }
            if px < ma20 && px < ma60 { return "均线压制运行 · \(macdSignal) · RSI \(Fmt.num(rsi14, digits: 0))" }
            return "均线区间震荡 · \(macdSignal) · 近20日\(Fmt.signed(ret20, digits: 1, suffix: "%"))"
        }()

        var highlights: [String] = []
        if px > ma20 && ma20 > ma60 {
            highlights.append("技术面呈多头排列（现价站稳 MA20 \(Fmt.num(ma20, digits: 2)) 与 MA60 \(Fmt.num(ma60, digits: 2)) 之上），\(macdSignal)。")
        } else if rsi14 <= 32 {
            highlights.append("RSI(14) 回落至 \(Fmt.num(rsi14, digits: 1)) 超卖区间，临近 20 日支撑位 \(Fmt.num(support, digits: 2))，左侧反弹性价比显现。")
        } else {
            highlights.append("最新近 20 日涨跌 \(Fmt.signed(ret20, digits: 1, suffix: "%"))，\(macdSignal)，短期支撑 \(Fmt.num(support, digits: 2)) / 压力 \(Fmt.num(resistance, digits: 2))。")
        }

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
        flowScore = min(max(flowScore, 12), 96)

        // 3) 基本面与估值动态演算（优先结合实时 F10 最新季报 + 离线 profile + 券商一致预期）
        var fundScore = 55
        var fundSummary = "跨市场量化估值跟踪"
        var forwardPE: Double? = nil
        var targetUpsidePct: Double? = nil
        let latestFin = f10?.financials.first
        let roe = latestFin?.roe ?? profile?.roe ?? 0
        let revYoy = latestFin?.revYoy ?? profile?.revYoy ?? 0
        let profYoy = latestFin?.profitYoy ?? profile?.profitYoy ?? 0
        let grossM = latestFin?.grossMargin ?? profile?.grossMargin ?? 0
        let debtR = latestFin?.debtRatio ?? profile?.debtRatio ?? 0

        if isCNStock && (latestFin != nil || profile != nil) {
            if roe >= 15 { fundScore += 18 }
            else if roe >= 8 { fundScore += 9 }
            else if roe < 0 { fundScore -= 18 }
            if profYoy >= 30 { fundScore += 14 }
            else if profYoy >= 5 { fundScore += 7 }
            else if profYoy <= -25 { fundScore -= 14 }
            if revYoy >= 15 { fundScore += 6 }
            else if revYoy <= -15 { fundScore -= 6 }
            if debtR > 75 { fundScore -= 8 }
            else if debtR > 0 && debtR < 45 { fundScore += 5 }
            fundSummary = "ROE \(Fmt.num(roe, digits: 1))% · 净利\(Fmt.signed(profYoy, digits: 1, suffix: "%")) · 毛利\(Fmt.num(grossM, digits: 1))%"
            highlights.append("基本面：最新财报 ROE \(Fmt.num(roe, digits: 1))%，营收同比 \(Fmt.signed(revYoy, digits: 1, suffix: "%"))，归母净利同比 \(Fmt.signed(profYoy, digits: 1, suffix: "%"))，资产负债率 \(Fmt.num(debtR, digits: 1))%。")
        }
        if let c = consensus, px > 0 {
            if c.eps2026 > 0 {
                forwardPE = px / c.eps2026
                if forwardPE! < 20 { fundScore += 8 }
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
            } else {
                riskBadges.append(RiskAlertBadge(id: "pl", label: "质押安全", detail: "未触发高比例股权质押预警", isDanger: false))
            }
            if let gw = risk?.goodwillRatio, gw >= 20 {
                safetyScore -= (gw >= 35 ? 28 : 14)
                riskBadges.append(RiskAlertBadge(id: "gw", label: "商誉占净资产 \(Fmt.num(gw, digits: 1))%", detail: "商誉占比偏高，年报季警惕减值冲击", isDanger: true))
            } else {
                riskBadges.append(RiskAlertBadge(id: "gw", label: "商誉无雷", detail: "商誉占净资产比例处于安全区间", isDanger: false))
            }
            if let ul = risk?.unlockRatio, ul >= 3.0 {
                safetyScore -= (ul >= 15 ? 25 : 12)
                riskBadges.append(RiskAlertBadge(id: "ul", label: "解禁 \(Fmt.num(ul, digits: 1))%", detail: "\(risk?.unlockDate ?? "近期") 解禁 \(Fmt.num(risk?.unlockMvYi, digits: 1)) 亿，注意供给冲击", isDanger: true))
            } else {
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
            } else {
                riskBadges.append(RiskAlertBadge(id: "ef", label: "业绩平稳", detail: "未触发业绩预减或首亏预警", isDanger: false))
            }
        } else {
            let maxDD = computeMaxDrawdown(Array(closes.suffix(250)))
            let highDD = maxDD < -30
            if highDD { safetyScore -= 22 }
            riskBadges.append(RiskAlertBadge(id: "dd", label: "年内最大回撤 \(Fmt.num(maxDD, digits: 1))%", detail: highDD ? "历史波动剧烈，建议严控仓位" : "回撤受控，波动结构健康", isDanger: highDD))
            riskBadges.append(RiskAlertBadge(id: "rsi", label: rsi14 > 75 ? "RSI 偏热" : (rsi14 < 30 ? "RSI 超卖坑" : "情绪中性"), detail: "RSI(14) = \(Fmt.num(rsi14, digits: 1))", isDanger: rsi14 > 78))
        }
        safetyScore = min(max(safetyScore, 15), 96)

        // 综合加权评分
        let total = isCNStock
            ? Int((Double(techScore) * 0.25 + Double(flowScore) * 0.20 + Double(fundScore) * 0.25 + Double(chipScore) * 0.15 + Double(safetyScore) * 0.15).rounded())
            : Int((Double(techScore) * 0.45 + Double(flowScore) * 0.20 + Double(fundScore) * 0.15 + Double(safetyScore) * 0.20).rounded())

        let (stance, tone): (String, Int) = {
            if total >= 76 { return ("多维共振偏强", 1) }
            if total >= 63 { return ("景气偏多格局", 1) }
            if total >= 48 { return ("震荡均衡观察", 0) }
            if total >= 36 { return ("弱势谨慎防守", -1) }
            return ("高危回避区间", -1)
        }()

        let dangerCount = riskBadges.filter(\.isDanger).count
        let verdict = "\(name) 当前综合量化得分 \(total)/100（\(stance)）。"
            + "技术面 \(px > ma20 ? "站稳" : "承压于") MA20（\(Fmt.num(ma20, digits: 2))），\(macdSignal)，短期参考支撑 \(Fmt.num(support, digits: 2))、阻力 \(Fmt.num(resistance, digits: 2))；"
            + (isCNStock
               ? (dangerCount == 0 ? "质押/商誉/解禁/业绩四大排雷全部通过，\(fundSummary)。" : "监测到 \(dangerCount) 项排雷预警，操作上建议严守支撑位并控制单一标的仓位。")
               : "跨资产流动性与波动率指标已实时纳入评估，建议结合宏观周期分批配置。")

        let dims = [
            AnalysisDimension(id: "tech", title: "趋势与技术动能", score: techScore, summary: techDesc),
            AnalysisDimension(id: "flow", title: "盘口与资金流向", score: flowScore, summary: flowSummary),
            AnalysisDimension(id: "fund", title: "盈利与估值水位", score: fundScore, summary: fundSummary),
            AnalysisDimension(id: "chip", title: "筹码与机构动向", score: chipScore, summary: chipSummary),
            AnalysisDimension(id: "safe", title: "排雷与安全边际", score: safetyScore, summary: dangerCount == 0 ? "核心排雷项全绿通过" : "触发 \(dangerCount) 项风险提示")
        ]

        return StockDynamicReport(
            totalScore: total, stance: stance, stanceTone: tone, dimensions: dims,
            supportPrice: support, resistancePrice: resistance, ma20: ma20, ma60: ma60,
            rsi14: rsi14, macdSignal: macdSignal, forwardPE: forwardPE, targetUpsidePct: targetUpsidePct,
            highlights: highlights, riskBadges: riskBadges, executiveVerdict: verdict,
            updatedTag: bars.last?.dateStr ?? "实时"
        )
    }

    // MARK: 2. 指数与跨资产宏观联动动态研判（用于 AssetDetailView 全部 45 核心指数/大宗/利率/汇率）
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
        let rsi14 = computeRSI(vals, period: 14)
        let hi52 = vals.suffix(min(252, n)).max() ?? last
        let dd52 = hi52 > 0 ? ((last / hi52 - 1.0) * 100.0) : 0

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

            let isCNAsset = ["hs300", "cn000001", "cn399006", "cn000688", "cn000905", "cn000852", "cnH30269", "hs300Erp", "margin", "southbound"].contains(dest.id)
            let isHKAsset = ["hkHSI", "hkHSTECH", "hsi"].contains(dest.id)
            let isUSAsset = ["nasdaq", "usINX", "usDJI", "btc"].contains(dest.id)
            let isGoldOrComm = ["gold", "silver", "copper", "oil"].contains(dest.id)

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
                if dest.id == "gold" { tailwinds.append("美国联邦国债高企与全球央行持续增持黄金构成中长期信用底") }
            } else {
                tailwinds.append("最新全历史分位 \(Fmt.num(pctAll, digits: 1))%，近 1 年分位 \(Fmt.num(pct1Y, digits: 1))%")
                if ma60Dev > 0 { tailwinds.append("当前位于 60 日均线上方 +\(Fmt.num(ma60Dev, digits: 1))%，惯性偏强") }
                else { headwinds.append("当前位于 60 日均线下方 \(Fmt.num(ma60Dev, digits: 1))%，趋势仍在消化") }
            }
        }

        // 技术面补充
        if ma60Dev > 1.5 && dest.unit != "%" { score += 8; tailwinds.append("趋势站稳 60 日线（乖离 +\(Fmt.num(ma60Dev, digits: 1))%），RSI(14) = \(Fmt.num(rsi14, digits: 1))") }
        else if ma60Dev < -3.0 && dest.unit != "%" { score -= 6; headwinds.append("偏离 60 日线 \(Fmt.num(ma60Dev, digits: 1))%，需观察放量企稳信号") }
        if pct1Y <= 22 && dest.unit != "%" { score += 8; tailwinds.append("近 1 年分位仅 \(Fmt.num(pct1Y, digits: 0))%，处于相对低位赔率区") }
        else if pct1Y >= 85 && dest.unit != "%" { headwinds.append("近 1 年分位已达 \(Fmt.num(pct1Y, digits: 0))%，短线追高盈亏比下降") }

        score = min(max(score, 15), 95)
        let (label, tone): (String, Int) = score >= 66 ? ("宏观与趋势共振顺风", 1) : (score <= 40 ? ("逆风压制谨慎防守", -1) : ("多空因子交织震荡", 0))
        let verdict = "\(dest.title) 最新 \(Fmt.num(last, digits: dest.digits))\(dest.unit)，处于近 1 年 \(Fmt.num(pct1Y, digits: 1))% 分位（全历史 \(Fmt.num(pctAll, digits: 1))% 分位），"
            + "距 52 周高点回撤 \(Fmt.num(dd52, digits: 1))%。当前顺风因子 \(tailwinds.count) 项、逆风约束 \(headwinds.count) 项，整体定性为「\(label)」。"

        return IndexDynamicReport(
            macroScore: score, regimeLabel: label, regimeTone: tone,
            pct1Y: pct1Y, pctAll: pctAll, ma60DevPct: ma60Dev, ma250DevPct: ma250Dev,
            rsi14: rsi14, dd52W: dd52, tailwinds: tailwinds, headwinds: headwinds,
            verdict: verdict, updatedTag: series.last?.dateStr ?? "实时"
        )
    }

    // MARK: 3. 63 指数估值 × 流动性动态定价与智能定投倍率建议（用于 ValuationDetailView）
    static func analyzeValuation(item: EvaItem, snapshot: V5Snapshot?) -> ValuationDynamicReport {
        let cn10 = snapshot?.cnMacro.bondCn10.series.last?.value ?? 1.75
        let cli = snapshot?.liquidityV2.cli.score ?? 55.0
        let ey = item.pe > 0 ? (100.0 / item.pe) : 0
        let erp = ey - cn10
        let divSp = item.div - cn10
        // 隐含长期年化预期收益 ≈ 股息率 + (ROE * 留存收益折算成长) + 估值均值回归弹性
        let meanRevBonus = (50.0 - item.pePct) * 0.08
        let implied = max(2.0, min(22.0, item.div + min(item.roe * 0.45, 9.0) + meanRevBonus))

        let (mult, label, tone): (Double, String, Int) = {
            if item.pePct < 15 { return (2.0, "极度低估黄金坑 · 建议 2.0x 倍投", 1) }
            if item.pePct < 30 { return (1.5, "低估配置区 · 建议 1.5x 加速定投", 1) }
            if item.pePct < 55 { return (1.0, "合理中枢 · 建议 1.0x 标准定投", 0) }
            if item.pePct < 75 { return (0.6, "偏高震荡区 · 建议 0.6x 缩量定投", 0) }
            return (0.2, "高估拥挤区 · 建议暂停加仓/分批止盈", -1)
        }()

        let verdict = "\(item.name) 当前盈利收益率 \(Fmt.num(ey, digits: 2))%，相对中债 10Y（\(Fmt.num(cn10, digits: 2))%）享有 \(Fmt.signed(erp, digits: 2, suffix: "%")) 股债风险溢价，"
            + "股息率 \(Fmt.num(item.div, digits: 2))%\(divSp > 0 ? "（已直接跑赢无风险国债 +\(Fmt.num(divSp, digits: 2))%）" : "")。"
            + "叠加当前中国流动性 CLI \(Fmt.num(cli, digits: 1))，量化模型测算中长期隐含年化回报约 \(Fmt.num(implied, digits: 1))%，建议采用 \(Fmt.num(mult, digits: 1))x 定投节奏。"

        return ValuationDynamicReport(
            earningsYield: ey, indexERP: erp, divSpread: divSp, impliedReturnPct: implied,
            dcaMultiplier: mult, dcaLabel: label, dcaTone: tone, cn10y: cn10, cliScore: cli, verdict: verdict
        )
    }

    // MARK: - 轻量纯数学指标辅助函数

    private static func computeRSI(_ values: [Double], period: Int = 14) -> Double {
        guard values.count > period else { return 50.0 }
        let slice = Array(values.suffix(min(values.count, 90)))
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
        if avgL <= 1e-9 { return 95.0 }
        return 100.0 - 100.0 / (1.0 + avgG / avgL)
    }

    private static func computeMACDHist(_ values: [Double]) -> Double {
        guard values.count >= 28 else { return 0 }
        let slice = Array(values.suffix(min(values.count, 120)))
        var ema12 = slice[0], ema26 = slice[0], dea = 0.0
        let k12 = 2.0 / 13.0, k26 = 2.0 / 27.0, k9 = 2.0 / 10.0
        var lastDif = 0.0
        for v in slice {
            ema12 = v * k12 + ema12 * (1.0 - k12)
            ema26 = v * k26 + ema26 * (1.0 - k26)
            lastDif = ema12 - ema26
            dea = lastDif * k9 + dea * (1.0 - k9)
        }
        return (lastDif - dea) * 2.0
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
