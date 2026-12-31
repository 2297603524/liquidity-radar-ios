import SwiftUI
import UIKit

// MARK: - 1. L2 全屏 Push：全市场 5,504 A股 & 2,041 场内基金多因子选股终端 + 高级筛选抽屉 + 空状态 + 实时盘口叠加

struct StockScreenerView: View {
    @EnvironmentObject private var store: MarketStore
    @EnvironmentObject private var router: AppRouter
    @Environment(\.radarTheme) private var theme

    var initialMode: Int = 0
    var initialPresetRaw: String = ScreenerPreset.hotAmount.rawValue
    var hidesDock: Bool = true

    @State private var mode: Int = 0
    @State private var query: String = ""
    @State private var preset: ScreenerPreset = .hotAmount
    @State private var sort: ScreenerSort = .amountDesc
    @State private var fundType: String = "ALL"
    // 高级筛选面板状态
    @State private var showFilterSheet: Bool = false
    @State private var maxPE: Double = 200
    @State private var maxPB: Double = 20
    @State private var minCapYi: Double = 0
    @State private var minTurnover: Double = 0
    @State private var didInit: Bool = false
    // GC-025: 后台异步加载 SQLite 结果与个股画像字典，杜绝列表滚动时逐行同步查库
    @State private var stats: UniverseDBStats = UniverseDBStats(stocksCount: 5504, fundsCount: 2041, universeCount: 527, klineBarsCount: 5280046, crisesCount: 30, chaptersCount: 60, calendarCount: 28, generatedAt: "")
    @State private var stockRows: [CNStockItem] = []
    @State private var profileCache: [String: UniverseDB.ScreenerProfile] = [:]
    @State private var fundRows: [CNFundItem] = []

    @State private var windowFilter = 0
    @State private var matches = 0

    private var screenerReloadKey: String {
        "\(windowFilter)|\(mode)|\(query)|\(preset.rawValue)|\(sort.rawValue)|\(fundType)|\(Int(maxPE))|\(Int(maxPB*10))|\(Int(minCapYi))|\(Int(minTurnover*10))"
    }

    private var activeFilterCount: Int {
        if mode == 1 { return fundType == "ALL" ? 0 : 1 }
        return (preset != .hotAmount ? 1 : 0)
            + (maxPE < 199.5 ? 1 : 0)
            + (maxPB < 19.5 ? 1 : 0)
            + (minCapYi > 0.1 ? 1 : 0)
            + (minTurnover > 0.05 ? 1 : 0)
    }

    private var activeChips: [ActiveFilterChip] {
        guard mode == 0 else {
            return fundType == "ALL" ? [] : [ActiveFilterChip(id: "ft", label: "类型: \(fundType)") { fundType = "ALL" }]
        }
        var out: [ActiveFilterChip] = []
        if preset != .hotAmount { out.append(ActiveFilterChip(id: "pr", label: "策略: \(preset.rawValue)") { preset = .hotAmount }) }
        if maxPE < 199.5 { out.append(ActiveFilterChip(id: "pe", label: "PE ≤ \(Int(maxPE))") { maxPE = 200 }) }
        if maxPB < 19.5 { out.append(ActiveFilterChip(id: "pb", label: "PB ≤ \(Fmt.num(maxPB, digits: 1))") { maxPB = 20 }) }
        if minCapYi > 0.1 { out.append(ActiveFilterChip(id: "cap", label: "市值 ≥ \(Int(minCapYi))亿") { minCapYi = 0 }) }
        if minTurnover > 0.05 { out.append(ActiveFilterChip(id: "to", label: "换手 ≥ \(Fmt.num(minTurnover, digits: 1))%") { minTurnover = 0 }) }
        return out
    }

    private func resetFilters() {
        windowFilter = 0; preset = .hotAmount; sort = .amountDesc; maxPE = 200; maxPB = 20; minCapYi = 0; minTurnover = 0; fundType = "ALL"; query = ""
    }

    var body: some View {
        ScrollView(.vertical, showsIndicators: true) {
            VStack(alignment: .leading, spacing: 13) {
                HStack(spacing: 8) {
                    dbBadge("A股全库", "\(stats.stocksCount)只", theme.upRed)
                    dbBadge("场内基金", "\(stats.fundsCount)只", theme.blue)
                    dbBadge("离线K线", "\(stats.klineBarsCount / 10000)万根", theme.accent)
                }

                FluidSegmentedBar(options: [(0, "A 股选股器 (\(stats.stocksCount))"), (1, "ETF / LOF (\(stats.fundsCount))")], selection: $mode)

                HStack(spacing: 8) {
                    HStack(spacing: 7) {
                        Image(systemName: "magnifyingglass").font(.system(size: 13)).foregroundStyle(theme.inkMuted)
                        TextField(mode == 0 ? "搜 5,504 A股（拼音缩写 zjky / 茅台 / 600519）" : "搜 2,041 基金（拼音缩写 / 沪深300 / 黄金）", text: $query)
                            .font(.system(size: 13)).foregroundStyle(theme.ink).textInputAutocapitalization(.never).autocorrectionDisabled()
                        if !query.isEmpty {
                            Button { query = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(theme.inkMuted) }
                        }
                    }
                    .padding(.horizontal, 11).padding(.vertical, 9.5)
                    .liquidGlassInset(cornerRadius: 12)

                    FilterTriggerButton(title: "筛选", activeCount: activeFilterCount) { showFilterSheet = true }
                }

                ActiveFilterChipsBar(chips: activeChips) { resetFilters() }

                if mode == 0 {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 7) {
                            ForEach(ScreenerPreset.allCases) { p in
                                let active = preset == p
                                Button {
                                    RadarHaptics.selection()
                                    preset = p
                                } label: {
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(p.rawValue).font(.system(size: 12, weight: .bold))
                                        Text(p.subtitle).font(.system(size: 9.5)).opacity(0.8)
                                    }
                                    .foregroundStyle(active ? theme.onAccent : theme.inkSecondary)
                                    .padding(.horizontal, 11).padding(.vertical, 6.5)
                                    .background(RoundedRectangle(cornerRadius: 11).fill(active ? theme.accent : theme.cardSecondary))
                                }
                            }
                        }
                    }

                    FluidSegmentedBar(options: [(0, "全部"), (1, "破前高"), (2, "净流入"), (3, "盈利价升")], selection: $windowFilter)
                    if !store.archive.day.isEmpty {
                        Text("日线 \(store.archive.day) · 破前高按前 20 日最高价，净流入按当日，盈利价升按净利同比和 20 日涨跌均为正")
                            .font(.caption).foregroundStyle(theme.inkMuted)
                    }
                    HStack {
                        Text("命中 \(matches) 只 · 显示 \(stockRows.count)").font(.caption).foregroundStyle(theme.inkSecondary)
                        Spacer()
                        Menu {
                            ForEach(ScreenerSort.allCases) { s in Button(s.rawValue) { sort = s } }
                        } label: {
                            Label(sort.rawValue, systemImage: "arrow.up.arrow.down")
                                .font(.system(size: 11.5, weight: .bold)).foregroundStyle(theme.accent)
                                .padding(.horizontal, 9).padding(.vertical, 5).background(Capsule().fill(theme.cardSecondary))
                        }
                    }

                    if stockRows.isEmpty {
                        RadarEmptyStateView(
                            icon: "magnifyingglass.circle",
                            title: "没有符合选股条件的 A 股",
                            message: "当前关键词或 PE/PB/市值/策略条件过滤过严，可一键清空筛选重新选股。",
                            primaryTitle: "重置全部选股条件",
                            primaryAction: { resetFilters() },
                            secondaryTitle: "打开筛选面板",
                            secondaryAction: { showFilterSheet = true }
                        )
                    } else {
                        LazyVStack(spacing: 8) {
                            ForEach(stockRows) { st in
                                let live = store.currentQuote(for: st.symbol)
                                let px = live?.price ?? st.price
                                let pct = live?.pct ?? st.pct
                                Button {
                                    router.push(.universeStockDetail(
                                        symbol: st.symbol, title: st.name,
                                        subtitle: "A股 \(st.code) · 总市值 \(Fmt.num(st.mktcapYi, digits: 0))亿",
                                        market: "CN", currency: "¥", price: px, pct: pct
                                    ))
                                } label: {
                                    stockRowCard(st, quote: live, price: px, pct: pct, isLive: (live?.updatedAt.timeIntervalSinceNow ?? -999) >= -300)
                                }.buttonStyle(ScalePressStyle())
                            }
                        }
                    }
                } else {
                    HStack(spacing: 8) {
                        fundChip("ALL", "全部基金")
                        fundChip("ETF", "仅 ETF")
                        fundChip("LOF", "仅 LOF")
                    }

                    if fundRows.isEmpty {
                        RadarEmptyStateView(
                            icon: "doc.text.magnifyingglass",
                            title: "未找到匹配的 ETF / LOF",
                            message: "未搜到与「\(query)」匹配的场内基金，请清空搜索词或切换基金类型。",
                            primaryTitle: "清空搜索与筛选",
                            primaryAction: { query = ""; fundType = "ALL" }
                        )
                    } else {
                        LazyVStack(spacing: 8) {
                            ForEach(fundRows) { f in
                                let live = store.liveQuote(for: f.symbol)
                                let px = live?.price ?? f.price
                                let pct = live?.pct ?? f.pct
                                Button {
                                    router.push(.universeStockDetail(
                                        symbol: f.symbol, title: f.name, subtitle: "\(f.fundType) \(f.code)",
                                        market: "ETF", currency: "¥", price: px, pct: pct
                                    ))
                                } label: {
                                    HStack(spacing: 10) {
                                        VStack(alignment: .leading, spacing: 3) {
                                            HStack(spacing: 5) {
                                                Text(f.name).font(.system(size: 14, weight: .bold)).foregroundStyle(theme.ink).lineLimit(1)
                                                Text(f.fundType).font(.system(size: 9, weight: .bold)).foregroundStyle(theme.blue)
                                                    .padding(.horizontal, 5).padding(.vertical, 1.5).background(Capsule().fill(theme.blue.opacity(0.14)))
                                            }
                                            Text("\(f.code) · 成交 \(Fmt.num(f.amountYi, digits: 2))亿 · 换手 \(Fmt.num(f.turnover, digits: 1))%")
                                                .font(.system(size: 10.5, design: .monospaced)).foregroundStyle(theme.inkMuted)
                                        }
                                        Spacer()
                                        VStack(alignment: .trailing, spacing: 3) {
                                            Text(Fmt.num(px, digits: 3)).font(.system(size: 14, weight: .bold, design: .monospaced)).foregroundStyle(theme.ink)
                                            DeltaPill(text: Fmt.signed(pct, digits: 2, suffix: "%"), direction: pct > 0 ? 1 : (pct < 0 ? -1 : 0))
                                        }
                                        Image(systemName: "chevron.right").font(.system(size: 9.5)).foregroundStyle(theme.inkMuted.opacity(0.6))
                                    }.radarCard(padding: 12)
                                }.buttonStyle(ScalePressStyle())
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
            await store.refreshAll()
        }
        .background(AmbientCanvasBackground())
        .navigationTitle("全市场 5,504 选股器")
        .navigationBarTitleDisplayMode(.large)
        .hidesFloatingDock(hidesDock)
        .onAppear {
            if !didInit {
                didInit = true
                mode = initialMode
                if let p = ScreenerPreset(rawValue: initialPresetRaw) { preset = p }
            }
        }
        .marketTask(id: 0) {
            let st = await Task.detached(priority: .utility) { UniverseDB.shared.fetchStats() }.value
            stats = st
        }
        .marketTask(id: screenerReloadKey) {
            // Coalesce typing and filter slider events before taking the SQLite lock.
            if !query.isEmpty || showFilterSheet { try? await Task.sleep(nanoseconds: 95_000_000) }
            guard !Task.isCancelled else { return }
            let m = mode, q = query, pr = preset, sr = sort, ft = fundType
            let mpe = maxPE, mpb = maxPB, mcap = minCapYi, mto = minTurnover
            if m == 0 {
                let windows = store.archive.windows, quotes = store.liveQuoteMap
                let latest = store.archive.day, scope = windowFilter
                let worker = Task.detached(priority: .userInitiated) { () -> ([CNStockItem], [String: UniverseDB.ScreenerProfile], Int) in
                    let dynamic = pr == .momentum || pr == .oversold
                    let key = PinyinHelper.normalized(q)
                    let all = UniverseDB.shared.queryCNStocks(query: "", preset: dynamic ? .hotAmount : pr, sort: sr, limit: Int(Int32.max))
                    func move(_ item: CNStockItem) -> Double {
                        guard let quote = quotes[item.symbol],
                              quote.shanghaiDay >= (windows[item.symbol]?.day ?? "") else { return item.pct }
                        return quote.pct
                    }
                    var moves: [String: Double] = [:]
                    var filtered = all.filter { st in
                        if Task.isCancelled { return false }
                        if !key.isEmpty && !st.name.lowercased().contains(key) && !st.symbol.contains(key)
                            && !PinyinHelper.matchesNormalized(key, name: st.name, code: st.code) { return false }
                        if scope != 0 {
                            guard let w = windows[st.symbol], w.day == latest else { return false }
                            if scope == 1 && !w.breakout { return false }
                            if scope == 2 && !(w.flowDay == w.day && (w.net ?? 0) > 0) { return false }
                            if scope == 3 && !((w.growth ?? 0) > 0 && (w.return20 ?? 0) > 0) { return false }
                        }
                        if dynamic || sr == .pctDesc || sr == .pctAsc {
                            let pct = move(st)
                            if pr == .momentum && pct < 3 { return false }
                            if pr == .oversold && pct > -3.5 { return false }
                            moves[st.symbol] = pct
                        }
                        return (mpe >= 199.5 || (st.pe > 0 && st.pe <= mpe)) &&
                            (mpb >= 19.5 || (st.pb > 0 && st.pb <= mpb)) &&
                            (mcap <= 0.1 || st.mktcapYi >= mcap) &&
                            (mto <= 0.05 || st.turnover >= mto)
                    }
                    if sr == .pctDesc || sr == .pctAsc {
                        filtered.sort {
                            let a = moves[$0.symbol] ?? $0.pct, b = moves[$1.symbol] ?? $1.pct
                            if a == b { return $0.symbol < $1.symbol }
                            return sr == .pctDesc ? a > b : a < b
                        }
                    }
                    let page = Array(filtered.prefix(180))
                    let profiles = UniverseDB.shared.screenerProfiles(codes: page.map(\.code))
                    return (page, profiles, filtered.count)
                }
                let (rows, profs, count) = await withTaskCancellationHandler(operation: { await worker.value },
                                                                           onCancel: { worker.cancel() })
                guard !Task.isCancelled else { return }
                matches = count
                stockRows = rows
                profileCache = profs
                let syms = rows.prefix(35).map { ($0.symbol, "CN") }
                if !syms.isEmpty {
                    await store.refreshLiveBatchQuotes(symbols: syms)
                }
            } else {
                let worker = Task.detached(priority: .userInitiated) {
                    var res = UniverseDB.shared.queryCNFunds(query: q, fundType: ft, limit: 120)
                    let qTrim = q.trimmingCharacters(in: .whitespacesAndNewlines)
                    if res.isEmpty && !qTrim.isEmpty {
                        let all = UniverseDB.shared.queryCNFunds(query: "", fundType: ft, limit: 2200)
                        let key = PinyinHelper.normalized(qTrim)
                        res = Array(all.lazy.filter { !Task.isCancelled && PinyinHelper.matchesNormalized(key, name: $0.name, code: $0.code) }.prefix(120))
                    }
                    return res
                }
                let fRows = await withTaskCancellationHandler(operation: { await worker.value },
                                                              onCancel: { worker.cancel() })
                guard !Task.isCancelled else { return }
                fundRows = fRows
            }
        }
        .sheet(isPresented: $showFilterSheet) {
            screenerFilterSheet
                .environment(\.radarTheme, theme)
                .preferredColorScheme(theme.colorScheme)
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
                .liquidGlassSheetBackdrop()
        }
    }

    private var screenerFilterSheet: some View {
        NavigationStack {
            ScrollView(.vertical, showsIndicators: true) {
                VStack(alignment: .leading, spacing: 14) {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("财务估值与规模硬门槛").font(.system(size: 14, weight: .bold)).foregroundStyle(theme.ink)
                        VStack(spacing: 3) {
                            HStack { Text("市盈率 PE 上限").font(.system(size: 13, weight: .semibold)); Spacer(); Text(maxPE >= 199.5 ? "不限" : "≤ \(Int(maxPE))x").font(.system(size: 13, weight: .bold, design: .monospaced)).foregroundStyle(theme.accent) }
                            Slider(value: $maxPE, in: 5...200, step: 5).tint(theme.accent)
                        }
                        VStack(spacing: 3) {
                            HStack { Text("市净率 PB 上限").font(.system(size: 13, weight: .semibold)); Spacer(); Text(maxPB >= 19.5 ? "不限" : "≤ \(Fmt.num(maxPB, digits: 1))x").font(.system(size: 13, weight: .bold, design: .monospaced)).foregroundStyle(theme.blue) }
                            Slider(value: $maxPB, in: 0.5...20, step: 0.5).tint(theme.blue)
                        }
                        VStack(spacing: 3) {
                            HStack { Text("总市值下限").font(.system(size: 13, weight: .semibold)); Spacer(); Text(minCapYi <= 0.1 ? "不限" : "≥ \(Int(minCapYi)) 亿").font(.system(size: 13, weight: .bold, design: .monospaced)).foregroundStyle(theme.rawGreen) }
                            Slider(value: $minCapYi, in: 0...1000, step: 50).tint(theme.rawGreen)
                        }
                        VStack(spacing: 3) {
                            HStack { Text("最低日换手率").font(.system(size: 13, weight: .semibold)); Spacer(); Text(minTurnover <= 0.05 ? "不限" : "≥ \(Fmt.num(minTurnover, digits: 1))%").font(.system(size: 13, weight: .bold, design: .monospaced)).foregroundStyle(theme.orange) }
                            Slider(value: $minTurnover, in: 0...15, step: 0.5).tint(theme.orange)
                        }
                    }.radarCard()

                    HStack(spacing: 10) {
                        Button("重置全部") { resetFilters() }
                            .font(.system(size: 14, weight: .bold)).foregroundStyle(theme.inkSecondary)
                            .frame(maxWidth: .infinity).padding(.vertical, 12).background(RoundedRectangle(cornerRadius: 12).fill(theme.cardSecondary))
                        Button("查看 \(stockRows.count) 只命中标的") { showFilterSheet = false }
                            .font(.system(size: 14, weight: .bold)).foregroundStyle(theme.onAccent)
                            .frame(maxWidth: .infinity).padding(.vertical, 12).background(RoundedRectangle(cornerRadius: 12).fill(theme.accent))
                    }
                }.padding(16)
            }
            .background(AmbientCanvasBackground())
            .navigationTitle("A 股多因子高级筛选")
            .navigationBarTitleDisplayMode(.inline)
        }
    }

    private func dbBadge(_ l: String, _ v: String, _ col: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(l).font(.system(size: 10)).foregroundStyle(theme.inkMuted)
            Text(v).font(.system(size: 14.5, weight: .bold, design: .monospaced)).foregroundStyle(col)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .radarCard(padding: 10)
    }

    private func fundChip(_ key: String, _ label: String) -> some View {
        let active = fundType == key
        return Button { fundType = key } label: {
            Text(label).font(.system(size: 12, weight: .bold))
                .foregroundStyle(active ? theme.onAccent : theme.inkSecondary)
                .frame(maxWidth: .infinity).padding(.vertical, 7)
                .background(RoundedRectangle(cornerRadius: 10).fill(active ? theme.accent : theme.cardSecondary))
        }
    }

    private func stockRowCard(_ st: CNStockItem, quote: LiveQuotePatch?, price: Double, pct: Double, isLive: Bool) -> some View {
        let prof = profileCache[st.code]
        return VStack(alignment: .leading, spacing: 6) {
            if let quote {
                Text("报价 \(FastDateFmt.ymdHmsShanghai(quote.updatedAt)) 北京时间").font(.caption2).foregroundStyle(theme.inkMuted)
            } else {
                Text("离线参考价 · 报价时间未提供").font(.caption2).foregroundStyle(theme.inkMuted)
            }
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 5) {
                        Text(st.name).font(.system(size: 14.5, weight: .bold)).foregroundStyle(theme.ink)
                        Text(st.code).font(.system(size: 11, design: .monospaced)).foregroundStyle(theme.inkMuted)
                        if let ind = prof?.industry, !ind.isEmpty {
                            Text(ind).font(.system(size: 9.5, weight: .semibold)).foregroundStyle(theme.accent)
                                .padding(.horizontal, 5.5).padding(.vertical, 1.5).background(Capsule().fill(theme.accent.opacity(0.14)))
                        }
                        if isLive {
                            Circle().fill(theme.rawGreen).frame(width: 5.5, height: 5.5)
                        }
                    }
                    let roeTag = prof.flatMap { $0.roe != 0 ? " · ROE \(Fmt.num($0.roe, digits: 1))%" : nil } ?? ""
                    Text("市值 \(Fmt.num(st.mktcapYi, digits: 0))亿 · PE \(st.pe > 0 ? Fmt.num(st.pe, digits: 1) : "亏") · PB \(Fmt.num(st.pb, digits: 2))\(roeTag)")
                        .font(.system(size: 10.5, design: .monospaced)).foregroundStyle(theme.inkSecondary)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 3) {
                    Text("¥\(Fmt.num(price, digits: 2))").font(.system(size: 14.5, weight: .bold, design: .monospaced)).foregroundStyle(theme.ink)
                    DeltaPill(text: Fmt.signed(pct, digits: 2, suffix: "%"), direction: pct > 0 ? 1 : (pct < 0 ? -1 : 0))
                }
                Image(systemName: "chevron.right").font(.system(size: 9.5)).foregroundStyle(theme.inkMuted.opacity(0.6))
            }
            HStack {
                Text("成交额 \(Fmt.num(st.amountYi, digits: 2)) 亿").font(.system(size: 10.5, design: .monospaced)).foregroundStyle(theme.inkMuted)
                if let p = prof, p.profitYoy != 0 {
                    Text("净利同比 \(Fmt.signed(p.profitYoy, digits: 1, suffix: "%"))")
                        .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                        .foregroundStyle(p.profitYoy >= 0 ? theme.upRed : theme.downGreen)
                }
                Spacer()
                Text("换手 \(Fmt.num(st.turnover, digits: 2))%").font(.system(size: 10.5, design: .monospaced)).foregroundStyle(theme.inkMuted)
            }
        }.radarCard(padding: 12)
    }
}

// MARK: - 2. L2 全屏 Push：全球 527 旗舰龙头池（80 港股蓝筹 + 159 A股 + 168 美股与全球ETF + 60 A股ETF + 47 境内外期货外汇 + 16 加密货币）

struct GlobalFlagshipsView: View {
    @EnvironmentObject private var store: MarketStore
    @EnvironmentObject private var router: AppRouter
    @Environment(\.radarTheme) private var theme

    var initialMarket: String = "ALL"
    var hidesDock: Bool = true

    @State private var market: String = "ALL"
    @State private var query: String = ""
    @State private var sortBy: String = "trend"
    @State private var signalFilter: String = "全部"
    @State private var minSharpe: Double = -2.0
    @State private var showFilterSheet: Bool = false
    @State private var didInit: Bool = false
    @State private var rows: [UniverseAssetItem] = []

    private let markets: [(String, String)] = [
        ("ALL", "全球全部"), ("CN", "A股龙头"), ("US", "美股/全球ETF"), ("HK", "港股旗舰"), ("ETF", "A股ETF"), ("FUT", "期货外汇"), ("CRYPTO", "加密货币")
    ]
    private let sigTags = ["全部", "多头突破", "MACD金叉", "RSI超卖坑", "震荡蓄势", "均线空头"]

    private var flagshipReloadKey: String {
        "\(market)|\(query)|\(sortBy)|\(signalFilter)|\(Int(minSharpe * 10))"
    }

    private var activeFilterCount: Int {
        (signalFilter != "全部" ? 1 : 0) + (minSharpe > -1.9 ? 1 : 0)
    }

    var body: some View {
        ScrollView(.vertical, showsIndicators: true) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    HStack(spacing: 7) {
                        Image(systemName: "magnifyingglass").font(.system(size: 13)).foregroundStyle(theme.inkMuted)
                        TextField("搜 527 旗舰（NVDA、茅台、腾讯、国债期货、BTC…）", text: $query)
                            .font(.system(size: 13)).foregroundStyle(theme.ink).autocorrectionDisabled()
                        if !query.isEmpty { Button { query = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(theme.inkMuted) } }
                    }
                    .padding(.horizontal, 11).padding(.vertical, 9.5)
                    .liquidGlassInset(cornerRadius: 12)

                    FilterTriggerButton(title: "筛选", activeCount: activeFilterCount) { showFilterSheet = true }
                }

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 7) {
                        ForEach(markets, id: \.0) { code, label in
                            let active = market == code
                            Button {
                                RadarHaptics.selection()
                                market = code
                            } label: {
                                Text(label).font(.system(size: 12, weight: .bold))
                                    .foregroundStyle(active ? theme.onAccent : theme.inkSecondary)
                                    .padding(.horizontal, 12).padding(.vertical, 6.5)
                                    .background(Capsule().fill(active ? theme.accent : theme.cardSecondary))
                            }
                        }
                    }
                }

                ActiveFilterChipsBar(
                    chips: [
                        signalFilter != "全部" ? ActiveFilterChip(id: "sg", label: "信号: \(signalFilter)") { signalFilter = "全部" } : nil,
                        minSharpe > -1.9 ? ActiveFilterChip(id: "sh", label: "夏普 ≥ \(Fmt.num(minSharpe, digits: 1))") { minSharpe = -2.0 } : nil
                    ].compactMap { $0 }
                ) { market = "ALL"; signalFilter = "全部"; minSharpe = -2.0; query = "" }

                HStack {
                    Text("命中 \(rows.count) 只 · 行情与历史数据").font(.caption)
                    Spacer()
                    Menu {
                        Button("按趋势评分↓") { sortBy = "trend" }
                        Button("按近1年涨幅↓") { sortBy = "ret1y" }
                        Button("按近3年涨幅↓") { sortBy = "ret3y" }
                        Button("按年内YTD↓") { sortBy = "ytd" }
                        Button("按RSI超卖↑") { sortBy = "rsiAsc" }
                        Button("按夏普比率↓") { sortBy = "sharpe" }
                    } label: {
                        Label("排序", systemImage: "arrow.up.arrow.down")
                            .font(.system(size: 11.5, weight: .bold)).foregroundStyle(theme.accent)
                            .padding(.horizontal, 9).padding(.vertical, 5).background(Capsule().fill(theme.cardSecondary))
                    }
                }

                if rows.isEmpty {
                    RadarEmptyStateView(
                        icon: "globe.asia.australia",
                        title: "没有符合条件的全球旗舰标的",
                        message: "当前市场、技术信号或夏普阈值筛选后结果为空，可一键重置查看全部 527 只旗舰资产。",
                        primaryTitle: "重置全部筛选",
                        primaryAction: { market = "ALL"; signalFilter = "全部"; minSharpe = -2.0; query = "" }
                    )
                } else {
                    LazyVStack(spacing: 9) {
                        ForEach(rows) { item in
                            let cur: String = {
                                switch item.market {
                                case "US", "CRYPTO": return "$"
                                case "HK": return "HK$"
                                case "FUT": return item.symbol.hasSuffix("0") ? "¥" : ""
                                default: return "¥"
                                }
                            }()
                            let live = store.liveQuote(for: item.symbol)
                            let px = live?.price ?? item.price
                            let pct = live?.pct ?? item.pct1d
                            Button {
                                router.push(.universeStockDetail(
                                    symbol: item.symbol, title: item.name,
                                    subtitle: "\(item.market) · \(item.sector) · \(item.barsCount)根历史日K (\(item.startDate)→\(item.endDate))",
                                    market: item.market, currency: cur, price: px, pct: pct
                                ))
                            } label: {
                                flagshipCard(item, currency: cur, price: px, pct: pct, isLive: (live?.updatedAt.timeIntervalSinceNow ?? -999) >= -300)
                            }.buttonStyle(ScalePressStyle())
                        }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 10)
            .padding(.bottom, hidesDock ? 36 : 98)
        }
        .refreshable {
            await store.refreshAll()
        }
        .background(AmbientCanvasBackground())
        .navigationTitle("全球 527 旗舰池")
        .navigationBarTitleDisplayMode(.large)
        .hidesFloatingDock(hidesDock)
        .onAppear {
            if !didInit { didInit = true; market = initialMarket }
        }
        .marketTask(id: flagshipReloadKey) {
            if !query.isEmpty { try? await Task.sleep(nanoseconds: 95_000_000) }
            guard !Task.isCancelled else { return }
            let m = market, q = query, sb = sortBy, sf = signalFilter, ms = minSharpe
            let res = await Task.detached(priority: .userInitiated) {
                var base = UniverseDB.shared.queryUniverseAssets(market: m, query: q, sortBy: sb)
                let qTrim = q.trimmingCharacters(in: .whitespacesAndNewlines)
                if base.isEmpty && !qTrim.isEmpty {
                    let all = UniverseDB.shared.queryUniverseAssets(market: m, query: "", sortBy: sb)
                    base = all.filter { PinyinHelper.matches(query: qTrim, name: $0.name, code: $0.symbol) }
                }
                return base.filter { item in
                    (sf == "全部" || item.signalTag == sf) &&
                    (ms <= -1.9 || item.sharpe >= ms)
                }
            }.value
            guard !Task.isCancelled else { return }
            rows = res
            let syms = res.prefix(40).map { ($0.symbol, $0.market) }
            if !syms.isEmpty {
                await store.refreshLiveBatchQuotes(symbols: syms)
            }
        }
        .sheet(isPresented: $showFilterSheet) {
            NavigationStack {
                ScrollView(.vertical, showsIndicators: true) {
                    VStack(alignment: .leading, spacing: 14) {
                        VStack(alignment: .leading, spacing: 9) {
                            Text("量化技术信号状态").font(.system(size: 14, weight: .bold)).foregroundStyle(theme.ink)
                            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                                ForEach(sigTags, id: \.self) { t in
                                    let active = signalFilter == t
                                    Button { signalFilter = t } label: {
                                        Text(t).font(.system(size: 12, weight: .bold))
                                            .foregroundStyle(active ? theme.onAccent : theme.inkSecondary)
                                            .frame(maxWidth: .infinity).padding(.vertical, 8.5)
                                            .background(RoundedRectangle(cornerRadius: 10).fill(active ? theme.accent : theme.cardSecondary))
                                    }
                                }
                            }
                        }.radarCard()

                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text("最低年化夏普比率").font(.system(size: 13.5, weight: .bold))
                                Spacer()
                                Text(minSharpe <= -1.9 ? "不限" : "≥ \(Fmt.num(minSharpe, digits: 1))")
                                    .font(.system(size: 13.5, weight: .bold, design: .monospaced)).foregroundStyle(theme.accent)
                            }
                            Slider(value: $minSharpe, in: -2.0...3.0, step: 0.25).tint(theme.accent)
                        }.radarCard()

                        HStack(spacing: 10) {
                            Button("重置") { signalFilter = "全部"; minSharpe = -2.0 }
                                .font(.system(size: 14, weight: .bold)).foregroundStyle(theme.inkSecondary)
                                .frame(maxWidth: .infinity).padding(.vertical, 12).background(RoundedRectangle(cornerRadius: 12).fill(theme.cardSecondary))
                            Button("查看 \(rows.count) 只旗舰") { showFilterSheet = false }
                                .font(.system(size: 14, weight: .bold)).foregroundStyle(theme.onAccent)
                                .frame(maxWidth: .infinity).padding(.vertical, 12).background(RoundedRectangle(cornerRadius: 12).fill(theme.accent))
                        }
                    }.padding(16)
                }
                .background(AmbientCanvasBackground())
                .navigationTitle("旗舰池量化筛选")
                .navigationBarTitleDisplayMode(.inline)
            }
            .environment(\.radarTheme, theme)
            .preferredColorScheme(theme.colorScheme)
            .presentationDetents([.medium])
            .presentationDragIndicator(.visible)
            .liquidGlassSheetBackdrop()
        }
    }

    private func flagshipCard(_ item: UniverseAssetItem, currency: String, price: Double, pct: Double, isLive: Bool) -> some View {
        let scoreCol = item.trendScore >= 65 ? theme.upRed : (item.trendScore <= 35 ? theme.downGreen : theme.accent)
        return VStack(alignment: .leading, spacing: 7) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 5) {
                        Text(item.name).font(.system(size: 14.5, weight: .bold)).foregroundStyle(theme.ink).lineLimit(1)
                        Text(item.sector).font(.system(size: 9.5, weight: .semibold)).foregroundStyle(theme.inkMuted)
                            .padding(.horizontal, 6).padding(.vertical, 2).background(Capsule().fill(theme.cardSecondary))
                        if isLive { Circle().fill(theme.rawGreen).frame(width: 5.5, height: 5.5) }
                    }
                    Text("\(item.symbol) · \(item.barsCount)日K线 · \(item.signalTag)")
                        .font(.system(size: 10.5, design: .monospaced)).foregroundStyle(theme.inkMuted)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 3) {
                    Text("\(currency)\(Fmt.num(price, digits: price < 10 ? 3 : 2))")
                        .font(.system(size: 14.5, weight: .bold, design: .monospaced)).foregroundStyle(theme.ink)
                    DeltaPill(text: Fmt.signed(pct, digits: 2, suffix: "%"), direction: pct > 0 ? 1 : (pct < 0 ? -1 : 0))
                }
            }

            ProgressBarSlim(ratio: Double(item.trendScore) / 100.0, color: scoreCol).frame(height: 4)

            HStack(spacing: 0) {
                miniCol("近20日", Fmt.signed(item.chg20d, digits: 1, suffix: "%"), item.chg20d >= 0 ? theme.upRed : theme.downGreen)
                miniCol("近1年", Fmt.signed(item.ret1y, digits: 1, suffix: "%"), item.ret1y >= 0 ? theme.upRed : theme.downGreen)
                miniCol("近3年", Fmt.signed(item.ret3y, digits: 1, suffix: "%"), item.ret3y >= 0 ? theme.upRed : theme.downGreen)
                miniCol("RSI", Fmt.num(item.rsi14, digits: 1), item.rsi14 <= 32 ? theme.rawGreen : (item.rsi14 >= 72 ? theme.rawRed : theme.ink))
                miniCol("夏普", Fmt.num(item.sharpe, digits: 2), theme.accent)
            }
        }.radarCard(padding: 12)
    }

    private func miniCol(_ l: String, _ v: String, _ c: Color) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(l).font(.system(size: 9.5)).foregroundStyle(theme.inkMuted)
            Text(v).font(.system(size: 11.5, weight: .bold, design: .monospaced)).foregroundStyle(c).lineLimit(1).minimumScaleFactor(0.75)
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - 3. L3/L4 全屏 Push：个股/全球旗舰深度终端（A股 5 维 F10 全景：分时+五档盘口+K线+资金流+10期财报+十大股东+概念主营+公告研报）

struct UniverseStockDetailView: View {
    @EnvironmentObject private var store: MarketStore
    @EnvironmentObject private var router: AppRouter
    @Environment(\.radarTheme) private var theme

    let symbol: String
    let title: String
    let subtitle: String
    let market: String
    let currency: String
    let price: Double
    let pct: Double
    let extraMeta: [(String, String)]

    @State private var bars: [OHLCVBar] = []
    @State private var weeklyBars: [OHLCVBar] = []
    @State private var monthlyBars: [OHLCVBar] = []
    @State private var isLoading: Bool = false
    @State private var isLoadingFullHistory: Bool = false
    @State private var loadError: String? = nil
    @State private var addedToast: Bool = false

    // A股个股 5 维 F10 全景与实时动态诊股状态（全后台异步计算，杜绝主线程查库与卡顿）
    @State private var cnTab: Int = 0 // 0=行情盘口, 1=财务F10, 2=股东筹码, 3=题材主营, 4=公告研报
    @State private var offlineProfile: CNStockRichProfile? = nil
    @State private var consensusItem: AShareConsensusItem? = nil
    @State private var riskSnapshot: StockRiskSnapshot? = nil
    @State private var f10Bundle: CNStockF10Bundle = CNStockF10Bundle()
    @State private var isLoadingF10: Bool = false
    @State private var loadedMeta: [(String, String)] = []
    @State private var offlineSnapState: (price: Double, pct: Double)? = nil
    @State private var reportRevision = 0
    @State private var cachedReport: StockDynamicReport? = nil

    private var effectiveMeta: [(String, String)] {
        extraMeta.isEmpty ? loadedMeta : extraMeta
    }

    private var isCNStock: Bool {
        let low = symbol.lowercased()
        let isPrefix = low.hasPrefix("sh") || low.hasPrefix("sz") || low.hasPrefix("bj")
        return isPrefix && market != "ETF" && market != "FUT"
    }

    private var displayTitle: String {
        title.isEmpty ? symbol : title
    }

    private var detailWatchItem: UniversalWatchItem {
        let kind: WatchAssetKind = isCNStock ? .stock : (market == "ETF" ? .etf : .global)
        let cleanCode = symbol.lowercased()
            .replacingOccurrences(of: "sh", with: "")
            .replacingOccurrences(of: "sz", with: "")
            .replacingOccurrences(of: "bj", with: "")
        return UniversalWatchItem(
            kind: kind, key: symbol, title: displayTitle, subtitle: subtitle,
            market: market, currency: currency, extraCode: cleanCode
        )
    }

    private var detailShareText: String {
        "【观潮】\(displayTitle) (\(symbol)) \(currency)\(Fmt.num(livePrice, digits: livePrice < 10 ? 3 : 2)) \(Fmt.signed(livePct, digits: 2, suffix: "%"))"
    }

    @State private var detailRevision = 0
    @State private var loadedSymbol = ""
    @State private var recentQuotes: [LiveQuotePatch] = []

    private var selectedQuote: LiveQuotePatch? {
        let mapped = store.liveQuote(for: symbol)
        let book = f10Bundle.orderBook
        var chosen = mapped
        if let book, book.updatedAt >= (mapped?.updatedAt ?? .distantPast) {
            chosen = LiveQuotePatch(price: book.price, pct: book.pct, prevClose: book.prevClose, updatedAt: book.updatedAt)
        }
        if isCNStock, let quote = chosen, let last = bars.last,
           FastDateFmt.ymdShanghai(quote.updatedAt) < last.dateStr { return nil }
        return chosen
    }

    private var livePrice: Double {
        selectedQuote?.price ?? bars.last?.close ?? offlineSnapState?.price ?? price
    }

    private var barChange: Double? {
        guard bars.count > 1, let last = bars.last, bars[bars.count - 2].close > 0 else { return nil }
        return (last.close / bars[bars.count - 2].close - 1) * 100
    }

    private var livePct: Double {
        selectedQuote?.pct ?? barChange ?? offlineSnapState?.pct ?? pct
    }

    private var priceSource: String {
        if let q = selectedQuote {
            let stamp = FastDateFmt.ymdHmsShanghai(q.updatedAt)
            return "报价 \(stamp) 北京时间" + (q.updatedAt.timeIntervalSinceNow < -300 ? " · 历史/缓存" : "")
        }
        if let day = bars.last?.dateStr { return "日线收盘 \(day)" }
        return "离线参考 · 报价时间未提供"
    }

    @ViewBuilder private var evidenceCard: some View {
        if isCNStock, let w = store.archive.windows[symbol.lowercased()] {
            VStack(alignment: .leading, spacing: 7) {
                Text("收盘与资金 · \(w.day.isEmpty ? "无有效日线" : w.day)").font(.subheadline.weight(.semibold))
                if let ret = w.return20, let hi = w.high, let lo = w.low {
                    Text("20 日涨跌 \(Fmt.signed(ret, digits: 2, suffix: "%")) · \(w.breakout ? "收盘突破前高" : "未突破前高")")
                    Text("前 20 个交易日区间 \(Fmt.num(lo, digits: 2)) – \(Fmt.num(hi, digits: 2))")
                } else {
                    Text("20 日涨跌样本不足")
                }
                if recentQuotes.count >= 2, let start = recentQuotes.last, let end = recentQuotes.first, start.price > 0 {
                    let change = (end.price / start.price - 1) * 100
                    Text("存档报价对比 · \(FastDateFmt.ymdShanghai(start.updatedAt)) 至 \(FastDateFmt.ymdShanghai(end.updatedAt))")
                    Text("\(Fmt.num(start.price, digits: 2)) → \(Fmt.num(end.price, digits: 2)) · \(Fmt.signed(change, digits: 2, suffix: "%"))（非复权）")
                }
                if let net = w.net {
                    Text("资金净流入 \(Fmt.signed(net, digits: 0, suffix: " 万元")) · \(w.flowDay)")
                } else {
                    Text("资金流暂无可用记录")
                }
                if let growth = w.growth {
                    Text("\(w.report) 净利润同比 \(Fmt.signed(growth, digits: 1, suffix: "%")) · \(w.available) 可用")
                } else {
                    Text("截至该交易日暂无可用净利润增速")
                }
            }
            .font(.footnote)
            .foregroundStyle(theme.inkSecondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .radarCard(padding: 13)
        }
    }

    private func recomputeStockReport() async {
        let sym = symbol, nm = title, mkt = market
        let px = livePrice, pc = livePct
        let bs = bars, isCN = isCNStock
        let prof = offlineProfile, f10 = isCN ? f10Bundle : nil
        let cons = consensusItem, risk = riskSnapshot
        guard !bs.isEmpty || prof != nil else { return }
        reportRevision += 1
        let revision = reportRevision
        let rep = await Task.detached(priority: .userInitiated) {
            DynamicAnalysisEngine.analyzeStock(
                symbol: sym, name: nm, market: mkt,
                livePrice: px, livePct: pc, bars: bs,
                isCNStock: isCN, profile: prof,
                f10: f10, consensus: cons, risk: risk
            )
        }.value
        guard !Task.isCancelled, revision == reportRevision else { return }
        cachedReport = rep
    }

    var body: some View {
        ScrollView(.vertical, showsIndicators: true) {
            VStack(alignment: .leading, spacing: 14) {
                // 顶部价格与实时状态条
                HStack(alignment: .center) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(displayTitle)
                            .font(.system(size: 18, weight: .bold))
                            .foregroundStyle(theme.ink)
                            .lineLimit(2)
                        HStack(spacing: 6) {
                            Text("\(currency)\(Fmt.num(livePrice, digits: livePrice < 10 ? 3 : 2))")
                                .font(.system(size: 26, weight: .bold, design: .monospaced)).foregroundStyle(theme.ink)
                            DeltaPill(text: Fmt.signed(livePct, digits: 2, suffix: "%"), direction: livePct > 0 ? 1 : (livePct < 0 ? -1 : 0))
                        }
                        Text(subtitle).font(.system(size: 11, design: .monospaced)).foregroundStyle(theme.inkMuted).lineLimit(1)
                        Text(priceSource).font(.caption2).foregroundStyle(theme.inkSecondary)
                    }
                    Spacer()
                    if let p = offlineProfile, !p.industry.isEmpty {
                        VStack(alignment: .trailing, spacing: 2) {
                            Text(p.industry).font(.system(size: 11, weight: .bold)).foregroundStyle(theme.accent)
                                .padding(.horizontal, 7).padding(.vertical, 2.5).background(Capsule().fill(theme.accent.opacity(0.14)))
                            Text(p.tradeMarket).font(.system(size: 9.5)).foregroundStyle(theme.inkMuted)
                        }
                    }
                }.radarCard(padding: 13)

                // A股个股专属 5 维 F10 液态玻璃分栏
                if isCNStock {
                    FluidSegmentedBar(
                        options: [(0, "盘口K线"), (1, "财务"), (2, "股东"), (3, "题材"), (4, "公告研报")],
                        selection: $cnTab
                    )
                }

                if !isCNStock || cnTab == 0 {
                    evidenceCard
                    // K线主图卡片
                    VStack(alignment: .leading, spacing: 10) {
                        if !bars.isEmpty {
                            CandlestickChartView(
                                bars: bars,
                                unit: currency,
                                digits: livePrice < 10 ? 3 : 2,
                                title: title,
                                weeklyBars: weeklyBars,
                                monthlyBars: monthlyBars,
                                isLoadingFullHistory: isLoadingFullHistory
                            )
                        } else if isLoading {
                            RadarLoadingSkeletonView(rows: 3, message: "正在直连拉取 \(symbol) 实时日 K 线…")
                        } else {
                            RadarEmptyStateView(
                                icon: "chart.xyaxis.line",
                                title: "暂未拉取到 \(symbol) 日 K 线",
                                message: loadError ?? "网络暂时波动，请点击下方重试直连最新行情通道。",
                                primaryTitle: "重新拉取 K 线",
                                primaryAction: { Task { await reloadDetail() } }
                            )
                        }
                    }.radarCard()

                    // 实时动态 5 维量化 + 基本面 + 4 大排雷综合诊股卡（异步后台演算，滚动 120Hz）
                    if let rep = cachedReport {
                        if let diag = rep.technical {
                            QuantTechDiagnosisCard(diag: diag, unit: currency, digits: diag.price < 10 ? 3 : 2,
                                symbol: symbol, name: title)
                        } else if !bars.isEmpty && !isLoadingFullHistory {
                            Text("日线技术分析需至少 60 根有效日线。").font(.caption).foregroundStyle(theme.inkMuted)
                        }
                        StockDynamicAnalysisCard(
                            report: rep,
                            currency: currency,
                            digits: livePrice < 10 ? 3 : 2
                        )
                    }

                    // A股专属：今日分时 + 五档买卖盘口 + 主力大单资金流
                    if isCNStock {
                        CNIntradayOrderBookSection(
                            orderBook: f10Bundle.orderBook,
                            minuteDate: f10Bundle.minuteDate,
                            minutes: f10Bundle.minutes,
                            capitalFlows: f10Bundle.capitalFlows,
                            isLoading: isLoadingF10
                        )
                    }

                    HStack(spacing: 8) {
                        Button {
                            RadarHaptics.light()
                            router.presentSheet(.createAlert(assetId: symbol))
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: "bell.badge.plus").font(.system(size: 12.5, weight: .semibold)).foregroundStyle(theme.rawRed)
                                Text("设预警").font(.system(size: 12.5, weight: .bold)).foregroundStyle(theme.ink)
                            }
                            .frame(maxWidth: .infinity).padding(.vertical, 10.5)
                            .liquidGlassInset(cornerRadius: 13)
                        }.buttonStyle(ScalePressStyle())

                        Button {
                            RadarHaptics.light()
                            router.presentSheet(.addPosition(symbol: symbol))
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: "briefcase.fill").font(.system(size: 12.5, weight: .semibold)).foregroundStyle(theme.rawGreen)
                                Text("记持仓").font(.system(size: 12.5, weight: .bold)).foregroundStyle(theme.ink)
                            }
                            .frame(maxWidth: .infinity).padding(.vertical, 10.5)
                            .liquidGlassInset(cornerRadius: 13)
                        }.buttonStyle(ScalePressStyle())

                        Button {
                            router.push(.strategyBacktest(symbol: symbol, name: title))
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: "waveform.path.ecg").font(.system(size: 12.5, weight: .semibold)).foregroundStyle(theme.accent)
                                Text("策略回测").font(.system(size: 12.5, weight: .bold)).foregroundStyle(theme.ink)
                            }
                            .frame(maxWidth: .infinity).padding(.vertical, 10.5)
                            .liquidGlassBubble(highlighted: true, cornerRadius: 13)
                        }.buttonStyle(ScalePressStyle())
                    }

                    if !effectiveMeta.isEmpty {
                        LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                            ForEach(Array(effectiveMeta.enumerated()), id: \.offset) { _, pair in
                                StatTile(title: pair.0, value: pair.1, suffix: "")
                            }
                        }
                    }

                    if !bars.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Text("最近 20 个交易日 OHLCV 明细").font(.system(size: 14.5, weight: .bold)).foregroundStyle(theme.ink)
                                Spacer()
                                Text("日线至 \(bars.last?.dateStr ?? "—")").font(.caption)
                            }
                            ForEach(Array(bars.suffix(20).reversed())) { b in
                                let up = b.close >= b.open
                                HStack {
                                    Text(b.dateStr).font(.system(size: 11.5, design: .monospaced)).foregroundStyle(theme.inkMuted).frame(width: 82, alignment: .leading)
                                    Text("开 \(Fmt.num(b.open, digits: 2))").font(.system(size: 11, design: .monospaced)).foregroundStyle(theme.inkSecondary)
                                    Spacer()
                                    Text("高 \(Fmt.num(b.high, digits: 2)) / 低 \(Fmt.num(b.low, digits: 2))").font(.system(size: 10.5, design: .monospaced)).foregroundStyle(theme.inkMuted)
                                    Spacer()
                                    Text("收 \(Fmt.num(b.close, digits: 2))").font(.system(size: 12, weight: .bold, design: .monospaced)).foregroundStyle(up ? theme.upRed : theme.downGreen)
                                }.padding(.vertical, 3)
                                Divider().overlay(theme.hairline)
                            }
                        }.radarCard()
                    }
                } else if cnTab == 1 {
                    FilingHistoryPanel(symbol: symbol)
                    CNFinancialF10Section(offlineProfile: offlineProfile, financials: f10Bundle.financials, isLoading: isLoadingF10)
                } else if cnTab == 2 {
                    CNShareholdersF10Section(offlineProfile: offlineProfile, freeHolders: f10Bundle.freeHolders, freeHolderDate: f10Bundle.freeHolderDate, holderTrend: f10Bundle.holderTrend, isLoading: isLoadingF10)
                } else if cnTab == 3 {
                    CNProfileConceptionSection(offlineProfile: offlineProfile, bundle: f10Bundle, isLoading: isLoadingF10)
                } else {
                    CNAnnouncementsReportsSection(
                        consensus: consensusItem,
                        announcements: f10Bundle.announcements,
                        reports: f10Bundle.reports,
                        isLoading: isLoadingF10
                    )
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 10)
            .padding(.bottom, 36)
        }
        .refreshable {
            await reloadDetail()
        }
        .background(AmbientCanvasBackground())
        .navigationTitle(displayTitle)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .navigationBarTrailing) {
                Button {
                    RadarHaptics.light()
                    router.presentSheet(.createAlert(assetId: symbol))
                } label: {
                    Image(systemName: "bell.badge.plus").foregroundStyle(theme.inkSecondary)
                }
                .accessibilityLabel("设置预警")
                UniversalWatchStarButton(item: detailWatchItem)
                ShareLink(item: detailShareText) {
                    Image(systemName: "square.and.arrow.up").foregroundStyle(theme.inkSecondary)
                }
            }
        }
        .marketTask(id: symbol) { await reloadDetail() }
    }

    private func reloadDetail() async {
        detailRevision &+= 1
        let ticket = detailRevision
        let sym = symbol, mkt = market, pxInit = price, isCN = isCNStock, needMeta = extraMeta.isEmpty
        if loadedSymbol != sym {
            loadedSymbol = sym
            recentQuotes = []
            reportRevision &+= 1
            bars = []; weeklyBars = []; monthlyBars = []
            loadedMeta = []; offlineSnapState = nil; offlineProfile = nil
            consensusItem = nil; riskSnapshot = nil; cachedReport = nil
            f10Bundle = CNStockF10Bundle()
        }
        let initPack = await Task.detached(priority: .userInitiated) {
            let meta: [(String, String)] = needMeta ? UniverseDB.shared.buildMetaForSymbol(sym, market: mkt, fallbackPrice: pxInit) : []
            let snap: (price: Double, pct: Double)? = isCN ? UniverseDB.shared.fetchCNStockPriceSnapshot(symbolOrCode: sym) : nil
            guard isCN else {
                return (meta, snap, nil as CNStockRichProfile?, nil as AShareConsensusItem?, nil as StockRiskSnapshot?, [] as [CNQuarterFinancial], [] as [CNHolderCountPoint], [] as [CNBonusHistory])
            }
            let prof = UniverseDB.shared.fetchCNStockProfile(symbolOrCode: sym)
            let cons = UniverseDB.shared.fetchConsensusForStock(symbolOrCode: sym)
            let risk = UniverseDB.shared.fetchStockRiskSnapshot(symbolOrCode: sym)
            let offFin = UniverseDB.shared.fetchOfflineFinancialHistory(symbolOrCode: sym)
            let offHold = UniverseDB.shared.fetchOfflineHolderHistory(symbolOrCode: sym)
            let offDiv = UniverseDB.shared.fetchOfflineDividendHistory(symbolOrCode: sym)
            return (meta, snap, prof, cons, risk, offFin, offHold, offDiv)
        }.value
        guard !Task.isCancelled, ticket == detailRevision else { return }
        if isCN {
            let history = await AShareArchive.shared.recentQuotes(for: sym.lowercased())
            guard !Task.isCancelled, ticket == detailRevision else { return }
            recentQuotes = history
        }
        if !initPack.0.isEmpty { loadedMeta = initPack.0 }
        if let s = initPack.1 { offlineSnapState = s }
        offlineProfile = initPack.2
        consensusItem = initPack.3
        riskSnapshot = initPack.4
        if f10Bundle.financials.isEmpty || (initPack.5.first?.period ?? "") > (f10Bundle.financials.first?.period ?? "") {
            f10Bundle.financials = initPack.5
        }
        if f10Bundle.holderTrend.isEmpty || (initPack.6.first?.date ?? "") > (f10Bundle.holderTrend.first?.date ?? "") {
            f10Bundle.holderTrend = initPack.6
        }
        if f10Bundle.bonuses.isEmpty { f10Bundle.bonuses = initPack.7 }

        async let bTask: Void = loadBars(ticket)
        async let fTask: Void = loadF10IfNeeded(ticket)
        _ = await (bTask, fTask)
    }

    private func loadF10IfNeeded(_ ticket: Int) async {
        guard isCNStock else { return }
        await loadF10(ticket)
    }

    private func loadF10(_ ticket: Int) async {
        isLoadingF10 = true
        let prevFin = f10Bundle.financials
        let prevHold = f10Bundle.holderTrend
        let prevDiv = f10Bundle.bonuses
        var res = await AShareF10Engine.fetchFullStockData(symbol: symbol)
        guard !Task.isCancelled, ticket == detailRevision else { return }
        if res.financials.isEmpty || (res.financials.first?.period ?? "") < (prevFin.first?.period ?? "") { res.financials = prevFin }
        if res.holderTrend.isEmpty || (res.holderTrend.first?.date ?? "") < (prevHold.first?.date ?? "") { res.holderTrend = prevHold }
        if res.minutes.isEmpty || res.minuteDate < f10Bundle.minuteDate {
            res.minuteDate = f10Bundle.minuteDate
            res.minutes = f10Bundle.minutes
        }
        if res.reports.isEmpty { res.reports = f10Bundle.reports }
        if res.announcements.isEmpty { res.announcements = f10Bundle.announcements }
        if res.capitalFlows.isEmpty { res.capitalFlows = f10Bundle.capitalFlows }
        if res.bonuses.isEmpty { res.bonuses = prevDiv }
        if let old = f10Bundle.orderBook, old.updatedAt > (res.orderBook?.updatedAt ?? .distantPast) {
            res.orderBook = old
        }
        f10Bundle = res
        isLoadingF10 = false
        await recomputeStockReport()
    }

    private func loadBars(_ ticket: Int) async {
        loadError = nil
        let code = symbol
        let local = await Task.detached(priority: .userInitiated) {
            UniverseDB.shared.fetchKlineBars(symbol: code, limit: 25000)
        }.value
        guard !Task.isCancelled, ticket == detailRevision else { return }
        if !local.isEmpty && bars.isEmpty {
            bars = local
            await recomputeStockReport()
        } else if bars.isEmpty {
            isLoading = true
        }
        // 永不停更尾根缝合 + 后台拉取上市以来全历史（日/周/月K）
        isLoadingFullHistory = true
        async let liveQuoteTask: Void = store.refreshLiveBatchQuotes(symbols: [(symbol, market)], force: true)
        async let tailTask = UniverseDB.fetchLiveKlineTail(symbol: symbol, market: market)
        async let fullTask = FullHistoryKlineLoader.shared.loadFullHistory(symbol: symbol, market: market, existingBars: local)
        let (tail, fullBundle) = await (tailTask, fullTask)
        _ = await liveQuoteTask

        guard !Task.isCancelled, ticket == detailRevision else { return }
        let updated = await Task.detached(priority: .userInitiated) {
            tail.isEmpty ? fullBundle : FullHistoryKlineLoader.combined(tail, with: fullBundle)
        }.value
        guard !Task.isCancelled, ticket == detailRevision else { return }
        if !updated.daily.isEmpty, (updated.daily.last?.dateStr ?? "") >= (bars.last?.dateStr ?? "") {
            bars = updated.daily
            weeklyBars = updated.weekly
            monthlyBars = updated.monthly
        } else if bars.isEmpty {
            loadError = "当前网络未能连接实时 K 线源"
        }
        isLoading = false
        isLoadingFullHistory = false
        await recomputeStockReport()
    }
}
