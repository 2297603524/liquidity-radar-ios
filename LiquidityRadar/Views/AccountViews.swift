import SwiftUI

enum AccountAction: String, Identifiable, CaseIterable {
    case deposit = "充值"
    case withdrawal = "提现"
    case dividend = "分红"
    case history = "明细"

    var id: String { rawValue }
    var icon: String {
        switch self {
        case .deposit: return "plus.circle.fill"
        case .withdrawal: return "arrow.up.right.circle"
        case .dividend: return "calendar.badge.plus"
        case .history: return "list.bullet.rectangle"
        }
    }
}

private func money(_ cents: Int64) -> String {
    "¥" + Fmt.num(Double(cents) / 100, digits: 2)
}

struct AccountOverview: View {
    @Environment(\.radarTheme) private var theme
    @ObservedObject var ledger: PortfolioLedgerStore
    let market: Double
    let hidden: Bool
    @Binding var action: AccountAction?

    private func metric(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.caption).foregroundStyle(theme.inkMuted)
            Text(hidden ? "••••" : value)
                .font(.subheadline.bold().monospacedDigit()).foregroundStyle(theme.ink)
                .lineLimit(1).minimumScaleFactor(0.6)
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    var body: some View {
        let balance = ledger.balance
        let ratio = balance.exposure(market)
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                metric("可用现金", money(balance.cash))
                metric("持仓市值", "¥" + Fmt.num(market, digits: 2))
                metric("总仓位", market + balance.yuan > 0 ? Fmt.num(ratio * 100, digits: 1) + "%" : "—")
            }
            ProgressView(value: hidden ? 0 : ratio).tint(theme.accent)
                .accessibilityLabel("持仓市值占总资产比例")
                .accessibilityHidden(hidden)
            HStack {
                metric("净充值", money(balance.funding))
                metric("分红已到账", money(balance.paid))
                metric("待到账", money(balance.pending))
            }
            if let day = balance.nextDay {
                Text("下笔分红 \(day) · 到账前不可用").font(.caption).foregroundStyle(theme.accent)
            }
            if ledger.isSyncingDividends {
                Text("正在根据分红数据自动同步…").font(.caption).foregroundStyle(theme.inkMuted)
            }
            HStack(spacing: 8) {
                ForEach(AccountAction.allCases) { item in
                    Button {
                        RadarHaptics.light()
                        action = item
                    } label: {
                        VStack(spacing: 5) {
                            Image(systemName: item.icon).font(.body)
                            Text(item.rawValue).font(.caption.bold())
                        }
                        .foregroundStyle(item == .deposit ? theme.onAccent : theme.accent)
                        .frame(maxWidth: .infinity).padding(.vertical, 9)
                        .background(RoundedRectangle(cornerRadius: 13)
                            .fill(item == .deposit ? theme.accent : theme.accent.opacity(0.09)))
                    }.buttonStyle(.plain)
                }
            }
            if ledger.account.entries.isEmpty {
                Text("已有持仓按期初结转。请用充值录入当前可用现金，勿重复计入持仓市值。")
                    .font(.caption).foregroundStyle(theme.inkSecondary)
            }
        }
    }
}

struct AccountSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.radarTheme) private var theme
    @EnvironmentObject private var store: MarketStore
    @ObservedObject var ledger: PortfolioLedgerStore
    let action: AccountAction
    @State private var input = ""
    @State private var note = ""
    @State private var symbol = ""
    @State private var payment = Date()
    @State private var error = ""
    @State private var filter = "全部"
    @State private var pendingCancel: LedgerCashEntry?
    @State private var pendingRevoke: LedgerCashEntry?
    @State private var events: [DividendEvent] = []
    @State private var isLoadingEvents = false
    @State private var selectedPlan = false
    @State private var suggestedAmount = ""
    @State private var syncHint = ""
    @State private var submitted = false
    @AppStorage("lr.account.autoDividend") private var autoDividendEnabled = true
    @AppStorage("lr.account.dividendTaxRate") private var dividendTaxRate = 0.0

    private var code: String {
        PinyinHelper.normalized(symbol).uppercased()
    }
    private var heldPosition: PortfolioPosition? {
        guard let norm = DividendPlanParser.normalizedCNCode(code) else { return nil }
        return ledger.positions.first { DividendPlanParser.normalizedCNCode($0.symbol) == norm }
    }
    private var day: String { FastDateFmt.ymdShanghai(payment) }
    private var future: Bool { action == .dividend && day > ledger.valueDay }
    private var signed: Int64? {
        guard let cents = LedgerCashEntry.amount(input) else { return nil }
        return action == .withdrawal ? -cents : cents
    }

    private func shanghaiDate(from ymd: String) -> Date? {
        let parts = ymd.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Asia/Shanghai") ?? .current
        return cal.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2], hour: 12))
    }

    private func selectSymbol(_ next: String) {
        if PinyinHelper.normalized(next).uppercased() != code {
            input = ""
            note = ""
            error = ""
            payment = Date()
            selectedPlan = false
            suggestedAmount = ""
            events = []
        }
        symbol = next
    }

    private func applyEventToForm(_ ev: DividendEvent, sharesOverride: Double? = nil) {
        guard ev.isActionable, let dt = shanghaiDate(from: ev.payDate) else { return }
        selectedPlan = true
        payment = dt
        error = ""
        note = String("按方案核对 · \(ev.planText) · \(ev.source)".prefix(160))
        input = ""
        var eligible = sharesOverride ?? 0
        if sharesOverride == nil, let position = heldPosition {
            let start = AutoDividendCalculator.effectiveStartDay(for: position, today: ledger.valueDay)
            let canUse = LedgerCashEntry.validDay(ev.recordDate) ? start <= ev.recordDate : start < ev.exDate
            if canUse {
                eligible = AutoDividendCalculator.eligibleShares(for: position, recordDay: ev.recordDate,
                    exDay: ev.exDate, trades: ledger.trades)
            }
        }
        if eligible > 0, let cps = ev.cashPerShare,
           let cents = AutoDividendCalculator.payoutCents(shares: eligible, cashPerShare: cps,
                                                          taxRatePct: dividendTaxRate, isETF: ev.isETF) {
            input = String(format: "%.2f", locale: Locale(identifier: "en_US_POSIX"), Double(cents) / 100)
        }
        suggestedAmount = input
    }

    private func isRecorded(_ status: AutoDividendMatch.Status) -> Bool {
        if case .alreadyRecorded = status { return true }
        return false
    }

    private func matchStatusLabel(_ status: AutoDividendMatch.Status) -> (String, Color) {
        switch status {
        case .readyToPost: return ("待填入", theme.accent)
        case .updatePending: return ("待更新", theme.orange)
        case .alreadyRecorded: return ("已入账/已预约", theme.rawGreen)
        case .dismissed: return ("已忽略", theme.inkMuted)
        case .ineligible(let reason): return (reason, theme.inkMuted)
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LabeledContent("可用现金", value: money(ledger.balance.cash))
                    if action == .history {
                        LabeledContent("累计净充值", value: money(ledger.balance.funding))
                        LabeledContent("已到账分红", value: money(ledger.balance.paid))
                    }
                } footer: {
                    Text("人民币模拟账本 · 仅在本机记账，不发生真实转账。")
                }
                if action == .history { history } else { editor }
                if !error.isEmpty { Text(error).foregroundStyle(theme.rawRed) }
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(action == .history ? "资金明细" : action.rawValue + "记账")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("关闭") { dismiss() } } }
            .tint(theme.accent)
            .confirmationDialog("取消这笔预约分红？", isPresented: Binding(
                get: { pendingCancel != nil }, set: { if !$0 { pendingCancel = nil } }
            ), titleVisibility: .visible, presenting: pendingCancel) { item in
                Button("取消 \(item.symbol) · \(money(item.cents))", role: .destructive) {
                    error = ledger.cancelDividend(id: item.id) ? "" : ledger.failure
                }
            }
            .confirmationDialog("撤销这笔自动分红？", isPresented: Binding(
                get: { pendingRevoke != nil }, set: { if !$0 { pendingRevoke = nil } }
            ), titleVisibility: .visible, presenting: pendingRevoke) { item in
                Button("撤销 \(item.symbol) · \(money(item.cents))", role: .destructive) {
                    error = ledger.revokeAutoDividend(id: item.id) ? "" : ledger.failure
                }
            }
        }
    }

    @ViewBuilder private var editor: some View {
        if action == .dividend { dividendEditor }
        Section {
            TextField(action == .dividend ? "税后净额（元，选代码可自动填入）" : "输入金额（元）", text: $input)
                .font(.title2.bold().monospacedDigit()).keyboardType(.decimalPad)
            if action != .dividend {
                HStack {
                    ForEach([1000, 5000, 10000], id: \.self) { amount in
                        Button("¥\(String(amount))") { input = String(amount) }
                            .frame(maxWidth: .infinity)
                    }
                }.buttonStyle(.borderless)
            }
            TextField("备注（选填）", text: $note)
            if let signed {
                let after = ledger.balance.cash + signed
                LabeledContent(future ? "到期计入" : "记账后现金", value: money(future ? signed : after))
                if after < 0 { Text("可用现金不足").foregroundStyle(theme.rawRed) }
            } else if !input.isEmpty {
                Text("请输入正金额，最多两位小数").font(.caption).foregroundStyle(theme.rawRed)
            }
            Button(future ? "预约 \(day) 到账" : "确认" + action.rawValue, action: submit)
                .disabled(signed == nil || submitted || (action == .dividend && code.isEmpty))
        } header: {
            if action == .dividend { Text("单笔补录 / 核对金额") }
        } footer: {
            Text("记账后保留资金流水。请核对金额，未到账的预约可在明细中取消。")
        }
    }

    @ViewBuilder private var dividendEditor: some View {
        Section {
            Toggle("自动按数据填入持仓分红", isOn: $autoDividendEnabled)
            Picker("A 股红利税口径", selection: $dividendTaxRate) {
                Text("派息日全额 (0%)").tag(0.0)
                Text("参考税后 (10%)").tag(10.0)
                Text("短期扣税 (20%)").tag(20.0)
            }
            .onChange(of: dividendTaxRate) { _ in
                guard selectedPlan, !suggestedAmount.isEmpty, input == suggestedAmount else { return }
                input = ""
                suggestedAmount = ""
                error = "税率已变，请重新选择分红方案或填写实际到账金额。"
            }
            Button {
                Task {
                    let res = await ledger.syncDividendsFromData(
                        boardDividends: store.boards[4]?.rowsDividends ?? [],
                        taxRatePct: dividendTaxRate
                    )
                    if res.added + res.updated + res.removed > 0 {
                        syncHint = "已同步：新增 \(res.added) 笔，更新 \(res.updated) 笔，撤回 \(res.removed) 笔"
                        store.showToast(syncHint)
                    } else {
                        syncHint = res.matchedCount > 0 ? "已核对 \(res.matchedCount) 条分红，无需变动" : "暂无符合条件的持仓分红"
                    }
                }
            } label: {
                HStack {
                    if ledger.isSyncingDividends {
                        ProgressView().controlSize(.small)
                        Text("正在同步持仓分红…")
                    } else {
                        Label("立即同步全部持仓分红", systemImage: "arrow.triangle.2.circlepath")
                    }
                }
            }
            .disabled(ledger.isSyncingDividends)
            if !syncHint.isEmpty {
                Text(syncHint).font(.caption).foregroundStyle(theme.inkSecondary)
            } else if !ledger.lastDividendSyncAt.isEmpty {
                Text("上次自动同步：\(ledger.lastDividendSyncAt)").font(.caption).foregroundStyle(theme.inkMuted)
            }
            ForEach(Array(ledger.latestDividendMatches.prefix(6))) { match in
                let badge = matchStatusLabel(match.status)
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("\(match.positionName) · \(match.event.effectivePayDay)")
                            .font(.subheadline.bold())
                        Spacer()
                        Text(badge.0)
                            .font(.caption2.bold())
                            .foregroundStyle(badge.1)
                    }
                    HStack {
                        Text("\(match.event.planText) · \(money(match.payoutCents))")
                            .font(.caption).foregroundStyle(theme.inkSecondary)
                        Spacer()
                        if !isRecorded(match.status), match.entry != nil, match.eligibleShares > 0 {
                            Button("填入") {
                                selectSymbol(match.positionSymbol)
                                applyEventToForm(match.event, sharesOverride: match.eligibleShares)
                            }
                            .font(.caption.bold())
                            .buttonStyle(.borderless)
                        }
                    }
                }
            }
        } header: {
            Text("自动分红同步")
        } footer: {
            Text("仅对已实施、有明确到账日且能核对持股的方案自动记账。金额按所选口径估算，请与券商流水核对。")
        }

        Section {
            if !ledger.positions.isEmpty {
                Menu {
                    ForEach(ledger.positions) { p in
                        Button("\(p.name) · \(p.symbol)") { selectSymbol(p.symbol) }
                    }
                } label: { Label("从现有持仓选择", systemImage: "briefcase") }
            }
            TextField("证券代码（已卖出也可填写）", text: Binding(get: { symbol }, set: selectSymbol))
                .textInputAutocapitalization(.characters).autocorrectionDisabled()
            DatePicker("到账日（上海）", selection: $payment, displayedComponents: .date)
                .environment(\.timeZone, TimeZone(identifier: "Asia/Shanghai") ?? .current)
        } header: {
            Text("单笔查看 / 补录")
        } footer: {
            Text("未确认到账日的方案仅供参考。手动补录请填写实际到账日和税后金额，同一代码同日合并登记。")
        }

        Section {
            if isLoadingEvents {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("正在拉取分红数据…").font(.caption).foregroundStyle(theme.inkSecondary)
                }
            }
            ForEach(Array(events.prefix(5))) { item in
                let cps = item.cashPerShare
                Button {
                    applyEventToForm(item)
                } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(item.planText).font(.subheadline.bold()).foregroundStyle(theme.ink)
                            Spacer()
                            if let cps {
                                Text("每份 ¥" + Fmt.num(cps, digits: 4)).font(.caption.bold().monospacedDigit()).foregroundStyle(theme.accent)
                            }
                        }
                        Text("\(item.progress) · 登记 \(item.recordDate.isEmpty ? "—" : item.recordDate) · 除权 \(item.exDate.isEmpty ? "—" : item.exDate) · 到账 \(item.effectivePayDay.isEmpty ? "待核实" : item.effectivePayDay) · \(item.source)")
                            .font(.caption).foregroundStyle(theme.inkSecondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(.plain)
                .disabled(!item.isActionable)
            }
            if !isLoadingEvents && events.isEmpty {
                Text(code.isEmpty ? "选择代码自动读取分红方案并填充" : "暂无匹配方案，可按券商流水登记。")
                    .foregroundStyle(theme.inkSecondary)
            }
        } header: { Text("分红方案 · 可核实的方案可点选") }
          footer: { Text("A 股合并东财实时、榜单与离线双表；场内 ETF 拉取天天基金实时分红。") }
            .marketTask(id: "\(code)|\(dividendTaxRate)") {
                isLoadingEvents = false
                events = []
                let key = code
                let initialPayment = payment
                guard let normCode = DividendPlanParser.normalizedCNCode(key) else { return }
                isLoadingEvents = true
                let isETF = (heldPosition?.market == "ETF") || normCode.hasPrefix("5") || normCode.hasPrefix("15") || normCode.hasPrefix("16")
                let boardRows = store.boards[4]?.rowsDividends ?? []
                let name = heldPosition?.name ?? ""
                let rows = await AShareF10Engine.fetchMergedDividendEvents(
                    symbolOrCode: key,
                    isETF: isETF,
                    name: name,
                    boardDividends: boardRows
                )
                guard !Task.isCancelled, key == code else {
                    if key == code { isLoadingEvents = false }
                    return
                }
                isLoadingEvents = false
                events = rows
                // A late response must never overwrite the user's amount or date.
                if !selectedPlan, input.isEmpty, note.isEmpty, payment == initialPayment,
                   let latest = rows.first(where: { $0.isActionable }) {
                    applyEventToForm(latest)
                }
            }
    }

    private func submit() {
        guard !submitted, let signed else { return }
        let kind: LedgerCashEntry.Kind = action == .deposit ? .deposit : (action == .withdrawal ? .withdrawal : .dividend)
        let entry = LedgerCashEntry(kind: kind, day: kind == .dividend ? day : PortfolioLedgerStore.todayStr(),
                                    cents: signed, symbol: kind == .dividend ? code : "", note: String(note.prefix(160)), automatic: false)
        guard ledger.record(entry) else { error = ledger.failure; return }
        submitted = true
        RadarHaptics.medium()
        store.showToast(future ? "已预约分红" : "资金已入账")
        dismiss()
    }

    private var history: some View {
        let rows = ledger.account.entries.reversed().filter { item in
            filter == "全部" || (filter == "待到账" && item.day > ledger.valueDay) || item.kind.title == filter
        }.sorted { $0.day > $1.day }
        return Section {
            Picker("筛选", selection: $filter) {
                ForEach(["全部", "待到账"] + LedgerCashEntry.Kind.allCases.map(\.title), id: \.self) { Text($0) }
            }
            if rows.isEmpty { Text("暂无符合条件的流水").foregroundStyle(theme.inkMuted) }
            ForEach(rows) { row in
                VStack(alignment: .leading, spacing: 5) {
                    HStack {
                        Text(row.kind.title + " " + row.symbol).font(.subheadline.bold())
                        Spacer()
                        Text((row.cents > 0 ? "+" : "−") + money(abs(row.cents)))
                            .monospacedDigit().foregroundStyle(row.cents > 0 ? theme.accent : theme.ink)
                    }
                    Text(row.day + (row.note.isEmpty ? "" : " · " + row.note))
                        .font(.caption).foregroundStyle(theme.inkSecondary)
                    if row.kind == .dividend && row.day > ledger.valueDay {
                        Button("待到账 · 取消预约") { pendingCancel = row }.buttonStyle(.borderless)
                    } else if row.isAutomaticDividend {
                        Button("撤销自动分红", role: .destructive) { pendingRevoke = row }.buttonStyle(.borderless)
                    }
                }
            }
        }
    }
}

struct AccountHolding: Identifiable {
    let position: PortfolioPosition
    let value: Double
    var id: String { position.id }
}

struct AccountResearch: View {
    @EnvironmentObject private var store: MarketStore
    @Environment(\.radarTheme) private var theme
    @AppStorage("lr.account.industryLimit") private var limit = 30.0
    @AppStorage("lr.account.showResearch") private var enabled = true
    @State private var expanded = false
    let holdings: [AccountHolding]
    let assets: Double

    private struct Exposure: Identifiable {
        let id: String
        let fraction: Double
    }

    private func window(_ row: AccountHolding) -> AShareWindow? {
        store.archive.windows[row.position.symbol.lowercased()]
    }

    private func industries(_ covered: [AccountHolding]) -> [Exposure] {
        var sums: [String: Double] = [:]
        for row in covered {
            guard let name = window(row)?.industry, !name.isEmpty, name != "—", name != "未知" else { continue }
            sums[name, default: 0] += row.value
        }
        return sums.map { Exposure(id: $0.key, fraction: assets > 0 ? $0.value / assets : 0) }
            .sorted { $0.fraction > $1.fraction }
    }

    @ViewBuilder var body: some View {
        if enabled {
            let covered = holdings.filter { window($0) != nil }.sorted { $0.value > $1.value }
            let sectors = industries(covered)
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Label("A 股持仓透视", systemImage: "chart.pie.fill").font(.headline)
                    Spacer()
                    Text("覆盖 \(covered.count)/\(holdings.count) 笔").foregroundStyle(theme.inkMuted).font(.caption)
                }
                if covered.isEmpty {
                    Text("暂无匹配的 A 股档案，未匹配的持仓不参与行业汇总。")
                        .font(.caption).foregroundStyle(theme.inkSecondary)
                } else {
                    Text("行业市值占总资产 · 提醒线 \(Int(limit))%").font(.caption).foregroundStyle(theme.inkMuted)
                    ForEach(Array(sectors.prefix(expanded ? sectors.count : 3))) { item in
                        let warning = item.fraction * 100 >= limit
                        HStack {
                            Text(item.id).lineLimit(1).frame(width: 90, alignment: .leading)
                            ProgressView(value: min(1, max(0, item.fraction))).tint(warning ? theme.orange : theme.accent)
                            if warning { Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(theme.orange) }
                            Text(Fmt.num(item.fraction * 100, digits: 1) + "%").monospacedDigit()
                        }.font(.caption.weight(.semibold))
                    }
                    DisclosureGroup("逐股查看涨跌、资金与盈利", isExpanded: $expanded) {
                        ForEach(covered) { row in
                            if let item = window(row) { detail(row.position, item) }
                        }
                    }.font(.subheadline).tint(theme.accent)
                }
            }.foregroundStyle(theme.ink).radarCard(padding: 14)
        }
    }

    private func detail(_ position: PortfolioPosition, _ item: AShareWindow) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Divider()
            Text(position.name + " · " + item.industry).font(.subheadline.bold()).foregroundStyle(theme.ink)
            if let change = item.return20, !item.day.isEmpty {
                Text("\(item.day) · 20 日涨跌 \(Fmt.signed(change, digits: 2, suffix: "%"))" + (item.breakout ? " · 突破前高" : ""))
            } else { Text("20 日涨跌样本不足") }
            if let net = item.net, !item.flowDay.isEmpty {
                Text("\(item.flowDay) · 资金净流入 \(Fmt.signed(net, digits: 0, suffix: " 万元"))")
            } else { Text("资金流缺失") }
            if let growth = item.growth, !item.report.isEmpty {
                Text("\(item.report) · 净利润同比 \(Fmt.signed(growth, digits: 1, suffix: "%"))")
                if !item.available.isEmpty { Text("财报可用日 \(item.available)") }
            } else { Text("利润同比缺失") }
        }.font(.caption).foregroundStyle(theme.inkSecondary)
            .frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 5)
    }
}
