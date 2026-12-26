import SwiftUI
import UIKit

// MARK: - 1. L2 全屏 Push：全市场 5,584 A股 & 2,121 场内基金多因子选股终端 + 高级筛选抽屉 + 空状态 + 实时盘口叠加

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

    private var stats: UniverseDBStats { UniverseDB.shared.fetchStats() }

    private var stockRows: [CNStockItem] {
        let base = UniverseDB.shared.queryCNStocks(query: query, preset: preset, sort: sort, limit: 180)
        return base.filter { st in
            (maxPE >= 199.5 || (st.pe > 0 && st.pe <= maxPE)) &&
            (maxPB >= 19.5 || (st.pb > 0 && st.pb <= maxPB)) &&
            (minCapYi <= 0.1 || st.mktcapYi >= minCapYi) &&
            (minTurnover <= 0.05 || st.turnover >= minTurnover)
        }
    }

    private var fundRows: [CNFundItem] { UniverseDB.shared.queryCNFunds(query: query, fundType: fundType, limit: 120) }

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
        preset = .hotAmount; sort = .amountDesc; maxPE = 200; maxPB = 20; minCapYi = 0; minTurnover = 0; fundType = "ALL"; query = ""
    }

    var body: some View {
        ScrollView(.vertical, showsIndicators: true) {
            LazyVStack(alignment: .leading, spacing: 13) {
                HStack(spacing: 8) {
                    dbBadge("A股全库", "\(stats.stocksCount)只", theme.upRed)
                    dbBadge("场内基金", "\(stats.fundsCount)只", theme.blue)
                    dbBadge("离线K线", "\(stats.klineBarsCount / 10000)万根", theme.accent)
                }

                FluidSegmentedBar(options: [(0, "A 股选股器 (\(stats.stocksCount))"), (1, "ETF / LOF (\(stats.fundsCount))")], selection: $mode)

                HStack(spacing: 8) {
                    HStack(spacing: 7) {
                        Image(systemName: "magnifyingglass").font(.system(size: 13)).foregroundStyle(theme.inkMuted)
                        TextField(mode == 0 ? "搜 5,584 A股（茅台、600519）" : "搜 2,121 基金（沪深300、黄金）", text: $query)
                            .font(.system(size: 13)).foregroundStyle(theme.ink).autocorrectionDisabled()
                        if !query.isEmpty {
                            Button { query = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(theme.inkMuted) }
                        }
                    }
                    .padding(.horizontal, 11).padding(.vertical, 9.5)
                    .background(RoundedRectangle(cornerRadius: 12).fill(theme.card).overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(theme.hairline, lineWidth: 1)))

                    FilterTriggerButton(title: "筛选", activeCount: activeFilterCount) { showFilterSheet = true }
                }

                ActiveFilterChipsBar(chips: activeChips) { resetFilters() }

                if mode == 0 {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 7) {
                            ForEach(ScreenerPreset.allCases) { p in
                                let active = preset == p
                                Button {
                                    UISelectionFeedbackGenerator().selectionChanged()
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

                    HStack {
                        FreshnessPill(text: "命中 \(stockRows.count) 只 · 实时盘口叠加", isLive: true)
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
                                let live = store.liveQuote(for: st.symbol)
                                let px = live?.price ?? st.price
                                let pct = live?.pct ?? st.pct
                                Button {
                                    router.push(.universeStockDetail(
                                        symbol: st.symbol, title: st.name,
                                        subtitle: "A股 \(st.code) · 总市值 \(Fmt.num(st.mktcapYi, digits: 0))亿",
                                        market: "CN", currency: "¥", price: px, pct: pct
                                    ))
                                } label: {
                                    stockRowCard(st, price: px, pct: pct, isLive: live != nil)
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
            let syms = (mode == 0 ? stockRows.prefix(40).map { ($0.symbol, "CN") } : fundRows.prefix(40).map { ($0.symbol, "ETF") })
            await store.refreshLiveBatchQuotes(symbols: syms)
        }
        .background(AmbientCanvasBackground())
        .navigationTitle("全市场 5,584 选股器")
        .navigationBarTitleDisplayMode(.large)
        .hidesFloatingDock(hidesDock)
        .onAppear {
            if !didInit {
                didInit = true
                mode = initialMode
                if let p = ScreenerPreset(rawValue: initialPresetRaw) { preset = p }
            }
            Task {
                let syms = stockRows.prefix(35).map { ($0.symbol, "CN") }
                await store.refreshLiveBatchQuotes(symbols: syms)
            }
        }
        .sheet(isPresented: $showFilterSheet) {
            screenerFilterSheet
                .environment(\.radarTheme, theme)
                .preferredColorScheme(theme.colorScheme)
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
        }
    }

    private var screenerFilterSheet: some View {
        NavigationStack {
            ScrollView(.vertical, showsIndicators: true) {
                LazyVStack(alignment: .leading, spacing: 14) {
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

    private func stockRowCard(_ st: CNStockItem, price: Double, pct: Double, isLive: Bool) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 5) {
                        Text(st.name).font(.system(size: 14.5, weight: .bold)).foregroundStyle(theme.ink)
                        Text(st.code).font(.system(size: 11, design: .monospaced)).foregroundStyle(theme.inkMuted)
                        if isLive {
                            Circle().fill(theme.rawGreen).frame(width: 5.5, height: 5.5)
                        }
                    }
                    Text("市值 \(Fmt.num(st.mktcapYi, digits: 0))亿 · PE \(st.pe > 0 ? Fmt.num(st.pe, digits: 1) : "亏") · PB \(Fmt.num(st.pb, digits: 2))")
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
                Spacer()
                Text("换手 \(Fmt.num(st.turnover, digits: 2))%").font(.system(size: 10.5, design: .monospaced)).foregroundStyle(theme.inkMuted)
            }
        }.radarCard(padding: 12)
    }
}

// MARK: - 2. L2 全屏 Push：全球 426 旗舰龙头池（含 50 港股蓝筹 + 159 A股 + 138 美股 + 60 ETF + 19 商品外汇加密）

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

    private let markets: [(String, String)] = [
        ("ALL", "全球全部"), ("CN", "A股龙头"), ("US", "美股巨头"), ("HK", "港股旗舰"), ("ETF", "旗舰ETF"), ("FUT", "商品加密")
    ]
    private let sigTags = ["全部", "多头突破", "MACD金叉", "RSI超卖坑", "震荡蓄势", "均线空头"]

    private var rows: [UniverseAssetItem] {
        let base = UniverseDB.shared.queryUniverseAssets(market: market, query: query, sortBy: sortBy)
        return base.filter { item in
            (signalFilter == "全部" || item.signalTag == signalFilter) &&
            (minSharpe <= -1.9 || item.sharpe >= minSharpe)
        }
    }

    private var activeFilterCount: Int {
        (signalFilter != "全部" ? 1 : 0) + (minSharpe > -1.9 ? 1 : 0)
    }

    var body: some View {
        ScrollView(.vertical, showsIndicators: true) {
            LazyVStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    HStack(spacing: 7) {
                        Image(systemName: "magnifyingglass").font(.system(size: 13)).foregroundStyle(theme.inkMuted)
                        TextField("搜 426 旗舰（NVDA、茅台、腾讯、黄金、BTC…）", text: $query)
                            .font(.system(size: 13)).foregroundStyle(theme.ink).autocorrectionDisabled()
                        if !query.isEmpty { Button { query = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(theme.inkMuted) } }
                    }
                    .padding(.horizontal, 11).padding(.vertical, 9.5)
                    .background(RoundedRectangle(cornerRadius: 12).fill(theme.card).overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(theme.hairline, lineWidth: 1)))

                    FilterTriggerButton(title: "筛选", activeCount: activeFilterCount) { showFilterSheet = true }
                }

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 7) {
                        ForEach(markets, id: \.0) { code, label in
                            let active = market == code
                            Button {
                                UISelectionFeedbackGenerator().selectionChanged()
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
                    FreshnessPill(text: "命中 \(rows.count) 只 · 10–16年K线 + 实时叠加", isLive: true)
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
                        message: "当前市场、技术信号或夏普阈值筛选后结果为空，可一键重置查看全部 426 只旗舰资产。",
                        primaryTitle: "重置全部筛选",
                        primaryAction: { market = "ALL"; signalFilter = "全部"; minSharpe = -2.0; query = "" }
                    )
                } else {
                    LazyVStack(spacing: 9) {
                        ForEach(rows) { item in
                            let cur = item.market == "US" ? "$" : (item.market == "HK" ? "HK$" : (item.market == "FUT" ? "" : "¥"))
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
                                flagshipCard(item, currency: cur, price: px, pct: pct, isLive: live != nil)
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
            await store.refreshLiveBatchQuotes(symbols: rows.prefix(50).map { ($0.symbol, $0.market) })
        }
        .background(AmbientCanvasBackground())
        .navigationTitle("全球 426 旗舰池")
        .navigationBarTitleDisplayMode(.large)
        .hidesFloatingDock(hidesDock)
        .onAppear {
            if !didInit { didInit = true; market = initialMarket }
            Task { await store.refreshLiveBatchQuotes(symbols: rows.prefix(40).map { ($0.symbol, $0.market) }) }
        }
        .sheet(isPresented: $showFilterSheet) {
            NavigationStack {
                ScrollView(.vertical, showsIndicators: true) {
                    LazyVStack(alignment: .leading, spacing: 14) {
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

// MARK: - 3. L3/L4 全屏 Push：个股/全球旗舰 10–16 年真 K 线深度页（自动实时尾根缝合 + 策略回测 + 持仓记账）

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
    @State private var isLoading: Bool = false
    @State private var loadError: String? = nil
    @State private var addedToast: Bool = false

    private var livePrice: Double { store.liveQuote(for: symbol)?.price ?? bars.last?.close ?? price }
    private var livePct: Double { store.liveQuote(for: symbol)?.pct ?? pct }

    var body: some View {
        ScrollView(.vertical, showsIndicators: true) {
            LazyVStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text(subtitle).font(.system(size: 11.5, design: .monospaced)).foregroundStyle(theme.inkMuted).lineLimit(1)
                        Spacer()
                        DeltaPill(text: Fmt.signed(livePct, digits: 2, suffix: "%"), direction: livePct > 0 ? 1 : (livePct < 0 ? -1 : 0))
                    }

                    if !bars.isEmpty {
                        CandlestickChartView(bars: bars, unit: currency, digits: livePrice < 10 ? 3 : 2, title: title)
                    } else if isLoading {
                        RadarLoadingSkeletonView(rows: 3, message: "正在直连拉取 \(symbol) 实时日 K 线…")
                    } else {
                        RadarEmptyStateView(
                            icon: "chart.xyaxis.line",
                            title: "暂未拉取到 \(symbol) 日 K 线",
                            message: loadError ?? "网络暂时波动，请点击下方重试直连最新行情通道。",
                            primaryTitle: "重新拉取 K 线",
                            primaryAction: { Task { await loadBars() } }
                        )
                    }
                }.radarCard()

                HStack(spacing: 10) {
                    Button {
                        router.push(.strategyBacktest(symbol: symbol, name: title))
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "waveform.path.ecg").foregroundStyle(theme.accent)
                            Text("量化策略回测").font(.system(size: 13, weight: .bold)).foregroundStyle(theme.ink)
                        }
                        .frame(maxWidth: .infinity).padding(.vertical, 11)
                        .background(RoundedRectangle(cornerRadius: 13).fill(theme.card).overlay(RoundedRectangle(cornerRadius: 13).strokeBorder(theme.accent.opacity(0.4), lineWidth: 1)))
                    }.buttonStyle(ScalePressStyle())

                    Button {
                        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                        PortfolioLedgerStore.shared.quickAdd(symbol: symbol, name: title, market: market, cost: livePrice, shares: 100)
                        addedToast = true
                        store.showToast("已将 \(title) 记入实盘持仓账本")
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: addedToast ? "checkmark.circle.fill" : "plus.circle.fill").foregroundStyle(theme.rawGreen)
                            Text(addedToast ? "已记入持仓账本" : "记入持仓账本").font(.system(size: 13, weight: .bold)).foregroundStyle(theme.ink)
                        }
                        .frame(maxWidth: .infinity).padding(.vertical, 11)
                        .background(RoundedRectangle(cornerRadius: 13).fill(theme.card).overlay(RoundedRectangle(cornerRadius: 13).strokeBorder(theme.hairline, lineWidth: 1)))
                    }.buttonStyle(ScalePressStyle())
                }

                LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                    ForEach(Array(extraMeta.enumerated()), id: \.offset) { _, pair in
                        StatTile(title: pair.0, value: pair.1, suffix: "")
                    }
                }

                if !bars.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("最近 20 个交易日 OHLCV 明细").font(.system(size: 14.5, weight: .bold)).foregroundStyle(theme.ink)
                            Spacer()
                            FreshnessPill(text: "至 \(bars.last?.dateStr ?? "")", isLive: true)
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
            }
            .padding(.horizontal, 16)
            .padding(.top, 10)
            .padding(.bottom, 36)
        }
        .refreshable { await loadBars() }
        .background(AmbientCanvasBackground())
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.large)
        .task { await loadBars() }
    }

    private func loadBars() async {
        loadError = nil
        let local = UniverseDB.shared.fetchKlineBars(symbol: symbol, limit: 2500)
        if !local.isEmpty {
            bars = local
        } else {
            isLoading = true
        }
        // 永不停更尾根缝合：后台拉取最新 15 日真实 K 线并无缝拼接到 SQLite 10–16 年历史末尾
        async let liveQuoteTask: Void = store.refreshLiveBatchQuotes(symbols: [(symbol, market)])
        let tail = await UniverseDB.fetchLiveKlineTail(symbol: symbol, market: market)
        _ = await liveQuoteTask
        if !tail.isEmpty {
            if local.isEmpty {
                bars = tail
            } else {
                var byDate = Dictionary(uniqueKeysWithValues: local.map { ($0.dateStr, $0) })
                let lastClose = local.last?.close ?? 0
                for tb in tail {
                    if let existing = byDate[tb.dateStr], existing.close > 0, abs(tb.close / existing.close - 1.0) > 0.35 {
                        continue
                    }
                    if lastClose > 0 && tb.close > 0 {
                        byDate[tb.dateStr] = tb
                    }
                }
                bars = byDate.keys.sorted().compactMap { byDate[$0] }
            }
        } else if bars.isEmpty {
            loadError = "当前网络未能连接实时 K 线源"
        }
        isLoading = false
    }
}
