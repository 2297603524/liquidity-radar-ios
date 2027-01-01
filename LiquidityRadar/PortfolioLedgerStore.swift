import Foundation
import SwiftUI
import Combine

final class PortfolioLedgerStore: ObservableObject {
    static let shared = PortfolioLedgerStore()
    @Published private(set) var positions: [PortfolioPosition] = []
    @Published private(set) var account = LedgerAccount()
    @Published private(set) var balance = LedgerCashSummary()
    @Published private(set) var valueDay = FastDateFmt.ymdShanghai()
    @Published private(set) var failure = ""
    @Published private(set) var isSyncingDividends = false
    @Published private(set) var lastDividendSyncAt = ""
    @Published private(set) var latestDividendMatches: [AutoDividendMatch] = []
    private var savedPositions: [PortfolioPosition] = []
    private var savedAccount = LedgerAccount()
    private let dismissedDividendsKey = "lr.v14.dismissedAutoDividends"
    var trades: [PortfolioTradeRecord] { account.trades }

    struct AutoDividendSyncResult {
        let added: Int
        let updated: Int
        let removed: Int
        let matchedCount: Int
    }

    func dismissedDividendKeys() -> Set<String> {
        account.dismissedKeys ?? Set(UserDefaults.standard.stringArray(forKey: dismissedDividendsKey) ?? [])
    }

    private func markDividendDismissed(_ dividendKey: String) {
        account.dismissedKeys = dismissedDividendKeys().union([dividendKey])
    }

    private func clearDividendDismissed(_ dividendKey: String) {
        account.dismissedKeys = dismissedDividendKeys().subtracting([dividendKey])
    }

    func refreshDay() {
        let today = Self.todayStr()
        guard valueDay != today else { return }
        valueDay = today
        balance = account.summary(on: today)
    }

    private func checkpoint() {
        savedAccount = account
        savedPositions = positions
        valueDay = Self.todayStr()
        balance = account.summary(on: valueDay)
    }

    private func fail(_ message: String) -> Bool {
        failure = message
        return false
    }

    func record(_ entry: LedgerCashEntry) -> Bool {
        guard [.deposit, .withdrawal, .dividend].contains(entry.kind) else { return fail("请在持仓中记录交易") }
        if let error = account.problem(with: entry, today: Self.todayStr()) { return fail(error) }
        account.entries.append(entry)
        if entry.kind == .dividend { clearDividendDismissed(entry.dividendKey) }
        return save()
    }

    func cancelDividend(id: String) -> Bool {
        guard let index = account.entries.firstIndex(where: {
            $0.id == id && $0.kind == .dividend && $0.day > Self.todayStr()
        }) else { return fail("仅可取消尚未到账的分红") }
        let removedKey = account.entries[index].dividendKey
        account.entries.remove(at: index)
        markDividendDismissed(removedKey)
        return save()
    }

    func revokeAutoDividend(id: String) -> Bool {
        guard let index = account.entries.firstIndex(where: {
            $0.id == id && $0.isAutomaticDividend
        }) else { return fail("仅可撤销自动同步的分红记录") }
        let target = account.entries[index]
        var testAccount = account
        testAccount.entries.remove(at: index)
        guard testAccount.valid(on: Self.todayStr()) else {
            return fail("该笔分红资金已使用，无法撤销")
        }
        account.entries.remove(at: index)
        markDividendDismissed(target.dividendKey)
        return save()
    }

    @discardableResult
    func applyAutoDividends(events: [DividendEvent], taxRatePct: Double, ignoreDismissed: Bool = false) -> AutoDividendSyncResult {
        let today = Self.todayStr()
        let dismissed = ignoreDismissed ? Set<String>() : dismissedDividendKeys()
        let eval = AutoDividendCalculator.evaluate(
            positions: positions,
            account: account,
            events: events,
            today: today,
            taxRatePct: taxRatePct,
            dismissedKeys: dismissed
        )

        var removed = 0
        var updated = 0
        var added = 0
        var clearedKeys: [String] = []

        if !eval.stalePendingIds.isEmpty {
            let staleSet = Set(eval.stalePendingIds)
            let before = account.entries.count
            account.entries.removeAll { staleSet.contains($0.id) }
            removed = before - account.entries.count
        }

        for match in eval.matches {
            switch match.status {
            case .updatePending(let existingId, _):
                guard let newEntry = match.entry,
                      let idx = account.entries.firstIndex(where: { $0.id == existingId }) else { continue }
                account.entries[idx] = LedgerCashEntry(
                    id: existingId,
                    kind: .dividend,
                    day: newEntry.day,
                    cents: newEntry.cents,
                    symbol: newEntry.symbol,
                    note: newEntry.note, entitlementDay: newEntry.entitlementDay,
                    automatic: true, throughRecordDay: newEntry.throughRecordDay
                )
                updated += 1
            case .readyToPost:
                guard let newEntry = match.entry else { continue }
                if account.problem(with: newEntry, today: today) == nil {
                    account.entries.append(newEntry)
                    added += 1
                    clearedKeys.append(newEntry.dividendKey)
                }
            default:
                break
            }
        }

        if added + updated + removed > 0 {
            for key in clearedKeys { clearDividendDismissed(key) }
            if !save() {
                added = 0
                updated = 0
                removed = 0
            }
        }

        latestDividendMatches = AutoDividendCalculator.evaluate(
            positions: positions,
            account: account,
            events: events,
            today: Self.todayStr(),
            taxRatePct: taxRatePct,
            dismissedKeys: dismissedDividendKeys()
        ).matches
        lastDividendSyncAt = FastDateFmt.hms()
        return AutoDividendSyncResult(added: added, updated: updated, removed: removed, matchedCount: latestDividendMatches.count)
    }

    private var dividendRequest = 0

    func syncDividendsFromData(
        boardDividends: [AShareDividendItem],
        taxRatePct: Double,
        ignoreDismissed: Bool = false
    ) async -> AutoDividendSyncResult {
        dividendRequest &+= 1
        let request = dividendRequest
        isSyncingDividends = true
        defer { if request == dividendRequest { isSyncingDividends = false } }

        let currentPositions = positions
        if currentPositions.isEmpty {
            return applyAutoDividends(events: [], taxRatePct: taxRatePct, ignoreDismissed: ignoreDismissed)
        }
        let events = await AShareF10Engine.fetchMergedDividendEvents(
            for: currentPositions,
            boardDividends: boardDividends
        )
        guard !Task.isCancelled, request == dividendRequest, positions == currentPositions else {
            return AutoDividendSyncResult(added: 0, updated: 0, removed: 0, matchedCount: latestDividendMatches.count)
        }
        return applyAutoDividends(events: events, taxRatePct: taxRatePct, ignoreDismissed: ignoreDismissed)
    }

    private func settle(symbol: String, name: String, isBuy: Bool, shares: Double,
                        price: Double, fee: Double, rate: Double, day: String) -> Bool {
        guard let cents = LedgerCashEntry.settlement(isBuy: isBuy, shares: shares, price: price, rate: rate, fee: fee)
        else { return fail("请核对股数、价格、汇率和费用，结算净额须至少为 0.01 元") }
        let entry = LedgerCashEntry(kind: isBuy ? .buy : .sell, day: day, cents: cents, symbol: symbol, note: name)
        if let error = account.problem(with: entry, today: day) { return fail(error) }
        account.entries.append(entry)
        return true
    }
    private let key = "lr.v7.portfolio.ledger"
    private let tradesKey = "lr.v12.portfolio.trades"

    var totalRealizedPnlCny: Double {
        trades.filter { !$0.isBuy }.map(\.realizedPnlCny).reduce(0, +)
    }

    var totalFeesCny: Double {
        trades.map(\.feeCny).reduce(0, +)
    }

    static func todayStr() -> String {
        FastDateFmt.ymdShanghai()
    }

    private init() {
        load()
    }

    private func load() {
        let vault = UserDataVault.shared.loadVault()
        if let vault, let snapshot = vault.ledgerAccount {
            positions = vault.positions
            account = snapshot
            if account.dismissedKeys == nil { account.dismissedKeys = dismissedDividendKeys() }
            checkpoint()
            return
        }
        if let rawT = UserDefaults.standard.data(forKey: tradesKey),
           let decodedT = try? JSONDecoder().decode([PortfolioTradeRecord].self, from: rawT) {
            account.trades = decodedT
        }
        if let raw = UserDefaults.standard.data(forKey: key),
           let decoded = try? JSONDecoder().decode([PortfolioPosition].self, from: raw) {
            positions = decoded
        } else if let old = vault?.positions {
            positions = old
        }
        // Legacy trades may be truncated. Carry positions forward with no assumed cash flows.
        checkpoint()
    }

    @discardableResult
    private func save() -> Bool {
        guard UserDataVault.shared.updateVault(positions: positions, ledgerAccount: account) else {
            positions = savedPositions
            account = savedAccount
            return fail("账本未能写入，已撤销本次修改。请检查存储空间和备份。")
        }
        failure = ""
        if let keys = account.dismissedKeys { UserDefaults.standard.set(Array(keys), forKey: dismissedDividendsKey) }
        checkpoint()
        if let data = try? JSONEncoder().encode(positions) {
            UserDefaults.standard.set(data, forKey: key)
        }
        if let tData = try? JSONEncoder().encode(trades) {
            UserDefaults.standard.set(tData, forKey: tradesKey)
        }
        return true
    }

    func replaceAll(_ newPositions: [PortfolioPosition], account snapshot: LedgerAccount? = nil) -> Bool {
        positions = newPositions
        if let snapshot { account = snapshot }
        guard save() else { return false }
        dividendRequest &+= 1
        isSyncingDividends = false
        latestDividendMatches = []
        lastDividendSyncAt = ""
        return true
    }

    func quickAdd(symbol: String, name: String, market: String, cost: Double, shares: Double, note: String = "",
                  feeCny: Double = 0, fxRate: Double = 1.0, opening: Bool = false) -> Bool {
        guard !symbol.isEmpty, (0...1e12).contains(cost), cost > 0, (0...1e12).contains(shares), shares > 0,
              fxRate > 0 && fxRate <= 1e12 else { return fail("请核对代码、股数、价格和汇率") }
        if opening {
            guard !positions.contains(where: { $0.symbol.caseInsensitiveCompare(symbol) == .orderedSame })
            else { return fail("已存在该持仓，请在调仓中修改期初数据") }
            positions.insert(PortfolioPosition(symbol: symbol, name: name, market: market, shares: shares,
                costPrice: cost, note: note, updatedAt: FastDateFmt.ymdHmsShanghai(), openedDate: Self.todayStr(), entryFxRate: fxRate), at: 0)
            return save()
        }
        let now = FastDateFmt.ymdHmsShanghai()
        let today = String(now.prefix(10))
        let useFx = fxRate
        guard settle(symbol: symbol, name: name, isBuy: true, shares: shares, price: cost,
                     fee: feeCny, rate: useFx, day: today) else { return false }
        let unitFeeInOrig = (shares > 0 && useFx > 0) ? (feeCny / useFx) / shares : 0
        let effectiveCost = cost + unitFeeInOrig

        if let idx = positions.firstIndex(where: { $0.symbol.caseInsensitiveCompare(symbol) == .orderedSame }) {
            let old = positions[idx]
            let oldFx = old.entryFxRate > 0 ? old.entryFxRate : useFx
            let newShares = old.shares + shares
            let newCost = ((old.shares * old.costPrice) + (shares * effectiveCost)) / max(newShares, 1e-6)
            let newFx = ((old.shares * old.costPrice * oldFx) + (shares * effectiveCost * useFx)) / max(old.shares * old.costPrice + shares * effectiveCost, 1e-6)
            positions[idx].shares = newShares
            positions[idx].costPrice = newCost
            positions[idx].entryFxRate = newFx
            positions[idx].updatedAt = now
            if positions[idx].todayBuyDate == today {
                positions[idx].todayBuyShares += shares
                positions[idx].todayBuyCost += shares * effectiveCost
            } else {
                positions[idx].todayBuyDate = today
                positions[idx].todayBuyShares = shares
                positions[idx].todayBuyCost = shares * effectiveCost
            }
            if !note.isEmpty { positions[idx].note = note }
        } else {
            positions.insert(PortfolioPosition(
                symbol: symbol, name: name, market: market, shares: shares,
                costPrice: effectiveCost, note: note, updatedAt: now,
                openedDate: today, entryFxRate: useFx,
                todayBuyDate: today, todayBuyShares: shares, todayBuyCost: shares * effectiveCost
            ), at: 0)
        }
        account.trades.insert(PortfolioTradeRecord(
            date: now, symbol: symbol, name: name, market: market,
            isBuy: true, shares: shares, price: cost, feeCny: feeCny,
            fxRate: useFx, realizedPnlCny: 0, note: note
        ), at: 0)
        return save()
    }

    func updatePosition(id: String, shares: Double, costPrice: Double, note: String, entryFxRate: Double? = nil) -> Bool {
        guard let idx = positions.firstIndex(where: { $0.id == id }), shares > 0, shares <= 1e12,
              costPrice > 0, costPrice <= 1e12 else { return fail("请核对当前持仓、股数与成本") }
        let oldTodayShares = positions[idx].todayBuyShares
        if oldTodayShares > 0 && shares < oldTodayShares {
            let ratio = shares / oldTodayShares
            positions[idx].todayBuyShares = shares
            positions[idx].todayBuyCost *= ratio
        }
        positions[idx].shares = shares
        positions[idx].costPrice = costPrice
        positions[idx].note = note
        if let fx = entryFxRate, fx > 0 { positions[idx].entryFxRate = fx }
        positions[idx].updatedAt = UserDataVault.isoNow()
        return save()
    }

    func adjustPosition(id: String, isBuy: Bool, deltaShares: Double, tradePrice: Double, feeCny: Double = 0, fxRate: Double = 1.0) -> Bool {
        guard let idx = positions.firstIndex(where: { $0.id == id }), deltaShares > 0 else { return fail("请核对持仓和交易数量") }
        let old = positions[idx]
        let now = FastDateFmt.ymdHmsShanghai()
        let today = String(now.prefix(10))
        guard isBuy || deltaShares <= old.shares else { return fail("卖出数量超过当前持仓") }
        let useFx = fxRate
        guard settle(symbol: old.symbol, name: old.name, isBuy: isBuy, shares: deltaShares, price: tradePrice,
                     fee: feeCny, rate: useFx, day: today) else { return false }
        let oldFx = old.entryFxRate > 0 ? old.entryFxRate : useFx

        if isBuy {
            let unitFeeOrig = (deltaShares > 0 && useFx > 0) ? (feeCny / useFx) / deltaShares : 0
            let effPx = tradePrice + unitFeeOrig
            let newShares = old.shares + deltaShares
            let newCost = (old.shares * old.costPrice + deltaShares * effPx) / max(newShares, 1e-6)
            let newFx = (old.shares * old.costPrice * oldFx + deltaShares * effPx * useFx) / max(old.shares * old.costPrice + deltaShares * effPx, 1e-6)
            positions[idx].shares = newShares
            positions[idx].costPrice = newCost
            positions[idx].entryFxRate = newFx
            positions[idx].updatedAt = now
            if positions[idx].todayBuyDate == today {
                positions[idx].todayBuyShares += deltaShares
                positions[idx].todayBuyCost += deltaShares * effPx
            } else {
                positions[idx].todayBuyDate = today
                positions[idx].todayBuyShares = deltaShares
                positions[idx].todayBuyCost = deltaShares * effPx
            }
            account.trades.insert(PortfolioTradeRecord(
                date: now, symbol: old.symbol, name: old.name, market: old.market,
                isBuy: true, shares: deltaShares, price: tradePrice, feeCny: feeCny,
                fxRate: useFx, realizedPnlCny: 0, note: "加仓"
            ), at: 0)
        } else {
            let soldShares = min(old.shares, deltaShares)
            let realizedCny = (tradePrice * useFx - old.costPrice * oldFx) * soldShares - feeCny
            account.trades.insert(PortfolioTradeRecord(
                date: now, symbol: old.symbol, name: old.name, market: old.market,
                isBuy: false, shares: soldShares, price: tradePrice, feeCny: feeCny,
                fxRate: useFx, realizedPnlCny: (realizedCny * 100).rounded() / 100,
                note: (old.shares - soldShares) <= 0 ? "清仓" : "减仓"
            ), at: 0)
            let rem = old.shares - soldShares
            if rem <= 0 {
                positions.remove(at: idx)
                // Settle eligibility with the sale even when the automatic refresh is disabled.
                if let code = DividendPlanParser.normalizedCNCode(old.symbol),
                   !positions.contains(where: { DividendPlanParser.normalizedCNCode($0.symbol) == code }) {
                    account.entries.removeAll { entry in
                        guard entry.isAutomaticDividend, entry.day > today, let cutoff = entry.entitlementDay,
                              DividendPlanParser.normalizedCNCode(entry.symbol) == code else { return false }
                        return today < cutoff || (today == cutoff && entry.throughRecordDay == true)
                    }
                }
            } else {
                positions[idx].shares = rem
                // 按比例扣减当日买入份额，防止减仓后当日盈亏失真
                if positions[idx].todayBuyDate == today && positions[idx].todayBuyShares > 0 {
                    let ratio = rem / max(old.shares, 1e-6)
                    positions[idx].todayBuyShares *= ratio
                    positions[idx].todayBuyCost *= ratio
                }
                positions[idx].updatedAt = now
            }
        }
        return save()
    }

    func remove(id: String) -> Bool {
        positions.removeAll { $0.id == id }
        return save()
    }

    func clearAll() -> Bool {
        positions.removeAll()
        return save()
    }
}

