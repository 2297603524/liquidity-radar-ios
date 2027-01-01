import SwiftUI

// MARK: - 全宇宙 8,000+ 标的秒搜添加自选 Sheet（支持所有 A股/ETF/估值指数/61宏观/527全球/129行业）

struct UniversalAddWatchSheet: View {
    @EnvironmentObject private var store: MarketStore
    @Environment(\.radarTheme) private var theme
    @Environment(\.dismiss) private var dismiss

    @State private var query: String = ""
    @State private var tab: Int = 0 // 0=A股, 1=ETF, 2=估值指数, 3=61宏观, 4=全球, 5=行业概念
    @FocusState private var searchFocused: Bool
    @EnvironmentObject private var updater: AppUpdateManager
    @State private var hits: [OmniSearchEntry] = []
    @State private var stats: UniverseDBStats?
    @State private var resolvedQuery: String?
    @State private var stocks: [CNStockItem] = []
    @State private var funds: [CNFundItem] = []
    @State private var globals: [UniverseAssetItem] = []
    @State private var inds: [AShareIndustryStatItem] = []

    private var qTrim: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }

    private var categoryLabels: [(Int, String)] {
        let counts = [stats?.stocksCount ?? 0, stats?.fundsCount ?? 0, store.data?.eva.items.count ?? 0,
                      MarketStore.catalog.count, stats?.universeCount ?? 0, inds.count]
        let labels = ["A股", "ETF", "估值", "宏观", "全球", "行业"]
        return labels.enumerated().map { index, label in
            (index, counts[index] > 0 ? "\(label) \(counts[index])" : label)
        }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 10) {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass").font(.system(size: 14)).foregroundStyle(theme.accent)
                    TextField("拼音缩写/代码/简称 (如 zjky, cyb, hs300, nvda)", text: $query)
                        .font(.system(size: 14)).foregroundStyle(theme.ink)
                        .focused($searchFocused)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    if !query.isEmpty {
                        Button { query = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(theme.inkMuted) }
                    }
                }
                .padding(.horizontal, 12).padding(.vertical, 10)
                .liquidGlassInset(cornerRadius: 12)
                .padding(.horizontal, 16)

                if !qTrim.isEmpty {
                    List {
                        ForEach(hits) { h in
                            if let wi = h.watchItem {
                                addRow(wi)
                            }
                        }
                    }
                    .listStyle(.plain)
                    .scrollContentBackground(.hidden)
                    .overlay {
                        if resolvedQuery != qTrim {
                            ProgressView("正在查找…")
                        } else if hits.isEmpty {
                            VStack(spacing: 8) {
                                Image(systemName: "magnifyingglass").font(.title2)
                                Text("未找到可加入自选的标的").font(.headline)
                                Text("试试证券代码、简称或拼音首字母").font(.subheadline)
                            }
                            .foregroundStyle(theme.inkSecondary)
                        }
                    }
                } else {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(categoryLabels, id: \.0) { idx, title in
                                let active = tab == idx
                                Button {
                                    RadarHaptics.selection()
                                    tab = idx
                                } label: {
                                    Text(title)
                                        .font(.system(size: 12, weight: active ? .bold : .medium))
                                        .foregroundStyle(active ? theme.onAccent : theme.inkSecondary)
                                        .padding(.horizontal, 11).padding(.vertical, 6.5)
                                        .background(Capsule().fill(active ? theme.accent : theme.cardSecondary))
                                }.buttonStyle(.plain)
                            }
                        }
                        .padding(.horizontal, 16)
                    }

                    List {
                        switch tab {
                        case 0:
                            if (stats?.stocksCount ?? 0) > stocks.count {
                                Text("按成交额展示前 \(stocks.count) 只，可搜索全部 A 股")
                                    .font(.footnote).foregroundStyle(theme.inkSecondary)
                            }
                            ForEach(stocks) { st in
                                addRow(UniversalWatchItem(
                                    kind: .stock, key: st.symbol, title: st.name,
                                    subtitle: "A股 \(st.code) · 市值 \(Fmt.num(st.mktcapYi, digits: 0))亿 · PE \(st.pe > 0 ? Fmt.num(st.pe, digits: 1) : "亏")",
                                    market: "CN", currency: "¥", extraCode: st.code
                                ))
                            }
                        case 1:
                            if (stats?.fundsCount ?? 0) > funds.count {
                                Text("按成交额展示前 \(funds.count) 只，可搜索全部场内基金")
                                    .font(.footnote).foregroundStyle(theme.inkSecondary)
                            }
                            ForEach(funds) { fn in
                                addRow(UniversalWatchItem(
                                    kind: .etf, key: fn.symbol, title: fn.name,
                                    subtitle: "\(fn.fundType) \(fn.code) · 日额 \(Fmt.num(fn.amountYi, digits: 2))亿",
                                    market: "ETF", currency: "¥", extraCode: fn.code
                                ))
                            }
                        case 2:
                            let evas = store.data?.eva.items ?? []
                            ForEach(evas) { ev in
                                addRow(UniversalWatchItem(
                                    kind: .valuation, key: ev.code, title: ev.name,
                                    subtitle: "\(ev.code) · PE \(Fmt.num(ev.pe, digits: 1)) · 息 \(Fmt.num(ev.div, digits: 2))%",
                                    market: "EVA", currency: "", extraCode: ev.code
                                ))
                            }
                        case 3:
                            ForEach(MarketStore.catalog) { d in
                                addRow(UniversalWatchItem(
                                    kind: .catalog, key: d.id, title: d.title,
                                    subtitle: d.subtitle, market: "MACRO", currency: d.unit
                                ))
                            }
                        case 4:
                            ForEach(Array(globals)) { u in
                                let cur: String = (u.market == "US" || u.market == "CRYPTO") ? "$" : (u.market == "HK" ? "HK$" : "¥")
                                addRow(UniversalWatchItem(
                                    kind: .global, key: u.symbol, title: u.name,
                                    subtitle: "\(u.market) · \(u.sector) · \(u.signalTag)",
                                    market: u.market, currency: cur, extraCode: u.symbol
                                ))
                            }
                        default:
                            ForEach(inds) { ind in
                                addRow(UniversalWatchItem(
                                    kind: .sector, key: ind.industry, title: ind.industry,
                                    subtitle: "\(ind.stockCount)只成分股 · 中位PE \(Fmt.num(ind.medianPe, digits: 1)) · 均ROE \(Fmt.num(ind.avgRoe, digits: 1))%",
                                    market: "SECTOR", currency: "", extraCode: ind.industry, isConcept: false
                                ))
                            }
                        }
                    }
                    .listStyle(.plain)
                    .scrollContentBackground(.hidden)
                }
            }
            .padding(.top, 8)
            .background(AmbientCanvasBackground())
            .navigationTitle("添加任意指标至自选")
            .marketTask(id: updater.hotDBSuccessMessage) {
                let defaults = await Task.detached(priority: .utility) {
                    let stocks = UniverseDB.shared.queryCNStocks(query: "", preset: .hotAmount, sort: .amountDesc, limit: 60)
                    let funds = UniverseDB.shared.queryCNFunds(query: "", limit: 60)
                    let globals = UniverseDB.shared.queryUniverseAssets(market: "ALL", query: "", sortBy: "trend")
                    let inds = UniverseDB.shared.fetchIndustryStats(query: "", sortBy: "score", limit: 2000)
                    return (stocks, funds, globals, inds, UniverseDB.shared.fetchStats())
                }.value
                guard !Task.isCancelled else { return }
                stocks = defaults.0
                funds = defaults.1
                globals = defaults.2
                inds = defaults.3
                stats = defaults.4
            }
            .marketTask(id: [qTrim, updater.hotDBSuccessMessage ?? "", String(store.data?.eva.items.count ?? 0)]) {
                let requested = qTrim
                resolvedQuery = nil
                hits = []
                guard !requested.isEmpty else { return }
                let rows = await PinyinSearchEngine.shared.lookup(requested, evaItems: store.data?.eva.items ?? [])
                guard !Task.isCancelled, requested == qTrim else { return }
                hits = rows
                resolvedQuery = requested
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("完成") { dismiss() }.fontWeight(.bold)
                }
            }
            .onAppear {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                    searchFocused = true
                }
            }
        }
    }

    private func addRow(_ item: UniversalWatchItem) -> some View {
        let watched = store.isUniversalWatched(kind: item.kind, key: item.key)
        return Button {
            RadarHaptics.light()
            store.toggleUniversalWatch(item)
        } label: {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2.5) {
                    Text(item.title).font(.system(size: 14, weight: .bold)).foregroundStyle(theme.ink)
                    Text(item.subtitle).font(.system(size: 11, design: .monospaced)).foregroundStyle(theme.inkMuted).lineLimit(1)
                }
                Spacer()
                Image(systemName: watched ? "star.fill" : "star")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(watched ? theme.accent : theme.inkMuted.opacity(0.6))
            }
            .padding(.vertical, 3)
        }
        .accessibilityValue(watched ? "已在自选" : "未加入自选")
        .accessibilityHint(watched ? "轻点移出自选" : "轻点加入自选")
        .listRowBackground(theme.glassListRow)
    }
}
