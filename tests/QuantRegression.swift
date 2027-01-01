import Foundation

private func verifyLedgerCash() {
    let start = "2024-02-28", payday = "2024-02-29"
    precondition(LedgerCashEntry.amount("0.01") == 1)
    precondition(LedgerCashEntry.amount("1234.50") == 123450)
    for invalid in ["-5", "1.999", "1e3", "nan", "0", "1,00", "1000000000001"] {
        precondition(LedgerCashEntry.amount(invalid) == nil)
    }
    precondition(!LedgerCashEntry.validDay("2025-02-29"))
    precondition(LedgerCashEntry.settlement(isBuy: true, shares: 1, price: 1.005, rate: 1, fee: 0) == -101)
    precondition(LedgerCashEntry.settlement(isBuy: true, shares: 10, price: 5, rate: 7.2, fee: 2) == -36200)
    precondition(LedgerCashEntry.settlement(isBuy: false, shares: 5, price: 10, rate: 7.2, fee: 1) == 35900)
    precondition(LedgerCashEntry.settlement(isBuy: false, shares: 1, price: 1, rate: 1, fee: 2) == nil)
    var book = LedgerAccount()
    let deposit = LedgerCashEntry(kind: .deposit, day: start, cents: 100000)
    let buy = LedgerCashEntry(kind: .buy, day: start, cents: -36200, symbol: "X")
    let dividend = LedgerCashEntry(kind: .dividend, day: payday, cents: 550, symbol: "sh600519")
    precondition(book.problem(with: buy, today: start) != nil)
    book.entries = [deposit, buy, dividend]
    let early = book.summary(on: start)
    precondition(early.cash == 63800 && early.pending == 550 && early.paid == 0 && early.nextDay == payday)
    precondition(early.exposure(638) == 0.5)
    let duplicate = LedgerCashEntry(kind: .dividend, day: payday, cents: 900, symbol: "600519.SH")
    precondition(book.problem(with: duplicate, today: start) != nil)
    let withdrawal = LedgerCashEntry(kind: .withdrawal, day: start, cents: -63801)
    precondition(book.problem(with: withdrawal, today: start) != nil)
    precondition(book.summary(on: payday).cash == 64350)
    precondition(book.summary(on: payday).cash == 64350)
    book.entries.append(LedgerCashEntry(kind: .sell, day: payday, cents: 35900, symbol: "X"))
    book.entries.append(LedgerCashEntry(kind: .withdrawal, day: payday, cents: -25000))
    let final = book.summary(on: "2024-03-01")
    precondition(final.cash == 75250 && final.paid == 550 && final.funding == 75000 && final.pending == 0)
    precondition(book.valid(on: payday))
    var backup = UserDataBackupPayload(schemaVersion: 14)
    backup.ledgerAccount = book
    let vault = UserDataVault.shared
    do {
        let raw = String(decoding: try JSONEncoder().encode(backup), as: UTF8.self)
        let restored = try vault.parseImportJSON(raw).get()
        precondition(restored.positions.isEmpty && restored.ledgerAccount?.summary(on: payday).cash == 75250)
        let legacy = try vault.parseImportJSON(#"{"schemaVersion":13,"watchlistIds":["gold"]}"#).get()
        precondition(legacy.ledgerAccount == nil)
        for invalid in [[deposit, deposit], [buy, deposit], [dividend, duplicate], [deposit, buy, dividend, withdrawal]] {
            backup.ledgerAccount = LedgerAccount(entries: invalid)
            let text = String(decoding: try JSONEncoder().encode(backup), as: UTF8.self)
            if case .success = vault.parseImportJSON(text) { fatalError("Invalid cash ledger accepted") }
        }
    } catch { fatalError("Cash ledger round trip failed \(error)") }

    // Auto dividend parser & calculator tests
    func approx(_ a: Double?, _ b: Double, tol: Double = 1e-6) -> Bool {
        guard let a else { return false }
        return abs(a - b) < tol
    }
    precondition(approx(DividendPlanParser.parseCashPerShare(planText: "10派256.00元(含税,扣税后230.40元)"), 25.6))
    precondition(approx(DividendPlanParser.parseCashPerShare(planText: "10转3.00派2.00元(含税,扣税后1.80元)"), 0.2))
    precondition(approx(DividendPlanParser.parseCashPerShare(planText: "10送3.50转6.50派8.00元(含税,扣税后6.20元)"), 0.8))
    precondition(approx(DividendPlanParser.parseCashPerShare(planText: "每10份派现金1.4300元", isETF: true), 0.143))
    precondition(approx(DividendPlanParser.parseCashPerShare(planText: "每份派现金0.052元", isETF: true), 0.052))
    precondition(DividendPlanParser.parseCashPerShare(planText: "10转4股") == nil)
    precondition(DividendPlanParser.parseCashPerShare(planText: "派发现金红利总金额不超过当期净利润") == nil)
    precondition(DividendPlanParser.parseCashPerShare(planText: "每10股派1.5美元") == nil)

    precondition(DividendPlanParser.isActionableProgress("实施分配", isETF: false))
    precondition(DividendPlanParser.isActionableProgress("实施方案", isETF: false))
    precondition(!DividendPlanParser.isActionableProgress("取消分配", isETF: false))
    precondition(!DividendPlanParser.isActionableProgress("股东大会否决", isETF: false))
    precondition(!DividendPlanParser.isActionableProgress("预披露", isETF: false))
    precondition(!DividendPlanParser.isActionableProgress("董事会决议通过", isETF: false))
    precondition(DividendPlanParser.isActionableProgress("", isETF: true))

    precondition(AutoDividendCalculator.payoutCents(shares: 100, cashPerShare: 1.043, taxRatePct: 0, isETF: false) == 10430)
    precondition(AutoDividendCalculator.payoutCents(shares: 100, cashPerShare: 1.043, taxRatePct: 10, isETF: false) == 9387)
    precondition(AutoDividendCalculator.payoutCents(shares: 1000, cashPerShare: 0.143, taxRatePct: 20, isETF: true) == 14300)

    let pos = PortfolioPosition(symbol: "sh600036", name: "招商银行", market: "CN", shares: 200, costPrice: 40, openedDate: "2026-12-01")
    let ev = DividendEvent(
        code: "600036", symbol: "sh600036", name: "招商银行",
        reportDate: "2026-06-30", noticeDate: "2026-12-25", recordDate: "2027-01-04",
        exDate: "2027-01-05", payDate: "2027-01-05", progress: "实施分配",
        planText: "10派10.43元(含税)", pretaxCashPer10: 10.43, isETF: false, source: "东财实时"
    )

    // 1. Opened after recordDate -> ineligible
    let latePos = PortfolioPosition(symbol: "sh600036", name: "招商银行", market: "CN", shares: 200, costPrice: 40, openedDate: "2027-01-05")
    let lateEval = AutoDividendCalculator.evaluate(positions: [latePos], account: LedgerAccount(), events: [ev], today: "2027-01-05", taxRatePct: 0, dismissedKeys: [])
    if case .ineligible = lateEval.matches.first?.status {} else { fatalError("Late position should be ineligible") }

    // 2. Opened before recordDate -> readyToPost
    let okEval = AutoDividendCalculator.evaluate(positions: [pos], account: LedgerAccount(), events: [ev], today: "2026-12-30", taxRatePct: 0, dismissedKeys: [])
    precondition(okEval.matches.count == 1 && okEval.matches[0].payoutCents == 20860)
    if case .readyToPost = okEval.matches[0].status {} else { fatalError("Expected readyToPost") }

    guard let scheduled = okEval.matches.first?.entry else { fatalError("Missing scheduled credit") }
    let scheduledAccount = LedgerAccount(entries: [scheduled], dismissedKeys: ["600036|2027-02-03"])
    guard let restored = try? JSONDecoder().decode(LedgerAccount.self, from: JSONEncoder().encode(scheduledAccount)) else { fatalError("Backup failed") }
    precondition(restored.dismissedKeys == scheduledAccount.dismissedKeys)
    precondition(restored.entries.first?.entitlementDay == ev.recordDate)
    precondition(LedgerCashEntry.shareText(0.125) == "0.125" && LedgerCashEntry.shareText(100) == "100")
    precondition(!LedgerAccount(entries: [scheduled, scheduled]).valid(on: "2027-01-05"))
    for (day, revoke) in [("2027-01-04", true), ("2027-01-05", false)] {
        let sale = AutoDividendCalculator.evaluate(positions: [], account: restored, events: [], today: day, taxRatePct: 0, dismissedKeys: [])
        precondition(sale.stalePendingIds == (revoke ? [scheduled.id] : []))
    }
    func plan(_ pay: String, _ progress: String) -> DividendEvent {
        DividendEvent(code: ev.code, symbol: ev.symbol, name: ev.name,
                      reportDate: ev.reportDate, noticeDate: ev.noticeDate, recordDate: ev.recordDate,
                      exDate: ev.exDate, payDate: pay, progress: progress,
                      planText: ev.planText, pretaxCashPer10: ev.pretaxCashPer10, isETF: false, source: ev.source)
    }
    precondition(!plan("", "实施").isActionable && !plan("2027-01-03", "实施").isActionable)
    precondition(!DividendPlanParser.isActionableProgress("取消", isETF: true))
    let later = plan("2027-01-08", "实施")
    let pending = AutoDividendCalculator.evaluate(positions: [pos], account: LedgerAccount(), events: [later], today: "2027-01-03", taxRatePct: 0, dismissedKeys: [])
    guard let futureEntry = pending.matches.first?.entry else { fatalError("Missing pending credit") }
    let sold = AutoDividendCalculator.evaluate(positions: [], account: LedgerAccount(entries: [futureEntry]), events: [], today: "2027-01-06", taxRatePct: 0, dismissedKeys: [])
    precondition(sold.stalePendingIds.isEmpty)
    for pair in [[ev, plan("", "取消")], [plan("", "取消"), ev]] {
        precondition(!AutoDividendCalculator.deduplicateEvents(pair).contains { $0.isActionable })
    }

    let canceled = AutoDividendCalculator.evaluate(positions: [pos], account: scheduledAccount,
        events: [plan(ev.payDate, "取消")], today: "2026-12-31", taxRatePct: 0, dismissedKeys: [])
    precondition(canceled.stalePendingIds == [scheduled.id])

    // 3. Buy after recordDate -> calculate using shares at recordDate (100, not 200)
    var afterTradeBook = LedgerAccount()
    afterTradeBook.trades = [PortfolioTradeRecord(date: "2027-01-05 10:00:00", symbol: "sh600036", name: "招商银行", market: "CN", isBuy: true, shares: 100, price: 41, feeCny: 0, fxRate: 1, realizedPnlCny: 0)]
    let afterEval = AutoDividendCalculator.evaluate(positions: [pos], account: afterTradeBook, events: [ev], today: "2027-01-05", taxRatePct: 0, dismissedKeys: [])
    precondition(afterEval.matches.first?.eligibleShares == 100 && afterEval.matches.first?.payoutCents == 10430)

    // 4. Adjust position before exDate -> updatePending
    let oldAuto = LedgerCashEntry(id: "auto-1", kind: .dividend, day: "2027-01-05", cents: 10430, symbol: "SH600036", note: "自动同步 · 旧")
    let updBook = LedgerAccount(entries: [oldAuto])
    let updEval = AutoDividendCalculator.evaluate(positions: [pos], account: updBook, events: [ev], today: "2026-12-30", taxRatePct: 0, dismissedKeys: [])
    if case .updatePending(let eid, let oldC) = updEval.matches.first?.status {
        precondition(eid == "auto-1" && oldC == 10430 && updEval.matches[0].payoutCents == 20860)
    } else { fatalError("Expected updatePending") }

    let migrated = AutoDividendCalculator.evaluate(positions: [pos], account: updBook, events: [later], today: "2027-01-06", taxRatePct: 0, dismissedKeys: [])
    if case .alreadyRecorded = migrated.matches.first?.status {} else { fatalError("Duplicate legacy credit") }

    // 5. Cleared before exDate -> stalePendingIds
    let staleEval = AutoDividendCalculator.evaluate(positions: [], account: updBook, events: [ev], today: "2026-12-30", taxRatePct: 0, dismissedKeys: [])
    precondition(staleEval.stalePendingIds == ["auto-1"])

    // 6. Dismissed key not re-added
    let disEval = AutoDividendCalculator.evaluate(positions: [pos], account: LedgerAccount(), events: [ev], today: "2026-12-30", taxRatePct: 0, dismissedKeys: ["600036|2027-01-05"])
    if case .dismissed = disEval.matches.first?.status {} else { fatalError("Expected dismissed") }

    // 7. Manual entry never overwritten
    let manual = LedgerCashEntry(id: "man-1", kind: .dividend, day: "2027-01-05", cents: 9999, symbol: "SH600036", note: "券商实到")
    let manEval = AutoDividendCalculator.evaluate(positions: [pos], account: LedgerAccount(entries: [manual]), events: [ev], today: "2026-12-30", taxRatePct: 0, dismissedKeys: [])
    if case .alreadyRecorded(let eid) = manEval.matches.first?.status {
        precondition(eid == "man-1")
    } else { fatalError("Manual dividend must not be overwritten") }
}

private func verifyChartData(_ sample: [OHLCVBar]) {
    precondition(sample.count >= 26)
    let points = sample.closePoints()
    precondition(points.map(\.date) == sample.map(\.date))
    precondition(points.movingAverage(window: 20).map(\.date) == sample.dropFirst(19).map(\.date))
    precondition(sample.rsiSeries().map(\.date) == sample.dropFirst(14).map(\.date))
    precondition(sample.rsiSeries(period: 0).isEmpty && sample.kdjSeries(period: 0).isEmpty)
    for range in TimeRange.allCases {
        for limit in [10, 90, 110, 1000] {
            let reference = points.sliced(range).renderSampled(maxPoints: limit)
            precondition(points.chartSamples(in: range, maxPoints: limit) == reference)
        }
    }
    precondition([TimePoint]().closestChartIndex(to: .distantPast) == nil)
    precondition(points.closestChartIndex(to: .distantPast) == 0)
    precondition(points.closestChartIndex(to: .distantFuture) == points.count - 1)
    for i in 1..<points.count {
        let start = points[i-1].date
        let half = points[i].date.timeIntervalSince(start) / 2
        precondition(points.closestChartIndex(to: start.addingTimeInterval(half)) == i - 1)
        precondition(points.closestChartIndex(to: start.addingTimeInterval(half + 1)) == i)
    }
    // Independent, array-based reference for the streaming implementation.
    func ema(_ values: [Double], _ span: Int) -> [Double] {
        let a = 2.0 / Double(span + 1)
        var out = [values[0]]
        for v in values.dropFirst() { out.append(a * v + (1 - a) * out[out.count - 1]) }
        return out
    }
    let closes = sample.map(\.close)
    let dif = zip(ema(closes, 12), ema(closes, 26)).map { $0.0 - $0.1 }
    let dea = ema(dif, 9)
    let macd = sample.macdSeries()
    precondition(macd.count == sample.count)
    for i in macd.indices {
        precondition(abs(macd[i].dif - dif[i]) < 1e-10 && abs(macd[i].dea - dea[i]) < 1e-10)
        precondition(abs(macd[i].hist - (dif[i] - dea[i]) * 2) < 1e-10)
    }
    let kdj = sample.kdjSeries()
    precondition(kdj.count == sample.count - 8)
    var k = 50.0, d = 50.0
    for i in kdj.indices {
        let window = sample[i...(i + 8)]
        let lo = window.map(\.low).min()!, hi = window.map(\.high).max()!
        let rsv = hi > lo ? (sample[i + 8].close - lo) / (hi - lo) * 100 : 50
        k = (2 * k + rsv) / 3
        d = (2 * d + k) / 3
        precondition(abs(kdj[i].k - k) < 1e-10 && abs(kdj[i].d - d) < 1e-10)
    }
    for _ in 0..<2 {
        precondition(PinyinHelper.matches(query: "zsyh", name: "招商银行"))
        precondition(PinyinHelper.matches(query: "600036", name: "招商银行", code: "sh600036"))
    }
}

func verifyQuant(_ sample: [OHLCVBar]) {
    verifyChartData(sample)
    verifyLedgerCash()
    // Verify optimized zero-alloc weekly & monthly OHLCV resampling across week/month boundaries
    let syntheticBars = [
        OHLCVBar(dateStr: "2026-12-28", open: 10.0, high: 12.0, low: 9.5, close: 11.0, volume: 100),
        OHLCVBar(dateStr: "2026-12-31", open: 11.0, high: 13.5, low: 10.5, close: 13.0, volume: 150),
        OHLCVBar(dateStr: "2027-01-04", open: 13.0, high: 14.0, low: 12.0, close: 12.5, volume: 200),
        OHLCVBar(dateStr: "2027-01-08", open: 12.5, high: 15.0, low: 12.0, close: 14.5, volume: 250)
    ]
    let weeklyResampled = FullHistoryKlineLoader.resample(bars: syntheticBars, toWeekly: true)
    precondition(weeklyResampled.count == 2)
    precondition(weeklyResampled[0].dateStr == "2026-12-31" && weeklyResampled[0].open == 10.0 && weeklyResampled[0].high == 13.5 && weeklyResampled[0].low == 9.5 && weeklyResampled[0].close == 13.0 && weeklyResampled[0].volume == 250)
    precondition(weeklyResampled[1].dateStr == "2027-01-08" && weeklyResampled[1].open == 13.0 && weeklyResampled[1].high == 15.0 && weeklyResampled[1].low == 12.0 && weeklyResampled[1].close == 14.5 && weeklyResampled[1].volume == 450)
    let monthlyResampled = FullHistoryKlineLoader.resample(bars: syntheticBars, toWeekly: false)
    precondition(monthlyResampled.count == 2 && monthlyResampled[0].dateStr == "2026-12-31" && monthlyResampled[1].dateStr == "2027-01-08")
    precondition(PinyinHelper.normalized(" ６００５１９．ＳＨ，银行  ") == "sh600519 银行")
    precondition(PinyinHelper.normalized("700.HK") == "hk00700")
    precondition(PinyinHelper.normalized("ＡＡＰＬ.US") == "aapl")
    precondition(DCACheck.solveXIRR(cashFlows: [(0,-100), (0,100)]) == nil)
    precondition(DCACheck.solveXIRR(cashFlows: [(0,-100), (365.25,-100)]) == nil)
    precondition(DCACheck.solveXIRR(cashFlows: [(0,100), (365.25,100)]) == nil)
    for (end, expected) in [(110.0,10.0), (5.0,-95.0), (500.0,400.0)] {
        guard let rate = DCACheck.solveXIRR(cashFlows: [(10,-100), (375.25,end)]) else { fatalError("Missing XIRR") }
        precondition(abs(rate - expected) < 1e-5)
    }
    // Multi-tranche cashflow XIRR consistency check
    if let multiRate = DCACheck.solveXIRR(cashFlows: [(0,-100), (182.625,-100), (365.25,215)]) {
        precondition(multiRate > 9.0 && multiRate < 11.0 && multiRate.isFinite)
    } else { fatalError("Missing multi-tranche XIRR") }
    let tied = (1...6).map { TimePoint(dateStr: "2026-01-0\($0)", value: 8) }
    let baseHist = tied + [TimePoint(dateStr: "2026-01-06", value: 8), TimePoint(dateStr: "2026-03-01", value: 16)]
    let ranks = DCACheck.valuationHistory(baseHist,
        on: ["2026-01-05", "2026-01-06", "2026-02-20", "2026-02-21", "2026-03-01"])
    precondition(ranks[0]?.rank == nil && ranks[1]?.rank == 50 && ranks[2]?.rank == 50 && ranks[3] == nil)
    precondition(abs((ranks[4]?.rank ?? -1) - 650.0/7.0) < 1e-7)
    // Strict point-in-time (no lookahead): future extreme spike must NOT alter historical rank
    let withFutureSpike = DCACheck.valuationHistory(baseHist + [TimePoint(dateStr: "2026-04-01", value: 999)],
        on: ["2026-01-05", "2026-01-06", "2026-02-20", "2026-02-21", "2026-03-01"])
    precondition(withFutureSpike[4]?.rank == ranks[4]?.rank)
    let delayed = DCACheck.valuationHistory([TimePoint(dateStr: "2026-01", value: 20)], on: ["2026-01-31", "2026-02-01"])
    precondition(delayed[0] == nil && delayed[1]?.value == 20)
    let validLimit = UserDataVault.shared.parseImportJSON("{\"monthlyDCALimit\":2500.50}")
    guard case .success(let restored) = validLimit, restored.monthlyDCALimit == 2500.5 else { fatalError("DCA limit lost") }
    for raw in ["{\"monthlyDCALimit\":-1}", "{\"monthlyDCALimit\":\"bad\"}"] {
        if case .success = UserDataVault.shared.parseImportJSON(raw) { fatalError("Malformed DCA limit accepted") }
    }
    var plan = DCAPlanItem(code: "SH000300", name: "沪深300", baseMonthlyAmount: 1200, lastExecutedDate: "2026-12-14")
    precondition(PlanCalendar.completed(plan, today: "2026-12-31"))
    precondition(!PlanCalendar.completed(plan, today: "2027-01-01"))
    plan.frequencyRaw = "每周"
    precondition(PlanCalendar.completed(plan, today: "2026-12-20"))
    precondition(!PlanCalendar.completed(plan, today: "2026-12-21"))
    guard let targets = PlanCalendar.rebalance([45, 28, 27], weights: [0.4, 0.3, 0.3], fee: 0.001) else { fatalError("rebalance") }
    let fees = (abs(45-targets[0])+abs(28-targets[1])+abs(27-targets[2]))*0.001
    precondition(abs(targets.reduce(0,+) + fees - 100) < 1e-8)
    precondition(PlanCalendar.rebalance([40,30,30], weights: [0.4,0.3,0.3], fee: 0.001) == nil)
    func bar(_ i: Int, _ px: Double, volume: Double = 100) -> OHLCVBar {
        OHLCVBar(dateStr: sample[i].dateStr, open: px, high: px+1, low: px-1, close: px, volume: volume)
    }
    func study(_ bars: [OHLCVBar]) -> QuantResearch {
        QuantResearch(clean: bars, wilder: bars.wilder())
    }
    func run(_ bars: [OHLCVBar], _ strategy: QuantStrategyType, _ fee: Double = 0, _ slip: Double = 0) -> StrategyBacktestResult {
        guard let result = BacktestEngine.runBacktest(bars: bars, strategy: strategy, horizon: .all,
            feeRate: fee, useATRStop: false, slippage: slip) else { fatalError("No simulation") }
        return result
    }

    let rising = (0..<160).map { bar($0, 100 + Double($0)) }
    let falling = (0..<160).map { bar($0, 300 - Double($0)) }
    let w = rising.wilder()
    precondition(w[26].adx == nil && w[27].adx == 100)
    precondition(w[27].atr == 2 && w[27].plus == 50 && w[27].minus == 0)
    precondition(study(rising).readings[159]?.bucket == 1)
    precondition(study(falling).readings[159]?.bucket == -1)
    let lots = (0..<10).map { bar($0, 100, volume: 100) }
    let shares = (0..<12).map { bar($0, 100, volume: 10000) }
    precondition(FullHistoryKlineLoader.mergeBars(lots, shares).last?.volume == 100)
    precondition(FullHistoryKlineLoader.mergeBars(shares, lots).first?.volume == 10000)
    precondition(FullHistoryKlineLoader.mergeBars(Array(lots.prefix(3)), shares).last?.volume == 10000)
    let mixed: [OHLCVBar] = (0..<62).map { i in
        let px = 100 + (i * 7 % 13) + i / 9
        return bar(i, Double(px))
    }
    let check = mixed.wilder()[61]
    precondition(abs((check.adx ?? 0) - 4.21228198753) < 1e-8)
    precondition(abs(check.atr - 7.42634264848) < 1e-8)
    precondition(abs(check.plus - 46.42711110476) < 1e-8)
    precondition(abs(check.minus - 40.10731038191) < 1e-8)
    let flat = sample.indices.map { bar($0, 100, volume: 0) }
    let neutral = study(flat)
    precondition(neutral.readings[58] == nil && neutral.readings[59]?.score == 50)
    precondition(neutral.history(bucket: 0).count == 22)
    precondition(run(flat, .bollMeanRev).trades.isEmpty)
    let invalid = OHLCVBar(dateStr: "2026-02-30", open: 10, high: 11, low: 9, close: 10, volume: 100)
    let bad = OHLCVBar(dateStr: sample[0].dateStr, open: .nan, high: 101, low: 99, close: 100, volume: 1)
    precondition([flat[1], flat[0], invalid, bad, flat[1]].researchBars() == Array(flat.prefix(2)))

    var missing = rising
    missing[159] = bar(159, 259, volume: .nan)
    guard let last = study(missing.researchBars()).readings[159] else { fatalError("Missing score") }
    precondition(last.mfi == nil && last.weights[4] == 0 && abs(last.weights.reduce(0,+) - 1) < 1e-10)
    let full = study(sample)
    for length in [60, 73, 119, 120, 175, 302, 499] {
        let partial = study(Array(sample.prefix(length)))
        let i = length - 1
        precondition(partial.readings[i]?.score == full.readings[i]?.score)
        precondition(partial.readings[i]?.wilder.adx == full.readings[i]?.wilder.adx)
        precondition(partial.readings[i]?.divergence == full.readings[i]?.divergence)
    }
    // A break of closing highs alone must not trigger a trade. Opening gap precedes the sell.
    var tape = Array(flat.prefix(90))
    tape[40] = bar(40, 100.5)
    tape[42] = bar(42, 103)
    tape[43] = bar(43, 105)
    tape[44] = bar(44, 96)
    tape[45] = bar(45, 94)
    let result = run(tape, .turtle20, 0.001, 0.002)
    guard let trade = result.trades.first else { fatalError("Expected channel trade") }
    precondition(result.closedCount == 1 && trade.buyDate == tape[43].dateStr && trade.sellDate == tape[45].dateStr)
    let expected = 94.0 * 0.998 * 0.999 / (105.0 * 1.002 * 1.001)
    precondition(abs(result.totalRet - (expected-1)*100) < 1e-8)
    precondition(result.stressReturn < result.totalRet && result.cagr == nil)

    let cycle = (0..<100).map { i in bar(i, i < 50 ? 150 - Double(i) : 100 + 3 * Double(i-50)) }
    let split = run(cycle, .rsiMeanRev, 0.0003, 0.0003)
    precondition(split.closedCount == 1 && split.trades.count == 1)
    precondition(split.trades[0].exitReason.contains("分批"))
    precondition(abs(split.trades[0].returnPct - split.totalRet) < 1e-8)
    let open = run(Array(cycle.prefix(57)), .rsiMeanRev)
    precondition(open.closedCount == 0 && open.trades.first?.sellDate == "持仓中")
    for strategy in QuantStrategyType.allCases {
        let check = run(sample, strategy, 0.0003, 0.0003)
        precondition(check.stressReturn <= check.totalRet + 1e-8)
        precondition(check.closedCount == check.trades.filter { $0.sellDate != "持仓中" }.count)
        precondition((0...100).contains(check.exposurePct) && check.winningBlocks <= check.blocks)
        precondition(!check.monthlyReturns.isEmpty)
        precondition(!check.priceCurve.isEmpty && check.priceCurve.count <= 180)
        precondition(check.inSampleRet != nil && check.outOfSampleRet != nil)
    }
    let arena = BacktestEngine.compareAllStrategies(bars: sample, horizon: .all, feeRate: 0.0003, useATRStop: true, slippage: 0.0003)
    precondition(arena.count == QuantStrategyType.allCases.count)
    precondition(arena.count >= 11)
}

func verifyDriverAttribution(baseline: V5Snapshot) {
    let catalogEntries: [(String, String)] = [
        ("gold", "COMEX 黄金"), ("silver", "COMEX 白银"), ("oil", "WTI 原油"), ("brent", "布伦特原油"),
        ("natgas", "天然气 NG"), ("copper", "COMEX 铜价"),
        ("sh000001", "上证指数"), ("hs300", "沪深 300 指数"), ("sh000510", "中证 A500"), ("sh000016", "上证 50"),
        ("sz399001", "深证成指"), ("sz399006", "创业板指"), ("sh000688", "科创 50"), ("sh000698", "科创 100"),
        ("bj899050", "北证 50"), ("sh000905", "中证 500"), ("sh000852", "中证 1000"), ("sz399303", "国证 2000"),
        ("sh000922", "中证红利"), ("sh000993", "全指信息"), ("sz399417", "新能源车"), ("sz399967", "中证军工"),
        ("sz399997", "中证白酒"), ("sh000932", "主要消费"), ("sz399989", "中证医疗"), ("sh000991", "全指医药"),
        ("sz399975", "证券公司"), ("sz399986", "中证银行"), ("sh000819", "有色金属"),
        ("hkHSI", "恒生指数"), ("hkHSTECH", "恒生科技"),
        ("nasdaq", "纳斯达克 100"), ("usINX", "标普 500"), ("usDJI", "道琼斯工业"),
        ("goldSilverRatio", "金银比"), ("copperGoldRatio", "铜金比"), ("hs300Erp", "沪深300 股债ERP"),
        ("usCnSpread", "中美 10Y 利差"), ("dxy", "美元指数 DXY"), ("usdcnh", "离岸人民币 CNH"),
        ("eurusd", "欧元/美元 EUR"), ("gbpusd", "英镑/美元 GBP"), ("audusd", "澳元/美元 AUD"), ("jpy", "美元/日元 JPY"),
        ("hyg", "高收益信用债 HYG"), ("tlt", "20Y 长端美债 TLT"), ("netLiq", "美元净流动性"), ("margin", "A 股两融余额"),
        ("realYield", "10Y 实际利率"), ("us10", "美国 10Y 名义利率"), ("usSpread", "美债 10Y-2Y 利差"),
        ("breakeven", "10Y 通胀预期"), ("vix", "VIX 恐慌指数"), ("btc", "比特币 BTC"),
        ("copperLme", "LME 铜库存"), ("copperShfe", "上期所铜库存"), ("goldReserve", "央行黄金储备"),
        ("gli", "GLI 全球流动性 v2"), ("cli", "CLI 中国流动性 v2"), ("bondCn10", "中国 10Y 国债"), ("debt", "美国联邦总国债")
    ]
    let validIds = Set(catalogEntries.map(\.0))

    func assertValid(_ rep: IndexDriverReport, selfId: String, expectMissing: Bool = false) {
        precondition(!rep.categoryLabel.isEmpty && !rep.topDriverSummary.isEmpty)
        precondition(rep.factors.count == 4)
        precondition(rep.factors.map(\.weightPct).reduce(0, +) == 100)
        var seenLinks = Set<String>()
        for f in rep.factors {
            precondition(f.weightPct > 0 && !f.liveValueText.isEmpty && !f.mechanism.isEmpty)
            if expectMissing {
                precondition(f.statusTag == "数据待同步" && f.tone == 0)
            }
            if let lid = f.linkedAssetId {
                precondition(validIds.contains(lid), "Unknown linkedAssetId: \(lid)")
                precondition(lid.lowercased() != selfId.lowercased(), "Self-link on \(selfId)")
                precondition(!seenLinks.contains(lid), "Duplicate link \(lid) on \(selfId)")
                seenLinks.insert(lid)
            }
        }
    }

    // 1. All 61 catalog items with real baseline + nil snapshot
    let nonAShareBroadIds: Set<String> = [
        "dxy", "usdcnh", "eurusd", "gbpusd", "audusd", "jpy",
        "us10", "realYield", "usSpread", "breakeven", "tlt", "hyg", "vix", "netLiq", "gli", "debt",
        "bondCn10", "usCnSpread", "cli", "hs300Erp", "margin",
        "gold", "silver", "goldSilverRatio", "copperGoldRatio", "oil", "brent", "natgas",
        "copper", "copperLme", "copperShfe", "goldReserve",
        "btc", "nasdaq", "usINX", "usDJI", "hkHSI", "hkHSTECH"
    ]
    for (cid, title) in catalogEntries {
        let rep = AssetDriverEngine.analyze(codeOrId: cid, name: title, snapshot: baseline)
        assertValid(rep, selfId: cid)
        if nonAShareBroadIds.contains(cid) {
            precondition(rep.categoryLabel != "A 股核心宽基指数", "\(cid) misclassified as A-share broad")
        }
        let nilRep = AssetDriverEngine.analyze(codeOrId: cid, name: title, snapshot: nil)
        assertValid(nilRep, selfId: cid, expectMissing: true)
    }

    // 2. Spot-check critical domain accuracy
    let dxyRep = AssetDriverEngine.analyze(codeOrId: "dxy", name: "美元指数 DXY", snapshot: baseline)
    precondition(dxyRep.categoryLabel == "全球核心储备货币指数")
    precondition(!dxyRep.topDriverSummary.contains("CLI") && !dxyRep.topDriverSummary.contains("沪深"))

    let hstRep = AssetDriverEngine.analyze(codeOrId: "hkHSTECH", name: "恒生科技", snapshot: baseline)
    precondition(hstRep.categoryLabel == "港股与离岸中国资产")

    let btcRep = AssetDriverEngine.analyze(codeOrId: "btc", name: "比特币 BTC", snapshot: baseline)
    precondition(btcRep.categoryLabel == "7×24 全球高弹性加密资产")
    precondition(!btcRep.factors.contains { $0.mechanism.contains("标普") || $0.mechanism.contains("EPS") })

    let reRep = AssetDriverEngine.analyze(codeOrId: "SZ399393", name: "国证地产", snapshot: baseline)
    precondition(reRep.categoryLabel == "A 股强政策与信用周期地产")

    let coalRep = AssetDriverEngine.analyze(codeOrId: "SZ399998", name: "中证煤炭", snapshot: baseline)
    precondition(coalRep.categoryLabel == "高股息国内能源周期行业")
    precondition(!coalRep.factors.contains { $0.mechanism.contains("购金") })

    let defRep = AssetDriverEngine.analyze(codeOrId: "SZ399967", name: "中证军工", snapshot: baseline)
    precondition(defRep.categoryLabel == "A 股国防军工成长赛道")
    precondition(!defRep.factors.contains { $0.mechanism.contains("纳指") })

    let daxRep = AssetDriverEngine.analyze(codeOrId: "GDAXI", name: "德国DAX", snapshot: baseline)
    precondition(daxRep.categoryLabel == "欧洲发达市场出口权益")

    let indRep = AssetDriverEngine.analyze(codeOrId: "935600", name: "MSCI印度", snapshot: baseline)
    precondition(indRep.categoryLabel == "高成长新兴市场权益")

    // 3. All 57 baseline eva.items must pass without self-links or invalid links
    for item in baseline.eva.items {
        let rep = AssetDriverEngine.analyze(codeOrId: item.code, name: item.name, snapshot: baseline)
        assertValid(rep, selfId: item.code)
    }

    // 4. Unknown foreign asset must NOT fall back to A-share broad
    let unknownRep = AssetDriverEngine.analyze(codeOrId: "UNKNOWN_GLOBAL", name: "未知海外资产", snapshot: baseline)
    precondition(unknownRep.categoryLabel == "跨市场宏观指标")
}


func verifyMarketPrices(_ baseline: V5Snapshot) {
    let guardrail = MarketPriceGuard.self
    precondition(guardrail.quoteKey("us.NDX") == "usNDX")
    precondition(guardrail.matchesQuote("usNDX", response: ".NDX"))
    precondition(!guardrail.matchesQuote("usNDX", response: "NDX.OQ"))
    precondition(guardrail.matchesQuote("usMSFT", response: "MSFT.OQ"))
    precondition(!guardrail.matchesQuote("sh600036", response: "600000"))
    precondition(!guardrail.coherent(price: 10, previous: 25000, change: -99.96, id: "us.NDX"))
    precondition(!guardrail.coherent(price: 4.24, previous: 4.94, change: 10.13, id: "sz002528"))
    precondition(guardrail.coherent(price: 101, previous: 100, change: 1, id: "sh600036"))
    for id in ["hs300","nasdaq","usINX","usDJI","hkHSI","hkHSTECH"] + Array(MarketPriceGuard.mainlandIndices) {
        precondition(!guardrail.accepts(10, relativeTo: 25000, id: id))
        precondition(!guardrail.accepts(2500000, relativeTo: 25000, id: id))
        precondition(guardrail.accepts(22000, relativeTo: 25000, id: id))
    }
    precondition(!guardrail.isIndex("sh600519"))
    precondition(guardrail.accepts(6.66, relativeTo: 6.68, id: "usdcnh"))
    precondition(!guardrail.accepts(666, relativeTo: 6.68, id: "usdcnh"))
    let ndx = baseline.markets.nasdaq.series
    let reference = Dictionary(ndx.map { ($0.dateStr, $0.value) }, uniquingKeysWith: { _, last in last })
    guard let bars = baseline.ohlcv?["nasdaq"], let last = bars.last else { fatalError("NDX missing") }
    precondition(bars.allSatisfy { reference[$0.dateStr] == $0.close })
    var broken = baseline
    let bad = TimePoint(dateStr: last.dateStr, value: 10)
    broken.markets.nasdaq.series = [bad]
    broken.markets.extraSeries?["nasdaq"] = SeriesPack(updated: last.dateStr, series: [bad])
    broken.ohlcv?["nasdaq"] = [OHLCVBar(dateStr: last.dateStr, open: 10, high: 10, low: 10, close: 10, volume: 0)]
    if let i = broken.markets.quotes.firstIndex(where: { $0.code == "NDX" }) {
        broken.markets.quotes[i].price = 10
        broken.markets.quotes[i].pct = -99.96
    }
    MarketPriceGuard.repair(&broken, against: baseline)
    for (_, rows) in broken.ohlcv ?? [:] {
        precondition(rows.allSatisfy { $0.low > 0 && $0.low <= min($0.open, $0.close)
            && $0.high >= max($0.open, $0.close) && $0.volume >= 0 })
    }
    precondition(broken.markets.nasdaq.series.last?.value == last.close)
    precondition(broken.markets.extraSeries?["nasdaq"] == nil)
    precondition(broken.ohlcv?["nasdaq"]?.last?.close == last.close)
    precondition(broken.markets.quotes.first(where: { $0.code == "NDX" })?.price == last.close)
    precondition(broken.markets.nasdaq.series.dayPct == ndx.dayPct)
    let invalid = OHLCVBar(dateStr: "2026-01-02", open: 20000, high: 20, low: 19, close: 20000, volume: 1)
    precondition(guardrail.bars([invalid], id: "nasdaq", prior: [], today: "2026-01-02").isEmpty)
}
