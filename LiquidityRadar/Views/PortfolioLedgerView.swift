import SwiftUI
import UIKit

struct PortfolioPosition: Identifiable, Codable, Hashable {
    var id: String = UUID().uuidString
    var symbol: String
    var name: String
    var market: String // CN / HK / US / ETF
    var shares: Double
    var costPrice: Double
}

@MainActor
final class PortfolioLedgerStore: ObservableObject {
    static let shared = PortfolioLedgerStore()
    @Published var positions: [PortfolioPosition] = []
    private let key = "lr.v7.portfolio.ledger"

    private init() {
        load()
    }

    private func load() {
        if let raw = UserDefaults.standard.data(forKey: key),
           let decoded = try? JSONDecoder().decode([PortfolioPosition].self, from: raw),
           !decoded.isEmpty {
            positions = decoded
            return
        }
        // 首次启动预置示例机构全天候持仓（用户可自由增删改）
        positions = [
            PortfolioPosition(symbol: "sh600519", name: "贵州茅台", market: "CN", shares: 100, costPrice: 1450.0),
            PortfolioPosition(symbol: "sh518880", name: "黄金ETF", market: "ETF", shares: 20000, costPrice: 5.85),
            PortfolioPosition(symbol: "sh510880", name: "红利ETF", market: "ETF", shares: 30000, costPrice: 3.05),
            PortfolioPosition(symbol: "hk00700", name: "腾讯控股", market: "HK", shares: 300, costPrice: 340.0),
            PortfolioPosition(symbol: "NVDA", name: "英伟达 NVDA", market: "US", shares: 120, costPrice: 128.0),
            PortfolioPosition(symbol: "SPY", name: "标普500 ETF (SPY)", market: "US", shares: 30, costPrice: 680.0),
        ]
        save()
    }

    func save() {
        if let data = try? JSONEncoder().encode(positions) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }

    func quickAdd(symbol: String, name: String, market: String, cost: Double, shares: Double) {
        if let idx = positions.firstIndex(where: { $0.symbol == symbol }) {
            let old = positions[idx]
            let newShares = old.shares + shares
            let newCost = ((old.shares * old.costPrice) + (shares * cost)) / max(newShares, 1)
            positions[idx].shares = newShares
            positions[idx].costPrice = (newCost * 100).rounded() / 100
        } else {
            positions.insert(PortfolioPosition(symbol: symbol, name: name, market: market, shares: shares, costPrice: cost), at: 0)
        }
        save()
    }

    func remove(id: String) {
        positions.removeAll { $0.id == id }
        save()
    }
}

struct PortfolioLedgerView: View {
    @EnvironmentObject private var store: MarketStore
    @ObservedObject private var ledger = PortfolioLedgerStore.shared
    @Environment(\.radarTheme) private var theme
    var hidesDock: Bool = true

    @State private var showAddSheet: Bool = false

    private func fxToCNY(_ market: String) -> Double {
        let usdcnh = store.series(for: "usdcnh").last?.value ?? 7.20
        switch market {
        case "US": return usdcnh
        case "HK": return usdcnh / 7.78
        default: return 1.0
        }
    }

    private func livePrice(for pos: PortfolioPosition) -> (price: Double, pct: Double) {
        let u = UniverseDB.shared.queryUniverseAssets(market: "ALL", query: pos.symbol)
        if let hit = u.first(where: { $0.symbol == pos.symbol }) {
            return (hit.price, hit.pct1d)
        }
        let cn = UniverseDB.shared.queryCNStocks(query: pos.symbol, preset: .hotAmount, sort: .amountDesc, limit: 5)
        if let hit = cn.first(where: { $0.symbol == pos.symbol || $0.code == pos.symbol }) {
            return (hit.price, hit.pct)
        }
        let fn = UniverseDB.shared.queryCNFunds(query: pos.symbol, limit: 5)
        if let hit = fn.first(where: { $0.symbol == pos.symbol || $0.code == pos.symbol }) {
            return (hit.price, hit.pct)
        }
        return (pos.costPrice, 0.0)
    }

    var body: some View {
        let evaluated = ledger.positions.map { pos -> (pos: PortfolioPosition, px: Double, pct: Double, mvCny: Double, costCny: Double, pnlCny: Double, retPct: Double) in
            let (px, pct) = livePrice(for: pos)
            let fx = fxToCNY(pos.market)
            let mv = pos.shares * px * fx
            let cost = pos.shares * pos.costPrice * fx
            let pnl = mv - cost
            let ret = cost > 0 ? (pnl / cost * 100.0) : 0
            return (pos, px, pct, mv, cost, pnl, ret)
        }
        let totalMv = evaluated.map(\.mvCny).reduce(0, +)
        let totalCost = evaluated.map(\.costCny).reduce(0, +)
        let totalPnl = totalMv - totalCost
        let totalRet = totalCost > 0 ? (totalPnl / totalCost * 100.0) : 0

        let byMarket: [(String, Double)] = ["CN", "ETF", "HK", "US"].compactMap { m in
            let sum = evaluated.filter { $0.pos.market == m }.map(\.mvCny).reduce(0, +)
            return sum > 0 ? (m, sum) : nil
        }

        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                // 账户总资产卡片
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("跨市场多币种总资产（折合人民币）").font(.system(size: 12.5, weight: .semibold)).foregroundStyle(theme.inkMuted)
                        Spacer()
                        Button {
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                            showAddSheet = true
                        } label: {
                            Label("记一笔", systemImage: "plus.circle.fill")
                                .font(.system(size: 12, weight: .bold)).foregroundStyle(theme.onAccent)
                                .padding(.horizontal, 11).padding(.vertical, 5.5)
                                .background(Capsule().fill(theme.accent))
                        }
                    }

                    Text("¥\(Fmt.num(totalMv, digits: 0))")
                        .font(.system(size: 32, weight: .bold, design: .monospaced)).monospacedDigit().foregroundStyle(theme.ink)

                    HStack(spacing: 12) {
                        DeltaPill(text: "累计盈亏 \(Fmt.signed(totalPnl, digits: 0, suffix: "元"))", direction: totalPnl >= 0 ? 1 : -1)
                        DeltaPill(text: Fmt.signed(totalRet, digits: 2, suffix: "%"), direction: totalRet >= 0 ? 1 : -1)
                        Spacer()
                        Text("\(ledger.positions.count) 项持仓").font(.system(size: 11.5, design: .monospaced)).foregroundStyle(theme.inkMuted)
                    }

                    if !byMarket.isEmpty && totalMv > 0 {
                        VStack(spacing: 6) {
                            ForEach(byMarket, id: \.0) { mk, val in
                                let ratio = val / totalMv
                                let label = mk == "CN" ? "A 股个股" : (mk == "ETF" ? "场内 ETF" : (mk == "HK" ? "港股资产" : "美股美元资产"))
                                HStack {
                                    Text(label).font(.system(size: 11.5, weight: .semibold)).foregroundStyle(theme.inkSecondary).frame(width: 78, alignment: .leading)
                                    ProgressBarSlim(ratio: ratio, color: mk == "US" ? theme.blue : (mk == "HK" ? theme.purple : (mk == "ETF" ? theme.accent : theme.upRed))).frame(height: 5.5)
                                    Text("\(Fmt.num(ratio * 100, digits: 1))%").font(.system(size: 11, weight: .bold, design: .monospaced)).foregroundStyle(theme.ink).frame(width: 44, alignment: .trailing)
                                }
                            }
                        }.padding(.top, 4)
                    }
                }.radarCard(highlight: true)

                SectionHeaderRow(title: "持仓明细（点入直达 10 年 K 线与策略回测）", trailing: "自动按实时汇率折算")

                LazyVStack(spacing: 10) {
                    ForEach(evaluated, id: \.pos.id) { row in
                        let cur = row.pos.market == "US" ? "$" : (row.pos.market == "HK" ? "HK$" : "¥")
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                NavigationLink {
                                    UniverseStockDetailView(
                                        symbol: row.pos.symbol, title: row.pos.name,
                                        subtitle: "\(row.pos.market) · 持仓 \(Fmt.num(row.pos.shares, digits: 0)) 股 · 成本 \(cur)\(Fmt.num(row.pos.costPrice, digits: 2))",
                                        market: row.pos.market, currency: cur, price: row.px, pct: row.pct,
                                        extraMeta: [
                                            ("持仓市值(CNY)", "¥\(Fmt.num(row.mvCny, digits: 0))"),
                                            ("持仓盈亏(CNY)", Fmt.signed(row.pnlCny, digits: 0, suffix: "元")),
                                            ("成本价", "\(cur)\(Fmt.num(row.pos.costPrice, digits: 2))"),
                                            ("现价", "\(cur)\(Fmt.num(row.px, digits: 2))")
                                        ]
                                    )
                                } label: {
                                    VStack(alignment: .leading, spacing: 2) {
                                        HStack(spacing: 5) {
                                            Text(row.pos.name).font(.system(size: 15, weight: .bold)).foregroundStyle(theme.ink)
                                            Text(row.pos.market).font(.system(size: 9.5, weight: .bold)).foregroundStyle(theme.accent)
                                                .padding(.horizontal, 6).padding(.vertical, 2).background(Capsule().fill(theme.accent.opacity(0.15)))
                                        }
                                        Text("\(row.pos.symbol) · \(Fmt.num(row.pos.shares, digits: 0))股 · 成本 \(cur)\(Fmt.num(row.pos.costPrice, digits: 2)) → 现价 \(cur)\(Fmt.num(row.px, digits: 2))")
                                            .font(.system(size: 10.5, design: .monospaced)).foregroundStyle(theme.inkMuted)
                                    }
                                }.buttonStyle(.plain)
                                Spacer()
                                Button {
                                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                    ledger.remove(id: row.pos.id)
                                } label: {
                                    Image(systemName: "trash").font(.system(size: 12.5)).foregroundStyle(theme.inkMuted.opacity(0.75))
                                }
                            }

                            HStack {
                                Text("折合市值 ¥\(Fmt.num(row.mvCny, digits: 0))").font(.system(size: 12, weight: .semibold, design: .monospaced)).foregroundStyle(theme.inkSecondary)
                                Spacer()
                                DeltaPill(text: "\(Fmt.signed(row.pnlCny, digits: 0, suffix: "元")) (\(Fmt.signed(row.retPct, digits: 1, suffix: "%")))", direction: row.pnlCny >= 0 ? 1 : -1)
                            }
                        }.radarCard(padding: 13)
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 10)
            .padding(.bottom, hidesDock ? 36 : 98)
        }
        .background(AmbientCanvasBackground())
        .navigationTitle("实盘持仓与盈亏账本")
        .navigationBarTitleDisplayMode(.large)
        .hidesFloatingDock(hidesDock)
        .sheet(isPresented: $showAddSheet) {
            AddPositionSheet()
                .environment(\.radarTheme, theme)
                .preferredColorScheme(theme.colorScheme)
                .presentationDragIndicator(.visible)
        }
    }
}

private struct AddPositionSheet: View {
    @Environment(\.radarTheme) private var theme
    @Environment(\.dismiss) private var dismiss

    @State private var search: String = ""
    @State private var selectedSymbol: String = "sh600519"
    @State private var selectedName: String = "贵州茅台"
    @State private var selectedMarket: String = "CN"
    @State private var sharesStr: String = "100"
    @State private var costStr: String = "1500"

    private var matches: [UniverseAssetItem] {
        Array(UniverseDB.shared.queryUniverseAssets(market: "ALL", query: search, sortBy: "trend").prefix(12))
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 13) {
                    TextField("搜索全球 320+ 旗舰标的（如 NVDA、茅台、腾讯、黄金ETF）", text: $search)
                        .padding(11).background(RoundedRectangle(cornerRadius: 11).fill(theme.cardSecondary)).foregroundStyle(theme.ink)

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 7) {
                            ForEach(matches) { m in
                                let active = selectedSymbol == m.symbol
                                Button {
                                    selectedSymbol = m.symbol; selectedName = m.name; selectedMarket = m.market
                                    costStr = Fmt.num(m.price, digits: 2).replacingOccurrences(of: ",", with: "")
                                } label: {
                                    Text("\(m.name) (\(m.market))").font(.system(size: 11.5, weight: .bold))
                                        .foregroundStyle(active ? theme.onAccent : theme.inkSecondary)
                                        .padding(.horizontal, 10).padding(.vertical, 6)
                                        .background(Capsule().fill(active ? theme.accent : theme.cardSecondary))
                                }
                            }
                        }
                    }

                    VStack(alignment: .leading, spacing: 9) {
                        Text("已选：\(selectedName) (\(selectedSymbol) · \(selectedMarket))").font(.system(size: 14, weight: .bold)).foregroundStyle(theme.accent)
                        HStack {
                            Text("持仓股数/份数").font(.system(size: 13)).foregroundStyle(theme.inkSecondary)
                            Spacer()
                            TextField("100", text: $sharesStr).keyboardType(.decimalPad).multilineTextAlignment(.trailing)
                                .font(.system(size: 14, weight: .bold, design: .monospaced)).frame(width: 120).padding(8)
                                .background(RoundedRectangle(cornerRadius: 9).fill(theme.cardSecondary))
                        }
                        HStack {
                            Text("买入均价").font(.system(size: 13)).foregroundStyle(theme.inkSecondary)
                            Spacer()
                            TextField("100", text: $costStr).keyboardType(.decimalPad).multilineTextAlignment(.trailing)
                                .font(.system(size: 14, weight: .bold, design: .monospaced)).frame(width: 120).padding(8)
                                .background(RoundedRectangle(cornerRadius: 9).fill(theme.cardSecondary))
                        }
                    }.radarCard()

                    Button {
                        let sh = Double(sharesStr) ?? 100
                        let cs = Double(costStr) ?? 100
                        if sh > 0 && cs > 0 {
                            PortfolioLedgerStore.shared.quickAdd(symbol: selectedSymbol, name: selectedName, market: selectedMarket, cost: cs, shares: sh)
                            dismiss()
                        }
                    } label: {
                        Text("保存到持仓账本").font(.system(size: 15, weight: .bold)).foregroundStyle(theme.onAccent)
                            .frame(maxWidth: .infinity).padding(.vertical, 13)
                            .background(RoundedRectangle(cornerRadius: 13).fill(theme.accent))
                    }.buttonStyle(ScalePressStyle())
                }.padding(16)
            }
            .background(AmbientCanvasBackground())
            .navigationTitle("新增持仓记录")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .navigationBarTrailing) { Button("取消") { dismiss() } } }
        }
    }
}
