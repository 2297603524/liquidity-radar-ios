import SwiftUI
import SQLite3

private struct PeriodFiling: Identifiable, Sendable {
    let id: String
    let notice: String
    let available: String
    let revenue: Double?
    let profit: Double?
    let revenueGrowth: Double?
    let profitGrowth: Double?
    let earnings: Double?
    let core: Double?
    let operatingCash: Double?
    let book: Double?
    let roe: Double?
}

private extension UniverseDB {
    func reports(for symbol: String) -> [PeriodFiling] {
        let key = symbol.lowercased()
        lock.lock()
        defer { lock.unlock() }
        guard let db else { return [] }
        let sql = """
        SELECT f.report_date,f.notice_date,f.available_date,f.revenue_yi,f.profit_yi,
               f.revenue_yoy,f.profit_yoy,f.eps,f.core_eps,f.ocf_ps,f.bvps,f.roe
        FROM a_share_filing_history f
        WHERE f.code=(SELECT code FROM stocks_cn WHERE symbol=? OR code=? LIMIT 1)
        ORDER BY f.report_date DESC LIMIT 32
        """
        var stmt: OpaquePointer?
        defer { sqlite3_finalize(stmt) }
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return [] }
        sqlite3_bind_text(stmt, 1, key, -1, transient)
        sqlite3_bind_text(stmt, 2, key, -1, transient)
        func number(_ n: Int32) -> Double? {
            guard sqlite3_column_type(stmt, n) != SQLITE_NULL else { return nil }
            let x = sqlite3_column_double(stmt, n)
            return x.isFinite ? x : nil
        }
        var rows = [PeriodFiling]()
        while sqlite3_step(stmt) == SQLITE_ROW {
            rows.append(PeriodFiling(id: colText(stmt, 0), notice: colText(stmt, 1), available: colText(stmt, 2),
                revenue: number(3), profit: number(4), revenueGrowth: number(5), profitGrowth: number(6),
                earnings: number(7), core: number(8), operatingCash: number(9), book: number(10), roe: number(11)))
        }
        return rows
    }
}

struct FilingHistoryPanel: View {
    @Environment(\.radarTheme) private var theme
    let symbol: String
    @State private var history: [PeriodFiling] = []
    @State private var selected = ""
    @State private var loaded = false

    private func display(_ value: Double?, suffix: String = "", digits: Int = 2) -> String {
        guard let value, value.isFinite else { return "—" }
        return Fmt.num(value, digits: digits) + suffix
    }

    private func trailing(_ row: PeriodFiling, _ field: KeyPath<PeriodFiling, Double?>) -> Double? {
        guard let y = Int(row.id.prefix(4)), let current = row[keyPath: field] else { return nil }
        let period = String(row.id.suffix(6))
        if period == "-12-31" { return current }
        let prior = String(y - 1)
        guard let annual = history.first(where: { $0.id == prior + "-12-31" })?[keyPath: field],
              let last = history.first(where: { $0.id == prior + period })?[keyPath: field] else { return nil }
        return annual + current - last
    }

    private func cell(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.caption).foregroundStyle(theme.inkSecondary)
            Text(value).font(.subheadline.weight(.semibold)).monospacedDigit().foregroundStyle(theme.ink)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private func details(_ row: PeriodFiling) -> some View {
        Text("公告 \(row.notice) · 回测可用 \(row.available)")
            .font(.caption).foregroundStyle(theme.inkSecondary)
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 124), spacing: 10)], alignment: .leading, spacing: 14) {
            cell("近 12 个月营收", display(trailing(row, \.revenue), suffix: " 亿"))
            cell("近 12 个月归母净利", display(trailing(row, \.profit), suffix: " 亿"))
            cell("累计营收同比", display(row.revenueGrowth, suffix: "%"))
            cell("累计归母净利同比", display(row.profitGrowth, suffix: "%"))
            cell("每股收益", display(row.earnings, suffix: " 元", digits: 3))
            cell("扣非每股收益", display(row.core, suffix: " 元", digits: 3))
            cell("每股经营现金流", display(row.operatingCash, suffix: " 元", digits: 3))
            cell("每股净资产", display(row.book, suffix: " 元"))
            cell("加权净资产收益率", display(row.roe, suffix: "%"))
            if let profit = row.earnings, profit > 0, let cash = row.operatingCash {
                cell("每股现金流 / 收益", display(cash / profit, suffix: " 倍"))
            }
        }
        if let profit = row.earnings, let cash = row.operatingCash, profit > 0 && cash < 0 {
            Label("本期盈利为正，经营现金净流出。可对照往年同期核查季节性影响。", systemImage: "exclamationmark.circle")
                .font(.footnote).foregroundStyle(theme.ink)
        }
        Text("东方财富 · 离线财报。损益与现金流按年内累计，近 12 个月用上年全年加本期减上年同期。缺数显示 —。回测从公告与更新中较晚日期的次日开始使用。")
            .font(.caption).foregroundStyle(theme.inkMuted)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("盈利与现金流").font(.headline).foregroundStyle(theme.ink)
            if let row = history.first(where: { $0.id == selected }) ?? history.first {
                Picker("报告期", selection: $selected) {
                    ForEach(history) { item in Text(item.id).tag(item.id) }
                }
                .pickerStyle(.menu).tint(theme.accent)
                details(row)
            } else if loaded {
                Text("当前离线库暂无该标的的公告日财报。").font(.footnote).foregroundStyle(theme.inkSecondary)
            } else {
                ProgressView("读取财报")
            }
        }
        .radarCard(padding: 14)
        .task(id: symbol) {
            let key = symbol
            loaded = false
            history = []
            let rows = await Task.detached(priority: .userInitiated) { UniverseDB.shared.reports(for: key) }.value
            guard !Task.isCancelled else { return }
            history = rows
            selected = rows.first?.id ?? ""
            loaded = true
        }
    }
}
