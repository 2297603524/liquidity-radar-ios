import Foundation
import SwiftUI

/// 观潮 v13.0 实盘指数定投计划与打卡账本（双写 UserDefaults + Documents 永久保险库，支持一键同步持仓账本）
@MainActor
final class DCAPlanStore: ObservableObject {
    static let shared = DCAPlanStore()

    @Published var plans: [DCAPlanItem] = []
    @Published var records: [DCAExecutionRecord] = []

    /// 只约束计划建议，不拦截真实成交的记账。0 表示不限额。
    @Published private(set) var monthlyLimit = UserDefaults.standard.double(forKey: "lr.v13.dca.limit")

    func setMonthlyLimit(_ amount: Double) {
        guard (0...1e10).contains(amount) else { return }
        monthlyLimit = (amount * 100).rounded() / 100
        UserDefaults.standard.set(monthlyLimit, forKey: "lr.v13.dca.limit")
        UserDataVault.shared.updateVault(monthlyDCALimit: monthlyLimit)
    }

    var spentThisMonth: Double {
        let month = String(FastDateFmt.ymdShanghai().prefix(7))
        return records.reduce(0.0) { $0 + ($1.date.hasPrefix(month) ? $1.amount : 0) }
    }

    var remainingThisMonth: Double? {
        monthlyLimit > 0 ? max(0, monthlyLimit - spentThisMonth) : nil
    }

    private let plansKey = "lr.v13.dca.plans"
    private let recordsKey = "lr.v13.dca.records"

    private init() {
        load()
    }

    private func load() {
        if UserDefaults.standard.object(forKey: "lr.v13.dca.limit") == nil,
           let saved = UserDataVault.shared.loadVault()?.monthlyDCALimit, (0...1e10).contains(saved) {
            monthlyLimit = saved
            UserDefaults.standard.set(saved, forKey: "lr.v13.dca.limit")
        }
        if let rawR = UserDefaults.standard.data(forKey: recordsKey),
           let decodedR = try? JSONDecoder().decode([DCAExecutionRecord].self, from: rawR) {
            records = decodedR
        } else { records = UserDataVault.shared.loadVault()?.executions ?? [] }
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
        if let encR = try? JSONEncoder().encode(records) {
            UserDefaults.standard.set(encR, forKey: recordsKey)
        }
        UserDataVault.shared.updateVault(dcaPlans: plans, executions: records, monthlyDCALimit: monthlyLimit)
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
        guard (0.01...1e10).contains(baseMonthlyAmount) else { return }
        let normCode = code.uppercased()
        if let idx = plans.firstIndex(where: { $0.code.uppercased() == normCode }) {
            plans[idx].name = name
            if !etfSymbol.isEmpty { plans[idx].etfSymbol = etfSymbol }
            plans[idx].baseMonthlyAmount = baseMonthlyAmount
            plans[idx].frequencyRaw = frequencyRaw
            plans[idx].riskProfileRaw = riskProfileRaw
            plans[idx].paydayDay = min(28, max(1, paydayDay))
            plans[idx].enabled = true
        } else {
            plans.append(DCAPlanItem(
                code: normCode,
                name: name,
                etfSymbol: etfSymbol,
                baseMonthlyAmount: baseMonthlyAmount,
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
                baseMonthlyAmount: slot.monthlyAmount,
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
        shares: Double = 0,
        note: String = ""
    ) -> Bool {
        guard (0.01...1e10).contains(amount), temperature.isFinite, multiplier.isFinite, let idx = plans.firstIndex(of: plan), plan.enabled else { return false }
        let today = FastDateFmt.ymdShanghai()
        guard !PlanCalendar.completed(plan, today: today) else { return false }
        if syncToLedger {
            guard !plan.etfSymbol.isEmpty, latestPrice > 0, shares > 0, shares.rounded() == shares,
                  abs(latestPrice * shares - amount) < 0.01 else { return false }
        }
        plans[idx].totalExecutedCount += 1
        plans[idx].totalExecutedAmount += amount
        plans[idx].lastExecutedDate = today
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
        if syncToLedger && !plan.etfSymbol.isEmpty && latestPrice > 0 {
            PortfolioLedgerStore.shared.quickAdd(
                symbol: plan.etfSymbol,
                name: plan.name,
                market: "ETF",
                cost: latestPrice,
                shares: shares,
                note: "定投打卡 \(today) (\(String(format: "%.1f", temperature))°)"
            )
        }
        save()
        return true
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

    func replaceAllPlans(_ items: [DCAPlanItem], executions: [DCAExecutionRecord] = []) {
        if !executions.isEmpty { records = executions }
        plans = items
        save()
    }

    /// 实时按最新指数温度计算每条启用定投计划的「本期建议扣款金额」与合计
    func computeThisPeriodOutflow(eva: EvaPack?, snapshot: V5Snapshot?) -> (items: [(plan: DCAPlanItem, temp: Double, mult: Double, suggested: Double, stageTitle: String)], totalSuggested: Double) {
        guard let eva = eva else { return ([], 0) }
        var out: [(DCAPlanItem, Double, Double, Double, String)] = []
        var total = 0.0
        let fresh = QuoteClock.usable(eva.date, days: 7)
        let today = FastDateFmt.ymdShanghai()
        for p in plans where p.enabled {
            let freq = DCAFrequency(rawValue: p.frequencyRaw) ?? .monthly
            let risk = DCARiskProfile(rawValue: p.riskProfileRaw) ?? .balanced
            if fresh, let evaIt = eva.items.first(where: { $0.code.caseInsensitiveCompare(p.code) == .orderedSame }), evaIt.pe > 0 || evaIt.pb > 0 {
                let rep = ValuationDCAEngine.analyze(item: evaIt, snapshot: snapshot)
                let calc = ValuationDCAEngine.computePlan(report: rep, baseMonthlyBudget: p.baseMonthlyAmount, frequency: freq, riskProfile: risk)
                out.append((p, rep.temperature, calc.recommendedMultiplier, calc.perPeriodAmount, rep.stage.title))
                if !PlanCalendar.completed(p, today: today) { total += calc.perPeriodAmount }
            } else {
                out.append((p, 0, 0, 0, "待估值"))
            }
        }
        guard let remaining = remainingThisMonth, total > remaining else { return (out, total) }
        let scale = remaining / total
        var adjusted = 0.0
        for i in out.indices {
            let row = out[i]
            guard !PlanCalendar.completed(row.0, today: today), row.3 > 0 else { continue }
            let allowed = (row.3 * scale * 100).rounded(.down) / 100
            out[i] = (row.0, row.1, row.2, allowed, "预算调整")
            adjusted += allowed
        }
        return (out, adjusted)
    }
}
