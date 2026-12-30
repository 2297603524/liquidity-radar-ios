import SwiftUI
import UIKit

/// 观潮 v9.1 A 股全市场全景指挥中心（100% 液态玻璃 + 7 大机构子模块 + 任意个股直达 6 维 F10 深度页）
/// 0=涨停梯队/炸板/跌停, 1=两融资金榜, 2=业绩预告掘金, 3=筹码集中榜, 4=分红派息, 5=限售解禁避雷, 6=新股IPO日历
struct ASharePanoramaView: View {
    @EnvironmentObject private var store: MarketStore
    @EnvironmentObject private var router: AppRouter
    @Environment(\.radarTheme) private var theme

    var initialTab: Int = 0
    var hidesDock: Bool = true

    @State private var tab: Int = 0
    @State private var didInit: Bool = false
    @State private var query: String = ""

    // 子筛选状态
    @State private var ztMode: Int = 0       // 0=涨停池, 1=炸板池, 2=跌停池
    @State private var marginByBal: Bool = false
    @State private var forecastFilter: String = "全部"
    @State private var holderConcOnly: Bool = true

    // 7 大全市场榜单实时直连状态（后台异步先载入离线 SQLite，再无缝刷新最新，0 主线程查库）
    @State private var liveZT: [AShareZTPoolItem] = []
    @State private var liveZB: [AShareZTPoolItem] = []
    @State private var liveDT: [AShareZTPoolItem] = []
    @State private var liveMarginNet: [AShareMarginItem] = []
    @State private var liveMarginBal: [AShareMarginItem] = []
    @State private var liveForecast: [AShareEarningsForecastItem] = []
    @State private var liveHolderConc: [AShareHolderChgItem] = []
    @State private var liveHolderDisp: [AShareHolderChgItem] = []
    @State private var liveDividends: [AShareDividendItem] = []
    @State private var liveUnlock: [AShareUnlockItem] = []
    @State private var liveIPO: [AShareIPOItem] = []
    @State private var loadedOfflineTabs: Set<Int> = []
    @State private var isRefreshing: Bool = false
    @State private var boardRevision = -1
    @State private var requestID = 0
    @State private var sourceLabel = ""

    private let tabs: [(Int, String, String)] = [
        (0, "涨停梯队", "flame.fill"),
        (1, "两融资金", "bolt.fill"),
        (2, "业绩预告", "chart.line.uptrend.xyaxis"),
        (3, "筹码集中", "person.3.fill"),
        (4, "分红派息", "yensign.circle.fill"),
        (5, "限售解禁", "lock.open.trianglebadge.exclamationmark.fill"),
        (6, "新股IPO", "sparkles")
    ]

    private var qLow: String { query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }

    private var ztItems: [AShareZTPoolItem] { liveZT }
    private var zbItems: [AShareZTPoolItem] { liveZB }
    private var dtItems: [AShareZTPoolItem] { liveDT }

    var body: some View {
        ScrollView(.vertical, showsIndicators: true) {
            VStack(alignment: .leading, spacing: 13) {
                topTabStrip
                searchActionBar
                if !sourceLabel.isEmpty {
                    Text(sourceLabel).font(.caption).foregroundStyle(theme.inkSecondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                activeTabBody
            }
            .padding(.horizontal, 16)
            .padding(.top, 10)
            .padding(.bottom, hidesDock ? 36 : 98)
        }
        .refreshable { await refreshCurrentTab(force: true) }
        .background(AmbientCanvasBackground())
        .navigationTitle("A 股全市场全景")
        .navigationBarTitleDisplayMode(.large)
        .hidesFloatingDock(hidesDock)
        .onAppear {
            if !didInit { didInit = true; tab = initialTab }
        }
        .marketTask(id: tab) {
            if boardRevision != store.dataRevision {
                boardRevision = store.dataRevision
                loadedOfflineTabs.removeAll()
            }
            let target = tab
            sourceLabel = ""
            await loadOfflineForTab(target)
            guard !Task.isCancelled, target == tab else { return }
            await refreshCurrentTab(force: false)
        }
    }

    private var topTabStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 7) {
                ForEach(tabs, id: \.0) { item in
                    panoramaTabChip(idx: item.0, title: item.1, icon: item.2)
                }
            }
        }
    }

    private func panoramaTabChip(idx: Int, title: String, icon: String) -> some View {
        let active = tab == idx
        let bg: Color = active ? theme.accent : theme.cardSecondary
        return Button {
            RadarHaptics.selection()
            tab = idx
        } label: {
            HStack(spacing: 5) {
                Image(systemName: icon).font(.system(size: 11.5, weight: .bold))
                Text(title).font(.system(size: 12.5, weight: .bold))
            }
            .foregroundStyle(active ? theme.onAccent : theme.inkSecondary)
            .padding(.horizontal, 12).padding(.vertical, 8)
            .background(
                Capsule().fill(bg)
                    .overlay(Capsule().strokeBorder(theme.glassRimHighlight.opacity(active ? 0.55 : 0.25), lineWidth: 0.7))
            )
        }.buttonStyle(.plain)
    }

    private var searchActionBar: some View {
        HStack(spacing: 8) {
            HStack(spacing: 7) {
                Image(systemName: "magnifyingglass").font(.system(size: 13)).foregroundStyle(theme.inkMuted)
                TextField("搜索股票名称、6位代码或行业…", text: $query)
                    .font(.system(size: 13)).foregroundStyle(theme.ink).autocorrectionDisabled()
                if !query.isEmpty {
                    Button { query = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(theme.inkMuted) }
                }
            }
            .padding(.horizontal, 11).padding(.vertical, 9)
            .liquidGlassInset(cornerRadius: 13)

            Button {
                RadarHaptics.light()
                Task { await refreshCurrentTab(force: true) }
            } label: {
                if isRefreshing {
                    SyncSpinRing(size: 15).frame(width: 36, height: 36).liquidGlassBubble(highlighted: true)
                } else {
                    Image(systemName: "arrow.clockwise").font(.system(size: 13.5, weight: .bold)).foregroundStyle(theme.accent)
                        .frame(width: 36, height: 36).liquidGlassBubble()
                }
            }.buttonStyle(ScalePressStyle())
        }
    }

    @ViewBuilder
    private var activeTabBody: some View {
        switch tab {
        case 0: ztPoolSection
        case 1: marginSection
        case 2: forecastSection
        case 3: holderChgSection
        case 4: dividendSection
        case 5: unlockSection
        default: ipoSection
        }
    }

    private func openStock(symbol: String, code: String, name: String, subtitle: String, price: Double, pct: Double) {
        router.push(.universeStockDetail(
            symbol: symbol, title: name, subtitle: subtitle,
            market: "CN", currency: "¥", price: price, pct: pct
        ))
    }

    private func loadOfflineForTab(_ targetTab: Int) async {
        guard !loadedOfflineTabs.contains(targetTab) else { return }
        switch targetTab {
        case 0:
            let pack = await Task.detached(priority: .userInitiated) {
                (UniverseDB.shared.fetchAShareZTPool(poolType: "ZT"),
                 UniverseDB.shared.fetchAShareZTPool(poolType: "ZB"),
                 UniverseDB.shared.fetchAShareZTPool(poolType: "DT"))
            }.value
            if !Task.isCancelled, !pack.0.isEmpty, (pack.0.map(\.tradeDate).max() ?? "") > (liveZT.map(\.tradeDate).max() ?? "") || liveZT.isEmpty { liveZT = pack.0 }
            if !Task.isCancelled, !pack.1.isEmpty, (pack.1.map(\.tradeDate).max() ?? "") > (liveZB.map(\.tradeDate).max() ?? "") || liveZB.isEmpty { liveZB = pack.1 }
            if !Task.isCancelled, !pack.2.isEmpty, (pack.2.map(\.tradeDate).max() ?? "") > (liveDT.map(\.tradeDate).max() ?? "") || liveDT.isEmpty { liveDT = pack.2 }
        case 1:
            let pack = await Task.detached(priority: .userInitiated) {
                (UniverseDB.shared.fetchAShareMarginTop(byBalance: false),
                 UniverseDB.shared.fetchAShareMarginTop(byBalance: true))
            }.value
            if !Task.isCancelled, !pack.0.isEmpty, (pack.0.map(\.tradeDate).max() ?? "") > (liveMarginNet.map(\.tradeDate).max() ?? "") || liveMarginNet.isEmpty { liveMarginNet = pack.0 }
            if !Task.isCancelled, !pack.1.isEmpty, (pack.1.map(\.tradeDate).max() ?? "") > (liveMarginBal.map(\.tradeDate).max() ?? "") || liveMarginBal.isEmpty { liveMarginBal = pack.1 }
        case 2:
            let rows = await Task.detached(priority: .userInitiated) { UniverseDB.shared.fetchAShareEarningsForecast() }.value
            if !Task.isCancelled, !rows.isEmpty, (rows.map(\.noticeDate).max() ?? "") > (liveForecast.map(\.noticeDate).max() ?? "") || liveForecast.isEmpty { liveForecast = rows }
        case 3:
            let pack = await Task.detached(priority: .userInitiated) {
                (UniverseDB.shared.fetchAShareHolderChg(concentratedOnly: true),
                 UniverseDB.shared.fetchAShareHolderChg(concentratedOnly: false))
            }.value
            if !Task.isCancelled, !pack.0.isEmpty, (pack.0.map(\.endDate).max() ?? "") > (liveHolderConc.map(\.endDate).max() ?? "") || liveHolderConc.isEmpty { liveHolderConc = pack.0 }
            if !Task.isCancelled, !pack.1.isEmpty, (pack.1.map(\.endDate).max() ?? "") > (liveHolderDisp.map(\.endDate).max() ?? "") || liveHolderDisp.isEmpty { liveHolderDisp = pack.1 }
        case 4:
            let rows = await Task.detached(priority: .userInitiated) { UniverseDB.shared.fetchAShareDividends() }.value
            if !Task.isCancelled, !rows.isEmpty, (rows.map(\.reportDate).max() ?? "") > (liveDividends.map(\.reportDate).max() ?? "") || liveDividends.isEmpty { liveDividends = rows }
        case 5:
            let rows = await Task.detached(priority: .userInitiated) { UniverseDB.shared.fetchAShareUnlock() }.value
            if liveUnlock.isEmpty { liveUnlock = rows }
        default:
            let rows = await Task.detached(priority: .userInitiated) { UniverseDB.shared.fetchAShareIPO() }.value
            if liveIPO.isEmpty { liveIPO = rows }
        }
        if !Task.isCancelled { loadedOfflineTabs.insert(targetTab) }
    }

    private func refreshCurrentTab(force: Bool) async {
        requestID &+= 1
        let ticket = requestID, target = tab, index = tab + 0
        isRefreshing = true
        defer { if requestID == ticket { isRefreshing = false } }
        let board: AShareBoard
        if !force, let existing = store.boards[index], !existing.cached, existing.received, existing.fetchedAt.timeIntervalSinceNow > -120 {
            board = existing
        } else {
            board = await store.requestBoard(index)
        }
        guard !Task.isCancelled, target == tab, ticket == requestID else { return }
        var applied = false
        var asOf = ""
        switch target {
        case 0:
            let dayZT = board.rowsZT.map(\.tradeDate).max() ?? ""
            if !board.rowsZT.isEmpty, dayZT >= (liveZT.map(\.tradeDate).max() ?? ""), dayZT <= FastDateFmt.ymdShanghai() {
                liveZT = board.rowsZT
                applied = true
            }
            asOf = max(asOf, liveZT.map(\.tradeDate).max() ?? "")
            let dayZB = board.rowsZB.map(\.tradeDate).max() ?? ""
            if !board.rowsZB.isEmpty, dayZB >= (liveZB.map(\.tradeDate).max() ?? ""), dayZB <= FastDateFmt.ymdShanghai() {
                liveZB = board.rowsZB
                applied = true
            }
            asOf = max(asOf, liveZB.map(\.tradeDate).max() ?? "")
            let dayDT = board.rowsDT.map(\.tradeDate).max() ?? ""
            if !board.rowsDT.isEmpty, dayDT >= (liveDT.map(\.tradeDate).max() ?? ""), dayDT <= FastDateFmt.ymdShanghai() {
                liveDT = board.rowsDT
                applied = true
            }
            asOf = max(asOf, liveDT.map(\.tradeDate).max() ?? "")
        case 1:
            let dayMarginNet = board.rowsMarginNet.map(\.tradeDate).max() ?? ""
            if !board.rowsMarginNet.isEmpty, dayMarginNet >= (liveMarginNet.map(\.tradeDate).max() ?? ""), dayMarginNet <= FastDateFmt.ymdShanghai() {
                liveMarginNet = board.rowsMarginNet
                applied = true
            }
            asOf = max(asOf, liveMarginNet.map(\.tradeDate).max() ?? "")
            let dayMarginBal = board.rowsMarginBal.map(\.tradeDate).max() ?? ""
            if !board.rowsMarginBal.isEmpty, dayMarginBal >= (liveMarginBal.map(\.tradeDate).max() ?? ""), dayMarginBal <= FastDateFmt.ymdShanghai() {
                liveMarginBal = board.rowsMarginBal
                applied = true
            }
            asOf = max(asOf, liveMarginBal.map(\.tradeDate).max() ?? "")
        case 2:
            let dayForecast = board.rowsForecast.map(\.noticeDate).max() ?? ""
            if !board.rowsForecast.isEmpty, dayForecast >= (liveForecast.map(\.noticeDate).max() ?? ""), dayForecast <= FastDateFmt.ymdShanghai() {
                liveForecast = board.rowsForecast
                applied = true
            }
            asOf = max(asOf, liveForecast.map(\.noticeDate).max() ?? "")
        case 3:
            let dayHolderConc = board.rowsHolderConc.map(\.endDate).max() ?? ""
            if !board.rowsHolderConc.isEmpty, dayHolderConc >= (liveHolderConc.map(\.endDate).max() ?? ""), dayHolderConc <= FastDateFmt.ymdShanghai() {
                liveHolderConc = board.rowsHolderConc
                applied = true
            }
            asOf = max(asOf, liveHolderConc.map(\.endDate).max() ?? "")
            let dayHolderDisp = board.rowsHolderDisp.map(\.endDate).max() ?? ""
            if !board.rowsHolderDisp.isEmpty, dayHolderDisp >= (liveHolderDisp.map(\.endDate).max() ?? ""), dayHolderDisp <= FastDateFmt.ymdShanghai() {
                liveHolderDisp = board.rowsHolderDisp
                applied = true
            }
            asOf = max(asOf, liveHolderDisp.map(\.endDate).max() ?? "")
        case 4:
            let dayDividends = board.rowsDividends.map(\.reportDate).max() ?? ""
            if !board.rowsDividends.isEmpty, dayDividends >= (liveDividends.map(\.reportDate).max() ?? ""), dayDividends <= FastDateFmt.ymdShanghai() {
                liveDividends = board.rowsDividends
                applied = true
            }
            asOf = max(asOf, liveDividends.map(\.reportDate).max() ?? "")
        case 5:
            if !board.rowsUnlock.isEmpty {
                liveUnlock = board.rowsUnlock
                applied = true
            }
        case 6:
            if !board.rowsIPO.isEmpty {
                liveIPO = board.rowsIPO
                applied = true
            }
        default: break
        }
        let stamp = FastDateFmt.ymdHmsShanghai(board.fetchedAt)
        sourceLabel = applied ? (board.cached ? "缓存 · 上次抓取 \(stamp)" : "抓取 \(stamp)") : "未取得更新 · 保留已有数据"
        if board.partial == true { sourceLabel = "部分数据保留较新缓存" }
        if !asOf.isEmpty { sourceLabel += " · 最近记录 \(asOf)" }
        if force { store.showToast(sourceLabel) }
    }

    // MARK: - 0. 涨停连板天梯 / 炸板池 / 跌停池

    @ViewBuilder
    private var ztPoolSection: some View {
        let ztCnt = ztItems.count
        let zbCnt = zbItems.count
        let dtCnt = dtItems.count
        let sealRate = (ztCnt + zbCnt) > 0 ? (Double(ztCnt) / Double(ztCnt + zbCnt) * 100.0) : 0
        let maxBoard = ztItems.map(\.lbc).max() ?? 1

        HStack(spacing: 8) {
            miniMetricCard("涨停家数", "\(ztCnt)", theme.upRed)
            miniMetricCard("封板率", "\(Fmt.num(sealRate, digits: 0))%", sealRate >= 65 ? theme.upRed : theme.orange)
            miniMetricCard("最高连板", "\(maxBoard)板", theme.accent)
            miniMetricCard("跌停家数", "\(dtCnt)", theme.downGreen)
        }

        FluidSegmentedBar(options: [(0, "涨停天梯 (\(ztCnt))"), (1, "炸板池 (\(zbCnt))"), (2, "跌停池 (\(dtCnt))")], selection: $ztMode)

        let rawList = ztMode == 0 ? ztItems : (ztMode == 1 ? zbItems : dtItems)
        let list = qLow.isEmpty ? rawList : rawList.filter { $0.name.lowercased().contains(qLow) || $0.code.contains(qLow) || $0.industry.lowercased().contains(qLow) }

        if list.isEmpty {
            RadarEmptyStateView(icon: "flame", title: "暂无匹配标的", message: "可清空搜索词或点击右上角刷新最新涨跌停数据。", primaryTitle: "清空搜索") { query = "" }
        } else {
            LazyVStack(spacing: 9) {
                ForEach(list) { item in
                    let badgeCol = ztMode == 0 ? theme.upRed : (ztMode == 1 ? theme.orange : theme.downGreen)
                    Button {
                        openStock(symbol: item.symbol, code: item.code, name: item.name,
                                  subtitle: "A股 \(item.code) · \(item.industry) · \(item.tradeDate)", price: item.price, pct: item.chgPct)
                    } label: {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text(item.name).font(.system(size: 14.5, weight: .bold)).foregroundStyle(theme.ink)
                                Text(item.code).font(.system(size: 11, design: .monospaced)).foregroundStyle(theme.inkMuted)
                                if ztMode == 0 && item.lbc >= 2 {
                                    Text("\(item.lbc)连板").font(.system(size: 10, weight: .heavy)).foregroundStyle(theme.onAccent)
                                        .padding(.horizontal, 6.5).padding(.vertical, 2).background(Capsule().fill(theme.upRed))
                                } else if !item.statText.isEmpty && ztMode == 0 {
                                    Text(item.statText).font(.system(size: 10, weight: .bold)).foregroundStyle(badgeCol)
                                        .padding(.horizontal, 6).padding(.vertical, 2).background(Capsule().fill(badgeCol.opacity(0.16)))
                                }
                                if !item.industry.isEmpty {
                                    Text(item.industry).font(.system(size: 10, weight: .semibold)).foregroundStyle(theme.inkSecondary)
                                        .padding(.horizontal, 6).padding(.vertical, 2).background(Capsule().fill(theme.cardSecondary))
                                }
                                Spacer()
                                Text("¥\(Fmt.num(item.price, digits: 2))").font(.system(size: 14, weight: .bold, design: .monospaced)).foregroundStyle(theme.ink)
                                DeltaPill(text: Fmt.signed(item.chgPct, digits: 2, suffix: "%"), direction: item.chgPct >= 0 ? 1 : -1)
                            }
                            HStack(spacing: 10) {
                                Text("首封 \(item.firstTime)").font(.system(size: 10.5, design: .monospaced)).foregroundStyle(theme.inkMuted)
                                Text("封单 \(Fmt.num(item.sealYi, digits: 2))亿").font(.system(size: 10.5, weight: .semibold, design: .monospaced)).foregroundStyle(theme.accent)
                                Text("成交 \(Fmt.num(item.amountYi, digits: 1))亿").font(.system(size: 10.5, design: .monospaced)).foregroundStyle(theme.inkSecondary)
                                Spacer()
                                Text("炸\(item.zbc)次 · 换\(Fmt.num(item.turnover, digits: 1))%").font(.system(size: 10.5, design: .monospaced)).foregroundStyle(theme.inkMuted)
                            }
                        }.radarCard(padding: 12)
                    }.buttonStyle(ScalePressStyle())
                }
            }
        }
    }

    // MARK: - 1. 融资融券个股明细 Top 80

    @ViewBuilder
    private var marginSection: some View {
        HStack(spacing: 8) {
            filterPill("融资净买入↓", active: !marginByBal) { marginByBal = false }
            filterPill("融资总余额↓", active: marginByBal) { marginByBal = true }
        }
        let all = marginByBal ? liveMarginBal : liveMarginNet
        let list = qLow.isEmpty ? all : all.filter { $0.name.lowercased().contains(qLow) || $0.code.contains(qLow) }
        LazyVStack(spacing: 9) {
            ForEach(list) { r in
                let col = r.rzNetWan >= 0 ? theme.upRed : theme.downGreen
                Button {
                    openStock(symbol: r.symbol, code: r.code, name: r.name,
                              subtitle: "两融标的 \(r.code) · \(r.tradeDate)", price: r.price, pct: r.chgPct)
                } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 6) {
                                Text(r.name).font(.system(size: 14.5, weight: .bold)).foregroundStyle(theme.ink)
                                Text(r.code).font(.system(size: 11, design: .monospaced)).foregroundStyle(theme.inkMuted)
                            }
                            Text("融资余额 \(Fmt.num(r.rzBalYi, digits: 2)) 亿 · 融券 \(Fmt.num(r.rqVolWan, digits: 1)) 万股")
                                .font(.system(size: 11, design: .monospaced)).foregroundStyle(theme.inkSecondary)
                        }
                        Spacer()
                        VStack(alignment: .trailing, spacing: 3) {
                            let netStr = abs(r.rzNetWan) >= 10000 ? Fmt.signed(r.rzNetWan / 10000.0, digits: 2, suffix: "亿") : Fmt.signed(r.rzNetWan, digits: 0, suffix: "万")
                            Text("净买 \(netStr)").font(.system(size: 13, weight: .bold, design: .monospaced)).foregroundStyle(col)
                            DeltaPill(text: Fmt.signed(r.chgPct, digits: 2, suffix: "%"), direction: r.chgPct >= 0 ? 1 : -1)
                        }
                    }.radarCard(padding: 12)
                }.buttonStyle(ScalePressStyle())
            }
        }
    }

    // MARK: - 2. 全市场业绩预告掘金与排雷

    @ViewBuilder
    private var forecastSection: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 7) {
                ForEach(["全部", "预增", "扭亏", "略增", "预减", "首亏"], id: \.self) { tag in
                    filterPill(tag, active: forecastFilter == tag) { forecastFilter = tag }
                }
            }
        }
        let all = liveForecast
        let list = all.filter {
            (forecastFilter == "全部" || $0.predictType.contains(forecastFilter)) &&
            (qLow.isEmpty || $0.name.lowercased().contains(qLow) || $0.code.contains(qLow) || $0.content.lowercased().contains(qLow))
        }
        if list.isEmpty {
            RadarEmptyStateView(icon: "doc.text.magnifyingglass", title: "暂无匹配的业绩预告", message: "切换预告类型或清空搜索即可查看全市场最新业绩预告。", primaryTitle: "查看全部预告") {
                forecastFilter = "全部"; query = ""
            }
        } else {
            LazyVStack(spacing: 9) {
                ForEach(list) { r in
                    let isPos = r.predictType.contains("增") || r.predictType.contains("扭亏") || r.predictType.contains("续盈")
                    let col = isPos ? theme.upRed : theme.downGreen
                    Button {
                        openStock(symbol: r.symbol, code: r.code, name: r.name,
                                  subtitle: "业绩预告 \(r.code) · 报告期 \(r.reportDate)", price: 0, pct: 0)
                    } label: {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text(r.name).font(.system(size: 14.5, weight: .bold)).foregroundStyle(theme.ink)
                                Text(r.code).font(.system(size: 11, design: .monospaced)).foregroundStyle(theme.inkMuted)
                                Text(r.predictType).font(.system(size: 10.5, weight: .bold)).foregroundStyle(col)
                                    .padding(.horizontal, 7).padding(.vertical, 2).background(Capsule().fill(col.opacity(0.16)))
                                Spacer()
                                if r.ampUpper != 0 || r.ampLower != 0 {
                                    Text("\(Fmt.signed(r.ampLower, digits: 0))% ~ \(Fmt.signed(r.ampUpper, digits: 0))%")
                                        .font(.system(size: 12, weight: .bold, design: .monospaced)).foregroundStyle(col)
                                }
                            }
                            if !r.content.isEmpty {
                                Text(r.content).font(.system(size: 11.5)).lineSpacing(2.5).foregroundStyle(theme.inkSecondary).lineLimit(2).multilineTextAlignment(.leading)
                            }
                            Text("公告日 \(r.noticeDate) · 报告期 \(r.reportDate)").font(.system(size: 10, design: .monospaced)).foregroundStyle(theme.inkMuted)
                        }.radarCard(padding: 12)
                    }.buttonStyle(ScalePressStyle())
                }
            }
        }
    }

    // MARK: - 3. 股东户数筹码集中榜

    @ViewBuilder
    private var holderChgSection: some View {
        HStack(spacing: 8) {
            filterPill("筹码大幅集中（户数锐减）", active: holderConcOnly) { holderConcOnly = true }
            filterPill("筹码派发（户数激增）", active: !holderConcOnly) { holderConcOnly = false }
        }
        let all = holderConcOnly ? liveHolderConc : liveHolderDisp
        let list = qLow.isEmpty ? all : all.filter { $0.name.lowercased().contains(qLow) || $0.code.contains(qLow) }
        LazyVStack(spacing: 9) {
            ForEach(list) { r in
                let col = r.chgPct < 0 ? theme.upRed : theme.downGreen
                Button {
                    openStock(symbol: r.symbol, code: r.code, name: r.name,
                              subtitle: "筹码监控 \(r.code) · 截止 \(r.endDate)", price: 0, pct: 0)
                } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 6) {
                                Text(r.name).font(.system(size: 14.5, weight: .bold)).foregroundStyle(theme.ink)
                                Text(r.code).font(.system(size: 11, design: .monospaced)).foregroundStyle(theme.inkMuted)
                            }
                            Text("最新 \(r.holderNum) 户 · 户均持仓 \(Fmt.num(r.avgHoldWan, digits: 1)) 万 · \(r.endDate)")
                                .font(.system(size: 11, design: .monospaced)).foregroundStyle(theme.inkSecondary)
                        }
                        Spacer()
                        VStack(alignment: .trailing, spacing: 2) {
                            Text(Fmt.signed(r.chgPct, digits: 1, suffix: "%")).font(.system(size: 14.5, weight: .bold, design: .monospaced)).foregroundStyle(col)
                            Text(r.chgPct < 0 ? "筹码集中" : "筹码分散").font(.system(size: 10, weight: .bold)).foregroundStyle(col)
                        }
                    }.radarCard(padding: 12)
                }.buttonStyle(ScalePressStyle())
            }
        }
    }

    // MARK: - 4. 最新分红送转方案

    @ViewBuilder
    private var dividendSection: some View {
        let all = liveDividends
        let list = qLow.isEmpty ? all : all.filter { $0.name.lowercased().contains(qLow) || $0.code.contains(qLow) || $0.planText.lowercased().contains(qLow) }
        LazyVStack(spacing: 9) {
            ForEach(list) { r in
                Button {
                    openStock(symbol: r.symbol, code: r.code, name: r.name,
                              subtitle: "分红派息 \(r.code) · \(r.reportDate)", price: 0, pct: 0)
                } label: {
                    VStack(alignment: .leading, spacing: 5) {
                        HStack {
                            Text(r.name).font(.system(size: 14.5, weight: .bold)).foregroundStyle(theme.ink)
                            Text(r.code).font(.system(size: 11, design: .monospaced)).foregroundStyle(theme.inkMuted)
                            Spacer()
                            Text(r.progress).font(.system(size: 10, weight: .bold)).foregroundStyle(theme.rawGreen)
                                .padding(.horizontal, 7).padding(.vertical, 2).background(Capsule().fill(theme.rawGreen.opacity(0.15)))
                        }
                        Text(r.planText).font(.system(size: 13, weight: .semibold)).foregroundStyle(theme.accent)
                        Text("除权/公告日 \(r.exDate) · 报告期 \(r.reportDate)").font(.system(size: 10.5, design: .monospaced)).foregroundStyle(theme.inkMuted)
                    }.radarCard(padding: 12)
                }.buttonStyle(ScalePressStyle())
            }
        }
    }

    // MARK: - 5. 限售股解禁压力预警

    @ViewBuilder
    private var unlockSection: some View {
        let all = liveUnlock
        let list = qLow.isEmpty ? all : all.filter { $0.name.lowercased().contains(qLow) || $0.code.contains(qLow) }
        LazyVStack(spacing: 9) {
            ForEach(list) { r in
                let highRisk = r.totalRatioPct >= 15.0 || r.liftMvYi >= 15.0
                let col = highRisk ? theme.rawRed : theme.orange
                Button {
                    openStock(symbol: r.symbol, code: r.code, name: r.name,
                              subtitle: "限售解禁 \(r.code) · 解禁日 \(r.freeDate)", price: 0, pct: 0)
                } label: {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text(r.name).font(.system(size: 14.5, weight: .bold)).foregroundStyle(theme.ink)
                            Text(r.code).font(.system(size: 11, design: .monospaced)).foregroundStyle(theme.inkMuted)
                            Spacer()
                            Text("解禁 \(Fmt.num(r.liftMvYi, digits: 2)) 亿").font(.system(size: 13.5, weight: .bold, design: .monospaced)).foregroundStyle(col)
                        }
                        HStack {
                            Text("\(r.freeDate) · \(r.shareType)").font(.system(size: 11)).foregroundStyle(theme.inkSecondary).lineLimit(1)
                            Spacer()
                            Text("占总股本 \(Fmt.num(r.totalRatioPct, digits: 1))%").font(.system(size: 11, weight: .bold, design: .monospaced)).foregroundStyle(col)
                        }
                        ProgressBarSlim(ratio: min(1.0, r.totalRatioPct / 60.0), color: col).frame(height: 4.5)
                    }.radarCard(padding: 12)
                }.buttonStyle(ScalePressStyle())
            }
        }
    }

    // MARK: - 6. 新股申购 IPO 日历

    @ViewBuilder
    private var ipoSection: some View {
        let all = liveIPO
        let list = qLow.isEmpty ? all : all.filter { $0.name.lowercased().contains(qLow) || $0.code.contains(qLow) }
        LazyVStack(spacing: 9) {
            ForEach(list) { r in
                Button {
                    openStock(symbol: r.symbol, code: r.code, name: r.name,
                              subtitle: "新股IPO \(r.code) · 申购 \(r.applyDate)", price: r.issuePrice, pct: 0)
                } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(spacing: 6) {
                                Text(r.name).font(.system(size: 14.5, weight: .bold)).foregroundStyle(theme.ink)
                                Text(r.code).font(.system(size: 11, design: .monospaced)).foregroundStyle(theme.inkMuted)
                                Text(r.market).font(.system(size: 9.5, weight: .bold)).foregroundStyle(theme.blue)
                                    .padding(.horizontal, 6).padding(.vertical, 2).background(Capsule().fill(theme.blue.opacity(0.15)))
                            }
                            Text("申购日 \(r.applyDate) · 上市日 \(r.listingDate)").font(.system(size: 11, design: .monospaced)).foregroundStyle(theme.inkSecondary)
                        }
                        Spacer()
                        VStack(alignment: .trailing, spacing: 3) {
                            Text(r.issuePrice > 0 ? "¥\(Fmt.num(r.issuePrice, digits: 2))" : "待定价")
                                .font(.system(size: 14, weight: .bold, design: .monospaced)).foregroundStyle(theme.accent)
                            Text(r.peIssue > 0 ? "发行PE \(Fmt.num(r.peIssue, digits: 1))x" : "发行中")
                                .font(.system(size: 10.5, design: .monospaced)).foregroundStyle(theme.inkMuted)
                        }
                    }.radarCard(padding: 12)
                }.buttonStyle(ScalePressStyle())
            }
        }
    }

    private func miniMetricCard(_ title: String, _ val: String, _ col: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.system(size: 10)).foregroundStyle(theme.inkMuted)
            Text(val).font(.system(size: 15, weight: .bold, design: .monospaced)).foregroundStyle(col)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .radarCard(padding: 9)
    }

    private func filterPill(_ title: String, active: Bool, action: @escaping () -> Void) -> some View {
        let bg: Color = active ? theme.accent : theme.cardSecondary
        return Button {
            RadarHaptics.selection()
            action()
        } label: {
            Text(title).font(.system(size: 12, weight: .bold))
                .foregroundStyle(active ? theme.onAccent : theme.inkSecondary)
                .padding(.horizontal, 11).padding(.vertical, 7)
                .background(Capsule().fill(bg))
        }.buttonStyle(.plain)
    }
}
