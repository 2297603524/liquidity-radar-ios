import SwiftUI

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

