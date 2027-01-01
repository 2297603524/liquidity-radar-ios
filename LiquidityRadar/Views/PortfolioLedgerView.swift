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

@MainActor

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
    @Environment(\.scenePhase) private var scenePhase
    @State private var fundsSheet: AccountAction?
    @AppStorage("lr.account.hideSummary") private var hideSummary = false
    @AppStorage("lr.account.autoDividend") private var autoDividendEnabled = true
    @AppStorage("lr.account.dividendTaxRate") private var dividendTaxRate = 0.0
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
            let current = FastDateFmt.ymdShanghai(live.updatedAt) == ledger.valueDay
            return (live.price, live.pct, live.prevClose, current ? .live : .offline)
        }
        if let s = store.asset(for: pos.symbol) {
            let pts = store.series(for: s.id)
            if let px = pts.last?.value, px > 0 {
                let pc = pts.count >= 2 ? pts[pts.count - 2].value : px
                return (px, pts.dayPct ?? 0, pc, pts.last?.dateStr == ledger.valueDay ? .live : .offline)
            }
        }
        if let cached = dbPriceCache[pos.symbol], cached.price > 0 {
            let pc = cached.pct > -100 && cached.pct != 0 ? (cached.price / (1.0 + cached.pct / 100.0)) : cached.price
            return (cached.price, cached.pct, pc, .offline)
        }
        // 缺失行情时严禁伪装成现价盈利/持平，显式标记 missing
        return (0, 0.0, 0, .missing)
    }

    private static let fxRateSession: URLSession = {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = 6
        cfg.timeoutIntervalForResource = 10
        cfg.requestCachePolicy = .reloadIgnoringLocalCacheData
        return URLSession(configuration: cfg)
    }()

    private func fetchRealHkdCnyRate() async -> Double? {
        guard let url = URL(string: "https://hq.sinajs.cn/list=fx_shkdcny") else { return nil }
        var req = URLRequest(url: url)
        req.timeoutInterval = 5
        req.setValue("Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/132.0.0.0 Safari/537.36", forHTTPHeaderField: "User-Agent")
        req.setValue("https://finance.sina.com.cn/", forHTTPHeaderField: "Referer")
        guard let (data, resp) = try? await Self.fxRateSession.data(for: req),
              (resp as? HTTPURLResponse)?.statusCode == 200,
              let txt = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1),
              let q1 = txt.firstIndex(of: "\""), let q2 = txt.lastIndex(of: "\""), q1 < q2 else { return nil }
        let parts = txt[txt.index(after: q1)..<q2].split(separator: ",")
        if parts.count > 1, let v = Double(parts[1]), v > 0.5 && v < 1.5 { return v }
        return nil
    }

    private func syncHeldDividends(notify: Bool, requested: Bool = true) async {
        guard requested, autoDividendEnabled else { return }
        let res = await ledger.syncDividendsFromData(
            boardDividends: store.boards[4]?.rowsDividends ?? [],
            taxRatePct: dividendTaxRate
        )
        let totalChanges = res.added + res.updated + res.removed
        if notify && totalChanges > 0 {
            if res.added > 0 && res.updated == 0 && res.removed == 0 {
                store.showToast("已按数据自动填入 \(res.added) 笔分红")
            } else {
                store.showToast("已按最新持仓更新自动分红（+\(res.added)/改\(res.updated)/撤\(res.removed)）")
            }
        }
    }

    private func refreshAllHoldings(force: Bool, includeDividends: Bool = true) async {
        isRefreshingLive = true
        async let dbTask: Void = reloadDBPrices()
        async let hkdTask = fetchRealHkdCnyRate()
        async let divTask: Void = syncHeldDividends(notify: true, requested: includeDividends)
        let targets = ledger.positions.map { ($0.symbol, $0.market) }
        if !targets.isEmpty {
            await store.refreshLiveBatchQuotes(symbols: targets, force: force)
        }
        _ = await dbTask
        _ = await divTask
        if let hkd = await hkdTask { liveHkdCnyRate = hkd }
        lastLiveTime = FastDateFmt.hms()
        isRefreshingLive = false
    }

    private func reloadDBPrices() async {
        let positions = ledger.positions
        let map = await Task.detached(priority: .userInitiated) { () -> [String: (price: Double, pct: Double)] in
            guard !positions.isEmpty else { return [:] }
            let symbols = positions.map(\.symbol)
            let fundCodes = symbols.map { String($0.suffix(6)) }
            let stockSnaps = UniverseDB.shared.fetchBatchCNStockPriceSnapshots(symbolsOrCodes: symbols)
            let fundMap = UniverseDB.shared.fetchBatchCNFunds(codes: fundCodes)
            let globalSnaps = UniverseDB.shared.fetchBatchUniverseAssetSnapshots(symbols: symbols)

            var out: [String: (price: Double, pct: Double)] = [:]
            for pos in positions {
                if let snap = stockSnaps[pos.symbol] {
                    out[pos.symbol] = snap; continue
                }
                let code6 = String(pos.symbol.suffix(6))
                if let hit = fundMap[code6],
                   hit.symbol.caseInsensitiveCompare(pos.symbol) == .orderedSame || hit.code == pos.symbol {
                    out[pos.symbol] = (hit.price, hit.pct); continue
                }
                if let snap = globalSnaps[pos.symbol.lowercased()] {
                    out[pos.symbol] = snap; continue
                }
            }
            return out
        }.value
        dbPriceCache = map
    }

    var body: some View {
        let today = ledger.valueDay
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
            VStack(alignment: .leading, spacing: 14) {
                // 全账户汇总使用全部持仓，筛选仅影响明细。
                VStack(alignment: .leading, spacing: 11) {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("账户总资产 · 人民币估值")
                                .font(.system(size: 12, weight: .semibold)).foregroundStyle(theme.inkMuted)
                            Text("USD \(Fmt.num(usdcnhRate, digits: 2)) · HKD \(Fmt.num(hkdcnyRate, digits: 3))\(liveHkdCnyRate != nil ? "(实)" : "(估)")" + (lastLiveTime.isEmpty ? "" : " · 刷新于 \(lastLiveTime)"))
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

                    HStack {
                        Text(hideSummary ? "¥ ••••••" : "¥\(Fmt.num(totalMv + ledger.balance.yuan, digits: 2))")
                            .lineLimit(1).minimumScaleFactor(0.55)
                        Spacer()
                        Button {
                            hideSummary.toggle()
                            RadarHaptics.selection()
                        } label: {
                            Image(systemName: hideSummary ? "eye.slash" : "eye").font(.body)
                                .frame(width: 44, height: 44)
                        }.accessibilityLabel(hideSummary ? "显示账户摘要" : "隐藏账户摘要")
                    }
                        .font(.system(size: 30, weight: .heavy, design: .monospaced))
                        .monospacedDigit()
                        .foregroundStyle(theme.ink)

                    AccountOverview(ledger: ledger, market: totalMv, hidden: hideSummary, action: $fundsSheet)
                    if evaluated.contains(where: { $0.quoteState != .live }) {
                        Text("含历史价或缺失行情。缺价按成本估值，今日盈亏仅统计有当日报价的持仓。")
                            .font(.caption).foregroundStyle(theme.inkMuted)
                    }
                    if !hideSummary {
                        HStack(spacing: 8) {
                        pnlBox(
                            title: "今日持仓盈亏",
                            val: evaluated.contains(where: { $0.quoteState == .live }) ? Fmt.signed(totalTodayPnl, digits: 0, suffix: "元") : "—",
                            sub: evaluated.allSatisfy({ $0.quoteState == .live }) && totalMv > 0 ? Fmt.signed(totalTodayPct, digits: 2, suffix: "%") : "行情不全",
                            col: totalTodayPnl >= 0 ? theme.upRed : theme.downGreen
                        )
                        pnlBox(
                            title: "持仓未实现盈亏",
                            val: Fmt.signed(totalPnl, digits: 0, suffix: "元"),
                            sub: Fmt.signed(totalRet, digits: 2, suffix: "%") + (abs(totalFxPnl) >= 10 ? " 汇\(Fmt.signed(totalFxPnl, digits: 0))" : ""),
                            col: totalPnl >= 0 ? theme.upRed : theme.downGreen
                        )
                        pnlBox(
                            title: "卖出已实现",
                            val: Fmt.signed(totalRealized, digits: 0, suffix: "元"),
                            sub: "成本 ¥\(Fmt.num(totalCost / 10000.0, digits: 1))万",
                            col: totalRealized >= 0 ? theme.upRed : theme.downGreen
                        )
                    }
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

                if !evaluated.isEmpty {
                    AccountResearch(holdings: evaluated.map { AccountHolding(position: $0.pos, value: $0.mvCny) },
                                    assets: totalMv + ledger.balance.yuan)
                }

                // 持仓与成交流水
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
                            secondaryTitle: ledger.positions.isEmpty ? "录入现金余额" : "新增持仓",
                            secondaryAction: {
                                if ledger.positions.isEmpty { fundsSheet = .deposit }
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
        .navigationTitle("持仓账本")
        .navigationBarTitleDisplayMode(.large)
        .hidesFloatingDock(hidesDock)
        .onAppear { ledger.refreshDay() }
        .onChange(of: scenePhase) { phase in
            if phase == .active { ledger.refreshDay() }
        }
        .task(id: ledger.valueDay) {
            ledger.refreshDay()
            var cal = Calendar(identifier: .gregorian)
            cal.timeZone = TimeZone(identifier: "Asia/Shanghai") ?? .current
            if let midnight = cal.dateInterval(of: .day, for: Date())?.end {
                let delay = max(1, midnight.timeIntervalSinceNow + 0.1)
                try? await Task.sleep(nanoseconds: UInt64(delay * 1e9))
                if !Task.isCancelled { ledger.refreshDay() }
            }
        }
        .sheet(item: $fundsSheet) { action in
            AccountSheet(ledger: ledger, action: action)
                .environmentObject(store)
                .environment(\.radarTheme, theme)
                .presentationDragIndicator(.visible)
                .liquidGlassSheetBackdrop()
        }
        .confirmationDialog("清空全部持仓？不会卖出或变更现金、分红和流水。", isPresented: $showClearConfirm, titleVisibility: .visible) {
            Button("清空全部持仓", role: .destructive) {
                store.showToast(ledger.clearAll() ? "已清空全部持仓记录" : ledger.failure)
            }
            Button("取消", role: .cancel) {}
        }
        .sheet(item: $editingPos) { pos in
            EditPositionSheet(
                position: pos,
                currentPrice: liveQuoteInfo(for: pos).state == .live ? liveQuoteInfo(for: pos).price : 0,
                currentFxRate: fxToCNY(pos.market, symbol: pos.symbol)
            )
                .environmentObject(store)
                .environment(\.radarTheme, theme)
                .preferredColorScheme(theme.colorScheme)
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
                .liquidGlassSheetBackdrop()
        }
        .marketTask(id: ledger.positions.map(\.symbol)) {
            await refreshAllHoldings(force: true, includeDividends: false)
        }
        .marketTask(id: ledger.positions.map { "\($0.symbol):\($0.shares)" }.joined(separator: ",") + "|\(autoDividendEnabled)|\(dividendTaxRate)") {
            await syncHeldDividends(notify: true)
        }
    }

    @ViewBuilder
    private var tradesHistorySection: some View {
        HStack {
            Text("累计已实现盈亏 \(Fmt.signed(ledger.totalRealizedPnlCny, digits: 2, suffix: "元")) · 累计费用 ¥\(Fmt.num(ledger.totalFeesCny, digits: 2))")
                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                .foregroundStyle(theme.inkSecondary)
            Spacer()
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
                            Text("\(LedgerCashEntry.shareText(tr.shares))股 @ \(Fmt.num(tr.price, digits: 3)) · 汇率 \(Fmt.num(tr.fxRate, digits: 3)) · 费 ¥\(Fmt.num(tr.feeCny, digits: 2))")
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
            case .live: return ("当日报价", theme.rawGreen)
            case .offline: return ("离线快照", theme.orange)
            case .missing: return ("暂无行情", theme.inkMuted)
            }
        }()
        return VStack(alignment: .leading, spacing: 9) {
            HStack(alignment: .top) {
                Button {
                    router.push(.universeStockDetail(
                        symbol: row.pos.symbol, title: row.pos.name,
                        subtitle: "\(row.pos.market) · 持仓 \(LedgerCashEntry.shareText(row.pos.shares)) 股 · 成本 \(row.currency)\(Fmt.num(row.pos.costPrice, digits: digits))",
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
                        Text("\(row.pos.symbol) · \(LedgerCashEntry.shareText(row.pos.shares))股 · 成本 \(row.currency)\(Fmt.num(row.pos.costPrice, digits: digits)) → \(row.quoteState == .missing ? "暂无行情" : "\(row.currency)\(Fmt.num(row.px, digits: digits))")")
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
                cellStat(row.quoteState == .missing ? "成本估值" : (row.quoteState == .offline ? "历史估值" : "当日市值"), "¥\(Fmt.num(row.mvCny, digits: 0))", theme.ink)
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
                store.showToast(ledger.remove(id: row.pos.id) ? "已删除持仓，现金不变" : ledger.failure)
            } label: { Label("删除记录（不回款）", systemImage: "trash") }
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

