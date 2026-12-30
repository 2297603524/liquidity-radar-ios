import Foundation

// One response per board, shared by the overview and the matching detail tab.
struct AShareBoard: Codable {
    var fetchedAt = Date()
    var cached = false
    var rowsZT: [AShareZTPoolItem] = []
    var rowsZB: [AShareZTPoolItem] = []
    var rowsDT: [AShareZTPoolItem] = []
    var rowsMarginNet: [AShareMarginItem] = []
    var rowsMarginBal: [AShareMarginItem] = []
    var rowsForecast: [AShareEarningsForecastItem] = []
    var rowsHolderConc: [AShareHolderChgItem] = []
    var rowsHolderDisp: [AShareHolderChgItem] = []
    var rowsDividends: [AShareDividendItem] = []
    var rowsUnlock: [AShareUnlockItem] = []
    var rowsIPO: [AShareIPOItem] = []
    var rowsCB: [AShareCBondItem] = []
    var rowsSurvey: [AShareOrgSurveyItem] = []
    var rowsConsensus: [AShareConsensusItem] = []
    var rowsBuyback: [AShareBuybackItem] = []
    var rowsInsider: [AShareInsiderChgItem] = []
    var rowsNorth: [AShareNorthboundItem] = []
    var rowsPledge: [ASharePledgeRiskItem] = []
    var rowsGoodwill: [AShareGoodwillRiskItem] = []

    var received = false
    var partial: Bool? = nil

    mutating func preserveLaterRecords(from previous: AShareBoard) {
        if (previous.rowsZT.map(\.tradeDate).max() ?? "") > (rowsZT.map(\.tradeDate).max() ?? "") { rowsZT = previous.rowsZT; partial = true }
        if (previous.rowsZB.map(\.tradeDate).max() ?? "") > (rowsZB.map(\.tradeDate).max() ?? "") { rowsZB = previous.rowsZB; partial = true }
        if (previous.rowsDT.map(\.tradeDate).max() ?? "") > (rowsDT.map(\.tradeDate).max() ?? "") { rowsDT = previous.rowsDT; partial = true }
        if (previous.rowsMarginNet.map(\.tradeDate).max() ?? "") > (rowsMarginNet.map(\.tradeDate).max() ?? "") { rowsMarginNet = previous.rowsMarginNet; partial = true }
        if (previous.rowsMarginBal.map(\.tradeDate).max() ?? "") > (rowsMarginBal.map(\.tradeDate).max() ?? "") { rowsMarginBal = previous.rowsMarginBal; partial = true }
        if (previous.rowsForecast.map(\.noticeDate).max() ?? "") > (rowsForecast.map(\.noticeDate).max() ?? "") { rowsForecast = previous.rowsForecast; partial = true }
        if (previous.rowsHolderConc.map(\.endDate).max() ?? "") > (rowsHolderConc.map(\.endDate).max() ?? "") { rowsHolderConc = previous.rowsHolderConc; partial = true }
        if (previous.rowsHolderDisp.map(\.endDate).max() ?? "") > (rowsHolderDisp.map(\.endDate).max() ?? "") { rowsHolderDisp = previous.rowsHolderDisp; partial = true }
        if (previous.rowsDividends.map(\.reportDate).max() ?? "") > (rowsDividends.map(\.reportDate).max() ?? "") { rowsDividends = previous.rowsDividends; partial = true }
        if (previous.rowsSurvey.map(\.surveyDate).max() ?? "") > (rowsSurvey.map(\.surveyDate).max() ?? "") { rowsSurvey = previous.rowsSurvey; partial = true }
        if (previous.rowsBuyback.map(\.noticeDate).max() ?? "") > (rowsBuyback.map(\.noticeDate).max() ?? "") { rowsBuyback = previous.rowsBuyback; partial = true }
        if (previous.rowsInsider.map(\.changeDate).max() ?? "") > (rowsInsider.map(\.changeDate).max() ?? "") { rowsInsider = previous.rowsInsider; partial = true }
        if (previous.rowsNorth.map(\.tradeDate).max() ?? "") > (rowsNorth.map(\.tradeDate).max() ?? "") { rowsNorth = previous.rowsNorth; partial = true }
        if (previous.rowsPledge.map(\.tradeDate).max() ?? "") > (rowsPledge.map(\.tradeDate).max() ?? "") { rowsPledge = previous.rowsPledge; partial = true }
        if (previous.rowsGoodwill.map(\.reportDate).max() ?? "") > (rowsGoodwill.map(\.reportDate).max() ?? "") { rowsGoodwill = previous.rowsGoodwill; partial = true }
    }

    static func fetch(_ index: Int) async -> AShareBoard {
        var result = AShareBoard()
        switch index {
        case 0:
            let rows = await AShareF10Engine.fetchLiveZTPools()
            result.rowsZT = rows.0
            result.rowsZB = rows.1
            result.rowsDT = rows.2
            result.received = !result.rowsZT.isEmpty || !result.rowsZB.isEmpty || !result.rowsDT.isEmpty
        case 1:
            async let net = AShareF10Engine.fetchLiveMarginTop(byBalance: false)
            async let balance = AShareF10Engine.fetchLiveMarginTop(byBalance: true)
            result.rowsMarginNet = await net
            result.rowsMarginBal = await balance
            result.received = !result.rowsMarginNet.isEmpty || !result.rowsMarginBal.isEmpty
        case 2:
            result.rowsForecast = await AShareF10Engine.fetchLiveEarningsForecast()
            result.received = !result.rowsForecast.isEmpty
        case 3:
            let rows = await AShareF10Engine.fetchLiveHolderChg()
            result.rowsHolderConc = rows.0
            result.rowsHolderDisp = rows.1
            result.received = !result.rowsHolderConc.isEmpty || !result.rowsHolderDisp.isEmpty
        case 4:
            result.rowsDividends = await AShareF10Engine.fetchLiveDividends()
            result.received = !result.rowsDividends.isEmpty
        case 5:
            result.rowsUnlock = await AShareF10Engine.fetchLiveUnlock()
            result.received = !result.rowsUnlock.isEmpty
        case 6:
            result.rowsIPO = await AShareF10Engine.fetchLiveIPO()
            result.received = !result.rowsIPO.isEmpty
        case 7:
            result.rowsCB = await AShareDeepLiveEngine.fetchLiveCBonds()
            result.received = !result.rowsCB.isEmpty
        case 8:
            result.rowsSurvey = await AShareDeepLiveEngine.fetchLiveOrgSurveys()
            result.received = !result.rowsSurvey.isEmpty
        case 9:
            result.rowsConsensus = await AShareDeepLiveEngine.fetchLiveConsensus()
            result.received = !result.rowsConsensus.isEmpty
        case 10:
            result.rowsBuyback = await AShareDeepLiveEngine.fetchLiveBuybacks()
            result.received = !result.rowsBuyback.isEmpty
        case 11:
            result.rowsInsider = await AShareDeepLiveEngine.fetchLiveInsiderChg()
            result.received = !result.rowsInsider.isEmpty
        case 12:
            result.rowsNorth = await AShareDeepLiveEngine.fetchLiveNorthbound()
            result.received = !result.rowsNorth.isEmpty
        case 13:
            result.rowsPledge = await AShareDeepLiveEngine.fetchLivePledgeRisk()
            result.received = !result.rowsPledge.isEmpty
        case 14:
            result.rowsGoodwill = await AShareDeepLiveEngine.fetchLiveGoodwillRisk()
            result.received = !result.rowsGoodwill.isEmpty
        default: break
        }
        result.fetchedAt = Date()
        return result
    }

    static func refresh() async -> [Int: AShareBoard] {
        await withTaskGroup(of: (Int, AShareBoard).self) { group in
            var found: [Int: AShareBoard] = [:]
            group.addTask {
                try? await Task.sleep(nanoseconds: 18_000_000_000)
                return (-1, AShareBoard())
            }
            var next = 0
            for id in 0..<4 {
                group.addTask { (id, await fetch(id)) }
                next += 1
            }
            while let (id, result) = await group.next() {
                if id < 0 { break }
                found[id] = result
                if next < 15 {
                    let target = next
                    group.addTask { (target, await fetch(target)) }
                    next += 1
                }
                if found.count == 15 { break }
            }
            group.cancelAll()
            return found
        }
    }
}
