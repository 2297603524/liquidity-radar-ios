import SwiftUI
import UIKit

// MARK: - 1. 顶级金融终端 Omni-Search 全库拼音秒搜（打开即弹输入法 + 拼音首字母 zjky + 历史 + 热门 + 一键加自选）

private struct RecentViewedTarget: Codable, Identifiable, Equatable {
    var id: String { "\(kindRaw)|\(symbol)" }
    var kindRaw: String
    var symbol: String
    var code: String
    var name: String
    var subtitle: String
    var market: String
    var currency: String
    var extraTargetSymbol: String
    var extraTargetName: String
}

struct GlobalSearchSheet: View {
    @EnvironmentObject private var store: MarketStore
    @EnvironmentObject private var router: AppRouter
    @Environment(\.radarTheme) private var theme
    @Environment(\.dismiss) private var dismiss

    @State private var query: String = ""
    @State private var selectedCategory: OmniSearchCategory = .all
    @State private var resolvedQuery = ""
    @State private var resolvedCategory: OmniSearchCategory = .all
    @State private var resolvedEntries: [OmniSearchEntry] = []
    private var searchReady: Bool { resolvedQuery == qTrim && resolvedCategory == selectedCategory }
    private var results: [OmniSearchEntry] { searchReady ? resolvedEntries : [] }
    @State private var categoryCounts: [OmniSearchCategory: Int] = [:]
    @State private var searchHistory: [String] = []
    @State private var recentViewed: [RecentViewedTarget] = []
    @State private var isIndexing: Bool = false
    @FocusState private var isSearchFocused: Bool

    private static let recentViewedKey = "lr.v13.search.recentViewed"

    private let semanticQuickChips: [(label: String, query: String)] = [
        ("低估指数", "低估"),
        ("低波净流入", "低波 净流入"),
        ("跑赢沪深300", "跑赢沪深300"),
        ("低 PE 绩优", "低pe 绩优"),
        ("冰点", "冰点"),
        ("双低转债", "双低"),
        ("高股息", "高股息"),
        ("北向重仓", "北向"),
        ("领涨行业", "领涨"),
        ("筑底反转", "反转"),
        ("财务F9", "F9")
    ]

    private let hotSearches: [(label: String, query: String)] = [
        ("紫金矿业 (zjky)", "zjky"),
        ("贵州茅台 (gzmt)", "gzmt"),
        ("创业板指", "创业板指"),
        ("北证50", "北证50"),
        ("COMEX黄金", "黄金"),
        ("NVDA", "NVDA"),
        ("沪深300", "沪深300"),
        ("中证A500", "中证A500"),
        ("恒生科技", "恒生科技"),
        ("原油", "原油")
    ]

    private var qTrim: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }

    private func loadRecentViewed() -> [RecentViewedTarget] {
        guard let raw = UserDefaults.standard.data(forKey: Self.recentViewedKey),
              let arr = try? JSONDecoder().decode([RecentViewedTarget].self, from: raw) else {
            return []
        }
        return arr
    }

    private func recordRecentViewed(_ entry: OmniSearchEntry) {
        let item = RecentViewedTarget(
            kindRaw: entry.kind.rawValue,
            symbol: entry.symbol,
            code: entry.code,
            name: entry.name,
            subtitle: entry.subtitle,
            market: entry.market,
            currency: entry.currency,
            extraTargetSymbol: entry.extraTargetSymbol,
            extraTargetName: entry.extraTargetName
        )
        var list = recentViewed.filter { $0.id != item.id }
        list.insert(item, at: 0)
        recentViewed = Array(list.prefix(8))
        if let enc = try? JSONEncoder().encode(recentViewed) {
            UserDefaults.standard.set(enc, forKey: Self.recentViewedKey)
        }
    }

    private func openRecent(_ item: RecentViewedTarget) {
        isSearchFocused = false
        RadarHaptics.light()
        switch OmniSearchKind(rawValue: item.kindRaw) ?? .stock {
        case .catalog:
            router.dismissOverlaysAndPush(.assetDetail(id: item.symbol))
        case .valuation:
            router.dismissOverlaysAndPush(.valuationDetail(code: item.code))
        case .industry:
            router.dismissOverlaysAndPush(.sectorDetail(code: item.symbol, name: item.name, isConcept: false))
        case .chapter:
            router.dismissOverlaysAndPush(.playbookDetail(id: item.symbol))
        case .crisis:
            router.dismissOverlaysAndPush(.crisisDetail(id: item.symbol))
        case .cbond:
            router.dismissOverlaysAndPush(.universeStockDetail(
                symbol: item.extraTargetSymbol.isEmpty ? item.symbol : item.extraTargetSymbol,
                title: item.extraTargetName.isEmpty ? item.name : item.extraTargetName,
                subtitle: item.subtitle, market: "CN", currency: "¥", price: 0, pct: 0
            ))
        case .stock, .etf, .flagship:
            let live = store.liveQuote(for: item.symbol)
            router.dismissOverlaysAndPush(.universeStockDetail(
                symbol: item.symbol, title: item.name, subtitle: item.subtitle,
                market: item.market, currency: item.currency,
                price: live?.price ?? 0, pct: live?.pct ?? 0
            ))
        }
    }

    private func highlightedName(_ text: String, query q: String) -> AttributedString {
        var attr = AttributedString(text)
        attr.foregroundColor = theme.ink
        let trimmed = q.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return attr }
        for token in trimmed.split(separator: " ").map(String.init) where !token.isEmpty {
            if let range = attr.range(of: token, options: .caseInsensitive) {
                attr[range].foregroundColor = theme.accent
            }
        }
        return attr
    }

    private func metricToneColor(_ tone: Int) -> Color {
        switch tone {
        case 1:  return theme.upRed
        case 2:  return theme.rawGreen
        case -1: return theme.orange
        default: return theme.accent
        }
    }

    private func recordHistory(_ text: String) {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        var list = searchHistory.filter { $0.caseInsensitiveCompare(t) != .orderedSame }
        list.insert(t, at: 0)
        searchHistory = Array(list.prefix(12))
        UserDataVault.shared.saveSearchHistory(searchHistory)
    }

    private func openEntry(_ entry: OmniSearchEntry) {
        isSearchFocused = false
        recordHistory(qTrim.isEmpty ? entry.name : qTrim)
        recordRecentViewed(entry)
        RadarHaptics.light()
        switch entry.kind {
        case .catalog:
            router.dismissOverlaysAndPush(.assetDetail(id: entry.symbol))
        case .valuation:
            router.dismissOverlaysAndPush(.valuationDetail(code: entry.code))
        case .industry:
            router.dismissOverlaysAndPush(.sectorDetail(code: entry.symbol, name: entry.name, isConcept: false))
        case .chapter:
            router.dismissOverlaysAndPush(.playbookDetail(id: entry.symbol))
        case .crisis:
            router.dismissOverlaysAndPush(.crisisDetail(id: entry.symbol))
        case .cbond:
            router.dismissOverlaysAndPush(.universeStockDetail(
                symbol: entry.extraTargetSymbol.isEmpty ? entry.symbol : entry.extraTargetSymbol,
                title: entry.extraTargetName.isEmpty ? entry.name : entry.extraTargetName,
                subtitle: entry.subtitle, market: "CN", currency: "¥", price: entry.price, pct: entry.pct
            ))
        case .stock, .etf, .flagship:
            let live = store.liveQuote(for: entry.symbol)
            router.dismissOverlaysAndPush(.universeStockDetail(
                symbol: entry.symbol, title: entry.name, subtitle: entry.subtitle,
                market: entry.market, currency: entry.currency,
                price: live?.price ?? entry.price, pct: live?.pct ?? entry.pct
            ))
        }
    }

    private func badgeColor(_ kind: OmniSearchKind) -> Color {
        switch kind {
        case .stock:     return theme.upRed
        case .etf:       return theme.blue
        case .flagship:  return theme.purple
        case .valuation: return theme.rawGreen
        case .cbond:     return theme.orange
        case .industry:  return theme.teal
        default:         return theme.accent
        }
    }

    @ViewBuilder
    private var searchHeader: some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            GlassEffectContainer(spacing: 6) { searchControls }
        } else {
            searchControls
        }
        #else
        searchControls
        #endif
    }

    private var searchControls: some View {
        HStack(spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(.body.weight(.medium))
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                TextField("代码、拼音或关键词", text: $query)
                    .font(.body)
                    .foregroundStyle(theme.ink)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .submitLabel(.search)
                    .focused($isSearchFocused)
                    .onSubmit {
                        if let first = results.first { openEntry(first) }
                    }
                if !query.isEmpty {
                    Button {
                        query = ""
                        isSearchFocused = true
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.secondary)
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("清空搜索词")
                }
            }
            .padding(.leading, 16)
            .padding(.trailing, query.isEmpty ? 16 : 2)
            .frame(minHeight: 48)
            .radarFloatingGlass(in: Capsule())

            Button {
                isSearchFocused = false
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.body.weight(.medium))
                    .foregroundStyle(theme.ink)
                    .frame(width: 48, height: 48)
                    .contentShape(Circle())
                    .radarFloatingGlass(in: Circle(), interactive: true)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("取消搜索")
        }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                searchHeader
                    .padding(.horizontal, 16)
                    .padding(.vertical, 14)

                // 分类筛选条（含实时命中计数）
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(OmniSearchCategory.allCases) { cat in
                            let active = selectedCategory == cat
                            let cnt = resolvedQuery == qTrim ? (categoryCounts[cat] ?? 0) : 0
                            let titleText = (!qTrim.isEmpty && cnt > 0) ? "\(cat.rawValue) \(cnt)" : cat.rawValue
                            Button {
                                RadarHaptics.selection()
                                selectedCategory = cat
                            } label: {
                                Text(titleText)
                                    .font(.system(size: 12, weight: active ? .bold : .medium))
                                    .foregroundStyle(active ? theme.ink : theme.inkSecondary)
                                    .padding(.horizontal, 11)
                                    .padding(.vertical, 6)
                                    .background(active ? theme.ink.opacity(0.11) : Color.clear, in: Capsule())
                            }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(active ? .isSelected : [])
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 8)
                }

                ScrollView(.vertical, showsIndicators: true) {
                    VStack(alignment: .leading, spacing: 14) {
                        if qTrim.isEmpty {
                            emptyQueryDiscoveryView
                        } else if !searchReady || (isIndexing && results.isEmpty) {
                            RadarLoadingSkeletonView(rows: 4, message: "正在搜索全市场…")
                        } else if results.isEmpty {
                            RadarEmptyStateView(
                                icon: "magnifyingglass",
                                title: "未找到「\(qTrim)」",
                                message: "支持 6 位代码、中文简称及拼音首字母缩写（如 zjky、gzmt、cyb、bz50、au、nvda）。",
                                primaryTitle: "清空搜索词"
                            ) {
                                query = ""
                                isSearchFocused = true
                            }
                        } else {
                            HStack {
                                Text("命中 \(results.count) 条 · 拼音/代码智能排序")
                                    .font(.system(size: 11, design: .monospaced))
                                    .foregroundStyle(theme.inkMuted)
                                Spacer()
                                Text("右侧点星标一键加自选")
                                    .font(.system(size: 10.5))
                                    .foregroundStyle(theme.inkMuted)
                            }
                            .padding(.horizontal, 2)

                            LazyVStack(spacing: 0) {
                                ForEach(results) { entry in
                                    VStack(spacing: 0) {
                                        searchResultRow(entry)
                                        if entry.id != results.last?.id {
                                            Divider().overlay(theme.hairline).padding(.leading, 14)
                                        }
                                    }
                                }
                            }
                            .radarCard(padding: 0)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                }
                .scrollDismissesKeyboard(.interactively)
            }
            .background(AmbientCanvasBackground())
            .navigationBarHidden(true)
            .onAppear {
                searchHistory = UserDataVault.shared.loadSearchHistory()
                recentViewed = loadRecentViewed()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
                    isSearchFocused = true
                }
                Task.detached(priority: .userInitiated) {
                    PinyinSearchEngine.shared.ensureIndexBuilt()
                }
            }
            .marketTask(id: [qTrim, selectedCategory.rawValue, String(store.data?.eva.items.count ?? 0)]) {
                let rawQ = qTrim
                let cat = selectedCategory
                guard !rawQ.isEmpty else {
                    isIndexing = false
                    resolvedQuery = ""
                resolvedEntries = []
                    categoryCounts = [:]
                    return
                }
                isIndexing = true
                try? await Task.sleep(nanoseconds: 70_000_000)
                guard !Task.isCancelled else { return }
                let evaItems = store.data?.eva.items ?? []
                let worker = Task.detached(priority: .userInitiated) {
                    PinyinSearchEngine.shared.searchWithCounts(query: rawQ, category: cat, evaItems: evaItems, limit: 60)
                }
                let pack = await withTaskCancellationHandler(operation: { await worker.value },
                                                             onCancel: { worker.cancel() })
                guard !Task.isCancelled else { return }
                guard qTrim == rawQ, selectedCategory == cat else { return }
            resolvedEntries = pack.entries
            resolvedCategory = cat
            resolvedQuery = rawQ
                categoryCounts = pack.counts
                isIndexing = false
                let liveTargets = pack.entries.prefix(20).compactMap { entry -> (String, String)? in
                    guard entry.kind == .stock || entry.kind == .etf || entry.kind == .flagship else { return nil }
                    return (entry.symbol, entry.market)
                }
                if !liveTargets.isEmpty {
                    await store.refreshLiveBatchQuotes(symbols: liveTargets, force: false)
                }
            }
        }
    }

    @ViewBuilder
    private var emptyQueryDiscoveryView: some View {
        // 0. 最近浏览直达
        if !recentViewed.isEmpty {
            VStack(alignment: .leading, spacing: 9) {
                HStack {
                    Label("最近浏览", systemImage: "eye.fill")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(theme.ink)
                    Spacer()
                    Button("清除") {
                        RadarHaptics.light()
                        recentViewed = []
                        UserDefaults.standard.removeObject(forKey: Self.recentViewedKey)
                    }
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(theme.inkMuted)
                }
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 7) {
                        ForEach(recentViewed) { item in
                            Button {
                                openRecent(item)
                            } label: {
                                HStack(spacing: 4) {
                                    Text(item.name)
                                        .font(.system(size: 12, weight: .bold))
                                        .foregroundStyle(theme.ink)
                                    if !item.code.isEmpty && item.code != item.name {
                                        Text(item.code)
                                            .font(.system(size: 10, design: .monospaced))
                                            .foregroundStyle(theme.inkMuted)
                                    }
                                }
                                .padding(.horizontal, 10).padding(.vertical, 6)
                                .liquidGlassInset(cornerRadius: 10)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            .radarCard(padding: 13)
        }

        // 1. 搜索历史
        if !searchHistory.isEmpty {
            VStack(alignment: .leading, spacing: 9) {
                HStack {
                    Label("最近搜索", systemImage: "clock.arrow.circlepath")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(theme.ink)
                    Spacer()
                    Button("清空") {
                        RadarHaptics.light()
                        searchHistory = []
                        UserDataVault.shared.saveSearchHistory([])
                    }
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(theme.inkMuted)
                }
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 7) {
                        ForEach(searchHistory, id: \.self) { hist in
                            Button {
                                RadarHaptics.selection()
                                query = hist
                            } label: {
                                Text(hist)
                                    .font(.system(size: 12.5, weight: .semibold))
                                    .foregroundStyle(theme.inkSecondary)
                                    .padding(.horizontal, 11).padding(.vertical, 6)
                                    .background(Capsule().fill(theme.cardSecondary))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            .radarCard(padding: 13)
        }

        // 1.5 语义量化快搜标签（直连 40 表量化/估值/行业 RRG）
        VStack(alignment: .leading, spacing: 9) {
            Label("量化快搜 · 空格组合多个条件", systemImage: "sparkles")
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(theme.blue)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 7) {
                    ForEach(semanticQuickChips, id: \.query) { item in
                        Button {
                            RadarHaptics.selection()
                            query = item.query
                        } label: {
                            Text(item.label)
                                .font(.system(size: 12, weight: .bold))
                                .foregroundStyle(theme.blue)
                                .padding(.horizontal, 11).padding(.vertical, 6)
                                .background(Capsule().fill(theme.blue.opacity(0.13)))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .radarCard(padding: 13)

        // 2. 热门秒搜（含拼音首字母示例）
        VStack(alignment: .leading, spacing: 9) {
            Label("热门秒搜（支持拼音首字母如 zjky / gzmt / au）", systemImage: "flame.fill")
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(theme.accent)

            LazyVGrid(columns: [GridItem(.adaptive(minimum: 105), spacing: 8)], spacing: 8) {
                ForEach(hotSearches, id: \.query) { item in
                    Button {
                        RadarHaptics.selection()
                        query = item.query
                    } label: {
                        Text(item.label)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(theme.ink)
                            .lineLimit(1)
                            .frame(maxWidth: .infinity)
                            .padding(.horizontal, 8).padding(.vertical, 7.5)
                            .liquidGlassInset(cornerRadius: 10)
                    }
                    .buttonStyle(ScalePressStyle())
                }
            }
        }
        .radarCard(padding: 13)

        // 3. 高频投研工具直达
        VStack(alignment: .leading, spacing: 9) {
            Text("机构终端直达").font(.system(size: 13, weight: .bold)).foregroundStyle(theme.ink)
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                quickJumpTile("国家队持仓", "汇金/证金/宽基ETF", "shield.lefthalf.filled", theme.upRed) {
                    router.dismissOverlaysAndPush(.nationalTeam(initialTab: 0))
                }
                quickJumpTile("5,504 A股选股", "多因子实时筛股", "line.3.horizontal.decrease.circle.fill", theme.blue) {
                    router.dismissOverlaysAndPush(.stockScreener(initialMode: 0, initialPreset: "成交活跃"))
                }
                quickJumpTile("智能定投实验", "全历史XIRR回测", "calendar.badge.clock", theme.rawGreen) {
                    router.dismissOverlaysAndPush(.dcaSimulator(initialCode: "SH000300"))
                }
                quickJumpTile("策略回测工坊", "11大机构策略验证", "waveform.path.ecg", theme.accent) {
                    router.dismissOverlaysAndPush(.strategyBacktest(symbol: "sh600519", name: "贵州茅台"))
                }
            }
        }
        .radarCard(padding: 13)
    }

    private func quickJumpTile(_ title: String, _ sub: String, _ icon: String, _ col: Color, action: @escaping () -> Void) -> some View {
        Button {
            RadarHaptics.light()
            action()
        } label: {
            HStack(spacing: 9) {
                Image(systemName: icon).font(.system(size: 16, weight: .bold)).foregroundStyle(col)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.system(size: 13, weight: .bold)).foregroundStyle(theme.ink).lineLimit(1)
                    Text(sub).font(.system(size: 10.5)).foregroundStyle(theme.inkMuted).lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .padding(10)
            .liquidGlassInset(cornerRadius: 11)
        }
        .buttonStyle(ScalePressStyle())
    }

    private func searchResultRow(_ entry: OmniSearchEntry) -> some View {
        let live = store.liveQuote(for: entry.symbol)
        let displayPx: Double? = {
            if let lp = live?.price { return lp }
            if entry.kind == .catalog { return store.series(for: entry.symbol).last?.value }
            return entry.price > 0 ? entry.price : nil
        }()
        let displayPct: Double? = {
            if let lp = live?.pct { return lp }
            if entry.kind == .catalog { return store.series(for: entry.symbol).dayPct }
            return entry.kind == .valuation ? nil : entry.pct
        }()
        let col = badgeColor(entry.kind)

        return HStack(spacing: 10) {
            Button {
                openEntry(entry)
            } label: {
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            Text(entry.kind.badgeText)
                                .font(.system(size: 9.5, weight: .bold))
                                .foregroundStyle(col)
                                .padding(.horizontal, 5.5).padding(.vertical, 1.5)
                                .background(Capsule().fill(col.opacity(0.14)))
                            Text(highlightedName(entry.name, query: qTrim))
                                .font(.system(size: 14.5, weight: .bold))
                                .lineLimit(1)
                            if !entry.badgeMetric.isEmpty {
                                let mCol = metricToneColor(entry.badgeTone)
                                Text(entry.badgeMetric)
                                    .font(.system(size: 9, weight: .bold, design: .monospaced))
                                    .foregroundStyle(mCol)
                                    .padding(.horizontal, 5).padding(.vertical, 1.5)
                                    .background(Capsule().fill(mCol.opacity(0.14)))
                                    .lineLimit(1)
                            }
                            if !entry.code.isEmpty && entry.code != entry.name {
                                Text(entry.code)
                                    .font(.system(size: 11, design: .monospaced))
                                    .foregroundStyle(theme.inkMuted)
                                    .lineLimit(1)
                            }
                        }
                        Text(entry.subtitle)
                            .font(.system(size: 11))
                            .foregroundStyle(theme.inkMuted)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 4)
                    if let px = displayPx {
                        VStack(alignment: .trailing, spacing: 2) {
                            let digits = entry.kind == .etf ? 3 : 2
                            let prefix = entry.kind == .catalog ? "" : entry.currency
                            let suffix = entry.kind == .catalog ? entry.currency : ""
                            Text("\(prefix)\(Fmt.num(px, digits: digits))\(suffix)")
                                .font(.system(size: 13.5, weight: .bold, design: .monospaced))
                                .foregroundStyle(theme.ink)
                            if let pct = displayPct {
                                Text(Fmt.signed(pct, digits: 2, suffix: "%"))
                                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                                    .foregroundStyle(pct > 0 ? theme.upRed : (pct < 0 ? theme.downGreen : theme.inkMuted))
                            }
                        }
                    }
                }
                .padding(.leading, 14)
                .padding(.vertical, 11)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if let wi = entry.watchItem {
                HStack(spacing: 6) {
                    if entry.kind == .stock || entry.kind == .etf || entry.kind == .flagship || (entry.kind == .catalog && !entry.isRelatedRecord) || entry.kind == .valuation {
                        Button {
                            RadarHaptics.light()
                            router.activeSheet = .createAlert(assetId: entry.symbol)
                        } label: {
                            Image(systemName: "bell")
                                .font(.system(size: 13.5, weight: .semibold))
                                .foregroundStyle(theme.inkMuted)
                                .frame(width: 28, height: 28)
                        }
                        .buttonStyle(.plain)
                    }
                    UniversalWatchStarButton(item: wi)
                }
                .padding(.trailing, 14)
            } else {
                Image(systemName: "chevron.right")
                    .font(.system(size: 10))
                    .foregroundStyle(theme.inkMuted)
                    .padding(.trailing, 14)
            }
        }
        .contextMenu {
            if let wi = entry.watchItem {
                Button {
                    RadarHaptics.light()
                    store.toggleUniversalWatch(wi)
                } label: {
                    Label(store.isUniversalWatched(kind: wi.kind, key: wi.key) ? "移出自选" : "加入自选", systemImage: "star")
                }
            }
            if entry.kind == .stock || entry.kind == .etf || entry.kind == .flagship || (entry.kind == .catalog && !entry.isRelatedRecord) || entry.kind == .valuation {
                Button {
                    RadarHaptics.light()
                    router.activeSheet = .createAlert(assetId: entry.kind == .valuation ? entry.code : entry.symbol)
                } label: {
                    Label("新建智能预警", systemImage: "bell.badge")
                }
            }
            if entry.kind == .stock || entry.kind == .etf || entry.kind == .flagship || (entry.kind == .catalog && !entry.isRelatedRecord) {
                Button {
                    RadarHaptics.light()
                    router.dismissOverlaysAndPush(.strategyBacktest(symbol: entry.symbol, name: entry.name))
                } label: {
                    Label("策略回测验证", systemImage: "waveform.path.ecg")
                }
            }
            if entry.kind == .valuation {
                Button {
                    RadarHaptics.light()
                    router.dismissOverlaysAndPush(.dcaSimulator(initialCode: entry.code))
                } label: {
                    Label("智能定投精测", systemImage: "calendar.badge.clock")
                }
            }
        }
    }
}

