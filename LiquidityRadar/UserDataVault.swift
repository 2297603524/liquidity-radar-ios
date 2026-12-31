import Foundation

struct PortfolioTradeRecord: Identifiable, Codable, Hashable {
    var id: String = UUID().uuidString
    var date: String
    var symbol: String
    var name: String
    var market: String
    var isBuy: Bool
    var shares: Double
    var price: Double
    var feeCny: Double
    var fxRate: Double
    var realizedPnlCny: Double // 卖出时记录已实现盈亏（含汇率差与费用），买入为 0
    var note: String = ""
}

/// Signed RMB cents. Only user-confirmed dividends may have a future value date.
struct LedgerCashEntry: Codable, Identifiable, Hashable {
    enum Kind: String, Codable, CaseIterable {
        case deposit, withdrawal, buy, sell, dividend
        var title: String {
            switch self {
            case .deposit: return "充值"
            case .withdrawal: return "提现"
            case .buy: return "买入"
            case .sell: return "卖出"
            case .dividend: return "分红"
            }
        }
    }
    var id = UUID().uuidString
    let kind: Kind
    let day: String
    let cents: Int64
    var symbol = ""
    var note = ""

    // Optional metadata keeps old v14 backups readable.
    var entitlementDay: String? = nil
    var automatic: Bool? = nil
    var throughRecordDay: Bool? = nil
    var isAutomaticDividend: Bool {
        kind == .dividend && (automatic ?? note.hasPrefix(AutoDividendCalculator.autoNotePrefix))
    }

    static let maximum: Int64 = 100_000_000_000_000
    static func shareText(_ shares: Double) -> String {
        String(format: "%.8f", locale: Locale(identifier: "en_US_POSIX"), shares)
            .replacingOccurrences(of: #"\.?0+$"#, with: "", options: .regularExpression)
    }

    static func amount(_ input: String) -> Int64? {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.count <= 16, text.range(of: #"^[0-9]+(\.[0-9]{1,2})?$"#, options: .regularExpression) != nil,
              let value = Decimal(string: text, locale: Locale(identifier: "en_US_POSIX")),
              value > 0, value <= Decimal(maximum / 100) else { return nil }
        return NSDecimalNumber(decimal: value * 100).int64Value
    }

    static func settlement(isBuy: Bool, shares: Double, price: Double, rate: Double, fee: Double) -> Int64? {
        guard [shares, price, rate].allSatisfy({ $0 > 0 && $0 <= 1e12 }), fee >= 0, fee <= 1e12 else { return nil }
        let posix = Locale(identifier: "en_US_POSIX")
        guard let count = Decimal(string: String(shares), locale: posix),
              let unit = Decimal(string: String(price), locale: posix),
              let fx = Decimal(string: String(rate), locale: posix),
              let fees = Decimal(string: String(fee), locale: posix) else { return nil }
        let gross = count * unit * fx
        var raw = (isBuy ? gross + fees : gross - fees) * 100
        var rounded = Decimal()
        NSDecimalRound(&rounded, &raw, 0, .plain)
        guard rounded > 0, rounded <= Decimal(maximum) else { return nil }
        let cents = NSDecimalNumber(decimal: rounded).int64Value
        return isBuy ? -cents : cents
    }

    var dividendKey: String {
        let code = PinyinHelper.normalized(symbol).uppercased()
        let normalized = code.replacingOccurrences(of: #"^(SH|SZ|BJ)(?=[0-9]{6}$)"#, with: "", options: .regularExpression)
        return normalized + "|" + day
    }

    static func validDay(_ day: String) -> Bool {
        let parts = day.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3, (1900...9999).contains(parts[0]),
              (1...12).contains(parts[1]), (1...31).contains(parts[2]) else { return false }
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Asia/Shanghai") ?? .current
        guard let date = cal.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2])) else { return false }
        return FastDateFmt.ymdShanghai(date) == day
    }
}

struct LedgerCashSummary {
    var cash: Int64 = 0
    var funding: Int64 = 0
    var paid: Int64 = 0
    var pending: Int64 = 0
    var nextDay: String?
    var yuan: Double { Double(cash) / 100 }
    func exposure(_ marketValue: Double) -> Double {
        marketValue > 0 ? marketValue / (marketValue + yuan) : 0
    }
}

struct LedgerAccount: Codable {
    var entries: [LedgerCashEntry] = []
    var dismissedKeys: Set<String>? = nil
    var trades: [PortfolioTradeRecord] = []

    func summary(on day: String) -> LedgerCashSummary {
        var result = LedgerCashSummary()
        for item in entries {
            if item.day > day {
                if item.kind == .dividend {
                    result.pending += item.cents
                    result.nextDay = min(result.nextDay ?? item.day, item.day)
                }
                continue
            }
            result.cash += item.cents
            if item.kind == .dividend { result.paid += item.cents }
            if item.kind == .deposit || item.kind == .withdrawal { result.funding += item.cents }
        }
        return result
    }

    func problem(with item: LedgerCashEntry, today: String) -> String? {
        guard !item.id.isEmpty, !entries.contains(where: { $0.id == item.id }),
              LedgerCashEntry.validDay(item.day), item.kind == .dividend || item.day == today,
              (-LedgerCashEntry.maximum...LedgerCashEntry.maximum).contains(item.cents), item.cents != 0,
              (item.cents < 0) == (item.kind == .buy || item.kind == .withdrawal) else { return "金额或日期无效" }
        if item.kind == .dividend {
            guard !PinyinHelper.normalized(item.symbol).isEmpty else { return "请选择或填写分红代码" }
            let key = item.dividendKey
            if entries.contains(where: { $0.kind == .dividend && $0.dividendKey == key }) {
                return "这个代码当天已有分红，请核对资金流水"
            }
        }
        let balance = summary(on: today)
        guard balance.cash + item.cents >= 0 else { return "可用现金不足，请先在持仓账本充值" }
        guard entries.reduce(Int64(0), { $0 + abs($1.cents) }) <= 1_000_000_000_000_000_000 - abs(item.cents)
        else { return "超出账本金额上限" }
        return nil
    }

    func valid(on today: String) -> Bool {
        var ids = Set<String>(), dividends = Set<String>(), days = Set<String>()
        var turnover: Int64 = 0
        for e in entries {
            guard !e.id.isEmpty, ids.insert(e.id).inserted,
                  (-LedgerCashEntry.maximum...LedgerCashEntry.maximum).contains(e.cents), e.cents != 0,
                  (e.cents < 0) == (e.kind == .withdrawal || e.kind == .buy),
                  e.kind == .dividend || e.day <= today,
                  days.contains(e.day) || LedgerCashEntry.validDay(e.day) else { return false }
            if let cutoff = e.entitlementDay {
                guard e.kind == .dividend, LedgerCashEntry.validDay(cutoff), cutoff <= e.day else { return false }
            }
            days.insert(e.day)
            if e.kind == .dividend || e.kind == .buy || e.kind == .sell {
                guard !PinyinHelper.normalized(e.symbol).isEmpty else { return false }
            }
            if e.kind == .dividend && !dividends.insert(e.dividendKey).inserted { return false }
            turnover += abs(e.cents)
            if turnover > 1_000_000_000_000_000_000 { return false }
        }
        var balance: Int64 = 0
        for entry in entries.enumerated().sorted(by: { ($0.element.day, $0.offset) < ($1.element.day, $1.offset) }) {
            balance += entry.element.cents
            if balance < 0 { return false }
        }
        return Set(trades.map(\.id)).count == trades.count && trades.allSatisfy {
            !$0.id.isEmpty && !$0.symbol.isEmpty && $0.shares > 0 && $0.shares <= 1e12 &&
            $0.price > 0 && $0.price <= 1e12 && (0...1e12).contains($0.feeCny) && $0.fxRate > 0 &&
            $0.fxRate <= 1e12 && LedgerCashEntry.validDay(String($0.date.prefix(10))) && String($0.date.prefix(10)) <= today
        }
    }
}

// MARK: - 自动分红解析与核算引擎（纯 Foundation，支持 A 股与场内 ETF）

struct DividendEvent: Identifiable, Hashable {
    let code: String
    let symbol: String
    let name: String
    let reportDate: String
    let noticeDate: String
    let recordDate: String
    let exDate: String
    let payDate: String
    let progress: String
    let planText: String
    let pretaxCashPer10: Double?
    let isETF: Bool
    let source: String

    var effectivePayDay: String {
        if LedgerCashEntry.validDay(payDate) { return payDate }
        return ""
    }

    var id: String {
        "\(code)_\(effectivePayDay)_\(reportDate)_\(String(planText.prefix(24)))"
    }

    var cashPerShare: Double? {
        DividendPlanParser.parseCashPerShare(planText: planText, pretaxPer10: pretaxCashPer10, isETF: isETF)
    }

    var canceled: Bool {
        ["取消", "否决", "未通过", "停止", "不分配", "不派"].contains {
            progress.contains($0) || planText.contains($0)
        }
    }

    var isActionable: Bool {
        guard !canceled, LedgerCashEntry.validDay(payDate) else { return false }
        let hasRecord = LedgerCashEntry.validDay(recordDate)
        let hasEx = LedgerCashEntry.validDay(exDate)
        guard hasRecord || hasEx, !hasRecord || recordDate <= payDate,
              !hasEx || exDate <= payDate, !(hasRecord && hasEx) || recordDate <= exDate else { return false }
        return cashPerShare != nil &&
        DividendPlanParser.isActionableProgress(progress, isETF: isETF)
    }
}

enum DividendPlanParser {
    private static let sixDigitRegex = try? NSRegularExpression(pattern: #"^[0-9]{6}$"#)
    private static let prefixRegex = try? NSRegularExpression(pattern: #"^(SH|SZ|BJ)(?=[0-9]{6}$)"#)
    private static let per10UnitRegex = try? NSRegularExpression(pattern: #"每\s*10\s*份[^派]*派(?:发现金红利|现金红利|现金|息|发)?\s*([0-9]+(?:\.[0-9]+)?)\s*元"#)
    private static let per1UnitRegex = try? NSRegularExpression(pattern: #"每\s*份[^派]*派(?:发现金红利|现金红利|现金|息|发)?\s*([0-9]+(?:\.[0-9]+)?)\s*元"#)
    private static let genericPlanRegex = try? NSRegularExpression(pattern: #"([0-9]+(?:\.[0-9]+)?)[^派]*派(?:发现金红利|现金红利|现金|息|发)?\s*([0-9]+(?:\.[0-9]+)?)\s*元"#)

    static func normalizedCNCode(_ symbolOrCode: String) -> String? {
        let norm = PinyinHelper.normalized(symbolOrCode).uppercased()
        guard !norm.isEmpty else { return nil }
        let stripped: String
        if let rx = prefixRegex {
            stripped = rx.stringByReplacingMatches(in: norm, range: NSRange(norm.startIndex..., in: norm), withTemplate: "")
        } else {
            stripped = norm
        }
        guard let rx6 = sixDigitRegex,
              rx6.firstMatch(in: stripped, range: NSRange(stripped.startIndex..., in: stripped)) != nil else {
            return nil
        }
        return stripped
    }

    static func isSupportedCNOrETF(market: String, symbol: String) -> Bool {
        (market == "CN" || market == "ETF") && normalizedCNCode(symbol) != nil
    }

    static func isActionableProgress(_ progress: String, isETF: Bool) -> Bool {
        let blocked = ["取消", "否决", "未通过", "停止", "不分配", "不派", "预披露", "预案", "未实施", "暂缓"]
        if blocked.contains(where: { progress.contains($0) }) { return false }
        return isETF || progress.contains("实施") || progress.contains("派息")
    }

    static func parseCashPerShare(planText: String, pretaxPer10: Double? = nil, isETF: Bool = false) -> Double? {
        if ["美元", "港元", "港币", "取消", "不派", "不分配"].contains(where: { planText.contains($0) }) { return nil }
        if let p10 = pretaxPer10, p10 > 0, p10.isFinite {
            return p10 / 10.0
        }
        let compact = planText.replacingOccurrences(of: " ", with: "")
            .replacingOccurrences(of: "\t", with: "")
            .replacingOccurrences(of: "\n", with: "")
            .replacingOccurrences(of: "\r", with: "")
        guard !compact.isEmpty else { return nil }
        let excluded = ["不超过", "不低于", "不少于", "上限", "美元", "港元", "港币", "USD", "HKD"]
        let upper = compact.uppercased()
        if excluded.contains(where: { compact.contains($0) || upper.contains($0) }) { return nil }

        let fullRange = NSRange(compact.startIndex..., in: compact)
        if let rx = per10UnitRegex,
           let m = rx.firstMatch(in: compact, range: fullRange),
           m.numberOfRanges >= 2,
           let r1 = Range(m.range(at: 1), in: compact),
           let cash = Double(compact[r1]), cash > 0, cash.isFinite {
            return cash / 10.0
        }
        if let rx = per1UnitRegex,
           let m = rx.firstMatch(in: compact, range: fullRange),
           m.numberOfRanges >= 2,
           let r1 = Range(m.range(at: 1), in: compact),
           let cash = Double(compact[r1]), cash > 0, cash.isFinite {
            return cash
        }
        if let rx = genericPlanRegex,
           let m = rx.firstMatch(in: compact, range: fullRange),
           m.numberOfRanges >= 3,
           let rBase = Range(m.range(at: 1), in: compact),
           let rCash = Range(m.range(at: 2), in: compact),
           let base = Double(compact[rBase]),
           let cash = Double(compact[rCash]),
           base > 0, cash > 0, base.isFinite, cash.isFinite {
            let value = cash / base
            return (value > 0 && value.isFinite) ? value : nil
        }
        _ = isETF
        return nil
    }
}

struct AutoDividendMatch: Identifiable, Hashable {
    enum Status: Hashable {
        case readyToPost
        case updatePending(existingId: String, oldCents: Int64)
        case alreadyRecorded(existingId: String)
        case dismissed
        case ineligible(reason: String)
    }

    let id: String
    let positionSymbol: String
    let positionName: String
    let event: DividendEvent
    let eligibleShares: Double
    let cashPerShare: Double
    let payoutCents: Int64
    let entry: LedgerCashEntry?
    let status: Status
}

enum AutoDividendCalculator {
    static let autoNotePrefix = "自动同步"

    private static func formatShares(_ shares: Double) -> String {
        if abs(shares.rounded() - shares) < 1e-6 {
            return String(format: "%.0f", shares)
        }
        return String(format: "%.2f", shares)
    }

    private static func formatRate(_ rate: Double) -> String {
        if abs(rate.rounded() - rate) < 1e-6 {
            return String(format: "%.0f", rate)
        }
        return String(format: "%.1f", rate)
    }

    static func makeAutoNote(event: DividendEvent, shares: Double, taxRatePct: Double) -> String {
        let unit = event.isETF ? "份" : "股"
        let clampedTax = event.isETF ? 0.0 : min(max(taxRatePct, 0), 50)
        let taxTag = event.isETF ? "·免税" : (clampedTax > 0 ? "·扣税\(formatRate(clampedTax))%" : "")
        let raw = "\(autoNotePrefix) · \(event.planText) · \(formatShares(shares))\(unit)\(taxTag) · \(event.source)"
        return String(raw.prefix(160))
    }

    static func effectiveStartDay(for position: PortfolioPosition, today: String) -> String {
        if LedgerCashEntry.validDay(position.openedDate) { return position.openedDate }
        let updatedDay = String(position.updatedAt.prefix(10))
        if LedgerCashEntry.validDay(updatedDay) { return updatedDay }
        return today
    }

    static func eligibleShares(for position: PortfolioPosition, recordDay: String, exDay: String, trades: [PortfolioTradeRecord]) -> Double {
        guard let posCode = DividendPlanParser.normalizedCNCode(position.symbol) else { return 0 }
        let hasValidRecord = LedgerCashEntry.validDay(recordDay)
        let hasValidEx = LedgerCashEntry.validDay(exDay)
        var sharesAtRecord = position.shares
        for trade in trades {
            guard DividendPlanParser.normalizedCNCode(trade.symbol) == posCode else { continue }
            let tDay = String(trade.date.prefix(10))
            guard LedgerCashEntry.validDay(tDay) else { continue }
            let isAfterCutoff: Bool
            if hasValidRecord {
                isAfterCutoff = tDay > recordDay
            } else if hasValidEx {
                isAfterCutoff = tDay >= exDay
            } else {
                continue
            }
            if isAfterCutoff {
                if trade.isBuy {
                    sharesAtRecord -= trade.shares
                } else {
                    sharesAtRecord += trade.shares
                }
            }
        }
        return sharesAtRecord > 1e-6 ? sharesAtRecord : 0
    }

    static func payoutCents(shares: Double, cashPerShare: Double, taxRatePct: Double, isETF: Bool) -> Int64? {
        guard taxRatePct.isFinite, shares > 0, cashPerShare > 0, shares.isFinite, cashPerShare.isFinite, shares <= 1e12, cashPerShare <= 1e12 else {
            return nil
        }
        let effectiveTax = isETF ? 0.0 : min(max(taxRatePct, 0), 50)
        let netFactor = 1.0 - effectiveTax / 100.0
        guard netFactor > 0 else { return nil }
        let posix = Locale(identifier: "en_US_POSIX")
        guard let count = Decimal(string: String(shares), locale: posix),
              let perShare = Decimal(string: String(cashPerShare), locale: posix),
              let factor = Decimal(string: String(netFactor), locale: posix) else {
            return nil
        }
        var raw = count * perShare * factor * 100
        var rounded = Decimal()
        NSDecimalRound(&rounded, &raw, 0, .plain)
        guard rounded > 0, rounded <= Decimal(LedgerCashEntry.maximum) else { return nil }
        return NSDecimalNumber(decimal: rounded).int64Value
    }

    private static func sourcePriority(_ source: String) -> Int {
        switch source {
        case "东财实时", "天天基金实时": return 3
        case "榜单实时": return 2
        default: return 1
        }
    }

    static func deduplicateEvents(_ events: [DividendEvent]) -> [DividendEvent] {
        var bestByKey: [String: DividendEvent] = [:]
        for event in events {
            let pay = event.effectivePayDay
            let key = LedgerCashEntry.validDay(event.exDate) ? "\(event.code)|ex|\(event.exDate)"
                : (pay.isEmpty ? "\(event.code)|\(event.reportDate)|\(event.noticeDate)" : "\(event.code)|\(pay)")
            if let existing = bestByKey[key] {
                let pNew = sourcePriority(event.source)
                let pOld = sourcePriority(existing.source)
                let canceled = ["暂缓", "未实施"]
                let newBlocked = event.canceled || canceled.contains { event.progress.contains($0) || event.planText.contains($0) }
                let oldBlocked = existing.canceled || canceled.contains { existing.progress.contains($0) || existing.planText.contains($0) }
                if newBlocked != oldBlocked {
                    if pNew > pOld || (newBlocked && pNew == pOld) { bestByKey[key] = event }
                } else if event.isActionable != existing.isActionable {
                    if event.isActionable { bestByKey[key] = event }
                } else if pNew > pOld {
                    bestByKey[key] = event
                } else if pNew == pOld {
                    let newScore = (LedgerCashEntry.validDay(event.recordDate) ? 2 : 0) + (event.pretaxCashPer10 != nil ? 1 : 0)
                    let oldScore = (LedgerCashEntry.validDay(existing.recordDate) ? 2 : 0) + (existing.pretaxCashPer10 != nil ? 1 : 0)
                    if newScore > oldScore {
                        bestByKey[key] = event
                    }
                }
            } else {
                bestByKey[key] = event
            }
        }
        return bestByKey.values.sorted {
            if $0.effectivePayDay != $1.effectivePayDay {
                return $0.effectivePayDay > $1.effectivePayDay
            }
            if $0.reportDate != $1.reportDate {
                return $0.reportDate > $1.reportDate
            }
            return $0.code < $1.code
        }
    }

    static func evaluate(
        positions: [PortfolioPosition],
        account: LedgerAccount,
        events: [DividendEvent],
        today: String,
        taxRatePct: Double,
        dismissedKeys: Set<String>
    ) -> (matches: [AutoDividendMatch], stalePendingIds: [String]) {
        let deduped = deduplicateEvents(events)
        var eventsByCode: [String: [DividendEvent]] = [:]
        for ev in deduped {
            eventsByCode[ev.code, default: []].append(ev)
        }

        var existingByKey: [String: LedgerCashEntry] = [:]
        for e in account.entries where e.kind == .dividend {
            existingByKey[e.dividendKey] = e
        }

        var heldCodes = Set<String>()
        var matches: [AutoDividendMatch] = []
        var evaluatedSharesByKey: [String: Double] = [:]

        for pos in positions {
            guard DividendPlanParser.isSupportedCNOrETF(market: pos.market, symbol: pos.symbol),
                  let code = DividendPlanParser.normalizedCNCode(pos.symbol) else { continue }
            heldCodes.insert(code)
            let codeEvents = eventsByCode[code] ?? []
            let startDay = effectiveStartDay(for: pos, today: today)
            let normSymbol = PinyinHelper.normalized(pos.symbol).uppercased()

            for ev in codeEvents {
                guard ev.isActionable, let cps = ev.cashPerShare else { continue }
                let hasValidRecord = LedgerCashEntry.validDay(ev.recordDate)
                let cutoffExDay = LedgerCashEntry.validDay(ev.exDate) ? ev.exDate : ev.recordDate
                let dateEligible: Bool
                if hasValidRecord {
                    dateEligible = startDay <= ev.recordDate
                } else {
                    dateEligible = startDay < ev.exDate
                }

                let eligShares = eligibleShares(for: pos, recordDay: ev.recordDate, exDay: ev.exDate, trades: account.trades)
                let key = "\(code)|\(ev.effectivePayDay)"
                evaluatedSharesByKey[key] = dateEligible ? eligShares : 0

                if !dateEligible {
                    let refCents = payoutCents(shares: pos.shares, cashPerShare: cps, taxRatePct: taxRatePct, isETF: ev.isETF) ?? 0
                    let reason = hasValidRecord ? "建仓晚于登记日" : "建仓晚于除权前"
                    matches.append(AutoDividendMatch(
                        id: "\(pos.id)_\(ev.id)",
                        positionSymbol: pos.symbol,
                        positionName: pos.name,
                        event: ev,
                        eligibleShares: 0,
                        cashPerShare: cps,
                        payoutCents: refCents,
                        entry: nil,
                        status: .ineligible(reason: reason)
                    ))
                    continue
                }

                if eligShares <= 0 {
                    let refCents = payoutCents(shares: pos.shares, cashPerShare: cps, taxRatePct: taxRatePct, isETF: ev.isETF) ?? 0
                    matches.append(AutoDividendMatch(
                        id: "\(pos.id)_\(ev.id)",
                        positionSymbol: pos.symbol,
                        positionName: pos.name,
                        event: ev,
                        eligibleShares: 0,
                        cashPerShare: cps,
                        payoutCents: refCents,
                        entry: nil,
                        status: .ineligible(reason: "登记日无持股")
                    ))
                    continue
                }

                guard let cents = payoutCents(shares: eligShares, cashPerShare: cps, taxRatePct: taxRatePct, isETF: ev.isETF) else {
                    continue
                }

                let entry = LedgerCashEntry(
                    kind: .dividend,
                    day: ev.effectivePayDay,
                    cents: cents,
                    symbol: normSymbol,
                    note: makeAutoNote(event: ev, shares: eligShares, taxRatePct: taxRatePct),
                    entitlementDay: hasValidRecord ? ev.recordDate : ev.exDate, automatic: true, throughRecordDay: hasValidRecord
                )

                let status: AutoDividendMatch.Status
                if let existing = existingByKey[entry.dividendKey] {
                    if existing.day > today && existing.isAutomaticDividend && (hasValidRecord ? today <= ev.recordDate : today < cutoffExDay) && existing.cents != cents {
                        status = .updatePending(existingId: existing.id, oldCents: existing.cents)
                    } else {
                        status = .alreadyRecorded(existingId: existing.id)
                    }
                } else if let legacy = existingByKey["\(code)|\(ev.exDate)"],
                          legacy.automatic == nil, legacy.isAutomaticDividend {
                    // Older ledgers sometimes used ex-date as payout date. Never silently credit twice.
                    status = .alreadyRecorded(existingId: legacy.id)
                } else if dismissedKeys.contains(entry.dividendKey) {
                    status = .dismissed
                } else {
                    status = .readyToPost
                }

                matches.append(AutoDividendMatch(
                    id: "\(pos.id)_\(ev.id)",
                    positionSymbol: pos.symbol,
                    positionName: pos.name,
                    event: ev,
                    eligibleShares: eligShares,
                    cashPerShare: cps,
                    payoutCents: cents,
                    entry: entry,
                    status: status
                ))
            }
        }

        var stalePendingIds: [String] = []
        for existing in account.entries where existing.kind == .dividend && existing.day > today && existing.isAutomaticDividend {
            guard let code = DividendPlanParser.normalizedCNCode(existing.symbol) else { continue }
            // Only confirmed cancellation of a matching future automatic entry can remove it.
            if eventsByCode[code]?.contains(where: {
                $0.canceled && $0.effectivePayDay == existing.day && sourcePriority($0.source) >= 2
            }) == true {
                stalePendingIds.append(existing.id)
                continue
            }
            // A sale after the record date does not forfeit a pending payout.
            let known = eventsByCode[code]?.first { $0.effectivePayDay == existing.day && $0.isActionable }
            let cutoff = existing.entitlementDay ?? known.map {
                LedgerCashEntry.validDay($0.recordDate) ? $0.recordDate : $0.exDate
            }
            guard let cutoff, LedgerCashEntry.validDay(cutoff) else { continue }
            let inclusive = existing.throughRecordDay ?? (known?.recordDate == cutoff)
            guard today < cutoff || (today == cutoff && inclusive) else { continue }
            if !heldCodes.contains(code) {
                stalePendingIds.append(existing.id)
                continue
            }
            let key = existing.dividendKey
            if let eligible = evaluatedSharesByKey[key], eligible <= 0 {
                stalePendingIds.append(existing.id)
            }
        }

        matches.sort {
            if $0.event.effectivePayDay != $1.event.effectivePayDay {
                return $0.event.effectivePayDay > $1.event.effectivePayDay
            }
            return $0.positionSymbol < $1.positionSymbol
        }
        return (matches, stalePendingIds)
    }
}

// MARK: - 观潮 v12.0 永久用户数据保险库（Documents 原子双持久化 + 向前/向后兼容 Schema + 一键导入导出）

struct UserDataBackupPayload: Codable {
    var schemaVersion: Int
    var exportedAt: String
    var universalWatchlist: [UniversalWatchItem]
    var watchlistIds: [String]
    var alerts: [PriceAlert]
    var positions: [PortfolioPosition]
    var ledgerAccount: LedgerAccount?
    var executions: [DCAExecutionRecord] = []
    var monthlyDCALimit: Double?
    var dcaPlans: [DCAPlanItem]
    var searchHistory: [String]
    var themeRaw: String?
    var intlColors: Bool?
    var glassOpacity: Double?

    init(
        schemaVersion: Int = 13,
        exportedAt: String = UserDataVault.isoNow(),
        universalWatchlist: [UniversalWatchItem] = [],
        watchlistIds: [String] = [],
        alerts: [PriceAlert] = [],
        positions: [PortfolioPosition] = [],
        dcaPlans: [DCAPlanItem] = [],
        searchHistory: [String] = [],
        themeRaw: String? = nil,
        intlColors: Bool? = nil,
        glassOpacity: Double? = nil
    ) {
        self.schemaVersion = schemaVersion
        self.exportedAt = exportedAt
        self.universalWatchlist = universalWatchlist
        self.watchlistIds = watchlistIds
        self.alerts = alerts
        self.positions = positions
        self.dcaPlans = dcaPlans
        self.searchHistory = searchHistory
        self.themeRaw = themeRaw
        self.intlColors = intlColors
        self.glassOpacity = glassOpacity
    }

    private enum CodingKeys: String, CodingKey {
        case schemaVersion, exportedAt, universalWatchlist, watchlistIds, alerts, positions, dcaPlans, executions, monthlyDCALimit, searchHistory, themeRaw, intlColors, glassOpacity, ledgerAccount
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.schemaVersion = (try? c.decodeIfPresent(Int.self, forKey: .schemaVersion)) ?? 13
        self.exportedAt = (try? c.decodeIfPresent(String.self, forKey: .exportedAt)) ?? ""
        self.universalWatchlist = (try? c.decodeIfPresent([UniversalWatchItem].self, forKey: .universalWatchlist)) ?? []
        self.watchlistIds = (try? c.decodeIfPresent([String].self, forKey: .watchlistIds)) ?? []
        self.alerts = (try? c.decodeIfPresent([PriceAlert].self, forKey: .alerts)) ?? []
        ledgerAccount = try c.decodeIfPresent(LedgerAccount.self, forKey: .ledgerAccount)
        if ledgerAccount != nil {
            positions = try c.decode([PortfolioPosition].self, forKey: .positions)
        } else {
            self.positions = (try? c.decodeIfPresent([PortfolioPosition].self, forKey: .positions)) ?? []
        }
        self.monthlyDCALimit = try? c.decodeIfPresent(Double.self, forKey: .monthlyDCALimit)
        self.executions = (try? c.decodeIfPresent([DCAExecutionRecord].self, forKey: .executions)) ?? []
        self.dcaPlans = (try? c.decodeIfPresent([DCAPlanItem].self, forKey: .dcaPlans)) ?? []
        self.searchHistory = (try? c.decodeIfPresent([String].self, forKey: .searchHistory)) ?? []
        self.themeRaw = try? c.decodeIfPresent(String.self, forKey: .themeRaw)
        self.intlColors = try? c.decodeIfPresent(Bool.self, forKey: .intlColors)
        self.glassOpacity = try? c.decodeIfPresent(Double.self, forKey: .glassOpacity)
    }
}

/// 跨版本永不丢数据守护引擎：将自选、持仓、预警、搜索历史与偏好同步镜像至 Documents/GuanChaoUserVault/user_state_v1.json
final class UserDataVault {
    static let shared = UserDataVault()

    private let lock = NSLock()
    private let seededKey = "lr.v12.hasSeededDefaults"
    private let searchHistoryKey = "lr.v12.search.history"

    private var vaultDirURL: URL? {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first?
            .appendingPathComponent("GuanChaoUserVault", isDirectory: true)
    }

    private var vaultFileURL: URL? {
        vaultDirURL?.appendingPathComponent("user_state_v1.json")
    }

    private init() {
        if let dir = vaultDirURL {
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }
    }

    static func isoNow() -> String {
        FastDateFmt.ymdHms()
    }

    var hasSeededBefore: Bool {
        if UserDefaults.standard.bool(forKey: seededKey) { return true }
        if let u = vaultFileURL, FileManager.default.fileExists(atPath: u.path) { return true }
        return false
    }

    func markSeeded() {
        UserDefaults.standard.set(true, forKey: seededKey)
    }

    /// 读取持久化镜像文件（若不存在返回 nil）
    func loadVault() -> UserDataBackupPayload? {
        lock.lock(); defer { lock.unlock() }
        guard let url = vaultFileURL,
              let data = try? Data(contentsOf: url),
              let payload = try? JSONDecoder().decode(UserDataBackupPayload.self, from: data) else {
            return nil
        }
        return payload
    }

    /// 原子更新保险库（支持局部字段更新，避免互相覆盖）
    @discardableResult
    func updateVault(
        universalWatchlist: [UniversalWatchItem]? = nil,
        watchlistIds: [String]? = nil,
        alerts: [PriceAlert]? = nil,
        positions: [PortfolioPosition]? = nil,
        ledgerAccount: LedgerAccount? = nil,
        dcaPlans: [DCAPlanItem]? = nil,
        executions: [DCAExecutionRecord]? = nil,
        monthlyDCALimit: Double? = nil,
        searchHistory: [String]? = nil
    ) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        let previous = loadVaultUnlocked()
        if previous == nil, let url = vaultFileURL, FileManager.default.fileExists(atPath: url.path) { return false }
        var current = previous ?? UserDataBackupPayload()
        if let ledgerAccount {
            current.schemaVersion = 14
            current.ledgerAccount = ledgerAccount
        }
        if let uw = universalWatchlist { current.universalWatchlist = uw }
        if let wi = watchlistIds { current.watchlistIds = wi }
        if let al = alerts { current.alerts = al }
        if let po = positions { current.positions = po }
        if let dp = dcaPlans { current.dcaPlans = dp }
        if let executions { current.executions = executions }
        if let monthlyDCALimit { current.monthlyDCALimit = monthlyDCALimit }
        if let sh = searchHistory { current.searchHistory = sh }
        current.exportedAt = Self.isoNow()
        current.themeRaw = UserDefaults.standard.string(forKey: "lr.v5.theme")
        current.intlColors = UserDefaults.standard.bool(forKey: "lr.v5.intlColors")
        let gOp = UserDefaults.standard.double(forKey: "lr.v12.glassOpacity")
        if gOp > 0 { current.glassOpacity = gOp }
        guard saveVaultUnlocked(current) else { return false }
        UserDefaults.standard.set(true, forKey: seededKey)
        return true
    }

    func loadSearchHistory() -> [String] {
        if let arr = UserDefaults.standard.stringArray(forKey: searchHistoryKey) {
            return arr
        }
        if let v = loadVault(), !v.searchHistory.isEmpty {
            UserDefaults.standard.set(v.searchHistory, forKey: searchHistoryKey)
            return v.searchHistory
        }
        return []
    }

    func saveSearchHistory(_ items: [String]) {
        let trimmed = Array(items.prefix(12))
        UserDefaults.standard.set(trimmed, forKey: searchHistoryKey)
        updateVault(searchHistory: trimmed)
    }

    func exportJSONString(
        universalWatchlist: [UniversalWatchItem],
        watchlistIds: [String],
        alerts: [PriceAlert],
        positions: [PortfolioPosition],
        ledgerAccount: LedgerAccount? = nil,
        dcaPlans: [DCAPlanItem]? = nil
    ) -> String {
        var payload = UserDataBackupPayload(
            schemaVersion: 13,
            exportedAt: Self.isoNow(),
            universalWatchlist: universalWatchlist,
            watchlistIds: watchlistIds,
            alerts: alerts,
            positions: positions,
            dcaPlans: dcaPlans ?? (loadVault()?.dcaPlans ?? []),
            searchHistory: loadSearchHistory(),
            themeRaw: UserDefaults.standard.string(forKey: "lr.v5.theme"),
            intlColors: UserDefaults.standard.bool(forKey: "lr.v5.intlColors"),
            glassOpacity: UserDefaults.standard.object(forKey: "lr.v12.glassOpacity") as? Double ?? 0.70
        )
        let archived = loadVault()
        payload.ledgerAccount = ledgerAccount ?? archived?.ledgerAccount
        if payload.ledgerAccount != nil { payload.schemaVersion = 14 }
        payload.executions = archived?.executions ?? []
        payload.monthlyDCALimit = UserDefaults.standard.object(forKey: "lr.v13.dca.limit") as? Double ?? archived?.monthlyDCALimit
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? enc.encode(payload), let str = String(data: data, encoding: .utf8) else {
            return "{}"
        }
        return str
    }

    func parseImportJSON(_ raw: String) -> Result<UserDataBackupPayload, Error> {
        guard let data = raw.trimmingCharacters(in: .whitespacesAndNewlines).data(using: .utf8) else {
            return .failure(NSError(domain: "UserDataVault", code: 1, userInfo: [NSLocalizedDescriptionKey: "备份文本编码无效"]))
        }
        do {
            let decoder = JSONDecoder()
            let payload = try decoder.decode(UserDataBackupPayload.self, from: data)
            guard payload.dcaPlans.allSatisfy({ !$0.code.isEmpty && (0.01...1e10).contains($0.baseMonthlyAmount) && (1...28).contains($0.paydayDay) && (0...1000000).contains($0.totalExecutedCount) && $0.totalExecutedAmount >= 0 }),
                  Set(payload.dcaPlans.map(\.id)).count == payload.dcaPlans.count,
                  Set(payload.dcaPlans.map { $0.code.uppercased() }).count == payload.dcaPlans.count,
                  payload.executions.allSatisfy({ (0.01...1e10).contains($0.amount) && !$0.planId.isEmpty && PlanCalendar.period($0.date, frequency: "每月") != nil }),
                  Set(payload.executions.map(\.id)).count == payload.executions.count else {
                throw NSError(domain: "UserDataVault", code: 4, userInfo: [NSLocalizedDescriptionKey: "计划重复或金额、日期无效"])
            }
            // 对外部导入严格验证，不能让兼容旧镜像的容错解码把坏备份当作恢复成功。
            guard let fields = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                  (1...14).contains(payload.schemaVersion),
                  (payload.schemaVersion == 14) == (payload.ledgerAccount != nil),
                  payload.ledgerAccount?.valid(on: FastDateFmt.ymdShanghai()) ?? true,
                  fields["schemaVersion"] == nil || fields["schemaVersion"] as? Int == payload.schemaVersion,
                  fields["universalWatchlist"] == nil || (fields["universalWatchlist"] as? [Any])?.count == payload.universalWatchlist.count,
                  fields["positions"] == nil || (fields["positions"] as? [Any])?.count == payload.positions.count,
                  fields["alerts"] == nil || (fields["alerts"] as? [Any])?.count == payload.alerts.count,
                  fields["monthlyDCALimit"] == nil || (0...1e10).contains(payload.monthlyDCALimit ?? -1),
                  fields["executions"] == nil || (fields["executions"] as? [Any])?.count == payload.executions.count,
                  fields["dcaPlans"] == nil || (fields["dcaPlans"] as? [Any])?.count == payload.dcaPlans.count,
                  fields["watchlistIds"] == nil || (fields["watchlistIds"] as? [String]) == payload.watchlistIds,
                  fields["searchHistory"] == nil || (fields["searchHistory"] as? [String]) == payload.searchHistory,
                  !payload.universalWatchlist.isEmpty || !payload.positions.isEmpty || !payload.alerts.isEmpty || !payload.dcaPlans.isEmpty ||
                    payload.ledgerAccount != nil || !payload.searchHistory.isEmpty || !payload.watchlistIds.isEmpty || !payload.executions.isEmpty || payload.monthlyDCALimit != nil || payload.themeRaw != nil ||
                    payload.intlColors != nil || payload.glassOpacity != nil,
                  payload.positions.allSatisfy({ !$0.symbol.isEmpty && $0.shares > 0 && $0.shares <= 1e12 && (0...1e12).contains($0.costPrice) && (0...1e12).contains($0.entryFxRate) }),
                  payload.universalWatchlist.allSatisfy({ !$0.key.isEmpty }),
                  payload.alerts.allSatisfy({ !$0.assetId.isEmpty }),
                  Set(payload.positions.map(\.id)).count == payload.positions.count,
                  Set(payload.alerts.map(\.id)).count == payload.alerts.count,
                  Set(payload.universalWatchlist.map(\.id)).count == payload.universalWatchlist.count,
                  (0.0...1.0).contains(payload.glassOpacity ?? 0.7) else {
                return .failure(NSError(domain: "UserDataVault", code: 3, userInfo: [NSLocalizedDescriptionKey: "备份内容为空、重复、损坏或版本不兼容。未更改当前数据。"]))
            }
            return .success(payload)
        } catch {
            return .failure(NSError(domain: "UserDataVault", code: 2, userInfo: [NSLocalizedDescriptionKey: "JSON 格式解析失败：\(error.localizedDescription)"]))
        }
    }

    private func loadVaultUnlocked() -> UserDataBackupPayload? {
        guard let url = vaultFileURL,
              let data = try? Data(contentsOf: url),
              let payload = try? JSONDecoder().decode(UserDataBackupPayload.self, from: data) else {
            return nil
        }
        return payload
    }

    private func saveVaultUnlocked(_ payload: UserDataBackupPayload) -> Bool {
        guard let dir = vaultDirURL, let url = vaultFileURL else { return false }
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            try JSONEncoder().encode(payload).write(to: url, options: .atomic)
            return true
        } catch { return false }
    }
}
