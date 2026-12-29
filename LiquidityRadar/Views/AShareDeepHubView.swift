import SwiftUI
import UIKit

/// 观潮 v9.5 A 股机构深水区终端（100% 液态玻璃 + 8 大机构/排雷/转债核心模块 + 打开自动实时更新）
/// 0=可转债双低, 1=机构调研, 2=券商预期, 3=回购护盘, 4=高管增减持, 5=北向重仓, 6=质押排雷, 7=商誉排雷
struct AShareDeepHubView: View {
    @EnvironmentObject private var store: MarketStore
    @EnvironmentObject private var router: AppRouter
    @Environment(\.radarTheme) private var theme

    var initialTab: Int = 0
    var hidesDock: Bool = true

    @State private var tab: Int = 0
    @State private var didInit: Bool = false
    @State private var query: String = ""
    @State private var cbSort: String = "doubleLow"
    @State private var insiderFilter: Int = 0 // 0=全部, 1=增持, 2=减持

    // 实时直连数据缓存
    @State private var liveCB: [AShareCBondItem] = []
    @State private var liveSurvey: [AShareOrgSurveyItem] = []
    @State private var liveConsensus: [AShareConsensusItem] = []
    @State private var liveBuyback: [AShareBuybackItem] = []
    @State private var liveInsider: [AShareInsiderChgItem] = []
    @State private var liveNorth: [AShareNorthboundItem] = []
    @State private var livePledge: [ASharePledgeRiskItem] = []
    @State private var liveGoodwill: [AShareGoodwillRiskItem] = []
    @State private var loadedOfflineTabs: Set<Int> = []
    @State private var refreshedTabs: Set<Int> = []
    @State private var isRefreshing: Bool = false

    private let tabs: [(Int, String, String)] = [
        (0, "可转债双低", "doc.richtext.fill"),
        (1, "机构调研", "binoculars.fill"),
        (2, "券商预期", "star.bubble.fill"),
        (3, "回购护盘", "arrow.uturn.left.circle.fill"),
        (4, "高管增减持", "person.badge.key.fill"),
        (5, "北向重仓", "globe.americas.fill"),
        (6, "质押排雷", "exclamationmark.shield.fill"),
        (7, "商誉排雷", "bolt.trianglebadge.exclamationmark.fill")
    ]

    private var qLow: String { query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }

    var body: some View {
        ScrollView(.vertical, showsIndicators: true) {
            LazyVStack(alignment: .leading, spacing: 13) {
                Button {
                    RadarHaptics.light()
                    router.push(.nationalTeam(initialTab: 0))
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "shield.lefthalf.filled")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundStyle(theme.rawRed)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("国家队持仓与宽基 ETF 护盘专区").font(.system(size: 13.5, weight: .bold)).foregroundStyle(theme.ink)
                            Text("汇金资产 · 汇金投资 · 证金 · 国新 · 诚通 · 梧桐树 实时重仓明细").font(.system(size: 10.5)).foregroundStyle(theme.inkMuted).lineLimit(1)
                        }
                        Spacer()
                        Image(systemName: "chevron.right").font(.system(size: 10.5, weight: .semibold)).foregroundStyle(theme.inkMuted)
                    }
                    .radarCard(padding: 12, highlight: true)
                }
                .buttonStyle(ScalePressStyle())

                topTabStrip
                searchActionBar
                activeTabBody
            }
            .padding(.horizontal, 16)
            .padding(.top, 10)
            .padding(.bottom, hidesDock ? 36 : 98)
        }
        .refreshable { await refreshTab(force: true) }
        .background(AmbientCanvasBackground())
        .navigationTitle("A 股机构深水区")
        .navigationBarTitleDisplayMode(.large)
        .hidesFloatingDock(hidesDock)
        .onAppear {
            if !didInit { didInit = true; tab = initialTab }
        }
        .task(id: tab) {
            await loadOfflineForTab(tab)
            await refreshTab(force: false)
        }
    }

    private var topTabStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 7) {
                ForEach(tabs, id: \.0) { item in
                    deepTabChip(idx: item.0, title: item.1, icon: item.2)
                }
            }
        }
    }

    private func deepTabChip(idx: Int, title: String, icon: String) -> some View {
        let active = tab == idx
        let bg: Color = active ? theme.accent : theme.cardSecondary
        return Button {
            RadarHaptics.selection()
            withAnimation(RadarMotion.snappy) { tab = idx }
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
                TextField("搜索名称、代码、行业或机构…", text: $query)
                    .font(.system(size: 13)).foregroundStyle(theme.ink).autocorrectionDisabled()
                if !query.isEmpty {
                    Button { query = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(theme.inkMuted) }
                }
            }
            .padding(.horizontal, 11).padding(.vertical, 9)
            .liquidGlassInset(cornerRadius: 13)

            Button {
                RadarHaptics.light()
                Task { await refreshTab(force: true) }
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
        case 0: cbondsSection
        case 1: surveySection
        case 2: consensusSection
        case 3: buybackSection
        case 4: insiderSection
        case 5: northboundSection
        case 6: pledgeSection
        default: goodwillSection
        }
    }

    private func openStock(_ sym: String, _ code: String, _ name: String, _ sub: String, _ px: Double = 0, _ pct: Double = 0) {
        router.push(.universeStockDetail(symbol: sym, title: name, subtitle: sub, market: "CN", currency: "¥", price: px, pct: pct))
    }

    private func loadOfflineForTab(_ targetTab: Int) async {
        guard !loadedOfflineTabs.contains(targetTab) else { return }
        loadedOfflineTabs.insert(targetTab)
        switch targetTab {
        case 0:
            let rows = await Task.detached(priority: .userInitiated) { UniverseDB.shared.fetchAShareCBonds(sortBy: "doubleLow") }.value
            if liveCB.isEmpty { liveCB = rows }
        case 1:
            let rows = await Task.detached(priority: .userInitiated) { UniverseDB.shared.fetchAShareOrgSurveys() }.value
            if liveSurvey.isEmpty { liveSurvey = rows }
        case 2:
            let rows = await Task.detached(priority: .userInitiated) { UniverseDB.shared.fetchAShareConsensus(limit: 220) }.value
            if liveConsensus.isEmpty { liveConsensus = rows }
        case 3:
            let rows = await Task.detached(priority: .userInitiated) { UniverseDB.shared.fetchAShareBuybacks() }.value
            if liveBuyback.isEmpty { liveBuyback = rows }
        case 4:
            let rows = await Task.detached(priority: .userInitiated) { UniverseDB.shared.fetchAShareInsiderChg() }.value
            if liveInsider.isEmpty { liveInsider = rows }
        case 5:
            let rows = await Task.detached(priority: .userInitiated) { UniverseDB.shared.fetchAShareNorthbound() }.value
            if liveNorth.isEmpty { liveNorth = rows }
        case 6:
            let rows = await Task.detached(priority: .userInitiated) { UniverseDB.shared.fetchASharePledgeRisk() }.value
            if livePledge.isEmpty { livePledge = rows }
        default:
            let rows = await Task.detached(priority: .userInitiated) { UniverseDB.shared.fetchAShareGoodwillRisk() }.value
            if liveGoodwill.isEmpty { liveGoodwill = rows }
        }
    }

    private func refreshTab(force: Bool) async {
        if !force && refreshedTabs.contains(tab) { return }
        if isRefreshing { return }
        isRefreshing = true
        defer { isRefreshing = false }
        switch tab {
        case 0:
            let r = await AShareDeepLiveEngine.fetchLiveCBonds()
            if !r.isEmpty { liveCB = r }
            refreshedTabs.insert(0)
        case 1:
            let r = await AShareDeepLiveEngine.fetchLiveOrgSurveys()
            if !r.isEmpty { liveSurvey = r }
            refreshedTabs.insert(1)
        case 2:
            let r = await AShareDeepLiveEngine.fetchLiveConsensus()
            if !r.isEmpty { liveConsensus = r }
            refreshedTabs.insert(2)
        case 3:
            let r = await AShareDeepLiveEngine.fetchLiveBuybacks()
            if !r.isEmpty { liveBuyback = r }
            refreshedTabs.insert(3)
        case 4:
            let r = await AShareDeepLiveEngine.fetchLiveInsiderChg()
            if !r.isEmpty { liveInsider = r }
            refreshedTabs.insert(4)
        case 5:
            let r = await AShareDeepLiveEngine.fetchLiveNorthbound()
            if !r.isEmpty { liveNorth = r }
            refreshedTabs.insert(5)
        case 6:
            let r = await AShareDeepLiveEngine.fetchLivePledgeRisk()
            if !r.isEmpty { livePledge = r }
            refreshedTabs.insert(6)
        default:
            let r = await AShareDeepLiveEngine.fetchLiveGoodwillRisk()
            if !r.isEmpty { liveGoodwill = r }
            refreshedTabs.insert(7)
        }
        if force { store.showToast("已实时更新最新机构数据") }
    }

    // MARK: - 0. A 股可转债双低全库（严格校验转股条款与到期状态，缺失条款不参与虚假双低排序）

    private static let todayDateString: String = {
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"; return f.string(from: Date())
    }()

    @ViewBuilder
    private var cbondsSection: some View {
        let base = sortCB(liveCB)
        let validCount = base.filter { $0.hasValidTerms && !$0.isExpired(referenceDate: Self.todayDateString) }.count
        let list = qLow.isEmpty ? base : base.filter { $0.name.lowercased().contains(qLow) || $0.code.contains(qLow) || $0.stockName.lowercased().contains(qLow) }

        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 7) {
                pill("双低值↑", cbSort == "doubleLow") { cbSort = "doubleLow" }
                pill("溢价率↑", cbSort == "premAsc") { cbSort = "premAsc" }
                pill("成交额↓", cbSort == "amtDesc") { cbSort = "amtDesc" }
                pill("涨幅↓", cbSort == "pctDesc") { cbSort = "pctDesc" }
            }
        }

        if validCount == 0 && !base.isEmpty {
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 13)).foregroundStyle(theme.orange).padding(.top, 1)
                Text("当前离线库缺少有效转股价条款，已暂停虚假双低与溢价率排序（仅展示债价与成交额）。请下拉刷新直连东财实时转股条款。")
                    .font(.system(size: 11.5)).foregroundStyle(theme.inkSecondary).lineSpacing(2.5)
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(theme.orange.opacity(0.12)))
        }

        LazyVStack(spacing: 9) {
            ForEach(list) { b in
                let expired = b.isExpired(referenceDate: Self.todayDateString)
                let valid = b.hasValidTerms && !expired
                Button {
                    if !b.stockSymbol.isEmpty {
                        openStock(b.stockSymbol, b.stockCode, b.stockName.isEmpty ? b.name : b.stockName, "正股 \(b.stockCode) · 关联转债 \(b.name)", 0, 0)
                    } else {
                        openStock(b.symbol, b.code, b.name, "可转债 \(b.code) · 评级 \(b.rating)", b.price, b.chgPct)
                    }
                } label: {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text(b.name).font(.system(size: 14.5, weight: .bold)).foregroundStyle(theme.ink)
                            Text(b.code).font(.system(size: 11, design: .monospaced)).foregroundStyle(theme.inkMuted)
                            Text(b.rating.isEmpty ? "--" : b.rating).font(.system(size: 9.5, weight: .bold)).foregroundStyle(theme.blue)
                                .padding(.horizontal, 6).padding(.vertical, 1.5).background(Capsule().fill(theme.blue.opacity(0.15)))
                            if expired {
                                Text("已到期").font(.system(size: 9.5, weight: .bold)).foregroundStyle(theme.rawRed)
                                    .padding(.horizontal, 5.5).padding(.vertical, 1.5).background(Capsule().fill(theme.rawRed.opacity(0.15)))
                            } else if !b.stockName.isEmpty {
                                Text("正股 \(b.stockName)").font(.system(size: 10)).foregroundStyle(theme.inkSecondary).lineLimit(1)
                            }
                            Spacer()
                            Text("¥\(Fmt.num(b.price, digits: 2))").font(.system(size: 14, weight: .bold, design: .monospaced)).foregroundStyle(theme.ink)
                            DeltaPill(text: Fmt.signed(b.chgPct, digits: 2, suffix: "%"), direction: b.chgPct >= 0 ? 1 : -1)
                        }
                        HStack(spacing: 10) {
                            if valid {
                                Text("双低 \(Fmt.num(b.doubleLow, digits: 1))").font(.system(size: 11, weight: .bold, design: .monospaced))
                                    .foregroundStyle(b.doubleLow <= 130 ? theme.rawGreen : theme.accent)
                                Text("溢价 \(Fmt.signed(b.premiumPct, digits: 1, suffix: "%"))").font(.system(size: 11, design: .monospaced)).foregroundStyle(theme.inkSecondary)
                                Text("转股价 \(Fmt.num(b.convPrice, digits: 2))").font(.system(size: 10.5, design: .monospaced)).foregroundStyle(theme.inkMuted)
                            } else {
                                Text(expired ? "已到期归档" : "转股条款缺失")
                                    .font(.system(size: 10.5, weight: .semibold))
                                    .foregroundStyle(expired ? theme.rawRed : theme.orange)
                            }
                            Text("成交 \(Fmt.num(b.amountYi, digits: 2))亿").font(.system(size: 11, design: .monospaced)).foregroundStyle(theme.inkMuted)
                            Spacer()
                            if !b.expireDate.isEmpty {
                                Text("到期 \(b.expireDate)").font(.system(size: 10, design: .monospaced)).foregroundStyle(expired ? theme.rawRed : theme.inkMuted)
                            }
                        }
                    }.radarCard(padding: 12)
                }.buttonStyle(ScalePressStyle())
            }
        }
    }

    private func sortCB(_ arr: [AShareCBondItem]) -> [AShareCBondItem] {
        let today = Self.todayDateString
        switch cbSort {
        case "premAsc":
            return arr.sorted { a, b in
                let av = a.hasValidTerms && !a.isExpired(referenceDate: today)
                let bv = b.hasValidTerms && !b.isExpired(referenceDate: today)
                if av != bv { return av }
                return av ? (a.premiumPct < b.premiumPct) : (a.amountYi > b.amountYi)
            }
        case "pctDesc": return arr.sorted { $0.chgPct > $1.chgPct }
        case "amtDesc": return arr.sorted { $0.amountYi > $1.amountYi }
        default:
            return arr.sorted { a, b in
                let av = a.hasValidTerms && !a.isExpired(referenceDate: today)
                let bv = b.hasValidTerms && !b.isExpired(referenceDate: today)
                if av != bv { return av }
                return av ? (a.doubleLow < b.doubleLow) : (a.amountYi > b.amountYi)
            }
        }
    }

    // MARK: - 1. 机构扎堆调研榜

    @ViewBuilder
    private var surveySection: some View {
        let base = liveSurvey
        let list = qLow.isEmpty ? base : base.filter { $0.name.lowercased().contains(qLow) || $0.code.contains(qLow) || $0.sampleOrg.lowercased().contains(qLow) }
        LazyVStack(spacing: 9) {
            ForEach(list) { r in
                Button { openStock(r.symbol, r.code, r.name, "机构调研 \(r.code) · \(r.surveyDate)") } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(spacing: 6) {
                                Text(r.name).font(.system(size: 14.5, weight: .bold)).foregroundStyle(theme.ink)
                                Text(r.code).font(.system(size: 11, design: .monospaced)).foregroundStyle(theme.inkMuted)
                            }
                            Text("代表机构：\(r.sampleOrg.isEmpty ? "多家公私募与券商" : r.sampleOrg)").font(.system(size: 11)).foregroundStyle(theme.inkSecondary).lineLimit(1)
                            Text("最新调研日 \(r.surveyDate) · \(r.place)").font(.system(size: 10, design: .monospaced)).foregroundStyle(theme.inkMuted)
                        }
                        Spacer()
                        VStack(alignment: .trailing, spacing: 2) {
                            Text("\(r.orgCount) 家").font(.system(size: 16, weight: .bold, design: .monospaced)).foregroundStyle(theme.accent)
                            Text("机构扎堆").font(.system(size: 10, weight: .semibold)).foregroundStyle(theme.upRed)
                        }
                    }.radarCard(padding: 12)
                }.buttonStyle(ScalePressStyle())
            }
        }
    }

    // MARK: - 2. 券商一致预期评级与盈利预测 (2,355 只覆盖)

    @ViewBuilder
    private var consensusSection: some View {
        let base = liveConsensus
        let list = qLow.isEmpty ? base : base.filter { $0.name.lowercased().contains(qLow) || $0.code.contains(qLow) || $0.industry.lowercased().contains(qLow) }
        LazyVStack(spacing: 9) {
            ForEach(list) { r in
                Button { openStock(r.symbol, r.code, r.name, "机构覆盖 \(r.orgNum) 家 · \(r.industry)") } label: {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text(r.name).font(.system(size: 14.5, weight: .bold)).foregroundStyle(theme.ink)
                            Text(r.code).font(.system(size: 11, design: .monospaced)).foregroundStyle(theme.inkMuted)
                            if !r.industry.isEmpty {
                                Text(r.industry).font(.system(size: 9.5, weight: .semibold)).foregroundStyle(theme.blue)
                                    .padding(.horizontal, 6).padding(.vertical, 1.5).background(Capsule().fill(theme.blue.opacity(0.14)))
                            }
                            Spacer()
                            Text("\(r.orgNum)家覆盖").font(.system(size: 12, weight: .bold, design: .monospaced)).foregroundStyle(theme.accent)
                        }
                        HStack(spacing: 10) {
                            Text("买入 \(r.buyNum) · 增持 \(r.addNum)").font(.system(size: 11, weight: .semibold)).foregroundStyle(theme.upRed)
                            Spacer()
                            Text("EPS 26E \(Fmt.num(r.eps2026, digits: 2)) → 27E \(Fmt.num(r.eps2027, digits: 2)) → 28E \(Fmt.num(r.eps2028, digits: 2))")
                                .font(.system(size: 10.5, design: .monospaced)).foregroundStyle(theme.inkSecondary)
                        }
                        if r.targetHigh > 0 {
                            Text("券商一致目标价区间：¥\(Fmt.num(r.targetLow, digits: 2)) ~ ¥\(Fmt.num(r.targetHigh, digits: 2))")
                                .font(.system(size: 10.5, weight: .semibold, design: .monospaced)).foregroundStyle(theme.rawGreen)
                        }
                    }.radarCard(padding: 12)
                }.buttonStyle(ScalePressStyle())
            }
        }
    }

    // MARK: - 3. 上市公司回购护盘榜

    @ViewBuilder
    private var buybackSection: some View {
        let base = liveBuyback
        let list = qLow.isEmpty ? base : base.filter { $0.name.lowercased().contains(qLow) || $0.code.contains(qLow) }
        LazyVStack(spacing: 9) {
            ForEach(list) { r in
                Button { openStock(r.symbol, r.code, r.name, "股份回购 \(r.code) · \(r.progress)") } label: {
                    VStack(alignment: .leading, spacing: 5) {
                        HStack {
                            Text(r.name).font(.system(size: 14.5, weight: .bold)).foregroundStyle(theme.ink)
                            Text(r.code).font(.system(size: 11, design: .monospaced)).foregroundStyle(theme.inkMuted)
                            Text(r.progress).font(.system(size: 9.5, weight: .bold)).foregroundStyle(theme.rawGreen)
                                .padding(.horizontal, 6.5).padding(.vertical, 2).background(Capsule().fill(theme.rawGreen.opacity(0.15)))
                            Spacer()
                            Text("上限 \(Fmt.num(r.amtMaxYi, digits: 2)) 亿").font(.system(size: 13.5, weight: .bold, design: .monospaced)).foregroundStyle(theme.accent)
                        }
                        HStack {
                            Text("金额 \(Fmt.num(r.amtMinYi, digits: 2))–\(Fmt.num(r.amtMaxYi, digits: 2)) 亿 · 价格上限 ¥\(Fmt.num(r.priceCap, digits: 2))")
                                .font(.system(size: 11, design: .monospaced)).foregroundStyle(theme.inkSecondary)
                            Spacer()
                            Text(r.noticeDate).font(.system(size: 10, design: .monospaced)).foregroundStyle(theme.inkMuted)
                        }
                    }.radarCard(padding: 12)
                }.buttonStyle(ScalePressStyle())
            }
        }
    }

    // MARK: - 4. 董监高增减持明细

    @ViewBuilder
    private var insiderSection: some View {
        HStack(spacing: 7) {
            pill("全部变动", insiderFilter == 0) { insiderFilter = 0 }
            pill("仅看增持", insiderFilter == 1) { insiderFilter = 1 }
            pill("仅看减持", insiderFilter == 2) { insiderFilter = 2 }
        }
        let base = liveInsider
        let list = base.filter {
            (insiderFilter == 0 || (insiderFilter == 1 ? $0.changeWanShares > 0 : $0.changeWanShares < 0)) &&
            (qLow.isEmpty || $0.name.lowercased().contains(qLow) || $0.code.contains(qLow) || $0.personName.lowercased().contains(qLow))
        }
        LazyVStack(spacing: 9) {
            ForEach(list) { r in
                let isBuy = r.changeWanShares >= 0
                let col = isBuy ? theme.upRed : theme.downGreen
                Button { openStock(r.symbol, r.code, r.name, "高管变动 \(r.code) · \(r.changeDate)") } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 6) {
                                Text(r.name).font(.system(size: 14.5, weight: .bold)).foregroundStyle(theme.ink)
                                Text(r.code).font(.system(size: 11, design: .monospaced)).foregroundStyle(theme.inkMuted)
                                Text(isBuy ? "增持" : "减持").font(.system(size: 9.5, weight: .bold)).foregroundStyle(col)
                                    .padding(.horizontal, 6).padding(.vertical, 1.5).background(Capsule().fill(col.opacity(0.15)))
                            }
                            Text("\(r.personName)（\(r.position)）· 均价 ¥\(Fmt.num(r.avgPrice, digits: 2)) · \(r.changeDate)")
                                .font(.system(size: 11)).foregroundStyle(theme.inkSecondary).lineLimit(1)
                        }
                        Spacer()
                        VStack(alignment: .trailing, spacing: 2) {
                            Text("\(Fmt.signed(r.changeWanShares, digits: 1)) 万股").font(.system(size: 13, weight: .bold, design: .monospaced)).foregroundStyle(col)
                            Text("\(Fmt.signed(r.amountWan, digits: 0)) 万元").font(.system(size: 10.5, design: .monospaced)).foregroundStyle(theme.inkMuted)
                        }
                    }.radarCard(padding: 12)
                }.buttonStyle(ScalePressStyle())
            }
        }
    }

    // MARK: - 5. 北向资金沪深股通重仓榜

    @ViewBuilder
    private var northboundSection: some View {
        let base = liveNorth
        let list = qLow.isEmpty ? base : base.filter { $0.name.lowercased().contains(qLow) || $0.code.contains(qLow) }
        LazyVStack(spacing: 9) {
            ForEach(list) { r in
                Button { openStock(r.symbol, r.code, r.name, "北向重仓 \(r.code) · \(r.tradeDate)", r.price, r.chgPct) } label: {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text(r.name).font(.system(size: 14.5, weight: .bold)).foregroundStyle(theme.ink)
                            Text(r.code).font(.system(size: 11, design: .monospaced)).foregroundStyle(theme.inkMuted)
                            Spacer()
                            Text("持仓 \(Fmt.num(r.holdMvYi, digits: 1)) 亿").font(.system(size: 14, weight: .bold, design: .monospaced)).foregroundStyle(theme.accent)
                            DeltaPill(text: Fmt.signed(r.chgPct, digits: 2, suffix: "%"), direction: r.chgPct >= 0 ? 1 : -1)
                        }
                        HStack {
                            Text("占流通股比例 \(Fmt.num(r.freeRatioPct, digits: 2))%").font(.system(size: 11, design: .monospaced)).foregroundStyle(theme.inkSecondary)
                            Spacer()
                            Text("截止 \(r.tradeDate)").font(.system(size: 10, design: .monospaced)).foregroundStyle(theme.inkMuted)
                        }
                        ProgressBarSlim(ratio: min(1.0, r.freeRatioPct / 20.0), color: theme.blue).frame(height: 4.5)
                    }.radarCard(padding: 12)
                }.buttonStyle(ScalePressStyle())
            }
        }
    }

    // MARK: - 6. 股权质押高危排雷榜

    @ViewBuilder
    private var pledgeSection: some View {
        let base = livePledge
        let list = qLow.isEmpty ? base : base.filter { $0.name.lowercased().contains(qLow) || $0.code.contains(qLow) || $0.industry.lowercased().contains(qLow) }
        LazyVStack(spacing: 9) {
            ForEach(list) { r in
                let col = r.pledgeRatio >= 50 ? theme.rawRed : theme.orange
                Button { openStock(r.symbol, r.code, r.name, "质押排雷 \(r.code) · 质押率 \(Fmt.num(r.pledgeRatio, digits: 1))%") } label: {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text(r.name).font(.system(size: 14.5, weight: .bold)).foregroundStyle(theme.ink)
                            Text(r.code).font(.system(size: 11, design: .monospaced)).foregroundStyle(theme.inkMuted)
                            if !r.industry.isEmpty {
                                Text(r.industry).font(.system(size: 9.5)).foregroundStyle(theme.inkSecondary)
                                    .padding(.horizontal, 6).padding(.vertical, 1.5).background(Capsule().fill(theme.cardSecondary))
                            }
                            Spacer()
                            Text("质押 \(Fmt.num(r.pledgeRatio, digits: 1))%").font(.system(size: 14, weight: .bold, design: .monospaced)).foregroundStyle(col)
                        }
                        HStack {
                            Text("质押笔数 \(r.dealNum) 笔 · 质押市值 \(Fmt.num(r.pledgeMvYi, digits: 1)) 亿").font(.system(size: 11, design: .monospaced)).foregroundStyle(theme.inkSecondary)
                            Spacer()
                            Text(r.tradeDate).font(.system(size: 10, design: .monospaced)).foregroundStyle(theme.inkMuted)
                        }
                        ProgressBarSlim(ratio: min(1.0, r.pledgeRatio / 100.0), color: col).frame(height: 4.5)
                    }.radarCard(padding: 12)
                }.buttonStyle(ScalePressStyle())
            }
        }
    }

    // MARK: - 7. 商誉占净资产高危排雷榜

    @ViewBuilder
    private var goodwillSection: some View {
        let base = liveGoodwill
        let list = qLow.isEmpty ? base : base.filter { $0.name.lowercased().contains(qLow) || $0.code.contains(qLow) }
        LazyVStack(spacing: 9) {
            ForEach(list) { r in
                let col = r.equityRatioPct >= 30 ? theme.rawRed : theme.orange
                Button { openStock(r.symbol, r.code, r.name, "商誉排雷 \(r.code) · 报告期 \(r.reportDate)") } label: {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text(r.name).font(.system(size: 14.5, weight: .bold)).foregroundStyle(theme.ink)
                            Text(r.code).font(.system(size: 11, design: .monospaced)).foregroundStyle(theme.inkMuted)
                            Spacer()
                            Text("占净资产 \(Fmt.num(r.equityRatioPct, digits: 1))%").font(.system(size: 13.5, weight: .bold, design: .monospaced)).foregroundStyle(col)
                        }
                        HStack {
                            Text("商誉绝对金额 \(Fmt.num(r.goodwillYi, digits: 2)) 亿元").font(.system(size: 11, design: .monospaced)).foregroundStyle(theme.inkSecondary)
                            Spacer()
                            Text("报告期 \(r.reportDate)").font(.system(size: 10, design: .monospaced)).foregroundStyle(theme.inkMuted)
                        }
                        ProgressBarSlim(ratio: min(1.0, r.equityRatioPct / 100.0), color: col).frame(height: 4.5)
                    }.radarCard(padding: 12)
                }.buttonStyle(ScalePressStyle())
            }
        }
    }

    private func pill(_ title: String, _ active: Bool, action: @escaping () -> Void) -> some View {
        let bg: Color = active ? theme.accent : theme.cardSecondary
        return Button {
            RadarHaptics.selection()
            action()
        } label: {
            Text(title).font(.system(size: 12, weight: .bold))
                .foregroundStyle(active ? theme.onAccent : theme.inkSecondary)
                .padding(.horizontal, 11).padding(.vertical, 6.5)
                .background(Capsule().fill(bg))
        }.buttonStyle(.plain)
    }
}
