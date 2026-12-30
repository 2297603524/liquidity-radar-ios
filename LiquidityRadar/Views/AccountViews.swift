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
    @State private var offline: [CNBonusHistory] = []
    @State private var submitted = false

    private var code: String {
        PinyinHelper.normalized(symbol).uppercased()
    }
    private var day: String { FastDateFmt.ymdShanghai(payment) }
    private var future: Bool { action == .dividend && day > ledger.valueDay }
    private var signed: Int64? {
        guard let cents = LedgerCashEntry.amount(input) else { return nil }
        return action == .withdrawal ? -cents : cents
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
        }
    }

    @ViewBuilder private var editor: some View {
        if action == .dividend { dividendEditor }
        Section {
            TextField(action == .dividend ? "税后净额（元）" : "输入金额（元）", text: $input)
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
        } footer: {
            Text("记账后保留资金流水。请核对金额，未到账的预约可在明细中取消。")
        }
    }

    @ViewBuilder private var dividendEditor: some View {
        Section {
            if !ledger.positions.isEmpty {
                Menu {
                    ForEach(ledger.positions) { p in
                        Button("\(p.name) · \(p.symbol)") { symbol = p.symbol }
                    }
                } label: { Label("从现有持仓选择", systemImage: "briefcase") }
            }
            TextField("证券代码（已卖出也可填写）", text: $symbol)
                .textInputAutocapitalization(.characters).autocorrectionDisabled()
            DatePicker("到账日（上海）", selection: $payment, displayedComponents: .date)
                .environment(\.timeZone, TimeZone(identifier: "Asia/Shanghai") ?? .current)
        } footer: {
            Text("按券商记录填写到账日和折合人民币的税后总额。同一代码同日合并登记，未来分红到日自动计入。")
        }
        Section {
            let latest = store.boards[4]?.rowsDividends.first {
                $0.symbol.uppercased() == code || $0.code == code
            }
            if let latest {
                Text("报告期 \(latest.reportDate) · \(latest.progress)\n\(latest.planText)")
            }
            ForEach(Array(offline.prefix(3).enumerated()), id: \.offset) { _, item in
                VStack(alignment: .leading, spacing: 4) {
                    Text(item.plan)
                    Text("\(item.progress) · 公告 \(item.noticeDate.isEmpty ? "未知" : item.noticeDate) · 除权 \(item.exDate.isEmpty ? "未知" : item.exDate)")
                        .font(.caption).foregroundStyle(theme.inkSecondary)
                }
            }
            if latest == nil && offline.isEmpty {
                Text(code.isEmpty ? "选择代码查看分红方案" : "暂无匹配方案，可按券商流水登记。")
                    .foregroundStyle(theme.inkSecondary)
            }
        } header: { Text("A 股分红资料") }
          footer: { Text("方案和除权日仅供核对，不能确定持股资格或实际到账日。") }
            .marketTask(id: code) {
                offline = []
                let key = code
                guard key.range(of: #"^(SH|SZ|BJ)?[0-9]{6}$"#, options: .regularExpression) != nil else { return }
                let rows = await Task.detached(priority: .utility) {
                    UniverseDB.shared.fetchOfflineDividendHistory(symbolOrCode: key)
                }.value
                if !Task.isCancelled && key == code { offline = rows }
            }
    }

    private func submit() {
        guard !submitted, let signed else { return }
        let kind: LedgerCashEntry.Kind = action == .deposit ? .deposit : (action == .withdrawal ? .withdrawal : .dividend)
        let entry = LedgerCashEntry(kind: kind, day: kind == .dividend ? day : PortfolioLedgerStore.todayStr(),
                                    cents: signed, symbol: kind == .dividend ? code : "", note: String(note.prefix(160)))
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
                    if row.day > ledger.valueDay {
                        Button("待到账 · 取消预约") { pendingCancel = row }.buttonStyle(.borderless)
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
