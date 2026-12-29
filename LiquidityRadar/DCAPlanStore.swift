import Foundation
import SwiftUI

/// 观潮 v13.0 实盘指数定投计划与打卡账本（双写 UserDefaults + Documents 永久保险库，支持一键同步持仓账本）
@MainActor
final class DCAPlanStore: ObservableObject {
    static let shared = DCAPlanStore()

    @Published var plans: [DCAPlanItem] = []
    @Published var records: [DCAExecutionRecord] = []

    private let plansKey = "lr.v13.dca.plans"
    private let recordsKey = "lr.v13.dca.records"

    private init() {
        load()
    }

    private func load() {
        if let rawR = UserDefaults.standard.data(forKey: recordsKey),
           let decodedR = try? JSONDecoder().decode([DCAExecutionRecord].self, from: rawR) {
            records = decodedR
        }
        if let rawP = UserDefaults.standard.data(forKey: plansKey),
           let decodedP = try? JSONDecoder().decode([DCAPlanItem].self, from: rawP) {
            plans = decodedP
            return
        }
        if let vaultPlans = UserDataVault.shared.loadVault()?.dcaPlans, !vaultPlans.isEmpty {
            plans = vaultPlans
            save()
        }
    }

    func save() {
        if let encP = try? JSONEncoder().encode(plans) {
            UserDefaults.standard.set(encP, forKey: plansKey)
        }
        if let encR = try? JSONEncoder().encode(Array(records.prefix(240))) {
            UserDefaults.standard.set(encR, forKey: recordsKey)
        }
        UserDataVault.shared.updateVault(dcaPlans: plans)
    }

    func addOrUpdatePlan(
        code: String,
        name: String,
        etfSymbol: String = "",
        baseMonthlyAmount: Double,
        frequencyRaw: String = "每月",
        riskProfileRaw: String = "均衡标准",
        paydayDay: Int = 15
    ) {
        let normCode = code.uppercased()
        if let idx = plans.firstIndex(where: { $0.code.uppercased() == normCode }) {
            plans[idx].name = name
            if !etfSymbol.isEmpty { plans[idx].etfSymbol = etfSymbol }
            plans[idx].baseMonthlyAmount = max(100, baseMonthlyAmount)
            plans[idx].frequencyRaw = frequencyRaw
            plans[idx].riskProfileRaw = riskProfileRaw
            plans[idx].paydayDay = min(28, max(1, paydayDay))
            plans[idx].enabled = true
        } else {
            plans.append(DCAPlanItem(
                code: normCode,
                name: name,
                etfSymbol: etfSymbol,
                baseMonthlyAmount: max(100, baseMonthlyAmount),
                frequencyRaw: frequencyRaw,
                riskProfileRaw: riskProfileRaw,
                paydayDay: min(28, max(1, paydayDay)),
                enabled: true
            ))
        }
        save()
    }

    func adoptRecommendedPortfolio(_ combo: RecommendedDCAPortfolio) {
        for slot in combo.slots {
            let etfSym = slot.report.profile.primaryEtfSymbol ?? ""
            addOrUpdatePlan(
                code: slot.report.item.code,
                name: slot.report.item.name,
                etfSymbol: etfSym,
                baseMonthlyAmount: max(500, slot.monthlyAmount),
                frequencyRaw: "每月",
                riskProfileRaw: "均衡标准",
                paydayDay: 15
            )
        }
    }

    func recordExecution(
        plan: DCAPlanItem,
        amount: Double,
        temperature: Double,
        multiplier: Double,
        syncToLedger: Bool = false,
        latestPrice: Double = 0,
        note: String = ""
    ) {
        guard amount > 0 else { return }
        let today = FastDateFmt.ymd()
        if let idx = plans.firstIndex(where: { $0.id == plan.id }) {
            plans[idx].totalExecutedCount += 1
            plans[idx].totalExecutedAmount += amount
            plans[idx].lastExecutedDate = today
        }
        records.insert(DCAExecutionRecord(
            planId: plan.id,
            code: plan.code,
            name: plan.name,
            date: today,
            amount: amount,
            temperature: temperature,
            multiplier: multiplier,
            note: note
        ), at: 0)
        if records.count > 240 { records = Array(records.prefix(240)) }
        if syncToLedger && !plan.etfSymbol.isEmpty && latestPrice > 0 {
            let estShares = max(100, (amount / latestPrice / 100.0).rounded() * 100.0)
            PortfolioLedgerStore.shared.quickAdd(
                symbol: plan.etfSymbol,
                name: plan.name,
                market: "ETF",
                cost: latestPrice,
                shares: estShares,
                note: "定投打卡 \(today) (\(String(format: "%.1f", temperature))°)"
            )
        }
        save()
    }

    func togglePlan(id: String) {
        guard let idx = plans.firstIndex(where: { $0.id == id }) else { return }
        plans[idx].enabled.toggle()
        save()
    }

    func removePlan(id: String) {
        plans.removeAll { $0.id == id }
        save()
    }

    func clearAll() {
        plans.removeAll()
        save()
    }

    func replaceAllPlans(_ items: [DCAPlanItem]) {
        plans = items
        save()
    }

    /// 实时按最新指数温度计算每条启用定投计划的「本期建议扣款金额」与合计
    func computeThisPeriodOutflow(eva: EvaPack?, snapshot: V5Snapshot?) -> (items: [(plan: DCAPlanItem, temp: Double, mult: Double, suggested: Double, stageTitle: String)], totalSuggested: Double) {
        guard let eva = eva else { return ([], 0) }
        var out: [(DCAPlanItem, Double, Double, Double, String)] = []
        var total = 0.0
        for p in plans where p.enabled {
            let freq = DCAFrequency(rawValue: p.frequencyRaw) ?? .monthly
            let risk = DCARiskProfile(rawValue: p.riskProfileRaw) ?? .balanced
            if let evaIt = eva.items.first(where: { $0.code.caseInsensitiveCompare(p.code) == .orderedSame }) {
                let rep = ValuationDCAEngine.analyze(item: evaIt, snapshot: snapshot)
                let calc = ValuationDCAEngine.computePlan(report: rep, baseMonthlyBudget: p.baseMonthlyAmount, frequency: freq, riskProfile: risk)
                out.append((p, rep.temperature, calc.recommendedMultiplier, calc.perPeriodAmount, rep.stage.title))
                total += calc.perPeriodAmount
            } else {
                let basePer = (p.baseMonthlyAmount / freq.periodsPerMonth).rounded()
                out.append((p, 50.0, 1.0, basePer, "待估值"))
                total += basePer
            }
        }
        return (out, total)
    }
}
