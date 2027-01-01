import SwiftUI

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
