import SwiftUI
import UIKit

/// 观潮 v9.0 全球全资产金融数据中心（100% 液态玻璃 + 多级下钻 K 线）
/// 1) 全球 12 大央行政策利率 & 10Y 主权国债矩阵
/// 2) 全球 45+ 境内外大宗商品 & 国债/股指期货全谱系（中债/股指/贵金属/有色/黑色/化工新能源/农产品/航运）
/// 3) Top 16 主流加密货币 7×24 全景
/// 4) A 股实时龙虎榜机构净买 Top 50 & 大宗交易折溢价 Top 40
struct GlobalFinancialDataHubView: View {
    @EnvironmentObject private var store: MarketStore
    @EnvironmentObject private var router: AppRouter
    @Environment(\.radarTheme) private var theme

    var initialTab: Int = 0 // 0=央行债市, 1=期货大宗, 2=加密货币, 3=龙虎大宗
    var hidesDock: Bool = true

    @State private var tab: Int = 0
    @State private var didInit: Bool = false
    @State private var query: String = ""
    @State private var futCat: String = "全部"
    @State private var instMode: Int = 0 // 0=龙虎榜, 1=大宗交易
    @State private var liveLHB: [LHBStockItem] = []
    @State private var liveBlock: [BlockTradeItem] = []
    @State private var liveBanks: [CentralBankItem] = []
    @State private var futAll: [UniverseAssetItem] = []
    @State private var cryptoAll: [UniverseAssetItem] = []
    @State private var isLoadingInst: Bool = false

    private let futCats = ["全部", "中国利率债", "股指期货", "贵金属", "有色金属", "黑色系", "能源化工", "新能源材料", "农产品", "全球航运", "外汇基准"]

    private var centralBanks: [CentralBankItem] {
        let all = liveBanks
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return all }
        return all.filter { $0.region.lowercased().contains(q) || $0.bankName.lowercased().contains(q) || $0.stance.lowercased().contains(q) }
    }

    private var futItems: [UniverseAssetItem] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let qFiltered = q.isEmpty ? futAll : futAll.filter { $0.name.lowercased().contains(q) || $0.symbol.lowercased().contains(q) || $0.sector.lowercased().contains(q) }
        guard futCat != "全部" else { return qFiltered }
        return qFiltered.filter {
            $0.sector.contains(futCat)
            || (futCat == "能源化工" && ($0.sector.contains("能源") || $0.sector.contains("建材")))
            || (futCat == "有色金属" && $0.sector.contains("工业金属"))
        }
    }

    private var cryptoItems: [UniverseAssetItem] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return cryptoAll }
        return cryptoAll.filter { $0.name.lowercased().contains(q) || $0.symbol.lowercased().contains(q) || $0.sector.lowercased().contains(q) }
    }

    private var lhbList: [LHBStockItem] {
        let base = liveLHB
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return base }
        return base.filter { $0.name.lowercased().contains(q) || $0.code.contains(q) || $0.reason.lowercased().contains(q) }
    }

    private var blockList: [BlockTradeItem] {
        let base = liveBlock
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return base }
        return base.filter { $0.name.lowercased().contains(q) || $0.code.contains(q) }
    }

    var body: some View {
        ScrollView(.vertical, showsIndicators: true) {
            VStack(alignment: .leading, spacing: 14) {
                FluidSegmentedBar(
                    options: [(0, "全球央行债市"), (1, "期货大宗"), (2, "加密货币"), (3, "龙虎/大宗")],
                    selection: $tab
                )

                HStack(spacing: 8) {
                    HStack(spacing: 7) {
                        Image(systemName: "magnifyingglass").font(.system(size: 13)).foregroundStyle(theme.inkMuted)
                        TextField(searchPlaceholder, text: $query)
                            .font(.system(size: 13)).foregroundStyle(theme.ink).autocorrectionDisabled()
                        if !query.isEmpty {
                            Button { query = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(theme.inkMuted) }
                        }
                    }
                    .padding(.horizontal, 11).padding(.vertical, 9)
                    .liquidGlassInset(cornerRadius: 13)

                    if tab == 3 {
                        Button {
                            RadarHaptics.light()
                            Task { await refreshLHB() }
                        } label: {
                            if isLoadingInst {
                                SyncSpinRing(size: 15).frame(width: 36, height: 36).liquidGlassBubble(highlighted: true)
                            } else {
                                Image(systemName: "arrow.clockwise").font(.system(size: 13.5, weight: .bold)).foregroundStyle(theme.accent)
                                    .frame(width: 36, height: 36).liquidGlassBubble()
                            }
                        }.buttonStyle(ScalePressStyle())
                    }
                }

                if tab == 0 {
                    centralBanksSection
                } else if tab == 1 {
                    futuresSection
                } else if tab == 2 {
                    cryptoSection
                } else {
                    lhbAndBlockSection
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 10)
            .padding(.bottom, hidesDock ? 36 : 98)
        }
        .scrollDismissesKeyboard(.interactively)
        .refreshable {
            if tab == 3 { await refreshLHB() }
            else if tab == 0 {
                let b = await AShareF10Engine.fetchLiveCentralBanks()
                if !b.isEmpty { liveBanks = b }
            } else {
                await store.refreshAll(silent: false)
            }
        }
        .background(AmbientCanvasBackground())
        .navigationTitle("全球全资产金融数据中心")
        .navigationBarTitleDisplayMode(.large)
        .hidesFloatingDock(hidesDock)
        .onAppear {
            if !didInit { didInit = true; tab = initialTab }
        }
        .marketTask(id: 0) {
            let offline = await Task.detached(priority: .userInitiated) {
                (UniverseDB.shared.fetchCentralBanks(),
                 UniverseDB.shared.queryUniverseAssets(market: "FUT", query: "", sortBy: "trend"),
                 UniverseDB.shared.queryUniverseAssets(market: "CRYPTO", query: "", sortBy: "trend"),
                 UniverseDB.shared.fetchAShareLHB(),
                 UniverseDB.shared.fetchAShareBlockTrades())
            }.value
            guard !Task.isCancelled else { return }
            if liveBanks.isEmpty { liveBanks = offline.0 }
            futAll = offline.1
            cryptoAll = offline.2
            if liveLHB.isEmpty { liveLHB = offline.3 }
            if liveBlock.isEmpty { liveBlock = offline.4 }

            await refreshLHB()
            let b = await AShareF10Engine.fetchLiveCentralBanks()
            if !b.isEmpty { liveBanks = b }
        }
    }

    private var searchPlaceholder: String {
        switch tab {
        case 0: return "搜索 美联储 / 欧央行 / 日央行 / 降息…"
        case 1: return "搜索 10年国债 / 螺纹钢 / 沪铜 / 碳酸锂 / 黄金 / 集运…"
        case 2: return "搜索 BTC / ETH / SOL / BNB / AAVE / SUI…"
        default: return "搜索 龙虎榜或大宗交易股票简称、代码或异动理由…"
        }
    }

    private func refreshLHB() async {
        isLoadingInst = true
        defer { isLoadingInst = false }
        let res = await UniverseDB.fetchLiveLHBAndBlock()
        if !res.lhb.isEmpty { liveLHB = res.lhb }
        if !res.block.isEmpty { liveBlock = res.block }
    }

    // MARK: - 1. 全球 12 大央行政策利率 & 10Y 主权国债矩阵

    @ViewBuilder
    private var centralBanksSection: some View {
        let banks = centralBanks
        Text("全球 \(banks.count) 大央行基准利率与 10Y 主权债锚 · 点击任意央行直达对应国家 ETF/国债 10 年 K 线")
            .font(.system(size: 11, design: .monospaced)).foregroundStyle(theme.inkMuted)

        if banks.isEmpty {
            RadarEmptyStateView(icon: "building.columns", title: "未找到匹配的央行", message: "清空搜索查看全球 12 大央行利率与主权债矩阵。", primaryTitle: "清空搜索") { query = "" }
        } else {
            LazyVStack(spacing: 10) {
                ForEach(banks) { cb in
                    let stanceCol: Color = cb.stance.contains("加息") ? theme.rawRed : (cb.stance.contains("降息") || cb.stance.contains("宽松") ? theme.rawGreen : theme.accent)
                    Button {
                        router.openSmartAsset(id: cb.linkedSymbol)
                    } label: {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Text(cb.region)
                                    .font(.system(size: 10.5, weight: .bold)).foregroundStyle(theme.onAccent)
                                    .padding(.horizontal, 7.5).padding(.vertical, 2.5).background(Capsule().fill(theme.accent))
                                Text(cb.bankName).font(.system(size: 15, weight: .bold)).foregroundStyle(theme.ink)
                                Spacer()
                                Text(cb.stance)
                                    .font(.system(size: 10.5, weight: .bold)).foregroundStyle(stanceCol)
                                    .padding(.horizontal, 8).padding(.vertical, 3).background(Capsule().fill(stanceCol.opacity(0.15)))
                            }
                            HStack(spacing: 12) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("政策利率").font(.system(size: 10.5)).foregroundStyle(theme.inkMuted)
                                    Text("\(Fmt.num(cb.policyRate, digits: 2))%").font(.system(size: 18, weight: .bold, design: .monospaced)).foregroundStyle(theme.ink)
                                }.frame(maxWidth: .infinity, alignment: .leading)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("10Y 主权债").font(.system(size: 10.5)).foregroundStyle(theme.inkMuted)
                                    Text("\(Fmt.num(cb.yield10y, digits: 2))%").font(.system(size: 18, weight: .bold, design: .monospaced)).foregroundStyle(theme.blue)
                                }.frame(maxWidth: .infinity, alignment: .leading)
                                VStack(alignment: .trailing, spacing: 2) {
                                    Text("锚定标的").font(.system(size: 10.5)).foregroundStyle(theme.inkMuted)
                                    HStack(spacing: 3) {
                                        Text(cb.linkedSymbol).font(.system(size: 12.5, weight: .bold, design: .monospaced)).foregroundStyle(theme.accent)
                                        Image(systemName: "chevron.right").font(.system(size: 9.5, weight: .bold)).foregroundStyle(theme.accent)
                                    }
                                }
                            }
                            Text(cb.commentary).font(.system(size: 12)).lineSpacing(3).foregroundStyle(theme.inkSecondary).multilineTextAlignment(.leading)
                        }.radarCard(padding: 13)
                    }.buttonStyle(ScalePressStyle())
                }
            }
        }
    }

    // MARK: - 2. 全球 45+ 境内外期货与大宗商品全谱系

    @ViewBuilder
    private var futuresSection: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 7) {
                ForEach(futCats, id: \.self) { c in
                    let active = futCat == c
                    Button {
                        RadarHaptics.selection()
                        futCat = c
                    } label: {
                        Text(c).font(.system(size: 11.5, weight: .bold))
                            .foregroundStyle(active ? theme.onAccent : theme.inkSecondary)
                            .padding(.horizontal, 11).padding(.vertical, 6)
                            .background(Capsule().fill(active ? theme.accent : theme.cardSecondary))
                    }.buttonStyle(.plain)
                }
            }
        }

        let items = futItems
        Text("命中 \(items.count) 项境内外期货/外汇品种 · 含 10Y/30Y 中债期货、四大股指、黑色有色、化工新能源、农产品与航运")
            .font(.system(size: 11, design: .monospaced)).foregroundStyle(theme.inkMuted)

        if items.isEmpty {
            RadarEmptyStateView(icon: "cube.box", title: "没有匹配的期货品种", message: "可切换全部分类或清空关键词查看全部境内外期货。", primaryTitle: "重置筛选") { futCat = "全部"; query = "" }
        } else {
            LazyVStack(spacing: 9) {
                ForEach(items) { u in
                    assetRowCard(u, currency: u.symbol.hasSuffix("0") ? "¥" : "")
                }
            }
        }
    }

    // MARK: - 3. Top 16 主流加密货币 7×24 全景

    @ViewBuilder
    private var cryptoSection: some View {
        let items = cryptoItems
        Text("覆盖全球 Top \(items.count) 主流加密资产（7×24 实时 Gate.io K 线尾根缝合 · 1,000 日真 K 线 + 量化回测）")
            .font(.system(size: 11, design: .monospaced)).foregroundStyle(theme.inkMuted)

        if items.isEmpty {
            RadarEmptyStateView(icon: "bitcoinsign.circle", title: "未匹配到加密资产", message: "清空关键词查看全部主流加密货币行情。", primaryTitle: "显示全部加密") { query = "" }
        } else {
            LazyVStack(spacing: 9) {
                ForEach(items) { u in
                    assetRowCard(u, currency: "$")
                }
            }
        }
    }

    // MARK: - 4. A 股实时龙虎榜 Top 50 & 大宗交易 Top 40

    @ViewBuilder
    private var lhbAndBlockSection: some View {
        FluidSegmentedBar(options: [(0, "龙虎榜净买 (\(lhbList.count))"), (1, "大宗交易 (\(blockList.count))")], selection: $instMode)

        if instMode == 0 {
            let rows = lhbList
            if rows.isEmpty {
                RadarEmptyStateView(icon: "flame", title: "暂无匹配的龙虎榜个股", message: "可清空搜索或下拉实时直连东财龙虎榜。", primaryTitle: "刷新龙虎榜") {
                    query = ""; Task { await refreshLHB() }
                }
            } else {
                LazyVStack(spacing: 9) {
                    ForEach(rows) { r in
                        let col = r.netBuyWan >= 0 ? theme.upRed : theme.downGreen
                        Button {
                            router.push(.universeStockDetail(
                                symbol: r.symbol, title: r.name,
                                subtitle: "A股龙虎榜 \(r.code) · \(r.tradeDate)",
                                market: "CN", currency: "¥", price: r.closePrice, pct: r.chgPct
                            ))
                        } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                HStack {
                                    Text(r.name).font(.system(size: 14.5, weight: .bold)).foregroundStyle(theme.ink)
                                    Text(r.code).font(.system(size: 11, design: .monospaced)).foregroundStyle(theme.inkMuted)
                                    Spacer()
                                    Text("净买 \(Fmt.signed(r.netBuyWan / 10000.0, digits: 2, suffix: "亿"))")
                                        .font(.system(size: 12.5, weight: .bold, design: .monospaced)).foregroundStyle(col)
                                    DeltaPill(text: Fmt.signed(r.chgPct, digits: 2, suffix: "%"), direction: r.chgPct >= 0 ? 1 : -1)
                                }
                                HStack {
                                    Text(r.reason).font(.system(size: 11)).foregroundStyle(theme.inkSecondary).lineLimit(1)
                                    Spacer()
                                    Text("\(r.tradeDate) · ¥\(Fmt.num(r.closePrice, digits: 2))").font(.system(size: 10.5, design: .monospaced)).foregroundStyle(theme.inkMuted)
                                }
                            }.radarCard(padding: 12)
                        }.buttonStyle(ScalePressStyle())
                    }
                }
            }
        } else {
            let rows = blockList
            if rows.isEmpty {
                RadarEmptyStateView(icon: "arrow.left.arrow.right.circle", title: "暂无匹配的大宗交易", message: "可清空搜索或下拉刷新最新大宗交易明细。", primaryTitle: "刷新大宗交易") {
                    query = ""; Task { await refreshLHB() }
                }
            } else {
                LazyVStack(spacing: 9) {
                    ForEach(rows) { r in
                        Button {
                            router.push(.universeStockDetail(
                                symbol: r.symbol, title: r.name,
                                subtitle: "A股大宗交易 \(r.code) · \(r.tradeDate)",
                                market: "CN", currency: "¥", price: r.dealPrice, pct: r.premiumPct
                            ))
                        } label: {
                            HStack(spacing: 10) {
                                VStack(alignment: .leading, spacing: 3) {
                                    HStack(spacing: 6) {
                                        Text(r.name).font(.system(size: 14.5, weight: .bold)).foregroundStyle(theme.ink)
                                        Text(r.code).font(.system(size: 11, design: .monospaced)).foregroundStyle(theme.inkMuted)
                                    }
                                    Text("\(r.tradeDate) · 成交价 ¥\(Fmt.num(r.dealPrice, digits: 2))").font(.system(size: 11, design: .monospaced)).foregroundStyle(theme.inkMuted)
                                }
                                Spacer()
                                VStack(alignment: .trailing, spacing: 3) {
                                    Text(r.dealAmtWan >= 10000 ? "\(Fmt.num(r.dealAmtWan / 10000.0, digits: 2)) 亿元" : "\(Fmt.num(r.dealAmtWan, digits: 0)) 万元")
                                        .font(.system(size: 13.5, weight: .bold, design: .monospaced)).foregroundStyle(theme.accent)
                                    DeltaPill(text: "折溢 \(Fmt.signed(r.premiumPct, digits: 2, suffix: "%"))", direction: r.premiumPct >= 0 ? 1 : -1)
                                }
                            }.radarCard(padding: 12)
                        }.buttonStyle(ScalePressStyle())
                    }
                }
            }
        }
    }

    private func assetRowCard(_ u: UniverseAssetItem, currency: String) -> some View {
        let digits = u.price < 1 ? 4 : (u.price < 20 ? 3 : 2)
        return Button {
            router.push(.universeStockDetail(
                symbol: u.symbol, title: u.name,
                subtitle: "\(u.market) · \(u.sector) · \(u.barsCount)日K (\(u.startDate)→\(u.endDate))",
                market: u.market, currency: currency, price: u.price, pct: u.pct1d
            ))
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text(u.name).font(.system(size: 14.5, weight: .bold)).foregroundStyle(theme.ink).lineLimit(1)
                            Text(u.sector).font(.system(size: 10, weight: .bold)).foregroundStyle(theme.accent)
                                .padding(.horizontal, 6.5).padding(.vertical, 2).background(Capsule().fill(theme.accent.opacity(0.15)))
                        }
                        Text("\(u.symbol) · \(u.barsCount)根日K · RSI \(Fmt.num(u.rsi14, digits: 0)) · \(u.signalTag)")
                            .font(.system(size: 10.5, design: .monospaced)).foregroundStyle(theme.inkMuted)
                    }
                    Spacer()
                    VStack(alignment: .trailing, spacing: 3) {
                        Text("\(currency)\(Fmt.num(u.price, digits: digits))")
                            .font(.system(size: 14.5, weight: .bold, design: .monospaced)).foregroundStyle(theme.ink)
                        DeltaPill(text: Fmt.signed(u.pct1d, digits: 2, suffix: "%"), direction: u.pct1d >= 0 ? 1 : -1)
                    }
                }
                HStack(spacing: 12) {
                    Text("近20日 \(Fmt.signed(u.chg20d, digits: 1, suffix: "%"))")
                        .font(.system(size: 10.5, design: .monospaced)).foregroundStyle(u.chg20d >= 0 ? theme.upRed : theme.downGreen)
                    Text("近1年 \(Fmt.signed(u.ret1y, digits: 1, suffix: "%"))")
                        .font(.system(size: 10.5, design: .monospaced)).foregroundStyle(u.ret1y >= 0 ? theme.upRed : theme.downGreen)
                    Text("近3年 \(Fmt.signed(u.ret3y, digits: 1, suffix: "%"))")
                        .font(.system(size: 10.5, design: .monospaced)).foregroundStyle(u.ret3y >= 0 ? theme.upRed : theme.downGreen)
                    Spacer()
                    Text("夏普 \(Fmt.num(u.sharpe, digits: 2))").font(.system(size: 10.5, design: .monospaced)).foregroundStyle(theme.inkMuted)
                }
            }.radarCard(padding: 12)
        }.buttonStyle(ScalePressStyle())
    }
}
