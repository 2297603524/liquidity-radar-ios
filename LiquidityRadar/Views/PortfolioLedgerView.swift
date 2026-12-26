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
           let decoded = try? JSONDecoder().decode([PortfolioPosition].self, from: raw) {
            positions = decoded
            return
        }
        restoreSamplePortfolio()
    }

    func restoreSamplePortfolio() {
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

    func clearAll() {
        positions.removeAll()
        save()
    }
}

struct PortfolioLedgerView: View {
    @EnvironmentObject private var store: MarketStore
    @EnvironmentObject private var router: AppRouter
    @ObservedObject private var ledger = PortfolioLedgerStore.shared
    @Environment(\.radarTheme) private var theme
    var hidesDock: Bool = true

    @State private var marketFilter: String = "ALL"
    @State private var showClearConfirm: Bool = false
    @State private var dbPriceCache: [String: (price: Double, pct: Double)] = [:]

    private func fxToCNY(_ market: String, symbol: String = "") -> Double {
        let usdcnh = store.series(for: "usdcnh").last?.value ?? 7.20
        switch market {
        case "US", "CRYPTO":
            return usdcnh
        case "HK":
            return usdcnh / 7.78
        case "FUT":
            // 国内期货主力连续通常以 "0" 结尾（如 AU0/CU0/RB0），外盘期货以美元计价
            return symbol.hasSuffix("0") ? 1.0 : usdcnh
        default:
            return 1.0
        }
    }

    private func livePrice(for pos: PortfolioPosition) -> (price: Double, pct: Double, isLive: Bool) {
        if let live = store.liveQuote(for: pos.symbol) {
            return (live.price, live.pct, true)
        }
        if let cached = dbPriceCache[pos.symbol] {
            return (cached.price, cached.pct, false)
        }
        return (pos.costPrice, 0.0, false)
    }

    private func reloadDBPrices() async {
        let positions = ledger.positions
        let map = await Task.detached(priority: .userInitiated) { () -> [String: (price: Double, pct: Double)] in
            var out: [String: (price: Double, pct: Double)] = [:]
            for pos in positions {
                if let hit = UniverseDB.shared.queryUniverseAssets(market: "ALL", query: pos.symbol).first(where: { $0.symbol == pos.symbol }) {
                    out[pos.symbol] = (hit.price, hit.pct1d); continue
                }
                if let hit = UniverseDB.shared.queryCNStocks(query: pos.symbol, preset: .hotAmount, sort: .amountDesc, limit: 5).first(where: { $0.symbol == pos.symbol || $0.code == pos.symbol }) {
                    out[pos.symbol] = (hit.price, hit.pct); continue
                }
                if let hit = UniverseDB.shared.queryCNFunds(query: pos.symbol, limit: 5).first(where: { $0.symbol == pos.symbol || $0.code == pos.symbol }) {
                    out[pos.symbol] = (hit.price, hit.pct); continue
                }
            }
            return out
        }.value
        dbPriceCache = map
    }

    var body: some View {
        let evaluated = ledger.positions.map { pos -> (pos: PortfolioPosition, px: Double, pct: Double, isLive: Bool, mvCny: Double, costCny: Double, pnlCny: Double, retPct: Double) in
            let (px, pct, isLive) = livePrice(for: pos)
            let fx = fxToCNY(pos.market, symbol: pos.symbol)
            let mv = pos.shares * px * fx
            let cost = pos.shares * pos.costPrice * fx
            let pnl = mv - cost
            let ret = cost > 0 ? (pnl / cost * 100.0) : 0
            return (pos, px, pct, isLive, mv, cost, pnl, ret)
        }
        let shown = marketFilter == "ALL" ? evaluated : evaluated.filter { $0.pos.market == marketFilter }
        let totalMv = evaluated.map(\.mvCny).reduce(0, +)
        let totalCost = evaluated.map(\.costCny).reduce(0, +)
        let totalPnl = totalMv - totalCost
        let totalRet = totalCost > 0 ? (totalPnl / totalCost * 100.0) : 0

        let byMarket: [(String, Double)] = ["CN", "ETF", "HK", "US", "CRYPTO", "FUT"].compactMap { m in
            let sum = evaluated.filter { $0.pos.market == m }.map(\.mvCny).reduce(0, +)
            return sum > 0 ? (m, sum) : nil
        }

        ScrollView(.vertical, showsIndicators: true) {
            LazyVStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("跨市场多币种总资产（折合人民币）").font(.system(size: 12.5, weight: .semibold)).foregroundStyle(theme.inkMuted)
                        Spacer()
                        Button {
                            router.presentSheet(.addPosition(symbol: nil))
                        } label: {
                            Label("记一笔", systemImage: "plus.circle.fill")
                                .font(.system(size: 12, weight: .bold)).foregroundStyle(theme.onAccent)
                                .padding(.horizontal, 11).padding(.vertical, 5.5)
                                .background(Capsule().fill(theme.accent))
                        }
                    }

                    Text("¥\(Fmt.num(totalMv, digits: 0))")
                        .font(.system(size: 32, weight: .bold, design: .monospaced))
                        .monospacedDigit()
                        .contentTransition(.numericText())
                        .foregroundStyle(theme.ink)
                        .animation(RadarMotion.fluid, value: totalMv)

                    HStack(spacing: 12) {
                        DeltaPill(text: "累计盈亏 \(Fmt.signed(totalPnl, digits: 0, suffix: "元"))", direction: totalPnl >= 0 ? 1 : -1)
                        DeltaPill(text: Fmt.signed(totalRet, digits: 2, suffix: "%"), direction: totalRet >= 0 ? 1 : -1)
                        Spacer()
                        Text("\(ledger.positions.count) 项持仓")
                            .font(.system(size: 11.5, design: .monospaced))
                            .contentTransition(.numericText())
                            .foregroundStyle(theme.inkMuted)
                            .animation(RadarMotion.snappy, value: ledger.positions.count)
                    }

                    if !byMarket.isEmpty && totalMv > 0 {
                        VStack(spacing: 6) {
                            ForEach(byMarket, id: \.0) { mk, val in
                                let ratio = val / totalMv
                                let label = mk == "CN" ? "A 股个股" : (mk == "ETF" ? "场内 ETF" : (mk == "HK" ? "港股资产" : "美股美元资产"))
                                HStack {
                                    Text(label).font(.system(size: 11.5, weight: .semibold)).foregroundStyle(theme.inkSecondary).frame(width: 78, alignment: .leading)
                                    AnimatedFlowBar(ratio: ratio, color: mk == "US" ? theme.blue : (mk == "HK" ? theme.purple : (mk == "ETF" ? theme.accent : theme.upRed)), height: 5.5)
                                    Text("\(Fmt.num(ratio * 100, digits: 1))%").font(.system(size: 11, weight: .bold, design: .monospaced)).contentTransition(.numericText()).foregroundStyle(theme.ink).frame(width: 44, alignment: .trailing)
                                }
                            }
                        }.padding(.top, 4)
                    }
                }.radarCard(highlight: true)

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 7) {
                        ForEach([("ALL", "全部市场"), ("CN", "A股"), ("ETF", "场内ETF"), ("HK", "港股"), ("US", "美股")], id: \.0) { code, lbl in
                            let active = marketFilter == code
                            Button { marketFilter = code } label: {
                                Text(lbl).font(.system(size: 12, weight: .bold))
                                    .foregroundStyle(active ? theme.onAccent : theme.inkSecondary)
                                    .padding(.horizontal, 12).padding(.vertical, 6.5)
                                    .background(Capsule().fill(active ? theme.accent : theme.cardSecondary))
                            }
                        }
                    }
                }

                HStack {
                    SectionHeaderRow(title: "持仓明细（点入直达 10 年 K 线与策略回测）", trailing: "")
                    Spacer()
                    if !ledger.positions.isEmpty {
                        Button("清空") {
                            showClearConfirm = true
                        }
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(theme.rawRed)
                    }
                }

                if shown.isEmpty {
                    RadarEmptyStateView(
                        icon: "briefcase",
                        title: ledger.positions.isEmpty ? "持仓账本暂无记录" : "该市场下暂无持仓",
                        message: ledger.positions.isEmpty
                            ? "点击「记一笔」录入中美港个股或 ETF 持仓，即可自动实时折算总资产与多币种盈亏。"
                            : "当前筛选市场下没有持仓记录，可切换至「全部市场」或新增一笔记录。",
                        primaryTitle: ledger.positions.isEmpty ? "记入第一笔持仓" : "查看全部市场",
                        primaryAction: {
                            if ledger.positions.isEmpty { router.presentSheet(.addPosition(symbol: nil)) }
                            else { marketFilter = "ALL" }
                        },
                        secondaryTitle: ledger.positions.isEmpty ? "载入示例组合" : "新增持仓",
                        secondaryAction: {
                            if ledger.positions.isEmpty { ledger.restoreSamplePortfolio() }
                            else { router.presentSheet(.addPosition(symbol: nil)) }
                        }
                    )
                } else {
                    LazyVStack(spacing: 10) {
                        ForEach(shown, id: \.pos.id) { row in
                            let cur = row.pos.market == "US" ? "$" : (row.pos.market == "HK" ? "HK$" : "¥")
                            VStack(alignment: .leading, spacing: 8) {
                                HStack {
                                    Button {
                                        router.push(.universeStockDetail(
                                            symbol: row.pos.symbol, title: row.pos.name,
                                            subtitle: "\(row.pos.market) · 持仓 \(Fmt.num(row.pos.shares, digits: 0)) 股 · 成本 \(cur)\(Fmt.num(row.pos.costPrice, digits: 2))",
                                            market: row.pos.market, currency: cur, price: row.px, pct: row.pct
                                        ))
                                    } label: {
                                        VStack(alignment: .leading, spacing: 2) {
                                            HStack(spacing: 5) {
                                                Text(row.pos.name).font(.system(size: 15, weight: .bold)).foregroundStyle(theme.ink)
                                                Text(row.pos.market).font(.system(size: 9.5, weight: .bold)).foregroundStyle(theme.accent)
                                                    .padding(.horizontal, 6).padding(.vertical, 2).background(Capsule().fill(theme.accent.opacity(0.15)))
                                                if row.isLive { Circle().fill(theme.rawGreen).frame(width: 5.5, height: 5.5) }
                                            }
                                            Text("\(row.pos.symbol) · \(Fmt.num(row.pos.shares, digits: 0))股 · 成本 \(cur)\(Fmt.num(row.pos.costPrice, digits: 2)) → 现价 \(cur)\(Fmt.num(row.px, digits: 2))")
                                                .font(.system(size: 10.5, design: .monospaced)).foregroundStyle(theme.inkMuted)
                                        }
                                    }.buttonStyle(.plain)
                                    Spacer()
                                    Button {
                                        RadarHaptics.medium()
                                        withAnimation(.easeOut(duration: 0.2)) {
                                            ledger.remove(id: row.pos.id)
                                        }
                                        store.showToast("已删除持仓：\(row.pos.name)")
                                    } label: {
                                        Image(systemName: "trash")
                                            .font(.system(size: 13.5, weight: .semibold))
                                            .foregroundStyle(theme.rawRed)
                                            .frame(width: 30, height: 30)
                                            .background(Circle().fill(theme.rawRed.opacity(0.12)))
                                    }
                                    .accessibilityLabel("删除持仓")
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
            }
            .padding(.horizontal, 16)
            .padding(.top, 10)
            .padding(.bottom, hidesDock ? 36 : 98)
        }
        .refreshable {
            await store.refreshLiveBatchQuotes(symbols: ledger.positions.map { ($0.symbol, $0.market) })
        }
        .background(AmbientCanvasBackground())
        .navigationTitle("实盘持仓与盈亏账本")
        .navigationBarTitleDisplayMode(.large)
        .hidesFloatingDock(hidesDock)
        .confirmationDialog("确认清空全部 \(ledger.positions.count) 笔持仓记录？", isPresented: $showClearConfirm, titleVisibility: .visible) {
            Button("清空全部持仓", role: .destructive) {
                withAnimation { ledger.clearAll() }
                store.showToast("已清空全部持仓记录")
            }
            Button("取消", role: .cancel) {}
        }
        .task(id: ledger.positions.map(\.symbol)) {
            await reloadDBPrices()
            await store.refreshLiveBatchQuotes(symbols: ledger.positions.map { ($0.symbol, $0.market) })
        }
    }
}

struct AddPositionSheet: View {
    @Environment(\.radarTheme) private var theme
    @Environment(\.dismiss) private var dismiss

    var initialSymbol: String? = nil

    @State private var search: String = ""
    @State private var selectedSymbol: String = "sh600519"
    @State private var selectedName: String = "贵州茅台"
    @State private var selectedMarket: String = "CN"
    @State private var sharesStr: String = "100"
    @State private var costStr: String = "1500"

    private struct PickCandidate: Identifiable {
        let id: String
        let symbol: String
        let name: String
        let market: String
        let price: Double
    }

    private var matches: [PickCandidate] {
        var seen = Set<String>()
        var out: [PickCandidate] = []
        for u in UniverseDB.shared.queryUniverseAssets(market: "ALL", query: search, sortBy: "trend").prefix(12) {
            if seen.insert(u.symbol).inserted {
                out.append(PickCandidate(id: u.symbol, symbol: u.symbol, name: u.name, market: u.market, price: u.price))
            }
        }
        if !search.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            for s in UniverseDB.shared.queryCNStocks(query: search, preset: .hotAmount, sort: .amountDesc, limit: 8) {
                if seen.insert(s.symbol).inserted {
                    out.append(PickCandidate(id: s.symbol, symbol: s.symbol, name: s.name, market: "CN", price: s.price))
                }
            }
            for f in UniverseDB.shared.queryCNFunds(query: search, limit: 6) {
                if seen.insert(f.symbol).inserted {
                    out.append(PickCandidate(id: f.symbol, symbol: f.symbol, name: f.name, market: "ETF", price: f.price))
                }
            }
        }
        return out
    }

    var body: some View {
        NavigationStack {
            ScrollView(.vertical, showsIndicators: true) {
                LazyVStack(alignment: .leading, spacing: 13) {
                    TextField("搜索 5,504 A股 / 2,041 基金 / 527 全球旗舰（NVDA、茅台、腾讯）", text: $search)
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
            .scrollDismissesKeyboard(.interactively)
            .background(AmbientCanvasBackground())
            .navigationTitle("新增持仓记录")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .navigationBarTrailing) { Button("取消") { dismiss() } } }
            .onAppear {
                guard let sym = initialSymbol, !sym.isEmpty else { return }
                if let hit = UniverseDB.shared.queryUniverseAssets(market: "ALL", query: sym).first(where: { $0.symbol.caseInsensitiveCompare(sym) == .orderedSame })
                    ?? UniverseDB.shared.queryUniverseAssets(market: "ALL", query: sym).first {
                    selectedSymbol = hit.symbol; selectedName = hit.name; selectedMarket = hit.market
                    costStr = Fmt.num(hit.price, digits: 2).replacingOccurrences(of: ",", with: "")
                } else if let st = UniverseDB.shared.queryCNStocks(query: sym, preset: .hotAmount, sort: .amountDesc, limit: 3).first {
                    selectedSymbol = st.symbol; selectedName = st.name; selectedMarket = "CN"
                    costStr = Fmt.num(st.price, digits: 2).replacingOccurrences(of: ",", with: "")
                } else if let fn = UniverseDB.shared.queryCNFunds(query: sym, limit: 3).first {
                    selectedSymbol = fn.symbol; selectedName = fn.name; selectedMarket = "ETF"
                    costStr = Fmt.num(fn.price, digits: 3).replacingOccurrences(of: ",", with: "")
                }
            }
        }
    }
}
