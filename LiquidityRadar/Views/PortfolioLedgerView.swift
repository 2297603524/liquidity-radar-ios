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

    init(
        id: String = UUID().uuidString,
        symbol: String,
        name: String,
        market: String,
        shares: Double,
        costPrice: Double,
        note: String = "",
        updatedAt: String = ""
    ) {
        self.id = id
        self.symbol = symbol
        self.name = name
        self.market = market
        self.shares = shares
        self.costPrice = costPrice
        self.note = note
        self.updatedAt = updatedAt
    }

    private enum CodingKeys: String, CodingKey {
        case id, symbol, name, market, shares, costPrice, note, updatedAt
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
    }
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
        UserDataVault.shared.updateVault(positions: positions)
    }

    func replaceAll(_ newPositions: [PortfolioPosition]) {
        positions = newPositions
        save()
    }

    func quickAdd(symbol: String, name: String, market: String, cost: Double, shares: Double, note: String = "") {
        let now = UserDataVault.isoNow()
        if let idx = positions.firstIndex(where: { $0.symbol.caseInsensitiveCompare(symbol) == .orderedSame }) {
            let old = positions[idx]
            let newShares = old.shares + shares
            let newCost = ((old.shares * old.costPrice) + (shares * cost)) / max(newShares, 1e-6)
            positions[idx].shares = newShares
            positions[idx].costPrice = (newCost * 1000).rounded() / 1000
            positions[idx].updatedAt = now
            if !note.isEmpty { positions[idx].note = note }
        } else {
            positions.insert(PortfolioPosition(symbol: symbol, name: name, market: market, shares: shares, costPrice: cost, note: note, updatedAt: now), at: 0)
        }
        save()
    }

    func updatePosition(id: String, shares: Double, costPrice: Double, note: String) {
        guard let idx = positions.firstIndex(where: { $0.id == id }) else { return }
        if shares <= 0 {
            positions.remove(at: idx)
        } else {
            positions[idx].shares = shares
            positions[idx].costPrice = costPrice
            positions[idx].note = note
            positions[idx].updatedAt = UserDataVault.isoNow()
        }
        save()
    }

    func adjustPosition(id: String, isBuy: Bool, deltaShares: Double, tradePrice: Double) {
        guard let idx = positions.firstIndex(where: { $0.id == id }), deltaShares > 0 else { return }
        let old = positions[idx]
        if isBuy {
            let newShares = old.shares + deltaShares
            let newCost = (old.shares * old.costPrice + deltaShares * tradePrice) / max(newShares, 1e-6)
            positions[idx].shares = newShares
            positions[idx].costPrice = (newCost * 1000).rounded() / 1000
            positions[idx].updatedAt = UserDataVault.isoNow()
        } else {
            let rem = old.shares - deltaShares
            if rem <= 0.0001 {
                positions.remove(at: idx)
            } else {
                positions[idx].shares = rem
                positions[idx].updatedAt = UserDataVault.isoNow()
            }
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

private struct EvaluatedPosition: Identifiable {
    var id: String { pos.id }
    let pos: PortfolioPosition
    let px: Double
    let pct: Double
    let isLive: Bool
    let mvCny: Double
    let costCny: Double
    let pnlCny: Double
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

    @State private var marketFilter: String = "ALL"
    @State private var sortMode: Int = 0 // 0=市值↓, 1=今日盈亏↓, 2=累计盈亏↓, 3=收益率↓
    @State private var showClearConfirm: Bool = false
    @State private var editingPos: PortfolioPosition? = nil
    @State private var isRefreshingLive: Bool = false
    @State private var lastLiveTime: String = ""
    @State private var dbPriceCache: [String: (price: Double, pct: Double)] = [:]

    private var usdcnhRate: Double { store.series(for: "usdcnh").last?.value ?? 7.20 }
    private var hkdcnyRate: Double { usdcnhRate / 7.78 }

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

    private func liveQuoteInfo(for pos: PortfolioPosition) -> (price: Double, pct: Double, prevClose: Double, isLive: Bool) {
        if let live = store.liveQuote(for: pos.symbol) {
            return (live.price, live.pct, live.prevClose, true)
        }
        if let s = store.asset(for: pos.symbol) {
            let pts = store.series(for: s.id)
            if let px = pts.last?.value, px > 0 {
                let pc = pts.count >= 2 ? pts[pts.count - 2].value : px
                return (px, pts.dayPct ?? 0, pc, true)
            }
        }
        if let cached = dbPriceCache[pos.symbol], cached.price > 0 {
            let pc = cached.pct != 0 ? (cached.price / (1.0 + cached.pct / 100.0)) : cached.price
            return (cached.price, cached.pct, pc, false)
        }
        return (pos.costPrice, 0.0, pos.costPrice, false)
    }

    private func refreshAllHoldings(force: Bool) async {
        isRefreshingLive = true
        await reloadDBPrices()
        let targets = ledger.positions.map { ($0.symbol, $0.market) }
        if !targets.isEmpty {
            await store.refreshLiveBatchQuotes(symbols: targets, force: force)
        }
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
        let evaluated: [EvaluatedPosition] = ledger.positions.map { pos in
            let q = liveQuoteInfo(for: pos)
            let fx = fxToCNY(pos.market, symbol: pos.symbol)
            let mv = pos.shares * q.price * fx
            let cost = pos.shares * pos.costPrice * fx
            let pnl = mv - cost
            let ret = cost > 0 ? (pnl / cost * 100.0) : 0
            let prevBase = q.prevClose > 0 ? q.prevClose : (q.pct != 0 ? (q.price / (1.0 + q.pct / 100.0)) : q.price)
            let todayPnl = pos.shares * (q.price - prevBase) * fx
            return EvaluatedPosition(
                pos: pos, px: q.price, pct: q.pct, isLive: q.isLive,
                mvCny: mv, costCny: cost, pnlCny: pnl, retPct: ret,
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
        let totalPnl = totalMv - totalCost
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
                            Text("USD \(Fmt.num(usdcnhRate, digits: 2)) · HKD \(Fmt.num(hkdcnyRate, digits: 3))" + (lastLiveTime.isEmpty ? "" : " · 实时 \(lastLiveTime)"))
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

                    // 今日盈亏 + 累计盈亏 + 总成本 3 宫格
                    HStack(spacing: 8) {
                        pnlBox(
                            title: "今日实时盈亏",
                            val: Fmt.signed(totalTodayPnl, digits: 0, suffix: "元"),
                            sub: Fmt.signed(totalTodayPct, digits: 2, suffix: "%"),
                            col: totalTodayPnl >= 0 ? theme.upRed : theme.downGreen
                        )
                        pnlBox(
                            title: "累计持仓盈亏",
                            val: Fmt.signed(totalPnl, digits: 0, suffix: "元"),
                            sub: Fmt.signed(totalRet, digits: 2, suffix: "%"),
                            col: totalPnl >= 0 ? theme.upRed : theme.downGreen
                        )
                        pnlBox(
                            title: "投入总成本",
                            val: "¥\(Fmt.num(totalCost / 10000.0, digits: 2))万",
                            sub: "\(ledger.positions.count) 项持仓",
                            col: theme.ink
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

                // 2. 市场筛选与排序栏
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
                    SectionHeaderRow(title: "持仓明细（长按或点「调仓」支持加仓/减仓/编辑）", trailing: "")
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
                        message: "点击「记一笔」录入中美港个股或 ETF 持仓，支持拼音秒搜、实时拉价与自动多币种盈亏核算。",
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
            EditPositionSheet(position: pos, currentPrice: liveQuoteInfo(for: pos).price)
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

    private func holdingCard(_ row: EvaluatedPosition, totalMv: Double) -> some View {
        let weightPct = totalMv > 0 ? (row.mvCny / totalMv * 100.0) : 0
        let digits = row.pos.market == "ETF" ? 3 : 2
        return VStack(alignment: .leading, spacing: 9) {
            HStack(alignment: .top) {
                Button {
                    router.push(.universeStockDetail(
                        symbol: row.pos.symbol, title: row.pos.name,
                        subtitle: "\(row.pos.market) · 持仓 \(Fmt.num(row.pos.shares, digits: 0)) 股 · 成本 \(row.currency)\(Fmt.num(row.pos.costPrice, digits: digits))",
                        market: row.pos.market, currency: row.currency, price: row.px, pct: row.pct
                    ))
                } label: {
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 5) {
                            Text(row.pos.name).font(.system(size: 15, weight: .bold)).foregroundStyle(theme.ink)
                            Text(row.pos.market).font(.system(size: 9.5, weight: .bold)).foregroundStyle(marketColor(row.pos.market))
                                .padding(.horizontal, 6).padding(.vertical, 1.5).background(Capsule().fill(marketColor(row.pos.market).opacity(0.14)))
                            if row.isLive { Circle().fill(theme.rawGreen).frame(width: 6, height: 6) }
                            Text("仓位 \(Fmt.num(weightPct, digits: 1))%")
                                .font(.system(size: 10, design: .monospaced)).foregroundStyle(theme.inkMuted)
                        }
                        Text("\(row.pos.symbol) · \(Fmt.num(row.pos.shares, digits: 0))股 · 成本 \(row.currency)\(Fmt.num(row.pos.costPrice, digits: digits)) → 现价 \(row.currency)\(Fmt.num(row.px, digits: digits))")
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
                cellStat("实时市值", "¥\(Fmt.num(row.mvCny, digits: 0))", theme.ink)
                cellStat("今日盈亏", "\(Fmt.signed(row.todayPnlCny, digits: 0)) (\(Fmt.signed(row.pct, digits: 1, suffix: "%")))", row.todayPnlCny >= 0 ? theme.upRed : theme.downGreen)
                cellStat("累计盈亏", "\(Fmt.signed(row.pnlCny, digits: 0)) (\(Fmt.signed(row.retPct, digits: 1, suffix: "%")))", row.pnlCny >= 0 ? theme.upRed : theme.downGreen)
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

    @State private var mode: Int = 0 // 0=加仓, 1=减仓, 2=直接编辑
    @State private var sharesStr: String = ""
    @State private var priceStr: String = ""
    @State private var noteStr: String = ""

    var body: some View {
        NavigationStack {
            ScrollView(.vertical, showsIndicators: true) {
                VStack(alignment: .leading, spacing: 14) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("\(position.name) (\(position.symbol))").font(.system(size: 16, weight: .bold)).foregroundStyle(theme.ink)
                        Text("当前持仓 \(Fmt.num(position.shares, digits: 0)) 股 · 成本 \(Fmt.num(position.costPrice, digits: 3)) · 现价 \(Fmt.num(currentPrice, digits: 3))")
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
                        if mode == 2 {
                            TextField("持仓备注（可选）", text: $noteStr)
                                .font(.system(size: 13.5)).padding(9).liquidGlassInset(cornerRadius: 9)
                        }
                    }.radarCard(padding: 13)

                    Button {
                        let sh = Double(sharesStr) ?? 0
                        let px = Double(priceStr) ?? currentPrice
                        if mode == 2 {
                            PortfolioLedgerStore.shared.updatePosition(id: position.id, shares: sh, costPrice: max(px, 0.001), note: noteStr)
                            store.showToast("已更新持仓：\(position.name)")
                        } else if sh > 0 {
                            PortfolioLedgerStore.shared.adjustPosition(id: position.id, isBuy: mode == 0, deltaShares: sh, tradePrice: max(px, 0.001))
                            store.showToast("\(mode == 0 ? "加仓" : "减仓")成功：\(position.name)")
                        }
                        RadarHaptics.medium()
                        dismiss()
                    } label: {
                        Text(mode == 0 ? "确认加仓（自动摊薄/重算成本）" : (mode == 1 ? "确认减仓" : "保存持仓修改"))
                            .font(.system(size: 15, weight: .bold)).foregroundStyle(theme.onAccent)
                            .frame(maxWidth: .infinity).padding(.vertical, 13)
                            .background(RoundedRectangle(cornerRadius: 13).fill(theme.accent))
                    }.buttonStyle(ScalePressStyle())

                    Button(role: .destructive) {
                        PortfolioLedgerStore.shared.remove(id: position.id)
                        store.showToast("已清仓删除：\(position.name)")
                        dismiss()
                    } label: {
                        Text("清仓并删除此记录")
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
                            PortfolioLedgerStore.shared.quickAdd(symbol: selectedSymbol, name: selectedName, market: selectedMarket, cost: cs, shares: sh, note: noteStr)
                            store.showToast("已加入持仓账本：\(selectedName)")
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
                guard let sym = initialSymbol, !sym.isEmpty else { return }
                if let hit = UniverseDB.shared.queryUniverseAssets(market: "ALL", query: sym).first(where: { $0.symbol.caseInsensitiveCompare(sym) == .orderedSame }) {
                    selectedSymbol = hit.symbol; selectedName = hit.name; selectedMarket = hit.market
                    costStr = String(format: "%.2f", hit.price)
                } else if let st = UniverseDB.shared.queryCNStocks(query: sym, preset: .hotAmount, sort: .amountDesc, limit: 3).first {
                    selectedSymbol = st.symbol; selectedName = st.name; selectedMarket = "CN"
                    costStr = String(format: "%.2f", st.price)
                } else if let fn = UniverseDB.shared.queryCNFunds(query: sym, limit: 3).first {
                    selectedSymbol = fn.symbol; selectedName = fn.name; selectedMarket = "ETF"
                    costStr = String(format: "%.3f", fn.price)
                }
            }
        }
    }
}
