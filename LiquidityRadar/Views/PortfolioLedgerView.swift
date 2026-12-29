import SwiftUI
import Charts
import UIKit

// MARK: - 观潮 v12.0 机构级实盘持仓与实时盈亏账本（实时行情/今日盈亏/累计盈亏/多币种实时汇率/加减仓调仓/永久持久化防丢）

struct PortfolioPosition: Identifiable, Codable, Hashable {
    var id: String = UUID().uuidString
    var symbol: String
    var name: String
    var market: String // CN / HK / US / ETF / FUT / CRYPTO
    var shares: Double
    var costPrice: Double
    var note: String = ""
    var updatedAt: String = ""
    // v12 精准核算扩展（兼容老版本数据，旧记录自动按期初结转）
    var openedDate: String = ""
    var entryFxRate: Double = 0
    var todayBuyDate: String = ""
    var todayBuyShares: Double = 0
    var todayBuyCost: Double = 0

    init(
        id: String = UUID().uuidString,
        symbol: String,
        name: String,
        market: String,
        shares: Double,
        costPrice: Double,
        note: String = "",
        updatedAt: String = "",
        openedDate: String = "",
        entryFxRate: Double = 0,
        todayBuyDate: String = "",
        todayBuyShares: Double = 0,
        todayBuyCost: Double = 0
    ) {
        self.id = id
        self.symbol = symbol
        self.name = name
        self.market = market
        self.shares = shares
        self.costPrice = costPrice
        self.note = note
        self.updatedAt = updatedAt
        self.openedDate = openedDate
        self.entryFxRate = entryFxRate
        self.todayBuyDate = todayBuyDate
        self.todayBuyShares = todayBuyShares
        self.todayBuyCost = todayBuyCost
    }

    private enum CodingKeys: String, CodingKey {
        case id, symbol, name, market, shares, costPrice, note, updatedAt
        case openedDate, entryFxRate, todayBuyDate, todayBuyShares, todayBuyCost
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = (try? c.decodeIfPresent(String.self, forKey: .id)) ?? UUID().uuidString
        self.symbol = (try? c.decodeIfPresent(String.self, forKey: .symbol)) ?? ""
        self.name = (try? c.decodeIfPresent(String.self, forKey: .name)) ?? ""
        self.market = (try? c.decodeIfPresent(String.self, forKey: .market)) ?? "CN"
        self.shares = (try? c.decodeIfPresent(Double.self, forKey: .shares)) ?? 0
        self.costPrice = (try? c.decodeIfPresent(Double.self, forKey: .costPrice)) ?? 0
        self.note = (try? c.decodeIfPresent(String.self, forKey: .note)) ?? ""
        self.updatedAt = (try? c.decodeIfPresent(String.self, forKey: .updatedAt)) ?? ""
        self.openedDate = (try? c.decodeIfPresent(String.self, forKey: .openedDate)) ?? ""
        self.entryFxRate = (try? c.decodeIfPresent(Double.self, forKey: .entryFxRate)) ?? 0
        self.todayBuyDate = (try? c.decodeIfPresent(String.self, forKey: .todayBuyDate)) ?? ""
        self.todayBuyShares = (try? c.decodeIfPresent(Double.self, forKey: .todayBuyShares)) ?? 0
        self.todayBuyCost = (try? c.decodeIfPresent(Double.self, forKey: .todayBuyCost)) ?? 0
    }
}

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

@MainActor
final class PortfolioLedgerStore: ObservableObject {
    static let shared = PortfolioLedgerStore()
    @Published var positions: [PortfolioPosition] = []
    @Published var trades: [PortfolioTradeRecord] = []
    private let key = "lr.v7.portfolio.ledger"
    private let tradesKey = "lr.v12.portfolio.trades"

    var totalRealizedPnlCny: Double {
        trades.filter { !$0.isBuy }.map(\.realizedPnlCny).reduce(0, +)
    }

    var totalFeesCny: Double {
        trades.map(\.feeCny).reduce(0, +)
    }

    static func todayStr() -> String {
        let df = DateFormatter(); df.dateFormat = "yyyy-MM-dd"; return df.string(from: Date())
    }

    private init() {
        load()
    }

    private func load() {
        if let rawT = UserDefaults.standard.data(forKey: tradesKey),
           let decodedT = try? JSONDecoder().decode([PortfolioTradeRecord].self, from: rawT) {
            trades = decodedT
        }
        if let raw = UserDefaults.standard.data(forKey: key),
           let decoded = try? JSONDecoder().decode([PortfolioPosition].self, from: raw) {
            positions = decoded
            UserDataVault.shared.updateVault(positions: decoded)
            return
        }
        if let vaultPos = UserDataVault.shared.loadVault()?.positions, !vaultPos.isEmpty {
            positions = vaultPos
            if let data = try? JSONEncoder().encode(vaultPos) {
                UserDefaults.standard.set(data, forKey: key)
            }
            return
        }
        if !UserDataVault.shared.hasSeededBefore {
            restoreSamplePortfolio()
        }
    }

    func restoreSamplePortfolio() {
        positions = [
            PortfolioPosition(symbol: "sh600519", name: "贵州茅台", market: "CN", shares: 100, costPrice: 1450.0, entryFxRate: 1.0),
            PortfolioPosition(symbol: "sh518880", name: "黄金ETF", market: "ETF", shares: 20000, costPrice: 5.85, entryFxRate: 1.0),
            PortfolioPosition(symbol: "sh510880", name: "红利ETF", market: "ETF", shares: 30000, costPrice: 3.05, entryFxRate: 1.0),
            PortfolioPosition(symbol: "hk00700", name: "腾讯控股", market: "HK", shares: 300, costPrice: 340.0, entryFxRate: 0.92),
            PortfolioPosition(symbol: "NVDA", name: "英伟达 NVDA", market: "US", shares: 120, costPrice: 128.0, entryFxRate: 7.20),
            PortfolioPosition(symbol: "SPY", name: "标普500 ETF (SPY)", market: "US", shares: 30, costPrice: 680.0, entryFxRate: 7.20),
        ]
        save()
    }

    func save() {
        if let data = try? JSONEncoder().encode(positions) {
            UserDefaults.standard.set(data, forKey: key)
        }
        if let tData = try? JSONEncoder().encode(trades) {
            UserDefaults.standard.set(tData, forKey: tradesKey)
        }
        UserDataVault.shared.updateVault(positions: positions)
    }

    func replaceAll(_ newPositions: [PortfolioPosition]) {
        positions = newPositions
        save()
    }

    func quickAdd(symbol: String, name: String, market: String, cost: Double, shares: Double, note: String = "", feeCny: Double = 0, fxRate: Double = 1.0) {
        let now = UserDataVault.isoNow()
        let today = Self.todayStr()
        let useFx = fxRate > 0 ? fxRate : 1.0
        let unitFeeInOrig = (shares > 0 && useFx > 0) ? (feeCny / useFx) / shares : 0
        let effectiveCost = cost + unitFeeInOrig

        if let idx = positions.firstIndex(where: { $0.symbol.caseInsensitiveCompare(symbol) == .orderedSame }) {
            let old = positions[idx]
            let oldFx = old.entryFxRate > 0 ? old.entryFxRate : useFx
            let newShares = old.shares + shares
            let newCost = ((old.shares * old.costPrice) + (shares * effectiveCost)) / max(newShares, 1e-6)
            let newFx = ((old.shares * old.costPrice * oldFx) + (shares * effectiveCost * useFx)) / max(old.shares * old.costPrice + shares * effectiveCost, 1e-6)
            positions[idx].shares = newShares
            positions[idx].costPrice = (newCost * 1000).rounded() / 1000
            positions[idx].entryFxRate = (newFx * 10000).rounded() / 10000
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
                costPrice: (effectiveCost * 1000).rounded() / 1000, note: note, updatedAt: now,
                openedDate: today, entryFxRate: useFx,
                todayBuyDate: today, todayBuyShares: shares, todayBuyCost: shares * effectiveCost
            ), at: 0)
        }
        trades.insert(PortfolioTradeRecord(
            date: now, symbol: symbol, name: name, market: market,
            isBuy: true, shares: shares, price: cost, feeCny: feeCny,
            fxRate: useFx, realizedPnlCny: 0, note: note
        ), at: 0)
        if trades.count > 400 { trades = Array(trades.prefix(400)) }
        save()
    }

    func updatePosition(id: String, shares: Double, costPrice: Double, note: String, entryFxRate: Double? = nil) {
        guard let idx = positions.firstIndex(where: { $0.id == id }) else { return }
        if shares <= 0 {
            positions.remove(at: idx)
        } else {
            positions[idx].shares = shares
            positions[idx].costPrice = costPrice
            positions[idx].note = note
            if let fx = entryFxRate, fx > 0 { positions[idx].entryFxRate = fx }
            positions[idx].updatedAt = UserDataVault.isoNow()
        }
        save()
    }

    func adjustPosition(id: String, isBuy: Bool, deltaShares: Double, tradePrice: Double, feeCny: Double = 0, fxRate: Double = 1.0) {
        guard let idx = positions.firstIndex(where: { $0.id == id }), deltaShares > 0 else { return }
        let old = positions[idx]
        let now = UserDataVault.isoNow()
        let today = Self.todayStr()
        let useFx = fxRate > 0 ? fxRate : (old.entryFxRate > 0 ? old.entryFxRate : 1.0)
        let oldFx = old.entryFxRate > 0 ? old.entryFxRate : useFx

        if isBuy {
            let unitFeeOrig = (deltaShares > 0 && useFx > 0) ? (feeCny / useFx) / deltaShares : 0
            let effPx = tradePrice + unitFeeOrig
            let newShares = old.shares + deltaShares
            let newCost = (old.shares * old.costPrice + deltaShares * effPx) / max(newShares, 1e-6)
            let newFx = (old.shares * old.costPrice * oldFx + deltaShares * effPx * useFx) / max(old.shares * old.costPrice + deltaShares * effPx, 1e-6)
            positions[idx].shares = newShares
            positions[idx].costPrice = (newCost * 1000).rounded() / 1000
            positions[idx].entryFxRate = (newFx * 10000).rounded() / 10000
            positions[idx].updatedAt = now
            if positions[idx].todayBuyDate == today {
                positions[idx].todayBuyShares += deltaShares
                positions[idx].todayBuyCost += deltaShares * effPx
            } else {
                positions[idx].todayBuyDate = today
                positions[idx].todayBuyShares = deltaShares
                positions[idx].todayBuyCost = deltaShares * effPx
            }
            trades.insert(PortfolioTradeRecord(
                date: now, symbol: old.symbol, name: old.name, market: old.market,
                isBuy: true, shares: deltaShares, price: tradePrice, feeCny: feeCny,
                fxRate: useFx, realizedPnlCny: 0, note: "加仓"
            ), at: 0)
        } else {
            let soldShares = min(old.shares, deltaShares)
            let realizedCny = (tradePrice * useFx - old.costPrice * oldFx) * soldShares - feeCny
            trades.insert(PortfolioTradeRecord(
                date: now, symbol: old.symbol, name: old.name, market: old.market,
                isBuy: false, shares: soldShares, price: tradePrice, feeCny: feeCny,
                fxRate: useFx, realizedPnlCny: (realizedCny * 100).rounded() / 100,
                note: (old.shares - soldShares) <= 0.0001 ? "清仓" : "减仓"
            ), at: 0)
            let rem = old.shares - soldShares
            if rem <= 0.0001 {
                positions.remove(at: idx)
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
        if trades.count > 400 { trades = Array(trades.prefix(400)) }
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

    func clearTrades() {
        trades.removeAll()
        save()
    }
}

private enum HoldingQuoteState {
    case live, offline, missing
}

private struct EvaluatedPosition: Identifiable {
    var id: String { pos.id }
    let pos: PortfolioPosition
    let px: Double
    let pct: Double
    let quoteState: HoldingQuoteState
    let mvCny: Double
    let costCny: Double
    let pnlCny: Double
    let fxPnlCny: Double
    let retPct: Double
    let todayPnlCny: Double
    let currency: String
}

struct PortfolioLedgerView: View {
    @EnvironmentObject private var store: MarketStore
    @EnvironmentObject private var router: AppRouter
    @ObservedObject private var ledger = PortfolioLedgerStore.shared
    @Environment(\.radarTheme) private var theme
    var hidesDock: Bool = true

    @State private var ledgerTab: Int = 0 // 0=当前持仓, 1=交易流水与已实现盈亏
    @State private var marketFilter: String = "ALL"
    @State private var sortMode: Int = 0 // 0=市值↓, 1=今日盈亏↓, 2=累计盈亏↓, 3=收益率↓
    @State private var showClearConfirm: Bool = false
    @State private var editingPos: PortfolioPosition? = nil
    @State private var isRefreshingLive: Bool = false
    @State private var lastLiveTime: String = ""
    @State private var dbPriceCache: [String: (price: Double, pct: Double)] = [:]
    @State private var liveHkdCnyRate: Double? = nil

    private var usdcnhRate: Double { store.series(for: "usdcnh").last?.value ?? 7.20 }
    private var hkdcnyRate: Double { liveHkdCnyRate ?? (usdcnhRate / 7.78) }

    private func fxToCNY(_ market: String, symbol: String = "") -> Double {
        switch market {
        case "US", "CRYPTO": return usdcnhRate
        case "HK": return hkdcnyRate
        case "FUT": return symbol.hasSuffix("0") ? 1.0 : usdcnhRate
        default: return 1.0
        }
    }

    private func currencySymbol(_ market: String, symbol: String = "") -> String {
        switch market {
        case "US", "CRYPTO": return "$"
        case "HK": return "HK$"
        case "FUT": return symbol.hasSuffix("0") ? "¥" : "$"
        default: return "¥"
        }
    }

    private func liveQuoteInfo(for pos: PortfolioPosition) -> (price: Double, pct: Double, prevClose: Double, state: HoldingQuoteState) {
        if let live = store.liveQuote(for: pos.symbol), live.price > 0 {
            return (live.price, live.pct, live.prevClose, .live)
        }
        if let s = store.asset(for: pos.symbol) {
            let pts = store.series(for: s.id)
            if let px = pts.last?.value, px > 0 {
                let pc = pts.count >= 2 ? pts[pts.count - 2].value : px
                return (px, pts.dayPct ?? 0, pc, .live)
            }
        }
        if let cached = dbPriceCache[pos.symbol], cached.price > 0 {
            let pc = cached.pct != 0 ? (cached.price / (1.0 + cached.pct / 100.0)) : cached.price
            return (cached.price, cached.pct, pc, .offline)
        }
        // 缺失行情时严禁伪装成现价盈利/持平，显式标记 missing
        return (0, 0.0, 0, .missing)
    }

    private func fetchRealHkdCnyRate() async -> Double? {
        guard let url = URL(string: "https://hq.sinajs.cn/list=fx_shkdcny") else { return nil }
        var req = URLRequest(url: url)
        req.timeoutInterval = 5
        req.setValue("https://finance.sina.com.cn/", forHTTPHeaderField: "Referer")
        guard let (data, _) = try? await URLSession.shared.data(for: req),
              let txt = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1),
              let q1 = txt.firstIndex(of: "\""), let q2 = txt.lastIndex(of: "\""), q1 < q2 else { return nil }
        let parts = txt[txt.index(after: q1)..<q2].split(separator: ",")
        if parts.count > 1, let v = Double(parts[1]), v > 0.5 && v < 1.5 { return v }
        return nil
    }

    private func refreshAllHoldings(force: Bool) async {
        isRefreshingLive = true
        async let dbTask: Void = reloadDBPrices()
        async let hkdTask = fetchRealHkdCnyRate()
        let targets = ledger.positions.map { ($0.symbol, $0.market) }
        if !targets.isEmpty {
            await store.refreshLiveBatchQuotes(symbols: targets, force: force)
        }
        _ = await dbTask
        if let hkd = await hkdTask { liveHkdCnyRate = hkd }
        let df = DateFormatter(); df.dateFormat = "HH:mm:ss"
        lastLiveTime = df.string(from: Date())
        isRefreshingLive = false
    }

    private func reloadDBPrices() async {
        let positions = ledger.positions
        let map = await Task.detached(priority: .userInitiated) { () -> [String: (price: Double, pct: Double)] in
            var out: [String: (price: Double, pct: Double)] = [:]
            for pos in positions {
                if let snap = UniverseDB.shared.fetchCNStockPriceSnapshot(symbolOrCode: pos.symbol) {
                    out[pos.symbol] = snap; continue
                }
                if let hit = UniverseDB.shared.queryCNFunds(query: pos.symbol, limit: 3).first(where: { $0.symbol == pos.symbol || $0.code == pos.symbol }) {
                    out[pos.symbol] = (hit.price, hit.pct); continue
                }
                if let hit = UniverseDB.shared.queryUniverseAssets(market: "ALL", query: pos.symbol).first(where: { $0.symbol.caseInsensitiveCompare(pos.symbol) == .orderedSame }) {
                    out[pos.symbol] = (hit.price, hit.pct1d); continue
                }
            }
            return out
        }.value
        dbPriceCache = map
    }

    var body: some View {
        let today = PortfolioLedgerStore.todayStr()
        let evaluated: [EvaluatedPosition] = ledger.positions.map { pos in
            let q = liveQuoteInfo(for: pos)
            let curFx = fxToCNY(pos.market, symbol: pos.symbol)
            let entryFx = pos.entryFxRate > 0 ? pos.entryFxRate : curFx
            let hasPx = q.state != .missing && q.price > 0
            let dispPx = hasPx ? q.price : pos.costPrice
            let mv = pos.shares * dispPx * curFx
            let cost = pos.shares * pos.costPrice * entryFx
            let pnl = hasPx ? (mv - cost) : 0
            let fxPnl = (hasPx && abs(curFx - entryFx) > 1e-5) ? (pos.shares * pos.costPrice * (curFx - entryFx)) : 0
            let ret = (hasPx && cost > 0) ? (pnl / cost * 100.0) : 0

            // 精准今日盈亏：区分「昨日结转股数（按现价-昨收）」与「今日新买股数（按现价-今日买入均价）」
            let todayPnl: Double = {
                guard q.state == .live && q.price > 0 else { return 0 }
                let prevBase = q.prevClose > 0 ? q.prevClose : (q.pct != 0 ? (q.price / (1.0 + q.pct / 100.0)) : q.price)
                let newTodayShares = (pos.todayBuyDate == today) ? min(pos.shares, max(0, pos.todayBuyShares)) : 0
                let carryShares = max(0, pos.shares - newTodayShares)
                let carryPnl = carryShares * (q.price - prevBase) * curFx
                let newBuyPnl = newTodayShares > 0 ? (newTodayShares * q.price - pos.todayBuyCost) * curFx : 0
                return carryPnl + newBuyPnl
            }()

            return EvaluatedPosition(
                pos: pos, px: dispPx, pct: q.pct, quoteState: q.state,
                mvCny: mv, costCny: cost, pnlCny: pnl, fxPnlCny: fxPnl, retPct: ret,
                todayPnlCny: todayPnl, currency: currencySymbol(pos.market, symbol: pos.symbol)
            )
        }

        let filtered = marketFilter == "ALL" ? evaluated : evaluated.filter { $0.pos.market == marketFilter }
        let shown: [EvaluatedPosition] = {
            switch sortMode {
            case 1: return filtered.sorted { $0.todayPnlCny > $1.todayPnlCny }
            case 2: return filtered.sorted { $0.pnlCny > $1.pnlCny }
            case 3: return filtered.sorted { $0.retPct > $1.retPct }
            default: return filtered.sorted { $0.mvCny > $1.mvCny }
            }
        }()

        let totalMv = evaluated.map(\.mvCny).reduce(0, +)
        let totalCost = evaluated.map(\.costCny).reduce(0, +)
        let totalPnl = evaluated.map(\.pnlCny).reduce(0, +)
        let totalFxPnl = evaluated.map(\.fxPnlCny).reduce(0, +)
        let totalRealized = ledger.totalRealizedPnlCny
        let totalRet = totalCost > 0 ? (totalPnl / totalCost * 100.0) : 0
        let totalTodayPnl = evaluated.map(\.todayPnlCny).reduce(0, +)
        let prevTotalMv = max(totalMv - totalTodayPnl, 1.0)
        let totalTodayPct = totalMv > 0 ? (totalTodayPnl / prevTotalMv * 100.0) : 0

        let byMarket: [(String, Double)] = ["CN", "ETF", "HK", "US", "CRYPTO", "FUT"].compactMap { m in
            let sum = evaluated.filter { $0.pos.market == m }.map(\.mvCny).reduce(0, +)
            return sum > 0 ? (m, sum) : nil
        }

        ScrollView(.vertical, showsIndicators: true) {
            LazyVStack(alignment: .leading, spacing: 14) {
                // 1. 机构级实盘总资产与实时盈亏主卡
                VStack(alignment: .leading, spacing: 11) {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("跨市场实时总资产（折合人民币）")
                                .font(.system(size: 12, weight: .semibold)).foregroundStyle(theme.inkMuted)
                            Text("USD \(Fmt.num(usdcnhRate, digits: 2)) · HKD \(Fmt.num(hkdcnyRate, digits: 3))\(liveHkdCnyRate != nil ? "(实)" : "(估)")" + (lastLiveTime.isEmpty ? "" : " · \(lastLiveTime)"))
                                .font(.system(size: 10, design: .monospaced)).foregroundStyle(theme.inkMuted)
                        }
                        Spacer()
                        Button {
                            RadarHaptics.light()
                            Task { await refreshAllHoldings(force: true) }
                        } label: {
                            if isRefreshingLive {
                                ProgressView().controlSize(.small).frame(width: 30, height: 30)
                            } else {
                                Image(systemName: "arrow.clockwise")
                                    .font(.system(size: 13, weight: .bold))
                                    .foregroundStyle(theme.accent)
                                    .frame(width: 30, height: 30)
                                    .liquidGlassBubble()
                            }
                        }.buttonStyle(.plain)

                        Button {
                            router.presentSheet(.addPosition(symbol: nil))
                        } label: {
                            Label("记一笔", systemImage: "plus.circle.fill")
                                .font(.system(size: 12, weight: .bold)).foregroundStyle(theme.onAccent)
                                .padding(.horizontal, 11).padding(.vertical, 6)
                                .background(Capsule().fill(theme.accent))
                        }.buttonStyle(ScalePressStyle())
                    }

                    Text("¥\(Fmt.num(totalMv, digits: 2))")
                        .font(.system(size: 30, weight: .heavy, design: .monospaced))
                        .monospacedDigit()
                        .foregroundStyle(theme.ink)

                    // 今日盈亏 + 未实现盈亏 + 已实现盈亏 3 宫格
                    HStack(spacing: 8) {
                        pnlBox(
                            title: "今日实时盈亏",
                            val: Fmt.signed(totalTodayPnl, digits: 0, suffix: "元"),
                            sub: Fmt.signed(totalTodayPct, digits: 2, suffix: "%"),
                            col: totalTodayPnl >= 0 ? theme.upRed : theme.downGreen
                        )
                        pnlBox(
                            title: "持仓未实现盈亏",
                            val: Fmt.signed(totalPnl, digits: 0, suffix: "元"),
                            sub: Fmt.signed(totalRet, digits: 2, suffix: "%") + (abs(totalFxPnl) >= 10 ? " 汇\(Fmt.signed(totalFxPnl, digits: 0))" : ""),
                            col: totalPnl >= 0 ? theme.upRed : theme.downGreen
                        )
                        pnlBox(
                            title: "已实现盈亏",
                            val: Fmt.signed(totalRealized, digits: 0, suffix: "元"),
                            sub: "成本 ¥\(Fmt.num(totalCost / 10000.0, digits: 1))万",
                            col: totalRealized >= 0 ? theme.upRed : theme.downGreen
                        )
                    }

                    // 市场分布结构条
                    if !byMarket.isEmpty && totalMv > 0 {
                        VStack(spacing: 6) {
                            ForEach(byMarket, id: \.0) { mk, val in
                                let ratio = val / totalMv
                                let label = marketLabel(mk)
                                HStack {
                                    Text(label).font(.system(size: 11.5, weight: .semibold)).foregroundStyle(theme.inkSecondary).frame(width: 72, alignment: .leading)
                                    AnimatedFlowBar(ratio: ratio, color: marketColor(mk), height: 5.5)
                                    Text("\(Fmt.num(ratio * 100, digits: 1))%").font(.system(size: 11, weight: .bold, design: .monospaced)).foregroundStyle(theme.ink).frame(width: 44, alignment: .trailing)
                                }
                            }
                        }
                        .padding(.top, 2)
                    }
                }
                .radarCard(padding: 14, highlight: true)

                // 2. 当前持仓 vs 成交流水与已实现盈亏切换
                FluidSegmentedBar(
                    options: [(0, "当前持仓 (\(ledger.positions.count))"), (1, "交易流水 (\(ledger.trades.count))")],
                    selection: $ledgerTab
                )

                if ledgerTab == 1 {
                    tradesHistorySection
                } else {
                    // 市场筛选与排序栏
                    HStack(spacing: 8) {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 6) {
                                ForEach([("ALL", "全部"), ("CN", "A股"), ("ETF", "ETF"), ("HK", "港股"), ("US", "美股")], id: \.0) { code, lbl in
                                    let active = marketFilter == code
                                    Button {
                                        RadarHaptics.selection()
                                        marketFilter = code
                                    } label: {
                                        Text(lbl).font(.system(size: 12, weight: .bold))
                                            .foregroundStyle(active ? theme.onAccent : theme.inkSecondary)
                                            .padding(.horizontal, 11).padding(.vertical, 6)
                                            .background(Capsule().fill(active ? theme.accent : theme.cardSecondary))
                                    }.buttonStyle(.plain)
                                }
                            }
                        }

                        Menu {
                            Button("按市值↓") { sortMode = 0 }
                            Button("按今日盈亏↓") { sortMode = 1 }
                            Button("按累计盈亏↓") { sortMode = 2 }
                            Button("按收益率↓") { sortMode = 3 }
                        } label: {
                            Image(systemName: "arrow.up.arrow.down")
                                .font(.system(size: 12.5, weight: .bold))
                                .foregroundStyle(theme.accent)
                                .frame(width: 32, height: 32)
                                .liquidGlassInset(cornerRadius: 9)
                        }
                    }

                    HStack {
                        SectionHeaderRow(title: "持仓明细（长按或点「调仓」记录买卖与费用）", trailing: "")
                        Spacer()
                        if !ledger.positions.isEmpty {
                            Button("清空") { showClearConfirm = true }
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundStyle(theme.rawRed)
                        }
                    }

                    if shown.isEmpty {
                        RadarEmptyStateView(
                            icon: "briefcase",
                            title: ledger.positions.isEmpty ? "持仓账本暂无记录" : "该市场下暂无持仓",
                            message: "点击「记一笔」录入中美港个股或 ETF 持仓，支持拼音秒搜、实时拉价、交易流水与已实现盈亏核算。",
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
                            ForEach(shown) { row in
                                holdingCard(row, totalMv: totalMv)
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 10)
            .padding(.bottom, hidesDock ? 36 : 98)
        }
        .refreshable {
            await refreshAllHoldings(force: true)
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
        .sheet(item: $editingPos) { pos in
            EditPositionSheet(
                position: pos,
                currentPrice: liveQuoteInfo(for: pos).price,
                currentFxRate: fxToCNY(pos.market, symbol: pos.symbol)
            )
                .environmentObject(store)
                .environment(\.radarTheme, theme)
                .preferredColorScheme(theme.colorScheme)
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
                .liquidGlassSheetBackdrop()
        }
        .task(id: ledger.positions.map(\.symbol)) {
            await refreshAllHoldings(force: true)
        }
    }

    @ViewBuilder
    private var tradesHistorySection: some View {
        HStack {
            Text("累计已实现盈亏 \(Fmt.signed(ledger.totalRealizedPnlCny, digits: 2, suffix: "元")) · 累计费用 ¥\(Fmt.num(ledger.totalFeesCny, digits: 2))")
                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                .foregroundStyle(theme.inkSecondary)
            Spacer()
            if !ledger.trades.isEmpty {
                Button("清空流水") { ledger.clearTrades() }
                    .font(.system(size: 11, weight: .semibold)).foregroundStyle(theme.inkMuted)
            }
        }
        if ledger.trades.isEmpty {
            RadarEmptyStateView(
                icon: "list.bullet.rectangle",
                title: "暂无交易流水",
                message: "历史老持仓自动作为期初结转保留；今后每次新增买入、加仓、减仓或清仓都将自动记入流水并精准核算已实现盈亏与费用。",
                primaryTitle: "记一笔买入"
            ) {
                router.presentSheet(.addPosition(symbol: nil))
            }
        } else {
            LazyVStack(spacing: 8) {
                ForEach(ledger.trades) { tr in
                    let dirCol = tr.isBuy ? theme.upRed : theme.downGreen
                    HStack(spacing: 10) {
                        Text(tr.isBuy ? "买入" : "卖出")
                            .font(.system(size: 10.5, weight: .bold))
                            .foregroundStyle(dirCol)
                            .padding(.horizontal, 7).padding(.vertical, 3)
                            .background(Capsule().fill(dirCol.opacity(0.14)))
                        VStack(alignment: .leading, spacing: 2.5) {
                            HStack(spacing: 5) {
                                Text(tr.name).font(.system(size: 13.5, weight: .bold)).foregroundStyle(theme.ink)
                                Text(tr.symbol).font(.system(size: 10.5, design: .monospaced)).foregroundStyle(theme.inkMuted)
                                if !tr.note.isEmpty {
                                    Text(tr.note).font(.system(size: 9.5)).foregroundStyle(theme.inkSecondary)
                                }
                            }
                            Text("\(Fmt.num(tr.shares, digits: 0))股 @ \(Fmt.num(tr.price, digits: 3)) · 汇率 \(Fmt.num(tr.fxRate, digits: 3)) · 费 ¥\(Fmt.num(tr.feeCny, digits: 1))")
                                .font(.system(size: 10.5, design: .monospaced)).foregroundStyle(theme.inkMuted)
                        }
                        Spacer()
                        VStack(alignment: .trailing, spacing: 2) {
                            if !tr.isBuy {
                                Text(Fmt.signed(tr.realizedPnlCny, digits: 1, suffix: "元"))
                                    .font(.system(size: 12.5, weight: .bold, design: .monospaced))
                                    .foregroundStyle(tr.realizedPnlCny >= 0 ? theme.upRed : theme.downGreen)
                            }
                            Text(String(tr.date.prefix(10)))
                                .font(.system(size: 10, design: .monospaced)).foregroundStyle(theme.inkMuted)
                        }
                    }
                    .radarCard(padding: 11)
                }
            }
        }
    }

    private func holdingCard(_ row: EvaluatedPosition, totalMv: Double) -> some View {
        let weightPct = totalMv > 0 ? (row.mvCny / totalMv * 100.0) : 0
        let digits = row.pos.market == "ETF" ? 3 : 2
        let quoteTag: (String, Color) = {
            switch row.quoteState {
            case .live: return ("实时", theme.rawGreen)
            case .offline: return ("离线快照", theme.orange)
            case .missing: return ("暂无行情", theme.inkMuted)
            }
        }()
        return VStack(alignment: .leading, spacing: 9) {
            HStack(alignment: .top) {
                Button {
                    router.push(.universeStockDetail(
                        symbol: row.pos.symbol, title: row.pos.name,
                        subtitle: "\(row.pos.market) · 持仓 \(Fmt.num(row.pos.shares, digits: 0)) 股 · 成本 \(row.currency)\(Fmt.num(row.pos.costPrice, digits: digits))",
                        market: row.pos.market, currency: row.currency, price: row.quoteState == .missing ? 0 : row.px, pct: row.pct
                    ))
                } label: {
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 5) {
                            Text(row.pos.name).font(.system(size: 15, weight: .bold)).foregroundStyle(theme.ink)
                            Text(row.pos.market).font(.system(size: 9.5, weight: .bold)).foregroundStyle(marketColor(row.pos.market))
                                .padding(.horizontal, 6).padding(.vertical, 1.5).background(Capsule().fill(marketColor(row.pos.market).opacity(0.14)))
                            Text(quoteTag.0).font(.system(size: 9, weight: .bold)).foregroundStyle(quoteTag.1)
                                .padding(.horizontal, 5).padding(.vertical, 1.5).background(Capsule().fill(quoteTag.1.opacity(0.13)))
                            Text("仓位 \(Fmt.num(weightPct, digits: 1))%")
                                .font(.system(size: 10, design: .monospaced)).foregroundStyle(theme.inkMuted)
                        }
                        Text("\(row.pos.symbol) · \(Fmt.num(row.pos.shares, digits: 0))股 · 成本 \(row.currency)\(Fmt.num(row.pos.costPrice, digits: digits)) → \(row.quoteState == .missing ? "暂无行情" : "\(row.currency)\(Fmt.num(row.px, digits: digits))")")
                            .font(.system(size: 10.8, design: .monospaced)).foregroundStyle(theme.inkMuted)
                    }
                    .contentShape(Rectangle())
                }.buttonStyle(.plain)

                Spacer(minLength: 4)

                Button {
                    RadarHaptics.light()
                    editingPos = row.pos
                } label: {
                    Text("调仓")
                        .font(.system(size: 11.5, weight: .bold))
                        .foregroundStyle(theme.accent)
                        .padding(.horizontal, 10).padding(.vertical, 5)
                        .background(Capsule().fill(theme.accent.opacity(0.14)))
                }.buttonStyle(.plain)
            }

            HStack(spacing: 7) {
                cellStat(row.quoteState == .missing ? "成本估值" : "实时市值", "¥\(Fmt.num(row.mvCny, digits: 0))", theme.ink)
                cellStat(
                    "今日盈亏",
                    row.quoteState == .live ? "\(Fmt.signed(row.todayPnlCny, digits: 0)) (\(Fmt.signed(row.pct, digits: 1, suffix: "%")))" : "—",
                    row.quoteState == .live ? (row.todayPnlCny >= 0 ? theme.upRed : theme.downGreen) : theme.inkMuted
                )
                cellStat(
                    "累计盈亏",
                    row.quoteState == .missing ? "缺行情" : "\(Fmt.signed(row.pnlCny, digits: 0)) (\(Fmt.signed(row.retPct, digits: 1, suffix: "%")))",
                    row.quoteState == .missing ? theme.inkMuted : (row.pnlCny >= 0 ? theme.upRed : theme.downGreen)
                )
            }
        }
        .radarCard(padding: 13)
        .contextMenu {
            Button {
                editingPos = row.pos
            } label: { Label("加仓 / 减仓 / 修改成本", systemImage: "slider.horizontal.3") }

            Button {
                router.presentSheet(.createAlert(assetId: row.pos.symbol))
            } label: { Label("设置价格预警", systemImage: "bell.badge.plus") }

            Button {
                router.push(.strategyBacktest(symbol: row.pos.symbol, name: row.pos.name))
            } label: { Label("量化策略回测", systemImage: "waveform.path.ecg") }

            Divider()

            Button(role: .destructive) {
                RadarHaptics.medium()
                withAnimation { ledger.remove(id: row.pos.id) }
                store.showToast("已删除持仓：\(row.pos.name)")
            } label: { Label("删除此持仓", systemImage: "trash") }
        }
    }

    private func pnlBox(title: String, val: String, sub: String, col: Color) -> some View {
        VStack(alignment: .leading, spacing: 2.5) {
            Text(title).font(.system(size: 9.5)).foregroundStyle(theme.inkMuted).lineLimit(1)
            Text(val).font(.system(size: 13, weight: .heavy, design: .monospaced)).foregroundStyle(col).lineLimit(1).minimumScaleFactor(0.72)
            Text(sub).font(.system(size: 10, weight: .semibold, design: .monospaced)).foregroundStyle(col.opacity(0.85)).lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 9).padding(.vertical, 8)
        .liquidGlassInset(cornerRadius: 10)
    }

    private func cellStat(_ t: String, _ v: String, _ col: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(t).font(.system(size: 9.5)).foregroundStyle(theme.inkMuted)
            Text(v).font(.system(size: 11, weight: .bold, design: .monospaced)).foregroundStyle(col).lineLimit(1).minimumScaleFactor(0.72)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 8).padding(.vertical, 6.5)
        .liquidGlassInset(cornerRadius: 9)
    }

    private func marketLabel(_ mk: String) -> String {
        switch mk {
        case "CN": return "A 股个股"
        case "ETF": return "场内 ETF"
        case "HK": return "港股资产"
        case "US": return "美股美元"
        case "CRYPTO": return "数字资产"
        default: return "期货商品"
        }
    }

    private func marketColor(_ mk: String) -> Color {
        switch mk {
        case "US": return theme.blue
        case "HK": return theme.purple
        case "ETF": return theme.accent
        case "CN": return theme.upRed
        default: return theme.teal
        }
    }
}

// MARK: - 持仓调仓面板（加仓 / 减仓 / 直接修改股数成本 / 删除）

struct EditPositionSheet: View {
    @EnvironmentObject private var store: MarketStore
    @Environment(\.radarTheme) private var theme
    @Environment(\.dismiss) private var dismiss

    let position: PortfolioPosition
    let currentPrice: Double
    var currentFxRate: Double = 1.0

    @State private var mode: Int = 0 // 0=加仓, 1=减仓, 2=直接编辑
    @State private var sharesStr: String = ""
    @State private var priceStr: String = ""
    @State private var feeStr: String = "0"
    @State private var noteStr: String = ""

    var body: some View {
        NavigationStack {
            ScrollView(.vertical, showsIndicators: true) {
                VStack(alignment: .leading, spacing: 14) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("\(position.name) (\(position.symbol))").font(.system(size: 16, weight: .bold)).foregroundStyle(theme.ink)
                        Text("当前持仓 \(Fmt.num(position.shares, digits: 0)) 股 · 成本 \(Fmt.num(position.costPrice, digits: 3)) · 现价 \(currentPrice > 0 ? Fmt.num(currentPrice, digits: 3) : "暂无行情")")
                            .font(.system(size: 11.5, design: .monospaced)).foregroundStyle(theme.inkMuted)
                    }.radarCard(padding: 12)

                    FluidSegmentedBar(options: [(0, "加仓买入"), (1, "减仓卖出"), (2, "直接修改")], selection: $mode)

                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text(mode == 0 ? "加仓股数/份数" : (mode == 1 ? "减仓股数/份数" : "总持仓股数/份数"))
                                .font(.system(size: 13)).foregroundStyle(theme.inkSecondary)
                            Spacer()
                            TextField("100", text: $sharesStr).keyboardType(.decimalPad).multilineTextAlignment(.trailing)
                                .font(.system(size: 15, weight: .bold, design: .monospaced)).frame(width: 130).padding(8)
                                .liquidGlassInset(cornerRadius: 9)
                        }
                        HStack {
                            Text(mode == 2 ? "持仓成本价" : "本次成交价")
                                .font(.system(size: 13)).foregroundStyle(theme.inkSecondary)
                            Spacer()
                            TextField("0", text: $priceStr).keyboardType(.decimalPad).multilineTextAlignment(.trailing)
                                .font(.system(size: 15, weight: .bold, design: .monospaced)).frame(width: 130).padding(8)
                                .liquidGlassInset(cornerRadius: 9)
                        }
                        if mode != 2 {
                            HStack {
                                Text("交易手续费（折合人民币）")
                                    .font(.system(size: 13)).foregroundStyle(theme.inkSecondary)
                                Spacer()
                                TextField("0", text: $feeStr).keyboardType(.decimalPad).multilineTextAlignment(.trailing)
                                    .font(.system(size: 15, weight: .bold, design: .monospaced)).frame(width: 130).padding(8)
                                    .liquidGlassInset(cornerRadius: 9)
                            }
                        }
                        if mode == 2 {
                            TextField("持仓备注（可选）", text: $noteStr)
                                .font(.system(size: 13.5)).padding(9).liquidGlassInset(cornerRadius: 9)
                        }
                    }.radarCard(padding: 13)

                    Button {
                        let sh = Double(sharesStr) ?? 0
                        let px = Double(priceStr) ?? (currentPrice > 0 ? currentPrice : position.costPrice)
                        let fee = max(0, Double(feeStr) ?? 0)
                        if mode == 2 {
                            PortfolioLedgerStore.shared.updatePosition(id: position.id, shares: sh, costPrice: max(px, 0.001), note: noteStr)
                            store.showToast("已更新持仓：\(position.name)")
                        } else if sh > 0 {
                            PortfolioLedgerStore.shared.adjustPosition(
                                id: position.id, isBuy: mode == 0, deltaShares: sh,
                                tradePrice: max(px, 0.001), feeCny: fee, fxRate: currentFxRate
                            )
                            store.showToast("\(mode == 0 ? "加仓" : "卖出并记入已实现盈亏")：\(position.name)")
                        }
                        RadarHaptics.medium()
                        dismiss()
                    } label: {
                        Text(mode == 0 ? "确认加仓（自动摊薄成本并记流水）" : (mode == 1 ? "确认卖出（自动核算已实现盈亏）" : "保存持仓修改"))
                            .font(.system(size: 15, weight: .bold)).foregroundStyle(theme.onAccent)
                            .frame(maxWidth: .infinity).padding(.vertical, 13)
                            .background(RoundedRectangle(cornerRadius: 13).fill(theme.accent))
                    }.buttonStyle(ScalePressStyle())

                    Button(role: .destructive) {
                        let sellPx = currentPrice > 0 ? currentPrice : position.costPrice
                        PortfolioLedgerStore.shared.adjustPosition(
                            id: position.id, isBuy: false, deltaShares: position.shares,
                            tradePrice: sellPx, feeCny: max(0, Double(feeStr) ?? 0), fxRate: currentFxRate
                        )
                        store.showToast("已清仓并归档已实现盈亏：\(position.name)")
                        dismiss()
                    } label: {
                        Text("按现价一键清仓（保留已实现盈亏流水）")
                            .font(.system(size: 13.5, weight: .semibold)).foregroundStyle(theme.rawRed)
                            .frame(maxWidth: .infinity).padding(.vertical, 10)
                    }
                }
                .padding(16)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(AmbientCanvasBackground())
            .navigationTitle("持仓调仓")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .navigationBarTrailing) { Button("取消") { dismiss() } } }
            .onAppear {
                sharesStr = mode == 2 ? Fmt.num(position.shares, digits: 0).replacingOccurrences(of: ",", with: "") : "100"
                priceStr = String(format: "%.3f", currentPrice > 0 ? currentPrice : position.costPrice)
                noteStr = position.note
            }
            .onChange(of: mode) { newMode in
                if newMode == 2 {
                    sharesStr = Fmt.num(position.shares, digits: 0).replacingOccurrences(of: ",", with: "")
                    priceStr = String(format: "%.3f", position.costPrice)
                } else {
                    sharesStr = "100"
                    priceStr = String(format: "%.3f", currentPrice > 0 ? currentPrice : position.costPrice)
                }
            }
        }
    }
}

// MARK: - 新增持仓 Sheet（支持拼音首字母秒搜如 zjky + 自动拉实时价预填）

struct AddPositionSheet: View {
    @EnvironmentObject private var store: MarketStore
    @Environment(\.radarTheme) private var theme
    @Environment(\.dismiss) private var dismiss

    var initialSymbol: String? = nil

    @State private var search: String = ""
    @State private var hits: [OmniSearchEntry] = []
    @State private var selectedSymbol: String = "sh600519"
    @State private var selectedName: String = "贵州茅台"
    @State private var selectedMarket: String = "CN"
    @State private var sharesStr: String = "100"
    @State private var costStr: String = "1500"
    @State private var noteStr: String = ""
    @FocusState private var isSearchFocused: Bool

    private var previewAmount: Double {
        (Double(sharesStr) ?? 0) * (Double(costStr) ?? 0)
    }

    var body: some View {
        NavigationStack {
            ScrollView(.vertical, showsIndicators: true) {
                LazyVStack(alignment: .leading, spacing: 13) {
                    HStack(spacing: 8) {
                        Image(systemName: "magnifyingglass").font(.system(size: 13.5)).foregroundStyle(theme.accent)
                        TextField("输入代码或拼音缩写（如 zjky、gzmt、510300、nvda）", text: $search)
                            .font(.system(size: 14)).foregroundStyle(theme.ink)
                            .autocorrectionDisabled().textInputAutocapitalization(.never)
                            .focused($isSearchFocused)
                        if !search.isEmpty {
                            Button { search = ""; hits = [] } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(theme.inkMuted) }
                        }
                    }
                    .padding(.horizontal, 12).padding(.vertical, 10)
                    .liquidGlassInset(cornerRadius: 12)

                    if !hits.isEmpty {
                        VStack(spacing: 0) {
                            ForEach(Array(hits.prefix(8).enumerated()), id: \.element.id) { idx, m in
                                Button {
                                    RadarHaptics.selection()
                                    selectedSymbol = m.symbol
                                    selectedName = m.name
                                    selectedMarket = m.market
                                    search = ""
                                    hits = []
                                    Task {
                                        await store.refreshLiveBatchQuotes(symbols: [(m.symbol, m.market)], force: true)
                                        let px = store.liveQuote(for: m.symbol)?.price ?? m.price
                                        if px > 0 {
                                            costStr = String(format: m.market == "ETF" ? "%.3f" : "%.2f", px)
                                        }
                                    }
                                } label: {
                                    HStack {
                                        Text(m.kind.badgeText).font(.system(size: 9.5, weight: .bold)).foregroundStyle(theme.accent)
                                            .padding(.horizontal, 5).padding(.vertical, 1.5).background(Capsule().fill(theme.accent.opacity(0.14)))
                                        Text(m.name).font(.system(size: 13.5, weight: .bold)).foregroundStyle(theme.ink)
                                        Text(m.code).font(.system(size: 11, design: .monospaced)).foregroundStyle(theme.inkMuted)
                                        Spacer()
                                        if m.price > 0 {
                                            Text("\(m.currency)\(Fmt.num(m.price, digits: 2))").font(.system(size: 12, design: .monospaced)).foregroundStyle(theme.inkSecondary)
                                        }
                                    }
                                    .padding(.vertical, 8).padding(.horizontal, 8)
                                    .contentShape(Rectangle())
                                }.buttonStyle(.plain)
                                if idx < min(hits.count, 8) - 1 { Divider().overlay(theme.hairline) }
                            }
                        }
                        .liquidGlassInset(cornerRadius: 11)
                    }

                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text("已选：\(selectedName) (\(selectedSymbol) · \(selectedMarket))")
                                .font(.system(size: 14, weight: .bold)).foregroundStyle(theme.accent)
                            Spacer()
                        }
                        HStack {
                            Text("持仓股数/份数").font(.system(size: 13)).foregroundStyle(theme.inkSecondary)
                            Spacer()
                            TextField("100", text: $sharesStr).keyboardType(.decimalPad).multilineTextAlignment(.trailing)
                                .font(.system(size: 14.5, weight: .bold, design: .monospaced)).frame(width: 130).padding(8)
                                .liquidGlassInset(cornerRadius: 9)
                        }
                        HStack {
                            Text("买入均价").font(.system(size: 13)).foregroundStyle(theme.inkSecondary)
                            Spacer()
                            TextField("100", text: $costStr).keyboardType(.decimalPad).multilineTextAlignment(.trailing)
                                .font(.system(size: 14.5, weight: .bold, design: .monospaced)).frame(width: 130).padding(8)
                                .liquidGlassInset(cornerRadius: 9)
                        }
                        HStack {
                            Text("预估投入本金").font(.system(size: 12)).foregroundStyle(theme.inkMuted)
                            Spacer()
                            Text(Fmt.num(previewAmount, digits: 2))
                                .font(.system(size: 14, weight: .heavy, design: .monospaced)).foregroundStyle(theme.ink)
                        }
                        TextField("备注（可选，如：中长线底仓）", text: $noteStr)
                            .font(.system(size: 13)).padding(9).liquidGlassInset(cornerRadius: 9)
                    }.radarCard()

                    Button {
                        let sh = Double(sharesStr) ?? 0
                        let cs = Double(costStr) ?? 0
                        if sh > 0 && cs > 0 {
                            let usdcnh = store.series(for: "usdcnh").last?.value ?? 7.20
                            let fx: Double = (selectedMarket == "US" || selectedMarket == "CRYPTO") ? usdcnh : (selectedMarket == "HK" ? usdcnh / 7.78 : 1.0)
                            PortfolioLedgerStore.shared.quickAdd(
                                symbol: selectedSymbol, name: selectedName, market: selectedMarket,
                                cost: cs, shares: sh, note: noteStr, fxRate: fx
                            )
                            store.showToast("已加入持仓账本并记入流水：\(selectedName)")
                            RadarHaptics.medium()
                            dismiss()
                        }
                    } label: {
                        Text("保存到持仓账本（自动实时更新盈亏）")
                            .font(.system(size: 15, weight: .bold)).foregroundStyle(theme.onAccent)
                            .frame(maxWidth: .infinity).padding(.vertical, 13)
                            .background(RoundedRectangle(cornerRadius: 13).fill(theme.accent))
                    }.buttonStyle(ScalePressStyle())
                }.padding(16)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(AmbientCanvasBackground())
            .navigationTitle("新增实盘持仓")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .navigationBarTrailing) { Button("取消") { dismiss() } } }
            .task(id: search) {
                let q = search.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !q.isEmpty else { hits = []; return }
                let res = await Task.detached(priority: .userInitiated) {
                    PinyinSearchEngine.shared.search(query: q, tradableOnly: true, limit: 10)
                }.value
                guard !Task.isCancelled else { return }
                hits = res
            }
            .onAppear {
                if initialSymbol == nil {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { isSearchFocused = true }
                }
            }
            .task {
                guard let sym = initialSymbol, !sym.isEmpty else { return }
                let resolved = await Task.detached(priority: .userInitiated) { () -> (symbol: String, name: String, market: String, price: Double)? in
                    if let hit = UniverseDB.shared.queryUniverseAssets(market: "ALL", query: sym).first(where: { $0.symbol.caseInsensitiveCompare(sym) == .orderedSame }) {
                        return (hit.symbol, hit.name, hit.market, hit.price)
                    }
                    if let st = UniverseDB.shared.queryCNStocks(query: sym, preset: .hotAmount, sort: .amountDesc, limit: 3).first {
                        return (st.symbol, st.name, "CN", st.price)
                    }
                    if let fn = UniverseDB.shared.queryCNFunds(query: sym, limit: 3).first {
                        return (fn.symbol, fn.name, "ETF", fn.price)
                    }
                    return nil
                }.value
                guard !Task.isCancelled, let r = resolved else { return }
                selectedSymbol = r.symbol
                selectedName = r.name
                selectedMarket = r.market
                let livePx = store.liveQuote(for: r.symbol)?.price ?? r.price
                if livePx > 0 {
                    costStr = String(format: r.market == "ETF" ? "%.3f" : "%.2f", livePx)
                }
            }
        }
    }
}
