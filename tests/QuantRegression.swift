import Foundation

func verifyQuant(_ sample: [OHLCVBar]) {
    precondition(PinyinHelper.normalized(" ６００５１９．ＳＨ，银行  ") == "sh600519 银行")
    precondition(PinyinHelper.normalized("700.HK") == "hk00700")
    precondition(PinyinHelper.normalized("ＡＡＰＬ.US") == "aapl")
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
