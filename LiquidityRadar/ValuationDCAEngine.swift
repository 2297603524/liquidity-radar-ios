import Foundation

// MARK: - 观潮机构级指数估值与智能定投引擎（核心回测与 XIRR 引擎；模型见 ValuationDCAModels.swift，估值分析见 ValuationDCAEngine+Valuation.swift）

enum ValuationDCAEngine {

    // MARK: 7. 专业级资金加权年化收益率（XIRR）求解器（区间扩展 + 二分法）

    /// cashFlows: [(日期间隔天数, 现金流金额)]，投入为负数，期末总资产/赎回为正数
    static func solveXIRR(cashFlows: [(days: Double, amount: Double)]) -> Double? {
        guard cashFlows.count >= 2 else { return nil }
        let hasNeg = cashFlows.contains { $0.amount < 0 }
        let hasPos = cashFlows.contains { $0.amount > 0 }
        guard hasNeg && hasPos, cashFlows.allSatisfy({ $0.days.isFinite && $0.amount.isFinite }),
              let origin = cashFlows.first(where: { $0.amount != 0 })?.days,
              cashFlows.contains(where: { $0.amount != 0 && $0.days != origin }) else { return nil }

        func npv(_ r: Double) -> Double {
            var sum = 0.0
            for cf in cashFlows {
                let t = (cf.days - origin) / 365.25
                sum += cf.amount / pow(1.0 + r, t)
            }
            return sum
        }

        var lo = -0.85, hi = 3.0
        var fLo = npv(lo), fHi = npv(hi)
        for _ in 0..<10 where fLo * fHi > 0 {
            lo = (1 + lo) / 2 - 1
            hi = hi * 2
            fLo = npv(lo)
            fHi = npv(hi)
        }
        guard fLo.isFinite, fHi.isFinite, fLo * fHi <= 0 else { return nil }

        var mid = 0.0
        for _ in 0..<56 {
            mid = (lo + hi) * 0.5
            let fMid = npv(mid)
            guard fMid.isFinite else { return nil }
            if fMid == 0 || hi - lo < 1e-10 { break }
            if fLo * fMid <= 0 {
                hi = mid
            } else {
                lo = mid
            }
        }
        return mid * 100.0
    }

    // MARK: 8. 任意起投日期滚动定投胜率矩阵（1年 / 2年 / 3年 / 5年真实历史分布）

    struct DCARollingHorizonStat: Identifiable {
        let months: Int
        let sampleCount: Int
        let winRatePct: Double
        let medianReturnPct: Double
        let medianXIRR: Double?
        let p25ReturnPct: Double
        let p75ReturnPct: Double
        let worstReturnPct: Double
        var id: Int { months }
        var label: String { "滚动 \(months / 12) 年" }
    }

    static func computeRollingWinRates(
        points: [(dateStr: String, date: Date, price: Double)],
        monthlyHorizons: [Int] = [12, 24, 36, 60]
    ) -> [DCARollingHorizonStat] {
        guard points.count >= 13, points.allSatisfy({ $0.price > 0 && $0.price.isFinite }) else { return [] }
        let n = points.count
        // 滚动区间不能跨缺失月份，收益计算复用倒数前缀和。
        var gaps = Array(repeating: 0, count: n)
        var priorMonth: Int?
        for i in points.indices {
            guard let month = PlanCalendar.period(points[i].dateStr, frequency: "每月") else { return [] }
            if let priorMonth { gaps[i] = gaps[i - 1] + (month == priorMonth + 1 ? 0 : 1) }
            priorMonth = month
        }
        var invPrefix = [Double](repeating: 0.0, count: n + 1)
        for i in 0..<n {
            invPrefix[i + 1] = invPrefix[i] + 1.0 / max(1e-6, points[i].price)
        }
        var out: [DCARollingHorizonStat] = []
        for h in monthlyHorizons {
            guard h > 0, n > h else { continue }
            var rets: [Double] = []
            rets.reserveCapacity(n - h)
            var xirrs: [Double] = []
            for start in 0..<(n - h) {
                let end = start + h
                let startDate = points[start].date
                let elapsed = points[end].date.timeIntervalSince(startDate) / 86400
                guard gaps[end] == gaps[start], elapsed > 0 else { continue }
                let finalValue = (invPrefix[end] - invPrefix[start]) * points[end].price
                rets.append((finalValue / Double(h) - 1) * 100)
                var flows: [(days: Double, amount: Double)] = []
                for j in start..<end {
                    flows.append((points[j].date.timeIntervalSince(startDate) / 86400, -1))
                }
                flows.append((elapsed, finalValue))
                if let rate = solveXIRR(cashFlows: flows) { xirrs.append(rate) }
            }
            rets.sort()
            xirrs.sort()
            guard !rets.isEmpty else { continue }
            let wins = rets.filter { $0 > 0 }.count
            func q(_ arr: [Double], _ p: Double) -> Double {
                let pos = Double(arr.count - 1) * p
                let lo = Int(floor(pos)), hi = Int(ceil(pos))
                return arr[lo] + (arr[hi] - arr[lo]) * (pos - Double(lo))
            }
            out.append(DCARollingHorizonStat(
                months: h,
                sampleCount: rets.count,
                winRatePct: Double(wins) / Double(rets.count) * 100.0,
                medianReturnPct: q(rets, 0.50),
                medianXIRR: xirrs.isEmpty ? nil : q(xirrs, 0.50),
                p25ReturnPct: q(rets, 0.25),
                p75ReturnPct: q(rets, 0.75),
                worstReturnPct: rets.first ?? 0.0
            ))
        }
        return out
    }

    // MARK: 9. 全 7 种定投策略无未来函数回测引擎（后台线程运行，含股息再投资与实盘费率）

    struct DCAStrategyPKRow: Identifiable {
        let modeId: Int
        let title: String
        let totalRet: Double
        let xirr: Double?
        let maxDD: Double
        let finalValue: Double
        let invested: Double
        let cashPool: Double
        let costAdvPct: Double
        var id: Int { modeId }
    }

    static func estimateAnnualDivYield(forCode code: String, eva: EvaPack?) -> Double {
        if let it = eva?.items.first(where: { $0.code.caseInsensitiveCompare(code) == .orderedSame }), it.div > 0 {
            return min(8.0, it.div)
        }
        return 1.8
    }

    struct ValuationObservation {
        let value: Double
        let rank: Double?
    }

    /// 按原始估值日期计算历史分位，再对齐成交样本。月度数据次月才可用，重复引用不增加样本数。
    /// 树状数组只加入当时可见的观测，7 个策略共享计算结果。并列值使用中秩。
    static func valuationHistory(_ history: [TimePoint], on dates: [String]) -> [ValuationObservation?] {
        let cal = FastCalendar.utcGregorian
        var unique: [String: Double] = [:]
        for point in history where point.dateStr.count == 7 || point.dateStr.count == 10 {
            let day = point.dateStr.count == 7 ? point.dateStr + "-01" : point.dateStr
            guard PlanCalendar.period(day, frequency: "每月") != nil else { continue }
            let key = point.dateStr.count == 7 ? point.dateStr + "-32" : point.dateStr
            unique[key] = point.value
        }
        let keys = unique.keys.sorted()
        let values = Set(unique.values.filter { $0.isFinite && $0 > 0 }).sorted()
        var positions: [Double: Int] = [:]
        for (i, value) in values.enumerated() { positions[value] = i + 1 }
        var tree = Array(repeating: 0, count: values.count + 1)
        func count(_ index: Int) -> Int {
            var i = index, sum = 0
            while i > 0 { sum += tree[i]; i &= i - 1 }
            return sum
        }
        var cursor = 0, total = 0
        var last: ValuationObservation?
        var validThrough = Date.distantPast
        return dates.map { day -> ValuationObservation? in
            while cursor < keys.count && keys[cursor] <= day {
                let key = keys[cursor]
                cursor += 1
                guard let value = unique[key], let position = positions[value] else { last = nil; continue }
                var i = position
                while i < tree.count { tree[i] += 1; i += i & (-i) }
                total += 1
                let rank = 50.0 * Double(count(position - 1) + count(position)) / Double(total)
                last = ValuationObservation(value: value, rank: total >= 6 ? rank : nil)
                let monthly = key.hasSuffix("-32")
                let stamp = DateParse.parse(monthly ? String(key.prefix(7)) + "-01" : key)
                let monthEnd = monthly ? (cal.range(of: .day, in: .month, for: stamp)?.count ?? 28) - 1 : 0
                validThrough = stamp.addingTimeInterval(Double(45 + monthEnd) * 86400)
            }
            return last != nil && DateParse.parse(day) <= validThrough ? last : nil
        }
    }

    static func computeDCARun(
        fullPoints: [(dateStr: String, date: Date, price: Double)],
        allPEHistory: [ValuationObservation?],
        allPBHistory: [ValuationObservation?],
        startIndex: Int,
        modeId: Int,
        periodsPerYear: Double,
        perPeriodAmount: Double,
        lowMultiplier: Double,
        takeProfitPct: Double,
        targetProfitPct: Double = 25.0,
        includeDividend: Bool,
        annualDivYieldPct: Double,
        feeRate: Double,
        isMonthlyFreq: Bool,
        isBiweeklyFreq: Bool
    ) -> (
        normalInvested: Double, normalValue: Double, normalRet: Double, normalXIRR: Double?, normalMaxDD: Double, normalWinRate: Double,
        smartInvested: Double, smartValue: Double, smartCashPool: Double, smartRet: Double, smartXIRR: Double?, smartMaxDD: Double, smartWinRate: Double,
        lumpSumRet: Double, lumpSumMaxDD: Double, costAdvPct: Double,
        lowInv: Double, midInv: Double, highInv: Double, tpEvents: Int,
        valuationPeriods: Int, priceFallbackPeriods: Int, warmupPeriods: Int,
        cNorm: [TimePoint], cSmart: [TimePoint], cLump: [TimePoint], yearlyRows: [DCAYearRow],
        priceCurve: [TimePoint], normCostCurve: [TimePoint], smartCostCurve: [TimePoint],
        maxFloatingLossYuan: Double, maxUnderwaterPeriods: Int, peakPeriodAmount: Double, peakYearAmount: Double, smartSharpe: Double?
    )? {
        guard fullPoints.indices.contains(startIndex), (0...6).contains(modeId),
              periodsPerYear.isFinite, (1...366).contains(periodsPerYear), perPeriodAmount.isFinite,
              perPeriodAmount > 0, (0..<1).contains(feeRate),
              (0...100).contains(annualDivYieldPct), lowMultiplier.isFinite, lowMultiplier > 0,
              takeProfitPct.isFinite, targetProfitPct.isFinite,
              fullPoints.allSatisfy({ $0.price.isFinite && $0.price > 0 }),
              fullPoints.indices.dropFirst().allSatisfy({ fullPoints[$0].date > fullPoints[$0-1].date }) else { return nil }
        let activeCount = fullPoints.count - startIndex
        guard activeCount >= 6 else { return nil }
        let allPrices = fullPoints.map(\.price)

        var normShares = 0.0, normInv = 0.0
        var smartShares = 0.0, smartInv = 0.0, smartCash = 0.0
        var normUnits = 0.0, normUnitNav = 1.0
        var smartUnits = 0.0, smartUnitNav = 1.0
        var valuationPeriods = 0, priceFallbackPeriods = 0, warmupPeriods = 0
        var lowInv = 0.0, midInv = 0.0, highInv = 0.0
        var tpEvents = 0
        var normWins = 0, smartWins = 0
        var normPeakNav = 1.0, normMaxDD = 0.0
        var smartPeakNav = 1.0, smartMaxDD = 0.0
        var lumpPeakNav = 1.0, lumpMaxDD = 0.0
        var maxFloatingLossYuan = 0.0
        var curUnderwaterPeriods = 0, maxUnderwaterPeriods = 0
        var peakPeriodAmount = 0.0, peakYearAmount = 0.0, recentContributions = 0.0
        var firstRecentFlow = 0
        var cycleBasis = 0.0, smartBookCost = 0.0
        var investedPeriods = 0
        var smartPeriodNavRets: [Double] = []
        var prevSmartUnitNav = 1.0
        var normCF: [(days: Double, amount: Double)] = []
        var smartCF: [(days: Double, amount: Double)] = []
        var cNorm: [TimePoint] = [], cSmart: [TimePoint] = [], cLump: [TimePoint] = []
        var cPrice: [TimePoint] = [], cNormCost: [TimePoint] = [], cSmartCost: [TimePoint] = []
        var byYear: [String: (normInv: Double, normVal: Double, smartInv: Double, smartVal: Double, tempSum: Double, tempCnt: Int, cash: Double)] = [:]

        let startDate = fullPoints[startIndex].date
        let startPrice = max(0.0001, fullPoints[startIndex].price)
        var previousDays = 0.0
        let maWindow = max(12, Int(round(periodsPerYear)))
        let divRate = includeDividend ? (annualDivYieldPct / 100.0) : 0.0
        let feeMult = max(0.0, 1.0 - feeRate)

        for globalIdx in startIndex..<fullPoints.count {
            let pt = fullPoints[globalIdx]
            let px = pt.price
            let daysSinceStart = max(0.0, pt.date.timeIntervalSince(startDate) / 86400.0)
            let dtDays = max(0.0, daysSinceStart - previousDays)

            // 仅用上一采样日及更早的信号，避免同一收盘价同时产生信号和成交。
            let signal = max(0, globalIdx - 1)
            let signalPx = allPrices[signal]
            let tempPct: Double
            let pe = globalIdx > 0 && signal < allPEHistory.count ? allPEHistory[signal] : nil
            let pb = globalIdx > 0 && signal < allPBHistory.count ? allPBHistory[signal] : nil
            let peVal = pe?.value ?? 0
            if let pePct = pe?.rank {
                valuationPeriods += 1
                tempPct = 0.65 * pePct + 0.35 * (pb?.rank ?? pePct)
            } else if let pbPct = pb?.rank {
                valuationPeriods += 1
                tempPct = pbPct
            } else {
                let winStart = max(0, signal - maWindow * 3 + 1)
                var score = 0.0
                let len = signal - winStart + 1
                for k in winStart...signal {
                    if allPrices[k] < signalPx { score += 1 }
                    else if allPrices[k] == signalPx { score += 0.5 }
                }
                if len < 6 {
                    warmupPeriods += 1
                    tempPct = 50
                } else {
                    priceFallbackPeriods += 1
                    tempPct = score / Double(len) * 100.0
                }
            }

            let signalShares = smartShares
            // 2) 可选股息再投资，决策只使用上一期份额
            // 未投入现金按零收益处理
            if divRate > 0 && dtDays > 0 {
                let g = pow(1.0 + divRate, dtDays / 365.0)
                if normShares > 0 { normShares *= g }
                if smartShares > 0 { smartShares *= g }
            }
            previousDays = daysSinceStart
            if normUnits > 0 { normUnitNav = (normShares * px) / normUnits }
            if smartUnits > 0 { smartUnitNav = (smartShares * px + smartCash) / smartUnits }

            // 3) 普通等额定投
            normInv += perPeriodAmount
            normShares += (perPeriodAmount * feeMult) / px
            normUnits += perPeriodAmount / max(normUnitNav, 1e-6)
            normCF.append((daysSinceStart, -perPeriodAmount))

            // 4) 7 大机构智能定投策略决策
            let stepIdx = globalIdx - startIndex
            var mult = 1.0
            switch modeId {
            case 0: // 估值温度倍投
                if tempPct < 15 { mult = lowMultiplier }
                else if tempPct < 30 { mult = (1.0 + lowMultiplier) * 0.5 }
                else if tempPct < 70 { mult = 1.0 }
                else if tempPct < 80 { mult = 0.4 }
                else { mult = 0.0 }
            case 1: // 倍投 + 止盈轮动
                if tempPct < 15 { mult = lowMultiplier }
                else if tempPct < 30 { mult = (1.0 + lowMultiplier) * 0.5 }
                else if tempPct < 65 { mult = 1.0 }
                else if tempPct < takeProfitPct { mult = 0.35 }
                else {
                    mult = 0.0
                    let redeemRatio = isMonthlyFreq ? 0.20 : (isBiweeklyFreq ? 0.12 : 0.06)
                    if smartShares > 0 {
                        let rs = smartShares * redeemRatio
                        smartBookCost *= max(0, 1 - rs / smartShares)
                        smartShares -= rs
                        smartCash += rs * px * feeMult
                        tpEvents += 1
                    }
                }
                if tempPct < 35 && smartCash > 100 {
                    let redeploy = smartCash * (isMonthlyFreq ? 0.35 : 0.18)
                    smartCash -= redeploy
                    smartBookCost += redeploy
                    cycleBasis += redeploy
                    smartShares += (redeploy * feeMult) / px
                }
            case 2: // 格雷厄姆盈利收益率法
                if globalIdx > 0 && peVal > 0 {
                    let ey = 100.0 / peVal
                    if ey >= 10.0 { mult = lowMultiplier }
                    else if ey >= 8.0 { mult = 1.25 }
                    else if ey >= 6.4 { mult = 0.75 }
                    else {
                        mult = 0.0
                        if smartShares > 0 {
                            let rs = smartShares * (isMonthlyFreq ? 0.15 : 0.05)
                            smartBookCost *= max(0, 1 - rs / smartShares)
                            smartShares -= rs
                            smartCash += rs * px * feeMult
                            tpEvents += 1
                        }
                    }
                } else {
                    if tempPct < 25 { mult = lowMultiplier }
                    else if tempPct < 60 { mult = 1.0 }
                    else if tempPct < 80 { mult = 0.5 }
                    else { mult = 0.0 }
                }
            case 3: // 估值 × 年线双核
                let maStart = max(0, signal - maWindow + 1)
                var maSum = 0.0
                for k in maStart...signal { maSum += allPrices[k] }
                let maVal = maSum / Double(max(1, signal - maStart + 1))
                let devPct = maVal > 0 ? ((signalPx / maVal - 1.0) * 100.0) : 0
                if tempPct < 30 {
                    mult = lowMultiplier + (devPct <= -8.0 ? 0.5 : 0.0)
                } else if tempPct < 70 {
                    mult = devPct <= -10.0 ? 1.3 : 1.0
                } else {
                    mult = devPct >= 20.0 ? 0.0 : 0.35
                }
            case 4: // 价值平均法 (Value Averaging)
                let rate = pow(1.08, 1.0 / periodsPerYear) - 1
                let targetVal = perPeriodAmount * (pow(1 + rate, Double(stepIdx + 1)) - 1) / rate
                let gap = targetVal - signalShares * signalPx
                let maxCap = perPeriodAmount * lowMultiplier
                if gap >= 0 {
                    mult = min(maxCap, gap) / perPeriodAmount
                } else if gap < -perPeriodAmount * 0.5 && smartShares > 0 {
                    mult = 0.0
                    let rs = min(signalShares * 0.25, -gap * 0.45 / signalPx)
                    let trimAmt = rs * px
                    smartBookCost *= max(0, 1 - rs / smartShares)
                    smartShares -= rs
                    smartCash += trimAmt * feeMult
                    tpEvents += 1
                } else {
                    mult = 0.0
                }
            case 6: // 目标收益止盈循环（Target Profit Reset）
                let curHoldRet = cycleBasis > 0 ? ((signalShares * signalPx / cycleBasis - 1.0) * 100.0) : 0.0
                let cashBeforeSale = smartCash
                if smartShares > 0 && stepIdx >= 6 && curHoldRet >= max(10.0, targetProfitPct) && signalShares * signalPx > perPeriodAmount * 3 {
                    let rs = smartShares * 0.80
                    smartBookCost *= max(0, 1 - rs / smartShares)
                    smartShares -= rs
                    cycleBasis = smartShares * px
                    smartCash += rs * px * feeMult
                    tpEvents += 1
                    mult = tempPct < 35 ? 1.2 : 0.5
                } else if tempPct < 25 {
                    mult = lowMultiplier
                } else if tempPct < 65 {
                    mult = 1.0
                } else {
                    mult = 0.6
                }
                if tempPct < 30 && cashBeforeSale > perPeriodAmount * 2 {
                    let redeploy = cashBeforeSale * (isMonthlyFreq ? 0.25 : 0.12)
                    smartCash -= redeploy
                    smartBookCost += redeploy
                    cycleBasis += redeploy
                    smartShares += (redeploy * feeMult) / px
                }
            default: // 5: 回撤阶梯微笑补仓（无PE依赖，适合所有标的）
                let winStart = max(0, signal - maWindow * 2 + 1)
                var peakP = signalPx
                for k in winStart...signal where allPrices[k] > peakP { peakP = allPrices[k] }
                let dd = peakP > 0 ? ((signalPx / peakP - 1.0) * 100.0) : 0.0
                if dd <= -28.0 { mult = lowMultiplier }
                else if dd <= -18.0 { mult = (1.0 + lowMultiplier) * 0.5 }
                else if dd <= -8.0 { mult = 1.15 }
                else if dd >= -2.0 && tempPct >= 75 { mult = 0.3 }
                else { mult = 1.0 }
            }

            let amt = max(0.0, perPeriodAmount * mult)
            if amt > peakPeriodAmount { peakPeriodAmount = amt }
            if amt > 0 {
                smartInv += amt
                smartBookCost += amt
                cycleBasis += amt
                smartShares += (amt * feeMult) / px
                smartUnits += amt / max(smartUnitNav, 1e-6)
                smartCF.append((daysSinceStart, -amt))
                recentContributions += amt
                while firstRecentFlow < smartCF.count && daysSinceStart - smartCF[firstRecentFlow].days >= 365 {
                    recentContributions += smartCF[firstRecentFlow].amount
                    firstRecentFlow += 1
                }
                peakYearAmount = max(peakYearAmount, recentContributions)
                if tempPct < 30 { lowInv += amt }
                else if tempPct < 70 { midInv += amt }
                else { highInv += amt }
            }

            let nVal = normShares * px
            let sVal = smartShares * px + smartCash
            let nRet = normInv > 0 ? (nVal / normInv - 1.0) * 100.0 : 0
            let sRet = smartInv > 0 ? (sVal / smartInv - 1.0) * 100.0 : 0
            let divFactor = divRate > 0 ? pow(1.0 + divRate, daysSinceStart / 365.0) : 1.0
            let lRet = ((px * divFactor * feeMult) / startPrice - 1.0) * 100.0
            if nRet > 0 { normWins += 1 }
            if smartInv > 0 { investedPeriods += 1 }
            if sRet > 0 { smartWins += 1 }

            let floatDiffYuan = sVal - smartInv
            if floatDiffYuan < maxFloatingLossYuan { maxFloatingLossYuan = floatDiffYuan }
            if floatDiffYuan < 0 {
                curUnderwaterPeriods += 1
                if curUnderwaterPeriods > maxUnderwaterPeriods { maxUnderwaterPeriods = curUnderwaterPeriods }
            } else {
                curUnderwaterPeriods = 0
            }

            let nNav = normUnits > 0 ? (nVal / normUnits) : 1.0
            let sNav = smartUnits > 0 ? (sVal / smartUnits) : 1.0
            if stepIdx > 0 && smartUnits > 0 && prevSmartUnitNav > 1e-6 {
                smartPeriodNavRets.append(sNav / prevSmartUnitNav - 1.0)
            }
            prevSmartUnitNav = sNav
            let lNav = (px * divFactor * feeMult) / startPrice
            if nNav > normPeakNav { normPeakNav = nNav }
            if sNav > smartPeakNav { smartPeakNav = sNav }
            if lNav > lumpPeakNav { lumpPeakNav = lNav }
            if normPeakNav > 0 { normMaxDD = min(normMaxDD, (nNav / normPeakNav - 1.0) * 100.0) }
            if smartPeakNav > 0 { smartMaxDD = min(smartMaxDD, (sNav / smartPeakNav - 1.0) * 100.0) }
            if lumpPeakNav > 0 { lumpMaxDD = min(lumpMaxDD, (lNav / lumpPeakNav - 1.0) * 100.0) }

            cNorm.append(TimePoint(dateStr: pt.dateStr, value: (nRet * 10).rounded() / 10))
            cSmart.append(TimePoint(dateStr: pt.dateStr, value: (sRet * 10).rounded() / 10))
            cLump.append(TimePoint(dateStr: pt.dateStr, value: (lRet * 10).rounded() / 10))

            // 真实微笑曲线：归一化市价 vs 普通定投持仓均价 vs 智能定投持仓均价（以起投价为 100）
            let normCostPx = normShares > 0 ? (normInv / normShares) : px
            let smartCostPx = smartShares > 0 ? max(0.0001, smartBookCost / smartShares) : px
            cPrice.append(TimePoint(dateStr: pt.dateStr, value: (px / startPrice * 1000.0).rounded() / 10.0))
            cNormCost.append(TimePoint(dateStr: pt.dateStr, value: (normCostPx / startPrice * 1000.0).rounded() / 10.0))
            cSmartCost.append(TimePoint(dateStr: pt.dateStr, value: (smartCostPx / startPrice * 1000.0).rounded() / 10.0))

            let yr = String(pt.dateStr.prefix(4))
            let prev = byYear[yr]
            byYear[yr] = (normInv, nVal, smartInv, sVal, (prev?.tempSum ?? 0) + tempPct, (prev?.tempCnt ?? 0) + 1, smartCash)
        }

        guard normInv > 0, smartInv > 0, let lastPt = fullPoints.last else { return nil }
        let finalDays = lastPt.date.timeIntervalSince(startDate) / 86400.0
        let nValFinal = normShares * lastPt.price
        let sValFinal = smartShares * lastPt.price + smartCash
        normCF.append((finalDays, nValFinal))
        smartCF.append((finalDays, sValFinal))

        let normAvgCost = normShares > 0 ? (normInv / normShares) : lastPt.price
        let smartAvgCost = smartShares > 0 ? (smartBookCost / smartShares) : lastPt.price
        let costAdv = normAvgCost > 0 ? ((1.0 - smartAvgCost / normAvgCost) * 100.0) : 0

        let smartSharpe: Double? = {
            guard smartPeriodNavRets.count >= 6 else { return nil }
            let rfP = 0.02 / periodsPerYear
            let meanR = smartPeriodNavRets.reduce(0, +) / Double(smartPeriodNavRets.count)
            let varR = smartPeriodNavRets.reduce(0.0) { $0 + ($1 - meanR) * ($1 - meanR) } / Double(smartPeriodNavRets.count)
            let sd = sqrt(varR)
            return sd > 1e-8 ? ((meanR - rfP) / sd) * sqrt(periodsPerYear) : nil
        }()

        let yearlyList = byYear.keys.sorted().compactMap { yr -> DCAYearRow? in
            guard let v = byYear[yr] else { return nil }
            return DCAYearRow(
                id: yr, year: yr,
                normInv: v.normInv, normVal: v.normVal,
                smartInv: v.smartInv, smartVal: v.smartVal,
                avgTempPct: v.tempCnt > 0 ? (v.tempSum / Double(v.tempCnt)) : 50.0,
                realizedCash: v.cash
            )
        }
        let finalDivFactor = divRate > 0 ? pow(1.0 + divRate, finalDays / 365.0) : 1.0

        return (
            normInv, nValFinal, (nValFinal / normInv - 1.0) * 100.0, solveXIRR(cashFlows: normCF), normMaxDD, Double(normWins) / Double(activeCount) * 100.0,
            smartInv, sValFinal, smartCash, (sValFinal / smartInv - 1.0) * 100.0, solveXIRR(cashFlows: smartCF), smartMaxDD, Double(smartWins) / Double(max(1, investedPeriods)) * 100.0,
            ((lastPt.price * finalDivFactor * feeMult) / startPrice - 1.0) * 100.0, lumpMaxDD, costAdv,
            lowInv, midInv, highInv, tpEvents, valuationPeriods, priceFallbackPeriods, warmupPeriods,
            cNorm.renderSampled(maxPoints: 180), cSmart.renderSampled(maxPoints: 180), cLump.renderSampled(maxPoints: 180), yearlyList,
            cPrice.renderSampled(maxPoints: 160), cNormCost.renderSampled(maxPoints: 160), cSmartCost.renderSampled(maxPoints: 160),
            maxFloatingLossYuan, maxUnderwaterPeriods, peakPeriodAmount, peakYearAmount, smartSharpe
        )
    }

    // MARK: 10. 多指数四象限组合联合定投回测引擎（支持年度动态再平衡 vs 单宽基基准对比）

    struct PortfolioDCALegSummary: Identifiable {
        let code: String
        let name: String
        let targetWeightPct: Double
        let endWeightPct: Double
        let finalValue: Double
        let investedShare: Double
        var id: String { code }
    }

    struct PortfolioDCAResult {
        let periods: Int
        let dateRangeText: String
        let invested: Double
        let finalValue: Double
        let totalRet: Double
        let xirr: Double?
        let maxDD: Double
        let sharpe: Double?
        let benchRet: Double
        let benchXIRR: Double?
        let benchMaxDD: Double
        let ddReductionPct: Double
        let rebalanceCount: Int
        let curvePort: [TimePoint]
        let curveBench: [TimePoint]
        let legSummaries: [PortfolioDCALegSummary]
    }

    static func computePortfolioDCARun(
        legs: [(code: String, name: String, weight: Double, divYieldPct: Double, points: [(dateStr: String, date: Date, price: Double)])],
        perPeriodAmount: Double,
        rebalanceAnnual: Bool,
        includeDividend: Bool,
        feeRate: Double
    ) -> PortfolioDCAResult? {
        let validLegs = legs.filter { $0.weight > 0.001 && $0.points.count >= 12 }
        guard validLegs.count >= 2, validLegs.count == legs.count, perPeriodAmount > 0, (0..<1).contains(feeRate) else { return nil }
        let wSum = validLegs.map(\.weight).reduce(0, +)
        guard wSum > 0, wSum.isFinite, perPeriodAmount.isFinite,
              validLegs.allSatisfy({ (0...100).contains($0.divYieldPct) }) else { return nil }
        let normW = validLegs.map { $0.weight / wSum }

        // 按年月 YYYY-MM 对齐公共交易月份
        var legMaps: [[String: (dateStr: String, date: Date, price: Double)]] = []
        var commonYMs: Set<String>? = nil
        for leg in validLegs {
            var mp: [String: (String, Date, Double)] = [:]
            for pt in leg.points where pt.price > 0 && pt.price.isFinite {
                guard PlanCalendar.period(pt.dateStr, frequency: "每月") != nil else { continue }
                let ym = String(pt.dateStr.prefix(7))
                if let prior = mp[ym], prior.1 >= pt.date { continue }
                mp[ym] = pt
            }
            legMaps.append(mp)
            let ks = Set(mp.keys)
            commonYMs = commonYMs.map { $0.intersection(ks) } ?? ks
        }
        guard let ymSet = commonYMs, ymSet.count >= 12 else { return nil }
        // 仅使用截至最后共同月份的连续数据，避免把缺失的数月算作一期收益。
        var suffix: [String] = []
        var next: Int?
        for ym in ymSet.sorted().reversed() {
            guard let month = PlanCalendar.period(ym + "-01", frequency: "每月") else { return nil }
            if let next, next != month + 1 { break }
            suffix.append(ym)
            next = month
        }
        guard suffix.count >= 12 else { return nil }
        let sortedYMs = Array(suffix.reversed())
        guard let firstYM = sortedYMs.first, let startPt0 = legMaps[0][firstYM] else { return nil }

        let k = validLegs.count
        var shares = Array(repeating: 0.0, count: k)
        var benchShares = 0.0
        var invested = 0.0
        var portUnits = 0.0, portUnitNav = 1.0
        var benchUnits = 0.0, benchUnitNav = 1.0
        var portPeak = 1.0, portMaxDD = 0.0
        var benchPeak = 1.0, benchMaxDD = 0.0
        var prevDays = 0.0
        var rebalanceCount = 0
        var portCF: [(days: Double, amount: Double)] = []
        var benchCF: [(days: Double, amount: Double)] = []
        var cPort: [TimePoint] = []
        var cBench: [TimePoint] = []
        var periodNavRets: [Double] = []
        var prevPortNav = 1.0
        let feeMult = max(0.0, 1.0 - feeRate)

        for (idx, ym) in sortedYMs.enumerated() {
            guard let refPt = legMaps[0][ym] else { return nil }
            let days = max(0.0, refPt.date.timeIntervalSince(startPt0.date) / 86400.0)
            let dtDays = max(0.0, days - prevDays)
            prevDays = days

            // 股息再投资滚存
            if includeDividend && dtDays > 0 {
                for j in 0..<k where shares[j] > 0 {
                    shares[j] *= pow(1.0 + max(0, validLegs[j].divYieldPct) / 100.0, dtDays / 365.0)
                }
                if benchShares > 0 {
                    benchShares *= pow(1.0 + max(0, validLegs[0].divYieldPct) / 100.0, dtDays / 365.0)
                }
            }

            // 估值现有资产
            var curVals = Array(repeating: 0.0, count: k)
            var totalVal = 0.0
            for j in 0..<k {
                let px = legMaps[j][ym]?.price ?? 0
                curVals[j] = shares[j] * px
                totalVal += curVals[j]
            }
            if portUnits > 0 { portUnitNav = totalVal / portUnits }
            let benchPx = refPt.price
            if benchUnits > 0 { benchUnitNav = (benchShares * benchPx) / benchUnits }

            // 每月新投入按目标权重分配
            invested += perPeriodAmount
            for j in 0..<k {
                if let px = legMaps[j][ym]?.price, px > 0 {
                    let legAmt = perPeriodAmount * normW[j]
                    shares[j] += (legAmt * feeMult) / px
                    curVals[j] = shares[j] * px
                }
            }
            portUnits += perPeriodAmount / max(portUnitNav, 1e-6)
            benchShares += (perPeriodAmount * feeMult) / benchPx
            benchUnits += perPeriodAmount / max(benchUnitNav, 1e-6)
            portCF.append((days, -perPeriodAmount))
            benchCF.append((days, -perPeriodAmount))

            // 年度自动再平衡（每年第 12 期检查偏离，恢复目标权重）
            if rebalanceAnnual && (idx + 1) % 12 == 0,
               let targets = PlanCalendar.rebalance(curVals, weights: normW, fee: feeRate) {
                for j in 0..<k {
                    guard let px = legMaps[j][ym]?.price, px > 0 else { return nil }
                    shares[j] = targets[j] / px
                }
                rebalanceCount += 1
            }

            var endTot = 0.0
            for j in 0..<k { endTot += shares[j] * (legMaps[j][ym]?.price ?? 0) }
            let endBench = benchShares * benchPx
            let pRet = invested > 0 ? (endTot / invested - 1.0) * 100.0 : 0.0
            let bRet = invested > 0 ? (endBench / invested - 1.0) * 100.0 : 0.0
            let pNav = portUnits > 0 ? (endTot / portUnits) : 1.0
            let bNav = benchUnits > 0 ? (endBench / benchUnits) : 1.0
            if idx > 0 && prevPortNav > 1e-6 { periodNavRets.append(pNav / prevPortNav - 1.0) }
            prevPortNav = pNav
            if pNav > portPeak { portPeak = pNav }
            if bNav > benchPeak { benchPeak = bNav }
            portMaxDD = min(portMaxDD, (pNav / portPeak - 1.0) * 100.0)
            benchMaxDD = min(benchMaxDD, (bNav / benchPeak - 1.0) * 100.0)

            cPort.append(TimePoint(dateStr: refPt.dateStr, value: (pRet * 10).rounded() / 10))
            cBench.append(TimePoint(dateStr: refPt.dateStr, value: (bRet * 10).rounded() / 10))
        }

        guard let lastYM = sortedYMs.last, let lastRef = legMaps[0][lastYM], invested > 0 else { return nil }
        let finalDays = lastRef.date.timeIntervalSince(startPt0.date) / 86400.0
        var finalLegVals: [Double] = []
        var finalTotal = 0.0
        for j in 0..<k {
            let v = shares[j] * (legMaps[j][lastYM]?.price ?? 0)
            finalLegVals.append(v)
            finalTotal += v
        }
        let finalBench = benchShares * lastRef.price
        portCF.append((finalDays, finalTotal))
        benchCF.append((finalDays, finalBench))

        let sharpe: Double? = {
            guard periodNavRets.count >= 6 else { return nil }
            let rfM = 0.02 / 12.0
            let meanR = periodNavRets.reduce(0, +) / Double(periodNavRets.count)
            let varR = periodNavRets.reduce(0.0) { $0 + ($1 - meanR) * ($1 - meanR) } / Double(periodNavRets.count)
            let sd = sqrt(varR)
            return sd > 1e-8 ? ((meanR - rfM) / sd) * sqrt(12.0) : nil
        }()

        let summaries: [PortfolioDCALegSummary] = (0..<k).map { j in
            PortfolioDCALegSummary(
                code: validLegs[j].code,
                name: validLegs[j].name,
                targetWeightPct: normW[j] * 100.0,
                endWeightPct: finalTotal > 0 ? (finalLegVals[j] / finalTotal * 100.0) : 0.0,
                finalValue: finalLegVals[j],
                investedShare: invested * normW[j]
            )
        }
        let firstDate = startPt0.dateStr
        let lastDate = lastRef.dateStr
        return PortfolioDCAResult(
            periods: sortedYMs.count,
            dateRangeText: "\(firstDate) → \(lastDate)",
            invested: invested,
            finalValue: finalTotal,
            totalRet: (finalTotal / invested - 1.0) * 100.0,
            xirr: solveXIRR(cashFlows: portCF),
            maxDD: portMaxDD,
            sharpe: sharpe,
            benchRet: (finalBench / invested - 1.0) * 100.0,
            benchXIRR: solveXIRR(cashFlows: benchCF),
            benchMaxDD: benchMaxDD,
            ddReductionPct: abs(benchMaxDD) - abs(portMaxDD),
            rebalanceCount: rebalanceCount,
            curvePort: cPort.renderSampled(maxPoints: 180),
            curveBench: cBench.renderSampled(maxPoints: 180),
            legSummaries: summaries
        )
    }
}
