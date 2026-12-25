import SwiftUI
import UIKit

// MARK: - 1. 全市场 5,500+ A股 & 2,100+ 场内基金多因子选股终端

struct StockScreenerView: View {
    @EnvironmentObject private var store: MarketStore
    @Environment(\.radarTheme) private var theme
    var hidesDock: Bool = true

    @State private var mode: Int = 0 // 0=A股5500+, 1=ETF/LOF 2100+
    @State private var query: String = ""
    @State private var preset: ScreenerPreset = .hotAmount
    @State private var sort: ScreenerSort = .amountDesc
    @State private var fundType: String = "ALL"

    private var stats: UniverseDBStats { UniverseDB.shared.fetchStats() }
    private var stockRows: [CNStockItem] { UniverseDB.shared.queryCNStocks(query: query, preset: preset, sort: sort, limit: 120) }
    private var fundRows: [CNFundItem] { UniverseDB.shared.queryCNFunds(query: query, fundType: fundType, limit: 120) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 13) {
                // 数据库规模总览条
                HStack(spacing: 8) {
                    dbBadge("A股全库", "\(stats.stocksCount)只", theme.upRed)
                    dbBadge("场内基金", "\(stats.fundsCount)只", theme.blue)
                    dbBadge("离线K线", "\(stats.klineBarsCount / 10000)万根", theme.accent)
                }

                FluidSegmentedBar(options: [(0, "A 股选股器 (\(stats.stocksCount))"), (1, "ETF / LOF (\(stats.fundsCount))")], selection: $mode)

                // 搜索栏
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass").font(.system(size: 13.5, weight: .semibold)).foregroundStyle(theme.inkMuted)
                    TextField(mode == 0 ? "搜索全市场 5,500+ A股代码或简称（如 茅台、600519）" : "搜索 2,100+ ETF / LOF（如 沪深300、半导体、黄金）", text: $query)
                        .font(.system(size: 13.5)).foregroundStyle(theme.ink).autocorrectionDisabled()
                    if !query.isEmpty {
                        Button { query = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(theme.inkMuted) }
                    }
                }
                .padding(.horizontal, 12).padding(.vertical, 10)
                .background(RoundedRectangle(cornerRadius: 13).fill(theme.card).overlay(RoundedRectangle(cornerRadius: 13).strokeBorder(theme.hairline, lineWidth: 1)))

                if mode == 0 {
                    // 大师多因子选股策略快捷条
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
                        Text("命中 \(stockRows.count) 只（本地 SQLite 毫秒直查 · 点入看真 K 线）")
                            .font(.system(size: 11, design: .monospaced)).foregroundStyle(theme.inkMuted)
                        Spacer()
                        Menu {
                            ForEach(ScreenerSort.allCases) { s in
                                Button(s.rawValue) { sort = s }
                            }
                        } label: {
                            Label(sort.rawValue, systemImage: "arrow.up.arrow.down")
                                .font(.system(size: 11.5, weight: .bold)).foregroundStyle(theme.accent)
                                .padding(.horizontal, 9).padding(.vertical, 5).background(Capsule().fill(theme.cardSecondary))
                        }
                    }

                    LazyVStack(spacing: 8) {
                        ForEach(stockRows) { st in
                            NavigationLink {
                                UniverseStockDetailView(
                                    symbol: st.symbol, title: st.name, subtitle: "A股 \(st.code) · 总市值 \(Fmt.num(st.mktcapYi, digits: 0))亿",
                                    market: "CN", currency: "¥", price: st.price, pct: st.pct,
                                    extraMeta: [("市盈率 PE", st.pe > 0 ? Fmt.num(st.pe, digits: 1) : "亏损"),
                                                ("市净率 PB", Fmt.num(st.pb, digits: 2)),
                                                ("总市值", "\(Fmt.num(st.mktcapYi, digits: 1))亿"),
                                                ("流通市值", "\(Fmt.num(st.nmcYi, digits: 1))亿"),
                                                ("成交额", "\(Fmt.num(st.amountYi, digits: 2))亿"),
                                                ("换手率", "\(Fmt.num(st.turnover, digits: 2))%")]
                                )
                            } label: {
                                stockRowCard(st)
                            }.buttonStyle(ScalePressStyle())
                        }
                    }
                } else {
                    HStack(spacing: 8) {
                        fundChip("ALL", "全部基金")
                        fundChip("ETF", "仅 ETF")
                        fundChip("LOF", "仅 LOF")
                    }

                    LazyVStack(spacing: 8) {
                        ForEach(fundRows) { f in
                            NavigationLink {
                                UniverseStockDetailView(
                                    symbol: f.symbol, title: f.name, subtitle: "\(f.fundType) \(f.code)",
                                    market: "ETF", currency: "¥", price: f.price, pct: f.pct,
                                    extraMeta: [("基金类型", f.fundType),
                                                ("最新价", "¥\(Fmt.num(f.price, digits: 4))"),
                                                ("成交额", "\(Fmt.num(f.amountYi, digits: 2))亿"),
                                                ("换手率", "\(Fmt.num(f.turnover, digits: 2))%")]
                                )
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
                                        Text(Fmt.num(f.price, digits: 3)).font(.system(size: 14, weight: .bold, design: .monospaced)).foregroundStyle(theme.ink)
                                        DeltaPill(text: Fmt.signed(f.pct, digits: 2, suffix: "%"), direction: f.pct > 0 ? 1 : (f.pct < 0 ? -1 : 0))
                                    }
                                    Image(systemName: "chevron.right").font(.system(size: 9.5)).foregroundStyle(theme.inkMuted.opacity(0.6))
                                }.radarCard(padding: 12)
                            }.buttonStyle(ScalePressStyle())
                        }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 10)
            .padding(.bottom, hidesDock ? 36 : 98)
        }
        .background(AmbientCanvasBackground())
        .navigationTitle("全市场 5,500+ 选股器")
        .navigationBarTitleDisplayMode(.large)
        .hidesFloatingDock(hidesDock)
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

    private func stockRowCard(_ st: CNStockItem) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 5) {
                        Text(st.name).font(.system(size: 14.5, weight: .bold)).foregroundStyle(theme.ink)
                        Text(st.code).font(.system(size: 11, design: .monospaced)).foregroundStyle(theme.inkMuted)
                    }
                    Text("市值 \(Fmt.num(st.mktcapYi, digits: 0))亿 · PE \(st.pe > 0 ? Fmt.num(st.pe, digits: 1) : "亏") · PB \(Fmt.num(st.pb, digits: 2))")
                        .font(.system(size: 10.5, design: .monospaced)).foregroundStyle(theme.inkSecondary)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 3) {
                    Text("¥\(Fmt.num(st.price, digits: 2))").font(.system(size: 14.5, weight: .bold, design: .monospaced)).foregroundStyle(theme.ink)
                    DeltaPill(text: Fmt.signed(st.pct, digits: 2, suffix: "%"), direction: st.pct > 0 ? 1 : (st.pct < 0 ? -1 : 0))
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

// MARK: - 2. 全球 320+ 旗舰龙头池（A股100 + 港股50 + 美股95 + 60ETF + 18商品外汇，10–16年离线真K线）

struct GlobalFlagshipsView: View {
    @EnvironmentObject private var store: MarketStore
    @Environment(\.radarTheme) private var theme
    var hidesDock: Bool = true

    @State private var market: String = "ALL"
    @State private var query: String = ""
    @State private var sortBy: String = "trend"

    private let markets: [(String, String)] = [
        ("ALL", "全球全部"), ("CN", "A股龙头"), ("US", "美股巨头"), ("HK", "港股旗舰"), ("ETF", "旗舰ETF"), ("FUT", "商品外汇")
    ]

    private var rows: [UniverseAssetItem] {
        UniverseDB.shared.queryUniverseAssets(market: market, query: query, sortBy: sortBy)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass").font(.system(size: 13.5)).foregroundStyle(theme.inkMuted)
                    TextField("搜全球 320+ 旗舰（NVDA、茅台、腾讯、黄金、SPY…）", text: $query)
                        .font(.system(size: 13.5)).foregroundStyle(theme.ink).autocorrectionDisabled()
                    if !query.isEmpty { Button { query = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(theme.inkMuted) } }
                }
                .padding(.horizontal, 12).padding(.vertical, 10)
                .background(RoundedRectangle(cornerRadius: 13).fill(theme.card).overlay(RoundedRectangle(cornerRadius: 13).strokeBorder(theme.hairline, lineWidth: 1)))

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

                HStack {
                    Text("离线秒开 \(rows.count) 只全球旗舰（最高 16 年日 K 线）")
                        .font(.system(size: 11, design: .monospaced)).foregroundStyle(theme.inkMuted)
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

                LazyVStack(spacing: 9) {
                    ForEach(rows) { item in
                        let cur = item.market == "US" ? "$" : (item.market == "HK" ? "HK$" : (item.market == "FUT" ? "" : "¥"))
                        NavigationLink {
                            UniverseStockDetailView(
                                symbol: item.symbol, title: item.name,
                                subtitle: "\(item.market) · \(item.sector) · \(item.barsCount)根历史日K (\(item.startDate)→\(item.endDate))",
                                market: item.market, currency: cur, price: item.price, pct: item.pct1d,
                                extraMeta: [
                                    ("趋势评分", "\(item.trendScore)分 (\(item.signalTag))"),
                                    ("RSI(14)", Fmt.num(item.rsi14, digits: 1)),
                                    ("近1年回报", Fmt.signed(item.ret1y, digits: 1, suffix: "%")),
                                    ("近3年回报", Fmt.signed(item.ret3y, digits: 1, suffix: "%")),
                                    ("距52W高回撤", "\(Fmt.num(item.dd52w, digits: 1))%"),
                                    ("年化夏普", Fmt.num(item.sharpe, digits: 2))
                                ]
                            )
                        } label: {
                            flagshipCard(item, currency: cur)
                        }.buttonStyle(ScalePressStyle())
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 10)
            .padding(.bottom, hidesDock ? 36 : 98)
        }
        .background(AmbientCanvasBackground())
        .navigationTitle("全球 320+ 旗舰池")
        .navigationBarTitleDisplayMode(.large)
        .hidesFloatingDock(hidesDock)
    }

    private func flagshipCard(_ item: UniverseAssetItem, currency: String) -> some View {
        let scoreCol = item.trendScore >= 65 ? theme.upRed : (item.trendScore <= 35 ? theme.downGreen : theme.accent)
        return VStack(alignment: .leading, spacing: 7) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 5) {
                        Text(item.name).font(.system(size: 14.5, weight: .bold)).foregroundStyle(theme.ink).lineLimit(1)
                        Text(item.sector).font(.system(size: 9.5, weight: .semibold)).foregroundStyle(theme.inkMuted)
                            .padding(.horizontal, 6).padding(.vertical, 2).background(Capsule().fill(theme.cardSecondary))
                    }
                    Text("\(item.symbol) · \(item.barsCount)日K线 · \(item.signalTag)")
                        .font(.system(size: 10.5, design: .monospaced)).foregroundStyle(theme.inkMuted)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 3) {
                    Text("\(currency)\(Fmt.num(item.price, digits: item.price < 10 ? 3 : 2))")
                        .font(.system(size: 14.5, weight: .bold, design: .monospaced)).foregroundStyle(theme.ink)
                    DeltaPill(text: Fmt.signed(item.pct1d, digits: 2, suffix: "%"), direction: item.pct1d > 0 ? 1 : (item.pct1d < 0 ? -1 : 0))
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

// MARK: - 3. 通用个股 / 全球旗舰 10–16年离线真 K 线详情页（支持一键量化策略回测 + 记入实盘持仓）

struct UniverseStockDetailView: View {
    @EnvironmentObject private var store: MarketStore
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
    @State private var addedToast: Bool = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text(subtitle).font(.system(size: 11.5, design: .monospaced)).foregroundStyle(theme.inkMuted)
                        Spacer()
                        DeltaPill(text: Fmt.signed(pct, digits: 2, suffix: "%"), direction: pct > 0 ? 1 : (pct < 0 ? -1 : 0))
                    }

                    if !bars.isEmpty {
                        CandlestickChartView(bars: bars, unit: currency, digits: price < 10 ? 3 : 2, title: title)
                    } else if isLoading {
                        VStack(spacing: 10) {
                            ProgressView()
                            Text("正在直连拉取 \(symbol) 实时日 K 线…").font(.system(size: 12)).foregroundStyle(theme.inkMuted)
                        }.frame(maxWidth: .infinity, minHeight: 240)
                    } else {
                        Text("暂无 K 线数据，请检查网络后下拉重试").font(.system(size: 13)).foregroundStyle(theme.inkMuted).frame(maxWidth: .infinity, minHeight: 160)
                    }
                }.radarCard()

                // 快捷操作：一键策略回测 / 一键记入持仓账本
                HStack(spacing: 10) {
                    NavigationLink {
                        StrategyBacktestView(initialSymbol: symbol, initialName: title, preloadedBars: bars)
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
                        PortfolioLedgerStore.shared.quickAdd(symbol: symbol, name: title, market: market, cost: price, shares: 100)
                        addedToast = true
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: addedToast ? "checkmark.circle.fill" : "plus.circle.fill").foregroundStyle(theme.rawGreen)
                            Text(addedToast ? "已记入持仓账本" : "记入持仓账本").font(.system(size: 13, weight: .bold)).foregroundStyle(theme.ink)
                        }
                        .frame(maxWidth: .infinity).padding(.vertical, 11)
                        .background(RoundedRectangle(cornerRadius: 13).fill(theme.card).overlay(RoundedRectangle(cornerRadius: 13).strokeBorder(theme.hairline, lineWidth: 1)))
                    }.buttonStyle(ScalePressStyle())
                }

                // 财务与技术细分卡片
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                    ForEach(Array(extraMeta.enumerated()), id: \.offset) { _, pair in
                        StatTile(title: pair.0, value: pair.1, suffix: "")
                    }
                }

                // 最近 20 日 OHLCV 交易明细流水
                if !bars.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("最近 20 个交易日 OHLCV 成交明细").font(.system(size: 14.5, weight: .bold)).foregroundStyle(theme.ink)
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
        .background(AmbientCanvasBackground())
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.large)
        .hidesFloatingDock(true)
        .task {
            let local = UniverseDB.shared.fetchKlineBars(symbol: symbol, limit: 2500)
            if !local.isEmpty {
                bars = local
            } else {
                isLoading = true
                bars = await UniverseDB.fetchLiveCNKline(symbol: symbol)
                isLoading = false
            }
        }
    }
}
