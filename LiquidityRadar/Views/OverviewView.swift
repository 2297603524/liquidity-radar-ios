import SwiftUI
import UIKit

/// 观潮 v10.0 总览主页（极简 4 板块 Apple Stocks × 彭博 液态玻璃架构 · 0 杂乱卡片堆砌 · 120Hz 满帧）
struct OverviewView: View {
    @EnvironmentObject private var store: MarketStore
    @EnvironmentObject private var router: AppRouter
    @Environment(\.radarTheme) private var theme
    @Binding var activeSheet: ActiveProSheet?
    @Binding var selectedTab: Int

    @AppStorage("overview.boardTab") private var boardTab: Int = 0 // 0=我的自选, 1=核心宏观, 2=估值洼地
    @State private var watchOfflinePrices: [String: (price: Double, pct: Double)] = [:]
    @State private var latestRegime: AShareMarketRegimeDay? = nil
    @State private var hotDBVersion: String = ""

    var body: some View {
        Group {
            if let d = store.data {
                ScrollView(.vertical, showsIndicators: true) {
                    LazyVStack(alignment: .leading, spacing: 18) {
                        OverviewUpdateBanner()
                        TimelineView(.periodic(from: .now, by: 60)) { _ in marketStatusRow }
                        macroHeroCard(d)
                        OverviewDcaRegimeStrip(snapshot: d, latestRegime: latestRegime)
                        unifiedLaunchpadCard
                        pulseAndNewsCard(d)
                        unifiedMarketBoard(d)
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 4)
                    .padding(.bottom, 120)
                }
                .scrollDismissesKeyboard(.interactively)
                .refreshable {
                    RadarHaptics.light()
                    await store.refreshAll(silent: false)
                }
            } else {
                RadarLoadingSkeletonView(rows: 5, message: "正在初始化观潮全市场终端…")
                    .padding(16)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .background(AmbientCanvasBackground())
        .background(OverviewHotDBObserver(hotDBVersion: $hotDBVersion))
        .navigationTitle("观潮")
        .navigationBarTitleDisplayMode(.large)
        .toolbar {
            RadarToolbarControls()
        }
        .marketTask(id: hotDBVersion) {
            let reg = await Task.detached(priority: .utility) {
                UniverseDB.shared.fetchMarketRegimeHistory(limit: 1).first
            }.value
            guard !Task.isCancelled else { return }
            latestRegime = reg
        }
        .marketTask(id: [hotDBVersion] + store.universalWatchlist.prefix(12).map(\.id)) {
            let nonCatalog = store.universalWatchlist.prefix(12).filter { $0.kind == .stock || $0.kind == .etf || $0.kind == .global }
            guard !nonCatalog.isEmpty else {
                watchOfflinePrices = [:]
                return
            }
            let items = nonCatalog
            let fetched = await Task.detached(priority: .utility) { () -> [String: (price: Double, pct: Double)] in
                let stockKeys = items.filter { $0.kind == .stock }.map { $0.extraCode.isEmpty ? $0.key : $0.extraCode }
                let etfCodes = items.filter { $0.kind == .etf }.map { String(($0.extraCode.isEmpty ? $0.key : $0.extraCode).suffix(6)) }
                let globalSyms = items.filter { $0.kind == .global }.map(\.key)

                let stockSnaps = UniverseDB.shared.fetchBatchCNStockPriceSnapshots(symbolsOrCodes: stockKeys)
                let etfSnaps = UniverseDB.shared.fetchBatchCNFundSnapshots(codes: etfCodes)
                let globalSnaps = UniverseDB.shared.fetchBatchUniverseAssetSnapshots(symbols: globalSyms)

                var out: [String: (price: Double, pct: Double)] = [:]
                for it in items {
                    switch it.kind {
                    case .stock:
                        let key = it.extraCode.isEmpty ? it.key : it.extraCode
                        if let snap = stockSnaps[key] { out[it.id] = snap }
                    case .etf:
                        let code = String((it.extraCode.isEmpty ? it.key : it.extraCode).suffix(6))
                        if let snap = etfSnaps[code] { out[it.id] = snap }
                    case .global:
                        if let snap = globalSnaps[it.key.lowercased()] { out[it.id] = snap }
                    default:
                        break
                    }
                }
                return out
            }.value
            guard !Task.isCancelled else { return }
            watchOfflinePrices = fetched
        }
    }

    // MARK: - 0. 极简一行市场开闭市状态条

    private var marketStatusRow: some View {
        let sessions = MarketSessionStatus.currentSessions()
        let passed = store.channels.filter(\.ok).count
        let syncColor = store.channels.isEmpty ? theme.inkMuted : (passed == 0 ? theme.rawRed : (passed == store.channels.count ? theme.rawGreen : theme.accent))
        let syncLabel = store.channels.isEmpty ? "本地快照" : "可用通道 \(passed) 个，共 \(store.channels.count) 个"
        return HStack(spacing: 0) {
            Button { router.presentSheet(.drillDown(.marketSessions)) } label: {
                HStack(spacing: 10) {
                    ForEach(sessions) { s in
                        HStack(spacing: 4) {
                            Image(systemName: s.isOpen ? "circle.fill" : "circle")
                                .font(.system(size: 6.5, weight: .bold))
                                .foregroundStyle(s.isOpen ? theme.rawGreen : theme.inkMuted)
                            Text(s.name).font(.system(size: 11.5, weight: .semibold)).foregroundStyle(theme.inkSecondary)
                        }
                    }
                }
            }.buttonStyle(.plain)
            .accessibilityLabel(sessions.map { "\($0.name) \($0.statusText)" }.joined(separator: "，"))

            Spacer()

            Button { router.push(.dataHealthCenter) } label: {
                HStack(spacing: 4) {
                    Circle().fill(syncColor).frame(width: 5.5, height: 5.5)
                    Text(store.isSyncing ? "更新中…" : store.lastSyncText)
                        .font(.system(size: 11, weight: .medium, design: .monospaced))
                        .foregroundStyle(theme.inkMuted)
                    Image(systemName: "chevron.right").font(.system(size: 8.5, weight: .semibold)).foregroundStyle(theme.inkMuted)
                }
            }.buttonStyle(.plain)
            .accessibilityLabel("数据状态，\(store.lastSyncText)，\(syncLabel)")
        }
        .padding(.horizontal, 4)
    }

    // MARK: - 1. 极简宏观流动性主卡（0 卡片套娃 · 清晰 3 列数据 + 4 项扁平快捷栏）

    @ViewBuilder
    private func macroHeroCard(_ d: V5Snapshot) -> some View {
        let g = d.liquidityV2.gli, c = d.liquidityV2.cli, fg = d.fearGreed
        let badge = (g.score < 35 && c.score >= 50) ? "外紧内宽 · 结构分化"
            : ((g.score >= 55 && c.score >= 55) ? "全球共振宽松" : "震荡均衡期")
        let headline = (g.score < 35 && c.score >= 50)
            ? "美元利率偏紧，国内宽货币具韧性"
            : ((g.score >= 55 && c.score >= 55) ? "海内外流动性双扩张，风险资产顺风" : "多空交织，聚焦低估分位与景气主线")

        VStack(alignment: .leading, spacing: 14) {
            // 顶栏状态与一句话定性
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Button { router.push(.macroClock(initialRegime: "")) } label: {
                        HStack(spacing: 5) {
                            Circle().fill(theme.accent).frame(width: 6.5, height: 6.5)
                            Text(badge).font(.system(size: 11.5, weight: .bold)).foregroundStyle(theme.accent)
                            Image(systemName: "chevron.right").font(.system(size: 8.5, weight: .bold)).foregroundStyle(theme.accent.opacity(0.7))
                        }
                    }.buttonStyle(.plain)
                    Spacer()
                    Text("净流动 $\(Fmt.num(d.netLiquidity.latest, digits: 2))T")
                        .font(.system(size: 11, weight: .medium, design: .monospaced))
                        .foregroundStyle(theme.inkMuted)
                }
                Text(headline)
                    .font(.headline)
                    .foregroundStyle(theme.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
            }

            // 3 列清爽宏观仪表（无多余边框嵌套）
            HStack(spacing: 0) {
                macroMetricColumn(title: "GLI 全球", score: g.score, tag: g.regime, color: g.score >= 55 ? theme.rawGreen : (g.score < 35 ? theme.rawRed : theme.accent)) {
                    router.switchTabAndPush(.liquidity)
                }
                Divider().overlay(theme.hairline).frame(height: 44)
                macroMetricColumn(title: "CLI 中国", score: c.score, tag: c.regime, color: c.score >= 55 ? theme.rawGreen : (c.score < 35 ? theme.rawRed : theme.blue)) {
                    router.switchTabAndPush(.liquidity)
                }
                Divider().overlay(theme.hairline).frame(height: 44)
                macroMetricColumn(title: "市场恐贪", score: fg.score, tag: fg.label, color: theme.accent) {
                    router.presentSheet(.drillDown(.fearGreed))
                }
            }

            Divider().overlay(theme.hairline)

            // 4 项扁平快捷入口
            HStack(spacing: 0) {
                heroAction("doc.plaintext", "晨报") { router.presentModal(.dailyBrief) }
                heroAction("arrow.left.arrow.right", "对比") { router.presentModal(.compareLab(lhs: "gold", rhs: "realYield")) }
                heroAction("bell.badge", "预警") { router.presentModal(.alertCenter) }
                heroAction("magnifyingglass", "秒搜") { router.presentModal(.globalSearch) }
            }
        }
        .radarCard(padding: 16, highlight: true)
    }

    private func macroMetricColumn(title: String, score: Double, tag: String, color: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Text(title).font(.system(size: 11, weight: .medium)).foregroundStyle(theme.inkMuted)
                Text(Fmt.num(score, digits: 1))
                    .font(.system(size: 21, weight: .bold, design: .monospaced))
                    .monospacedDigit().foregroundStyle(color)
                Text(tag).font(.system(size: 10, weight: .semibold)).foregroundStyle(theme.inkSecondary).lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }.buttonStyle(.plain)
    }

    private func heroAction(_ icon: String, _ title: String, action: @escaping () -> Void) -> some View {
        Button {
            RadarHaptics.light()
            action()
        } label: {
            HStack(spacing: 5) {
                Image(systemName: icon).font(.system(size: 12.5, weight: .semibold)).foregroundStyle(theme.accent)
                Text(title).font(.system(size: 12, weight: .semibold)).foregroundStyle(theme.inkSecondary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 4)
            .contentShape(Rectangle())
        }.buttonStyle(.plain)
    }

    // MARK: - 2. 统一 3×4 极简核心终端图标宫格（固定静态 3×4 排布，避免 LazyVStack 内嵌套 LazyVGrid 引发滚动抖动）

    private var unifiedLaunchpadCard: some View {
        let rows: [[(icon: String, title: String, color: Color, action: () -> Void)]] = [
            [
                ("shield.lefthalf.filled", "国家队持仓", theme.rawRed, { router.push(.nationalTeam(initialTab: 0)) }),
                ("sparkles.rectangle.stack.fill", "A股阿尔法", theme.accent, { router.push(.aShareAlphaCenter(initialTab: 0)) }),
                ("flame.fill", "A股全景", theme.upRed, { router.push(.aSharePanorama(initialTab: 0)) }),
                ("binoculars.fill", "机构深水", theme.purple, { router.push(.aShareDeepHub(initialTab: 0)) })
            ],
            [
                ("briefcase.fill", "持仓账本", theme.rawGreen, { router.push(.portfolioLedger) }),
                ("calendar.badge.clock", "智能定投", theme.teal, { router.push(.dcaSimulator(initialCode: "SH000300")) }),
                ("waveform.path.ecg", "策略回测", theme.orange, { router.push(.strategyBacktest(symbol: "NVDA", name: "英伟达 NVDA")) }),
                ("bolt.horizontal.circle.fill", "金十电报", theme.rawRed, { router.push(.newsWire(initialCat: "全部")) })
            ],
            [
                ("line.3.horizontal.decrease.circle.fill", "全库选股", theme.blue, { router.push(.stockScreener(initialMode: 0, initialPreset: "成交活跃")) }),
                ("globe.asia.australia.fill", "527旗舰", theme.teal, { router.push(.globalFlagships(initialMarket: "ALL")) }),
                ("building.columns.fill", "全球中心", theme.accent, { router.push(.globalDataHub(initialTab: 0)) }),
                ("square.grid.2x2.fill", "投研工坊", theme.inkSecondary, { router.switchTabAndPush(.macro) })
            ]
        ]

        return VStack(spacing: 14) {
            ForEach(0..<rows.count, id: \.self) { rIdx in
                HStack(spacing: 8) {
                    ForEach(0..<rows[rIdx].count, id: \.self) { cIdx in
                        let item = rows[rIdx][cIdx]
                        Button {
                            RadarHaptics.light()
                            item.action()
                        } label: {
                            VStack(spacing: 7) {
                                ZStack {
                                    Circle()
                                        .fill(item.color.opacity(theme.isDark ? 0.16 : 0.11))
                                        .frame(width: 42, height: 42)
                                    Image(systemName: item.icon)
                                        .font(.system(size: 17, weight: .semibold))
                                        .foregroundStyle(item.color)
                                }
                                Text(item.title)
                                    .font(.system(size: 11.5, weight: .semibold))
                                    .foregroundStyle(theme.ink)
                                    .lineLimit(1)
                            }
                            .frame(maxWidth: .infinity)
                            .contentShape(Rectangle())
                        }.buttonStyle(ScalePressStyle())
                    }
                }
            }
        }
        .radarCard(padding: 15)
    }

    // MARK: - 3. 今日盘面宽度 + 7×24 财经电报合一精简卡

    @ViewBuilder
    private func pulseAndNewsCard(_ d: V5Snapshot) -> some View {
        let br = d.capital.breadth, sb = d.capital.southbound
        VStack(alignment: .leading, spacing: 12) {
            // 上半部：A 股实时成交与涨跌宽度
            Button { router.presentSheet(.drillDown(.breadthAndSouthbound)) } label: {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("A 股盘面").font(.system(size: 14, weight: .bold)).foregroundStyle(theme.ink)
                        Spacer()
                        Text("涨 \(br.up) · 跌 \(br.down)").font(.system(size: 11.5, weight: .semibold, design: .monospaced)).foregroundStyle(theme.inkSecondary)
                        Image(systemName: "chevron.right").font(.system(size: 9.5)).foregroundStyle(theme.inkMuted)
                    }
                    Text(br.updated.count == 10 ? "成交参考日 \(br.updated)" : (br.updated.count > 10 ? "快照标记 \(br.updated) · 交易日待核" : "来源日期未提供"))
                        .font(.caption).foregroundStyle(theme.inkSecondary)
                    AnimatedBreadthBar(upRatio: br.upRatio)
                    HStack(spacing: 0) {
                        pulseStat("两市成交", "\(Fmt.num(br.turnoverYi, digits: 0))亿", theme.ink)
                        pulseStat("南向单日", Fmt.signed(sb.netYi, digits: 1, suffix: "亿"), sb.netYi >= 0 ? theme.upRed : theme.downGreen)
                        pulseStat("沪深300 ERP", "\(Fmt.num(d.cnMacro.hs300Erp?.series.last?.value, digits: 2))%", theme.rawGreen)
                    }
                }.contentShape(Rectangle())
            }.buttonStyle(.plain)

            Divider().overlay(theme.hairline)

            if !store.archive.windows.isEmpty || !store.coverageMessage.isEmpty {
                Button { router.push(.stockScreener(initialMode: 0, initialPreset: "成交活跃")) } label: {
                    VStack(alignment: .leading, spacing: 5) {
                        if !store.archive.day.isEmpty {
                            Text("\(store.archive.day) 日线 · \(store.archive.breakoutCount) 只收盘突破前 20 日高点 / \(store.archive.covered) 只可比")
                                .font(.footnote.weight(.medium)).foregroundStyle(theme.ink)
                        }
                        if store.archive.quoteCount > 0 {
                            Text("\(store.archive.sourceDay) 报价样本 \(store.archive.quoteCount) 只 · 涨 \(store.archive.advances) 跌 \(store.archive.declines)")
                                .font(.caption).foregroundStyle(theme.inkSecondary)
                        }
                        if !store.coverageMessage.isEmpty {
                            Text(store.coverageMessage).font(.caption).foregroundStyle(theme.inkSecondary)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                Divider().overlay(theme.hairline)
            }

            // 下半部：隔离订阅 MarketNewsStore 的 7×24 实时电报（仅刷新这 2 行，绝不重绘整页）
            OverviewNewsStrip()
        }
        .radarCard(padding: 15)
    }

    private func pulseStat(_ title: String, _ val: String, _ col: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.system(size: 10.5)).foregroundStyle(theme.inkMuted)
            Text(val).font(.system(size: 14, weight: .bold, design: .monospaced)).monospacedDigit().foregroundStyle(col)
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: - 4. Apple Stocks 风格合一分组行情看板（我的自选 / 核心宏观 / 估值洼地）

    @ViewBuilder
    private func unifiedMarketBoard(_ d: V5Snapshot) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                HStack(spacing: 16) {
                    boardTabButton(0, "我的自选")
                    boardTabButton(1, "核心宏观")
                    boardTabButton(2, "估值洼地")
                }
                Spacer()
                if boardTab == 0 {
                    Button { router.switchTabAndPush(.watchlist) } label: {
                        Text("全部自选 ›").font(.system(size: 12, weight: .semibold)).foregroundStyle(theme.accent)
                    }
                } else if boardTab == 1 {
                    Button { router.push(.globalQuotesBoard(initialRegion: "全部")) } label: {
                        Text("全球 \(d.markets.quotes.count) 盘 ›").font(.system(size: 12, weight: .semibold)).foregroundStyle(theme.accent)
                    }
                } else {
                    Button { router.switchTabAndPush(.macro) } label: {
                        Text("全部\(d.eva.items.count)只 ›").font(.system(size: 12, weight: .semibold)).foregroundStyle(theme.accent)
                    }
                }
            }
            .padding(.horizontal, 4)

            VStack(spacing: 0) {
                if boardTab == 0 {
                    let allWatched = Array(store.universalWatchlist.prefix(12))
                    if allWatched.isEmpty {
                        Button { router.switchTabAndPush(.watchlist) } label: {
                            HStack {
                                Image(systemName: "star.circle").foregroundStyle(theme.accent)
                                Text("暂无自选，点击添加 A股 / ETF / 估值 / 宏观标的").font(.system(size: 13)).foregroundStyle(theme.inkSecondary)
                                Spacer()
                            }.padding(16)
                        }.buttonStyle(.plain)
                    } else {
                        ForEach(Array(allWatched.enumerated()), id: \.element.id) { idx, item in
                            if item.kind == .catalog, let asset = store.asset(for: item.key) {
                                appleStockRow(asset: asset)
                            } else {
                                overviewUniversalWatchRow(item: item, snapshot: d)
                            }
                            if idx < allWatched.count - 1 { Divider().overlay(theme.hairline).padding(.leading, 16) }
                        }
                    }
                } else if boardTab == 1 {
                    let coreIds = ["gold", "realYield", "hs300Erp", "netLiq", "dxy", "usdcnh", "nasdaq", "btc"]
                    let assets = coreIds.compactMap { store.asset(for: $0) }
                    ForEach(Array(assets.enumerated()), id: \.element.id) { idx, asset in
                        appleStockRow(asset: asset)
                        if idx < assets.count - 1 { Divider().overlay(theme.hairline).padding(.leading, 16) }
                    }
                } else {
                    let ranked = Array(ValuationDCAEngine.analyzeAll(eva: d.eva, snapshot: d)
                        .filter { !$0.hasPeDistortion }
                        .sorted { $0.temperature < $1.temperature }
                        .prefix(8))
                    ForEach(Array(ranked.enumerated()), id: \.element.item.code) { idx, rep in
                        let item = rep.item
                        let col = rep.stage.tone > 0 ? theme.rawGreen : (rep.stage.tone < 0 ? theme.rawRed : theme.accent)
                        Button { router.push(.valuationDetail(code: item.code)) } label: {
                            HStack(spacing: 10) {
                                VStack(alignment: .leading, spacing: 2.5) {
                                    HStack(spacing: 6) {
                                        Text(item.name).font(.system(size: 14.5, weight: .semibold)).foregroundStyle(theme.ink)
                                        Text(rep.profile.category.rawValue)
                                            .font(.system(size: 9.5, weight: .semibold)).foregroundStyle(theme.inkMuted)
                                            .padding(.horizontal, 5).padding(.vertical, 1.5)
                                            .background(Capsule().fill(theme.cardSecondary))
                                    }
                                    Text("PE \(Fmt.num(item.pe, digits: 1)) · 息 \(Fmt.num(item.div, digits: 2))% · 年化约 \(Fmt.num(rep.bogle.totalExpectedPct, digits: 1))%")
                                        .font(.system(size: 11, design: .monospaced)).foregroundStyle(theme.inkMuted)
                                }
                                Spacer()
                                VStack(alignment: .trailing, spacing: 2.5) {
                                    Text("温度 \(Fmt.num(rep.temperature, digits: 0))°")
                                        .font(.system(size: 13.5, weight: .bold, design: .monospaced))
                                        .foregroundStyle(col)
                                    Text("\(Fmt.num(rep.baseMultiplier, digits: 1))× \(rep.stage.title)")
                                        .font(.system(size: 10.5, weight: .semibold)).foregroundStyle(theme.inkMuted)
                                }
                            }
                            .padding(.horizontal, 16).padding(.vertical, 12)
                            .contentShape(Rectangle())
                        }.buttonStyle(.plain)
                        if idx < ranked.count - 1 { Divider().overlay(theme.hairline).padding(.leading, 16) }
                    }
                }
            }
            .radarCard(padding: 0)
        }
    }

    @ViewBuilder
    private func overviewUniversalWatchRow(item: UniversalWatchItem, snapshot: V5Snapshot) -> some View {
        let live = store.liveQuote(for: item.key)
        let off = watchOfflinePrices[item.id]
        let px = live?.price ?? off?.price ?? 0
        let pct = live?.pct ?? off?.pct ?? 0
        Button {
            switch item.kind {
            case .valuation:
                router.push(.valuationDetail(code: item.key))
            case .sector:
                router.push(.sectorDetail(code: item.extraCode, name: item.title, isConcept: item.isConcept))
            default:
                router.push(.universeStockDetail(
                    symbol: item.key, title: item.title,
                    subtitle: item.subtitle.isEmpty ? item.kind.rawValue : item.subtitle,
                    market: item.market, currency: item.currency, price: px, pct: pct
                ))
            }
        } label: {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2.5) {
                    HStack(spacing: 5) {
                        Text(item.kind.shortLabel)
                            .font(.system(size: 9.5, weight: .bold))
                            .foregroundStyle(theme.accent)
                            .padding(.horizontal, 5).padding(.vertical, 1.5)
                            .background(Capsule().fill(theme.accent.opacity(0.14)))
                        Text(item.title).font(.system(size: 14.5, weight: .semibold)).foregroundStyle(theme.ink).lineLimit(1)
                    }
                    Text((live.map { $0.shanghaiDay + " · " } ?? (off != nil ? "离线 · " : "")) + (item.subtitle.isEmpty ? item.key : item.subtitle))
                        .font(.system(size: 11)).foregroundStyle(theme.inkMuted).lineLimit(1)
                }
                Spacer(minLength: 4)
                if item.kind == .valuation, let eva = snapshot.eva.items.first(where: { $0.code == item.key }) {
                    let rep = ValuationDCAEngine.analyze(item: eva, snapshot: snapshot)
                    let col = rep.stage.tone > 0 ? theme.rawGreen : (rep.stage.tone < 0 ? theme.rawRed : theme.accent)
                    VStack(alignment: .trailing, spacing: 2.5) {
                        Text("\(Fmt.num(rep.temperature, digits: 0))°")
                            .font(.system(size: 14, weight: .bold, design: .monospaced)).foregroundStyle(col)
                        Text(rep.baseMultiplier <= 0.01 ? "止盈" : "\(Fmt.num(rep.baseMultiplier, digits: 1))× \(rep.stage.title)")
                            .font(.system(size: 10.5, weight: .semibold)).foregroundStyle(theme.inkMuted)
                    }
                } else {
                    let dir = pct > 0 ? 1 : (pct < 0 ? -1 : 0)
                    VStack(alignment: .trailing, spacing: 3) {
                        Text(px > 0 ? "\(item.currency)\(Fmt.num(px, digits: item.kind == .etf ? 3 : 2))" : "—")
                            .font(.system(size: 14, weight: .bold, design: .monospaced))
                            .monospacedDigit().foregroundStyle(theme.ink)
                        DeltaPill(text: px > 0 ? Fmt.signed(pct, digits: 2, suffix: "%") : "点击看盘", direction: px > 0 ? dir : 0)
                    }
                    .frame(minWidth: 82, alignment: .trailing)
                }
            }
            .padding(.horizontal, 16).padding(.vertical, 11.5)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func boardTabButton(_ idx: Int, _ title: String) -> some View {
        let active = boardTab == idx
        return Button {
            RadarHaptics.selection()
            boardTab = idx
        } label: {
            VStack(spacing: 4) {
                Text(title)
                    .font(.system(size: active ? 15.5 : 14.5, weight: active ? .bold : .medium))
                    .foregroundStyle(active ? theme.ink : theme.inkMuted)
                Capsule()
                    .fill(active ? theme.accent : Color.clear)
                    .frame(width: 22, height: 2.5)
            }
        }.buttonStyle(.plain)
    }

    private func appleStockRow(asset: AssetDestination) -> some View {
        let s = store.series(for: asset.id)
        let pct = asset.unit == "%" ? s.dayDelta : s.dayPct
        let dir = (pct ?? 0) > 0 ? 1 : ((pct ?? 0) < 0 ? -1 : 0)
        let col = theme.semanticColor(asset.accentHex)
        return Button { router.push(.assetDetail(id: asset.id)) } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2.5) {
                    Text(asset.title).font(.system(size: 14.5, weight: .semibold)).foregroundStyle(theme.ink).lineLimit(1)
                    Text((s.last?.dateStr ?? "暂无数据") + " · " + asset.subtitle)
                        .font(.system(size: 11)).foregroundStyle(theme.inkMuted).lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                SparklineChart(points: s, color: col)
                    .equatable()
                    .frame(width: 56, height: 24)

                VStack(alignment: .trailing, spacing: 3) {
                    Text(Fmt.num(s.last?.value, digits: asset.digits) + asset.unit)
                        .font(.system(size: 14, weight: .bold, design: .monospaced))
                        .monospacedDigit().foregroundStyle(theme.ink)
                    DeltaPill(
                        text: asset.unit == "%" ? Fmt.signed(s.dayDelta.map { $0 * 100 }, digits: 1, suffix: " bp") : (pct.map { Fmt.signed($0, digits: 2, suffix: "%") } ?? "—"),
                        direction: dir
                    )
                }
                .frame(minWidth: 82, alignment: .trailing)
            }
            .padding(.horizontal, 16).padding(.vertical, 11.5)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu {
            if store.isWatched(asset.id) {
                Button(role: .destructive) {
                    RadarHaptics.medium()
                    store.toggleWatchlist(asset.id)
                } label: {
                    Label("取消自选", systemImage: "star.slash.fill")
                }
            } else {
                Button {
                    RadarHaptics.light()
                    store.toggleWatchlist(asset.id)
                } label: {
                    Label("加入自选", systemImage: "star.fill")
                }
            }
            Button {
                RadarHaptics.light()
                router.presentSheet(.createAlert(assetId: asset.id))
            } label: {
                Label("设价格预警", systemImage: "bell.badge.fill")
            }
            Button {
                router.push(.assetDetail(id: asset.id))
            } label: {
                Label("查看全历史K线", systemImage: "chart.xyaxis.line")
            }
        }
    }
}

struct SectionHeaderRow: View {
    @Environment(\.radarTheme) private var theme
    let title: String
    var trailing: String = ""

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).font(.system(size: 16.5, weight: .bold)).foregroundStyle(theme.ink)
            Spacer()
            if !trailing.isEmpty {
                Text(trailing).font(.system(size: 11.5, weight: .medium)).foregroundStyle(theme.inkMuted)
            }
        }.padding(.horizontal, 2)
    }
}

// MARK: - 总览隔离微子视图（避免后台版本检查 / 快讯拉取 / 定投计划更新触发整页重绘）

private struct OverviewUpdateBanner: View {
    @EnvironmentObject private var updater: AppUpdateManager
    @EnvironmentObject private var router: AppRouter
    @Environment(\.radarTheme) private var theme

    var body: some View {
        if updater.shouldShowOverviewBanner, let rel = updater.latestRelease {
            HStack(spacing: 10) {
                Image(systemName: "sparkles").font(.system(size: 15, weight: .bold)).foregroundStyle(theme.accent)
                VStack(alignment: .leading, spacing: 2) {
                    Text("发现新版本 v\(rel.version)").font(.system(size: 13.5, weight: .bold)).foregroundStyle(theme.ink)
                    Text("全能签软件源一键覆盖升级，保留全部自选与持仓").font(.system(size: 11)).foregroundStyle(theme.inkMuted).lineLimit(1)
                }
                Spacer(minLength: 4)
                Button("更新") { router.presentSheet(.updateCenter) }
                    .font(.system(size: 12, weight: .bold)).foregroundStyle(theme.onAccent)
                    .padding(.horizontal, 11).padding(.vertical, 6)
                    .background(Capsule().fill(theme.accent))
                Button { updater.bannerDismissedVersion = rel.version } label: {
                    Image(systemName: "xmark").font(.system(size: 11, weight: .bold)).foregroundStyle(theme.inkMuted).frame(width: 24, height: 24)
                }
            }
            .radarCard(padding: 13, highlight: true)
        }
    }
}

private struct OverviewHotDBObserver: View {
    @EnvironmentObject private var updater: AppUpdateManager
    @Binding var hotDBVersion: String

    var body: some View {
        Color.clear
            .frame(width: 0, height: 0)
            .allowsHitTesting(false)
            .onChange(of: updater.hotDBSuccessMessage) { msg in
                let next = msg ?? ""
                if hotDBVersion != next { hotDBVersion = next }
            }
    }
}

private struct OverviewDcaRegimeStrip: View {
    @EnvironmentObject private var router: AppRouter
    @Environment(\.radarTheme) private var theme
    @ObservedObject private var dcaStore = DCAPlanStore.shared
    let snapshot: V5Snapshot
    let latestRegime: AShareMarketRegimeDay?

    var body: some View {
        let outflow = dcaStore.computeThisPeriodOutflow(eva: snapshot.eva, snapshot: snapshot)
        let breadth = latestRegime?.pctAboveMa20
        let regimeTag = latestRegime?.regimeTag ?? "宽度载入"
        let breadthCol: Color = {
            guard let b = breadth else { return theme.inkMuted }
            if b <= 20 { return theme.rawGreen }
            if b >= 75 { return theme.rawRed }
            return theme.accent
        }()

        HStack(spacing: 8) {
            Button {
                RadarHaptics.light()
                router.push(.aShareDeepHub(initialTab: 0))
            } label: {
                HStack(spacing: 6) {
                    Circle().fill(breadthCol).frame(width: 6.5, height: 6.5)
                    VStack(alignment: .leading, spacing: 1.5) {
                        Text("全A站上MA20").font(.system(size: 9.5, weight: .semibold)).foregroundStyle(theme.inkMuted)
                        HStack(spacing: 4) {
                            Text(breadth.map { "\(Fmt.num($0, digits: 1))%" } ?? "—")
                                .font(.system(size: 13, weight: .heavy, design: .monospaced)).foregroundStyle(breadthCol)
                            Text(regimeTag).font(.system(size: 9.5, weight: .bold)).foregroundStyle(theme.inkSecondary).lineLimit(1)
                        }
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right").font(.system(size: 8.5, weight: .bold)).foregroundStyle(theme.inkMuted)
                }
                .padding(.horizontal, 11).padding(.vertical, 9)
                .radarCard(padding: 0)
            }.buttonStyle(.plain)

            Button {
                RadarHaptics.light()
                if let firstCode = outflow.items.first?.plan.code {
                    router.push(.dcaSimulator(initialCode: firstCode))
                } else {
                    router.push(.dcaSimulator(initialCode: "SH000300"))
                }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "calendar.badge.checkmark")
                        .font(.system(size: 12, weight: .bold)).foregroundStyle(theme.teal)
                    VStack(alignment: .leading, spacing: 1.5) {
                        Text(outflow.items.isEmpty ? "智能指数定投" : "本期定投(\(outflow.items.count)项)")
                            .font(.system(size: 9.5, weight: .semibold)).foregroundStyle(theme.inkMuted)
                        Text(outflow.items.isEmpty ? "7策略 · 组合精测" : "¥\(Fmt.num(outflow.totalSuggested, digits: 0))")
                            .font(.system(size: 13, weight: .heavy, design: .monospaced))
                            .foregroundStyle(outflow.items.isEmpty ? theme.teal : theme.ink)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right").font(.system(size: 8.5, weight: .bold)).foregroundStyle(theme.inkMuted)
                }
                .padding(.horizontal, 11).padding(.vertical, 9)
                .radarCard(padding: 0)
            }.buttonStyle(.plain)
        }
    }
}

private struct OverviewNewsStrip: View {
    @EnvironmentObject private var newsStore: MarketNewsStore
    @EnvironmentObject private var router: AppRouter
    @Environment(\.radarTheme) private var theme

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                HStack(spacing: 5) {
                    Circle().fill(theme.rawRed).frame(width: 6, height: 6)
                    Text("7×24 快讯").font(.system(size: 12.5, weight: .bold)).foregroundStyle(theme.ink)
                }
                Spacer()
                Button { router.push(.newsWire(initialCat: "全部")) } label: {
                    Text("全部电报 ›").font(.system(size: 11.5, weight: .semibold)).foregroundStyle(theme.accent)
                }
            }
            if newsStore.newsItems.isEmpty {
                Button { router.push(.newsWire(initialCat: "全部")) } label: {
                    Text(newsStore.isLoadingNews ? "正在直连全球财经电报流…" : "点此查看最新宏观与市场电报")
                        .font(.system(size: 12.5)).foregroundStyle(theme.inkMuted).lineLimit(1)
                }.buttonStyle(.plain)
            } else {
                ForEach(Array(newsStore.newsItems.prefix(2))) { item in
                    Button { router.presentSheet(.newsDetail(item)) } label: {
                        HStack(spacing: 8) {
                            Text(String(item.time.suffix(8).prefix(5)))
                                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                                .foregroundStyle(item.important ? theme.rawRed : theme.inkMuted)
                            Text(item.title)
                                .font(.system(size: 12.5, weight: item.important ? .semibold : .regular))
                                .foregroundStyle(theme.ink)
                                .lineLimit(1)
                            Spacer(minLength: 0)
                        }.contentShape(Rectangle())
                    }.buttonStyle(.plain)
                }
            }
        }
    }
}

struct ProgressBarSlim: View {
    @Environment(\.radarTheme) private var theme
    let ratio: Double
    let color: Color

    private var clamped: Double { min(max(ratio, 0), 1) }

    var body: some View {
        ZStack(alignment: .leading) {
            Capsule().fill(theme.hairline)
            Capsule()
                .fill(
                    LinearGradient(
                        colors: [color.opacity(0.76), color],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                )
                .scaleEffect(x: max(0.02, clamped), y: 1, anchor: .leading)
        }
        .clipShape(Capsule())
    }
}
