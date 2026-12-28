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
    // v11.0 机构级深度增强字段（ATR动态止损 / 行业相对估值 / 杜邦现金流 / 盈利加速度 / 建议仓位）
    var stopLossPrice: Double = 0
    var volRatio5d: Double = 1.0
    var suggestedMaxPosPct: Int = 10
    var industryRelativeText: String? = nil
    var dupontCashflowText: String? = nil
    var profitAccelText: String? = nil
    var actionPlaybook: String = ""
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

struct QuantTechFactor: Identifiable, Hashable {
    let id: String
    let name: String
    let reading: String
    let score: Int      // 0...100
    let signal: String
    let tone: Int       // 1=多, 0=中, -1=空
}

/// 机构级自适应量化技术面诊断报告（ADX 状态机 + EMA 均线束 + MACD + Wilder RSI/KDJ + OBV/MFI + 线性回归 R² + 背离形态 + ATR 止损）
struct QuantTechDiagnosis {
    let score: Int
    let regimeLabel: String     // 强趋势多头 / 强趋势空头 / 震荡箱体 / 布林挤压变盘
    let signalTag: String
    let tone: Int               // 1 / 0 / -1
    let adx14: Double
    let plusDI: Double
    let minusDI: Double
    let rsi14: Double
    let mfi14: Double
    let macdHist: Double
    let atr14: Double
    let atrPct: Double
    let bollPctB: Double
    let bollSqueeze: Bool
    let regSlopePct: Double
    let regR2: Double
    let pivotSupport: Double
    let pivotResistance: Double
    let stopLossPrice: Double
    let divergenceAlert: String?
    let candlePattern: String?
    let factors: [QuantTechFactor]
    let playbook: String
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

    // MARK: 0. 机构级自适应多因子量化技术面诊断引擎（ADX 趋势/震荡状态机）
    static func computeInstitutionalTech(bars: [OHLCVBar], livePrice: Double? = nil) -> QuantTechDiagnosis? {
        guard bars.count >= 25 else { return nil }
        let px = (livePrice ?? 0) > 0 ? (livePrice ?? bars[bars.count - 1].close) : bars[bars.count - 1].close
        guard px > 0 else { return nil }

        let e5 = bars.emaSeries(period: 5).last ?? px
        let e10 = bars.emaSeries(period: 10).last ?? px
        let e20 = bars.emaSeries(period: 20).last ?? px
        let e60 = bars.emaSeries(period: 60).last ?? e20
        let e120 = bars.emaSeries(period: min(120, bars.count)).last ?? e60

        let (adx, pDI, mDI) = bars.adxSeries(period: 14)
        let atr = bars.atrValue(period: 14)
        let atrPct = (atr / px) * 100.0
        let rsi14 = bars.rsiSeries(period: 14).last?.value ?? 50.0
        let kdjLast = bars.kdjSeries(period: 9).last
        let macdList = bars.macdSeries()
        let macdCur = macdList.last
        let macdPrev = macdList.count >= 2 ? macdList[macdList.count - 2] : macdCur
        let macdHist = macdCur?.hist ?? 0
        let mfi14 = bars.mfiValue(period: 14)
        let obv = bars.obvTrendSlope(window: 20)
        let boll = bars.bollingerStats(window: 20, k: 2.0)
        let reg = bars.linearRegressionTrend(window: 20)
        let divAlert = bars.detectDivergence()
        let pattern = bars.detectCandlestickPattern()

        // 1) EMA 均线束排列评分
        var emaScore = 50
        if px > e5 { emaScore += 6 } else { emaScore -= 6 }
        if px > e20 { emaScore += 12 } else { emaScore -= 12 }
        if px > e60 { emaScore += 12 } else { emaScore -= 10 }
        if e5 > e10 && e10 > e20 { emaScore += 10 }
        else if e5 < e10 && e10 < e20 { emaScore -= 10 }
        if e20 > e60 && e60 >= e120 * 0.99 { emaScore += 8 }
        else if e20 < e60 && e60 < e120 { emaScore -= 8 }
        emaScore = min(max(emaScore, 8), 96)

        // 2) ADX 趋势状态识别 + 方向得分
        let isTrending = adx >= 25.0
        let isRanging = adx < 20.0
        var trendDirScore = 50
        if pDI > mDI {
            trendDirScore += Int(min(38.0, (pDI - mDI) * 1.4 + (isTrending ? 10.0 : 0.0)))
        } else {
            trendDirScore -= Int(min(38.0, (mDI - pDI) * 1.4 + (isTrending ? 10.0 : 0.0)))
        }
        if reg.rSquared >= 0.55 {
            trendDirScore += reg.slopePctPerDay > 0 ? 8 : -8
        }
        trendDirScore = min(max(trendDirScore, 8), 96)

        // 3) MACD 动量与加速得分
        var macdScore = 50
        if let cur = macdCur {
            if cur.dif > cur.dea { macdScore += 18 } else { macdScore -= 18 }
            if cur.dif > 0 { macdScore += 10 } else { macdScore -= 8 }
            if let prev = macdPrev {
                if cur.hist > prev.hist { macdScore += 12 } else { macdScore -= 10 }
                if cur.hist > 0 && prev.hist <= 0 { macdScore += 10 }
                if cur.hist < 0 && prev.hist >= 0 { macdScore -= 10 }
            }
        }
        macdScore = min(max(macdScore, 8), 96)

        // 4) 震荡指标均值回归得分（趋势市降权，震荡市主权）
        var oscScore = 50
        if isRanging {
            if rsi14 <= 32 { oscScore += 28 }
            else if rsi14 <= 42 { oscScore += 14 }
            else if rsi14 >= 72 { oscScore -= 26 }
            else if rsi14 >= 62 { oscScore -= 12 }
            if boll.percentB <= 0.15 { oscScore += 16 }
            else if boll.percentB >= 0.88 { oscScore -= 16 }
        } else {
            // 趋势市：RSI 50-72 属于健康强势，只有 >82 才警惕短线过热
            if rsi14 >= 50 && rsi14 <= 75 { oscScore += 14 }
            else if rsi14 > 82 { oscScore -= 12 }
            else if rsi14 < 30 { oscScore += 16 }
            else if rsi14 < 45 { oscScore -= 12 }
        }
        if let kdj = kdjLast {
            if kdj.j < 15 { oscScore += 8 }
            else if kdj.j > 95 && isRanging { oscScore -= 8 }
        }
        oscScore = min(max(oscScore, 8), 96)

        // 5) OBV + MFI 量价资金确认得分
        var volScore = 50
        if mfi14 >= 55 && mfi14 <= 80 { volScore += 14 }
        else if mfi14 <= 25 { volScore += 16 }
        else if mfi14 >= 85 { volScore -= 10 }
        else if mfi14 < 42 { volScore -= 12 }
        if obv.slopeNorm > 0.08 { volScore += 16 }
        else if obv.slopeNorm < -0.08 { volScore -= 16 }
        if !obv.confirmsPrice { volScore -= 8 }
        volScore = min(max(volScore, 10), 96)

        // 6) 背离与 K 线形态加成
        var structScore = 52
        if let d = divAlert {
            structScore += d.contains("底背离") ? 24 : -24
        }
        if let p = pattern {
            if p.contains("突破") || p.contains("看涨") || p.contains("锤子") { structScore += 16 }
            else if p.contains("看跌") || p.contains("流星") { structScore -= 16 }
        }
        structScore = min(max(structScore, 12), 96)

        // 自适应市场状态加权合成（核心机构算法！）
        let compositeRaw: Double
        if isTrending {
            compositeRaw = Double(emaScore) * 0.30 + Double(trendDirScore) * 0.25 + Double(macdScore) * 0.20 + Double(volScore) * 0.15 + Double(oscScore) * 0.05 + Double(structScore) * 0.05
        } else if isRanging {
            compositeRaw = Double(oscScore) * 0.32 + Double(structScore) * 0.20 + Double(volScore) * 0.18 + Double(emaScore) * 0.15 + Double(macdScore) * 0.15
        } else {
            compositeRaw = Double(emaScore) * 0.24 + Double(macdScore) * 0.22 + Double(trendDirScore) * 0.18 + Double(volScore) * 0.16 + Double(oscScore) * 0.12 + Double(structScore) * 0.08
        }
        let score = min(max(Int(compositeRaw.rounded()), 10), 96)

        let regimeLabel: String = {
            if boll.isSqueeze { return "布林收口变盘挤压" }
            if isTrending { return pDI >= mDI ? "强趋势多头 (ADX \(Fmt.num(adx, digits: 0)))" : "强趋势空头 (ADX \(Fmt.num(adx, digits: 0)))" }
            if isRanging { return "箱体震荡市 (ADX \(Fmt.num(adx, digits: 0)))" }
            return "趋势酝酿期 (ADX \(Fmt.num(adx, digits: 0)))"
        }()

        let (sigTag, tone): (String, Int) = {
            if score >= 74 { return ("机构多头共振", 1) }
            if score >= 60 { return ("趋势偏多占优", 1) }
            if score <= 30 { return ("空头破位防守", -1) }
            if score <= 42 { return ("弱势承压观察", -1) }
            return ("多空平衡震荡", 0)
        }()

        // Pivot 枢轴支撑/压力 + 2×ATR 动态止损
        let recent20 = bars.suffix(min(20, bars.count))
        let recent60 = bars.suffix(min(60, bars.count))
        let hi20 = recent20.map(\.high).max() ?? px * 1.05
        let lo20 = recent20.map(\.low).min() ?? px * 0.95
        let pivot = (hi20 + lo20 + px) / 3.0
        let pivotSup = min(lo20, max(px * 0.88, 2.0 * pivot - hi20))
        let pivotRes = max(recent60.map(\.high).max() ?? hi20, 2.0 * pivot - lo20)
        let stopLoss = max(px * 0.85, min(pivotSup * 0.99, px - 2.0 * atr))

        let factors: [QuantTechFactor] = [
            QuantTechFactor(id: "ema", name: "EMA 均线束", reading: px > e20 ? "站上EMA20" : "弱于EMA20", score: emaScore, signal: e5 > e20 && e20 > e60 ? "多头排列" : (e5 < e20 && e20 < e60 ? "空头排列" : "均线缠绕"), tone: emaScore >= 60 ? 1 : (emaScore <= 40 ? -1 : 0)),
            QuantTechFactor(id: "adx", name: "ADX 趋势强度", reading: "ADX \(Fmt.num(adx, digits: 1)) · R² \(Fmt.num(reg.rSquared, digits: 2))", score: trendDirScore, signal: pDI >= mDI ? "+DI主导" : "-DI主导", tone: trendDirScore >= 60 ? 1 : (trendDirScore <= 40 ? -1 : 0)),
            QuantTechFactor(id: "macd", name: "MACD 动量", reading: "柱 \(Fmt.signed(macdHist, digits: 2))", score: macdScore, signal: macdHist > 0 ? "多头红柱" : "空头绿柱", tone: macdScore >= 60 ? 1 : (macdScore <= 40 ? -1 : 0)),
            QuantTechFactor(id: "osc", name: "RSI / 布林%B", reading: "RSI \(Fmt.num(rsi14, digits: 1)) · %B \(Fmt.num(boll.percentB * 100, digits: 0))%", score: oscScore, signal: rsi14 <= 32 ? "超卖区" : (rsi14 >= 72 ? "偏热区" : "中性区"), tone: oscScore >= 60 ? 1 : (oscScore <= 40 ? -1 : 0)),
            QuantTechFactor(id: "vol", name: "OBV / MFI 量价", reading: "MFI \(Fmt.num(mfi14, digits: 0))", score: volScore, signal: obv.confirmsPrice ? "量价配合" : "量价背离", tone: volScore >= 60 ? 1 : (volScore <= 40 ? -1 : 0)),
            QuantTechFactor(id: "pat", name: "背离与形态", reading: divAlert ?? pattern ?? "常态结构", score: structScore, signal: structScore >= 65 ? "看涨共振" : (structScore <= 40 ? "顶部警惕" : "无异动"), tone: structScore >= 60 ? 1 : (structScore <= 42 ? -1 : 0))
        ]

        let playbook: String = {
            if boll.isSqueeze {
                return "布林带宽度收窄至 \(Fmt.num(boll.bandwidthPct, digits: 1))% 进入变盘临界，重点观察放量突破 \(Fmt.num(hi20, digits: 2)) 或跌破 \(Fmt.num(lo20, digits: 2)) 的方向选择。"
            }
            if isTrending && pDI > mDI && score >= 62 {
                return "强趋势多头市（ADX \(Fmt.num(adx, digits: 1))，R² \(Fmt.num(reg.rSquared, digits: 2))）：顺势持有为主，回踩 EMA20（\(Fmt.num(e20, digits: 2))）低吸，2×ATR 动态保护止损位 \(Fmt.num(stopLoss, digits: 2))。"
            }
            if isRanging {
                return "震荡箱体市（ADX \(Fmt.num(adx, digits: 1)) < 20）：切忌追涨杀跌，围绕支撑 \(Fmt.num(pivotSup, digits: 2)) 与压力 \(Fmt.num(pivotRes, digits: 2)) 高抛低吸，破 \(Fmt.num(stopLoss, digits: 2)) 防守。"
            }
            if score <= 40 {
                return "空头结构承压：等待放量重返 EMA20（\(Fmt.num(e20, digits: 2))）或底背离确认后再左侧试探，严控仓位防跌破 \(Fmt.num(stopLoss, digits: 2))。"
            }
            return "多空拉锯均衡：结合 2×ATR 止损位 \(Fmt.num(stopLoss, digits: 2)) 与支撑 \(Fmt.num(pivotSup, digits: 2)) 分批应对，上行压力关注 \(Fmt.num(pivotRes, digits: 2))。"
        }()

        return QuantTechDiagnosis(
            score: score, regimeLabel: regimeLabel, signalTag: sigTag, tone: tone,
            adx14: adx, plusDI: pDI, minusDI: mDI, rsi14: rsi14, mfi14: mfi14,
            macdHist: macdHist, atr14: atr, atrPct: atrPct,
            bollPctB: boll.percentB, bollSqueeze: boll.isSqueeze,
            regSlopePct: reg.slopePctPerDay, regR2: reg.rSquared,
            pivotSupport: pivotSup, pivotResistance: pivotRes, stopLossPrice: stopLoss,
            divergenceAlert: divAlert, candlePattern: pattern, factors: factors, playbook: playbook
        )
    }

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

        let instTech = computeInstitutionalTech(bars: bars, livePrice: px)
        var techScore = instTech?.score ?? 50
        if instTech == nil {
            if px > ma20 { techScore += 14 } else { techScore -= 12 }
            if px > ma60 { techScore += 12 } else { techScore -= 10 }
            if ma5 > ma20 && ma20 > ma60 { techScore += 10 }
            else if ma5 < ma20 && ma20 < ma60 { techScore -= 10 }
            if macdHist > 0 { techScore += 8 } else { techScore -= 6 }
            if rsi14 < 30 { techScore += 8 }
            else if rsi14 > 78 { techScore -= 8 }
            techScore = min(max(techScore, 10), 96)
        }

        let techDesc: String = {
            if let it = instTech {
                return "\(it.regimeLabel) · \(macdSignal) · MFI \(Fmt.num(it.mfi14, digits: 0))"
            }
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

        // 3) 基本面与行业相对估值 + 杜邦现金流 + 成长加速度动态演算
        let qf = isCNStock ? UniverseDB.shared.fetchQuantFactor(code: symbol) : nil
        let cfq = isCNStock ? UniverseDB.shared.fetchCashflowQuality(code: symbol) : nil
        let indName = profile?.industry ?? qf?.industry ?? ""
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

        // 综合六维加权评分
        let total = isCNStock
            ? Int((Double(techScore) * 0.20 + Double(flowScore) * 0.16 + Double(fundScore) * 0.22 + Double(growthScore) * 0.15 + Double(chipScore) * 0.13 + Double(safetyScore) * 0.14).rounded())
            : Int((Double(techScore) * 0.45 + Double(flowScore) * 0.20 + Double(fundScore) * 0.15 + Double(safetyScore) * 0.20).rounded())

        let (stance, tone): (String, Int) = {
            if total >= 76 { return ("六维共振强势", 1) }
            if total >= 63 { return ("景气偏多格局", 1) }
            if total >= 48 { return ("震荡均衡观察", 0) }
            if total >= 36 { return ("弱势谨慎防守", -1) }
            return ("高危回避区间", -1)
        }()

        // 14日 ATR 自适应动态止损位 & 建议仓位上限
        let atr14: Double = {
            let tail = Array(bars.suffix(min(15, bars.count)))
            guard tail.count >= 2 else { return px * 0.03 }
            var trs: [Double] = []
            for i in 1..<tail.count {
                let h = tail[i].high, l = tail[i].low, pc = tail[i - 1].close
                trs.append(max(h - l, max(abs(h - pc), abs(l - pc))))
            }
            return trs.isEmpty ? px * 0.03 : (trs.reduce(0, +) / Double(trs.count))
        }()
        let stopLoss = max(px * 0.85, min(support * 0.985, px - 2.0 * atr14))
        let volRatio = qf?.volRatio5d ?? 1.0
        let dangerCount = riskBadges.filter(\.isDanger).count
        let maxPos: Int = {
            if dangerCount >= 2 || total < 40 { return 0 }
            if total >= 75 && dangerCount == 0 { return 15 }
            if total >= 62 && dangerCount <= 1 { return 10 }
            return 5
        }()

        let playbook: String = {
            if dangerCount >= 2 || total < 40 {
                return "风控优先：触发 \(dangerCount) 项硬核排雷或综合评分偏弱，建议规避抄底，反弹至压力位 \(Fmt.num(resistance, digits: 2)) 逢高减仓。"
            }
            if px > ma20 && macdHist > 0 {
                return "右侧趋势跟踪：回踩 MA20（\(Fmt.num(ma20, digits: 2))）附近分批承接，以 \(Fmt.num(stopLoss, digits: 2))（ATR 动态防线）为保护止损，波段目标看前高 \(Fmt.num(resistance, digits: 2))；单股仓位上限 ≤\(maxPos)%。"
            }
            if rsi14 <= 34 {
                return "左侧超跌博弈：临近支撑带 \(Fmt.num(support, digits: 2)) 可小仓试探（≤\(maxPos)%），等待放量站回 MA20（\(Fmt.num(ma20, digits: 2))）再右侧加仓，跌破 \(Fmt.num(stopLoss, digits: 2)) 严格止损。"
            }
            return "箱体高抛低吸：区间下沿 \(Fmt.num(support, digits: 2)) 低吸、上沿 \(Fmt.num(resistance, digits: 2)) 分批兑现，严守 \(Fmt.num(stopLoss, digits: 2)) 风控线与 ≤\(maxPos)% 仓位纪律。"
        }()

        let verdict = "\(name) 实时六维量化综合 \(total)/100（\(stance)）。"
            + "技术面 \(px > ma20 ? "站稳" : "承压于") MA20（\(Fmt.num(ma20, digits: 2))），\(macdSignal)，5日量比 \(Fmt.num(volRatio, digits: 2))x；"
            + (isCNStock
               ? (dangerCount == 0 ? "质押/商誉/解禁/业绩四大排雷全绿通过，\(fundSummary)。" : "监测到 \(dangerCount) 项排雷预警，操作上严守 ATR 止损位 \(Fmt.num(stopLoss, digits: 2)) 并控制仓位。")
               : "跨资产流动性与波动率指标已实时纳入评估，建议结合宏观周期分批配置。")

        var dims = [
            AnalysisDimension(id: "tech", title: "趋势与量价动能", score: techScore, summary: techDesc),
            AnalysisDimension(id: "flow", title: "盘口与主力资金", score: flowScore, summary: flowSummary),
            AnalysisDimension(id: "fund", title: "盈利与行业估值", score: fundScore, summary: fundSummary)
        ]
        if isCNStock {
            dims.append(AnalysisDimension(id: "grow", title: "成长与盈利加速", score: growthScore, summary: growthSummary))
        }
        dims.append(AnalysisDimension(id: "chip", title: "筹码与机构抱团", score: chipScore, summary: chipSummary))
        dims.append(AnalysisDimension(id: "safe", title: "排雷与安全边际", score: safetyScore, summary: dangerCount == 0 ? "核心排雷项全绿通过" : "触发 \(dangerCount) 项风险提示"))

        return StockDynamicReport(
            totalScore: total, stance: stance, stanceTone: tone, dimensions: dims,
            supportPrice: support, resistancePrice: resistance, ma20: ma20, ma60: ma60,
            rsi14: rsi14, macdSignal: macdSignal, forwardPE: forwardPE, targetUpsidePct: targetUpsidePct,
            highlights: highlights, riskBadges: riskBadges, executiveVerdict: verdict,
            updatedTag: bars.last?.dateStr ?? "实时",
            stopLossPrice: stopLoss, volRatio5d: volRatio, suggestedMaxPosPct: maxPos,
            industryRelativeText: industryRelativeText, dupontCashflowText: dupontCashflowText,
            profitAccelText: profitAccelText, actionPlaybook: playbook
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
        let rsi14 = computeRSI(vals, period: 14)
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
