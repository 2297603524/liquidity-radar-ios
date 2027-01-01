import SwiftUI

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

