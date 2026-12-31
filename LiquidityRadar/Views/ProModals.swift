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

// MARK: - 1.5 自选观察快捷管理器

struct WatchlistManagerSheet: View {
    @EnvironmentObject private var store: MarketStore
    @Environment(\.radarTheme) private var theme
    @Environment(\.dismiss) private var dismiss

    @State private var query: String = ""

    private var filtered: [AssetDestination] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return MarketStore.catalog }
        return MarketStore.catalog.filter {
            PinyinHelper.matches(query: q, name: $0.title, code: $0.id, extra: $0.subtitle)
        }
    }

    var body: some View {
        NavigationStack {
            List {
                Section("点击星标添加或移出自选（已选 \(store.universalWatchlist.count) 项）") {
                    if filtered.isEmpty {
                        RadarEmptyStateView(
                            icon: "magnifyingglass",
                            title: "未找到「\(query)」",
                            message: "没有匹配的跨资产或宏观指标，点击下方恢复查看全部目录。",
                            primaryTitle: "清空搜索"
                        ) { query = "" }
                    } else {
                        ForEach(filtered) { asset in
                            let starred = store.isWatched(asset.id)
                            Button {
                                RadarHaptics.light()
                                store.toggleWatchlist(asset.id)
                            } label: {
                                HStack(spacing: 12) {
                                    Image(systemName: starred ? "star.fill" : "star")
                                        .font(.system(size: 16, weight: .semibold))
                                        .foregroundStyle(starred ? theme.accent : theme.inkMuted)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(asset.title).font(.system(size: 14.5, weight: .bold)).foregroundStyle(theme.ink)
                                        Text(asset.subtitle).font(.system(size: 11.5)).foregroundStyle(theme.inkMuted).lineLimit(1)
                                    }
                                    Spacer()
                                    let s = store.series(for: asset.id)
                                    Text(Fmt.num(s.last?.value, digits: asset.digits) + asset.unit)
                                        .font(.system(size: 12.5, weight: .semibold, design: .monospaced))
                                        .foregroundStyle(theme.inkSecondary)
                                }
                            }
                        }
                    }
                }
                .listRowBackground(theme.glassListRow)
            }
            .scrollContentBackground(.hidden)
            .scrollDismissesKeyboard(.interactively)
            .background(AmbientCanvasBackground())
            .navigationTitle("管理自选观察")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "筛选宏观与宽基（支持拼音首字母）")
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("恢复推荐") { store.restoreDefaultWatchlist() }
                        .font(.system(size: 13.5, weight: .medium))
                }
                ToolbarItem(placement: .navigationBarTrailing) { Button("完成") { dismiss() }.fontWeight(.bold) }
            }
        }
    }
}

// MARK: - 2. 全面重做的智能阈值预警中心（支持全市场 A股/ETF/全球/宏观 + 距触发进度条 + 4 种触发条件 + 测试推送）

private enum AlertSheetMode: Identifiable {
    case create
    case edit(PriceAlert)

    var id: String {
        switch self {
        case .create: return "create"
        case .edit(let a): return "edit-\(a.id)"
        }
    }
}

struct AlertCenterSheet: View {
    @EnvironmentObject private var store: MarketStore
    @EnvironmentObject private var alertStatus: MarketAlertStatusStore
    @EnvironmentObject private var router: AppRouter
    @Environment(\.radarTheme) private var theme
    @Environment(\.dismiss) private var dismiss

    @State private var activeSheet: AlertSheetMode? = nil
    @State private var showClearConfirm: Bool = false
    @State private var filterTab: Int = 0 // 0=全部, 1=已触发, 2=监控中, 3=触发记录
    @State private var isRefreshing: Bool = false
    @State private var showPushSettings: Bool = false
    @State private var webhookDraft: String = ""
    @State private var testingWebhook: Bool = false
    @State private var webhookFeedback: String = ""

    private var filteredAlerts: [PriceAlert] {
        guard filterTab == 1 || filterTab == 2 else { return store.alerts }
        return store.alerts.filter { alert in
            let snap = store.alertCurrentSnapshot(for: alert)
            let hit = snap.isFresh && alert.isTriggered(
                currentValue: snap.value,
                dayPct: snap.dayPct,
                valTemp: snap.valTemp,
                quantScore: snap.quantScore,
                rsi14: snap.rsi14,
                marketBreadth: snap.marketBreadth
            )
            switch filterTab {
            case 1: return hit
            case 2: return alert.enabled && !hit
            default: return true
            }
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView(.vertical, showsIndicators: true) {
                VStack(alignment: .leading, spacing: 13) {
                    // 顶部监控仪表盘（含真实通知权限诊断与前往系统设置入口）
                    alertDashboardCard

                    // 定时任务及触发转发
                    pushScheduleAndWebhookCard

                    // 一键快捷预警模板（含全A冰点 + 持仓止盈止损 + 定投计划温度）
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 7) {
                            quickPresetChip("全A冰点 <20%") {
                                store.addAlert(PriceAlert(assetId: "all_a_breadth", assetTitle: "全A站上MA20宽度", unit: "%", condition: .regimeBreadthBelow, threshold: 20.0, note: "全A冰点区逆向加仓信号", market: "REGIME", symbol: "all_a_breadth", createdAt: UserDataVault.isoNow()))
                            }
                            quickPresetChip("一键持仓止盈止损") {
                                store.generatePortfolioAlerts(positions: PortfolioLedgerStore.shared.positions)
                            }
                            quickPresetChip("一键定投温度预警") {
                                store.generateDCAPlanAlerts(plans: DCAPlanStore.shared.plans)
                            }
                            quickPresetChip("沪深300 <25°") {
                                store.addAlert(PriceAlert(assetId: "SH000300", assetTitle: "沪深300 估值温度", unit: "°", condition: .valTempBelow, threshold: 25.0, note: "低估倍投击球区", market: "EVA", symbol: "SH000300", createdAt: UserDataVault.isoNow()))
                            }
                            quickPresetChip("VIX > 25 恐慌") {
                                store.addAlert(PriceAlert(assetId: "vix", assetTitle: "VIX 恐慌指数", unit: "", condition: .above, threshold: 25.0, note: "全球情绪恐慌抄底窗", market: "MACRO", symbol: "vix", createdAt: UserDataVault.isoNow()))
                            }
                            quickPresetChip("黄金 ≥ 4000") {
                                store.addAlert(PriceAlert(assetId: "gold", assetTitle: "COMEX 黄金", unit: "$", condition: .above, threshold: 4000.0, note: "金价关口突破", market: "MACRO", symbol: "gold", createdAt: UserDataVault.isoNow()))
                            }
                            quickPresetChip("茅台跌 ≥ 5%") {
                                store.addAlert(PriceAlert(assetId: "sh600519", assetTitle: "贵州茅台", unit: "¥", condition: .pctDown, threshold: 5.0, note: "核心资产急跌提醒", market: "CN", symbol: "sh600519", createdAt: UserDataVault.isoNow()))
                            }
                        }
                    }

                    // 4 态分段筛选（含真实触发历史记录！）
                    let hitsCnt = store.triggeredAlertCount
                    let activeCnt = store.alerts.filter(\.enabled).count
                    FluidSegmentedBar(
                        options: [
                            (0, "全部 \(store.alerts.count)"),
                            (1, "已触发 \(hitsCnt)"),
                            (2, "监控中 \(max(0, activeCnt - hitsCnt))"),
                            (3, "记录 \(store.alertHistory.count)")
                        ],
                        selection: $filterTab
                    )

                    if filterTab == 3 {
                        alertHistorySection
                    } else if filteredAlerts.isEmpty {
                        RadarEmptyStateView(
                            icon: filterTab == 1 ? "checkmark.shield" : "bell.slash",
                            title: filterTab == 1 ? "当前暂无触发的预警" : "尚未设置预警规则",
                            message: "支持沪深北、港美股行情，以及有数据的估值、评分、RSI 与市场宽度。数据过期时暂停提醒。",
                            primaryTitle: "新建智能预警",
                            primaryAction: { activeSheet = .create },
                            secondaryTitle: store.alerts.isEmpty ? "恢复推荐宏观预警" : nil,
                            secondaryAction: store.alerts.isEmpty ? { store.restoreDefaultAlerts() } : nil
                        )
                    } else {
                        LazyVStack(spacing: 10) {
                            ForEach(filteredAlerts) { alert in
                                alertCard(alert)
                            }
                        }
                    }
                }
                .padding(16)
            }
            .refreshable {
                await store.refreshAlertQuotes()
            }
            .background(AmbientCanvasBackground())
            .navigationTitle("智能预警中心")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button {
                        RadarHaptics.light()
                        activeSheet = .create
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "plus.circle.fill")
                            Text("新建")
                        }
                        .font(.system(size: 14, weight: .bold))
                    }
                }
                ToolbarItemGroup(placement: .navigationBarTrailing) {
                    if !store.alerts.isEmpty {
                        Button("清空") { showClearConfirm = true }
                            .font(.system(size: 13.5, weight: .medium))
                            .foregroundStyle(theme.rawRed)
                    }
                    Button("完成") { dismiss() }.fontWeight(.bold)
                }
            }
            .confirmationDialog("确认清空全部 \(store.alerts.count) 条预警规则？", isPresented: $showClearConfirm, titleVisibility: .visible) {
                Button("清空全部预警", role: .destructive) {
                    withAnimation { store.clearAllAlerts() }
                }
                Button("取消", role: .cancel) {}
            }
            .sheet(item: $activeSheet) { mode in
                switch mode {
                case .create:
                    CreateAlertSheet(initialAssetId: "gold")
                        .environmentObject(store)
                        .environment(\.radarTheme, theme)
                        .preferredColorScheme(theme.colorScheme)
                        .liquidGlassSheetBackdrop()
                case .edit(let alert):
                    CreateAlertSheet(initialAssetId: alert.assetId, editingAlert: alert)
                        .environmentObject(store)
                        .environment(\.radarTheme, theme)
                        .preferredColorScheme(theme.colorScheme)
                        .liquidGlassSheetBackdrop()
                }
            }
            .task {
                webhookDraft = store.alertPrefs.webhookURL
                await store.checkNotificationChannels()
                await store.hydrateAlertDBCache()
                await store.refreshAlertQuotes()
            }
        }
    }

    private var alertDashboardCard: some View {
        let hits = store.triggeredAlertCount
        let activeCnt = store.alerts.filter(\.enabled).count
        let isDenied = (store.alertAuthStatus == .denied)
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("预警与手机通知").font(.system(size: 15, weight: .bold)).foregroundStyle(theme.ink)
                    Text("监控 \(activeCnt) 条 · 已触发 \(hits) 条 · 上次核验 \(alertStatus.lastAlertCheckAt.map { FastDateFmt.hms($0) } ?? "待检测")")
                        .font(.system(size: 10.5, design: .monospaced)).foregroundStyle(theme.inkMuted)
                }
                Spacer()
                Button {
                    RadarHaptics.light()
                    Task {
                        isRefreshing = true
                        await store.refreshAlertQuotes()
                        isRefreshing = false
                        store.showToast("检测完成，过期或缺失数据不会触发")
                    }
                } label: {
                    if isRefreshing {
                        ProgressView().controlSize(.small)
                    } else {
                        Label("检测", systemImage: "arrow.clockwise")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(theme.onAccent)
                            .padding(.horizontal, 10).padding(.vertical, 6)
                            .background(Capsule().fill(theme.accent))
                    }
                }
                .buttonStyle(.plain)
            }

            HStack(spacing: 8) {
                Button {
                    if isDenied {
                        if let url = URL(string: UIApplication.openSettingsURLString) {
                            UIApplication.shared.open(url)
                        }
                    } else if store.notificationsAuthorized {
                        store.sendTestAlertNotification()
                    } else {
                        store.requestNotificationPermission()
                    }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: store.notificationsAuthorized ? "bell.badge.fill" : (isDenied ? "gearshape.fill" : "bell.slash"))
                            .foregroundStyle(store.notificationsAuthorized ? theme.rawGreen : (isDenied ? theme.rawRed : theme.orange))
                        Text(store.notificationsAuthorized ? "发送 5 秒测试通知 · 可锁屏验证" : (isDenied ? "系统已禁用通知 · 点此前往设置开启" : "点击开启系统手机推送通知"))
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(theme.inkSecondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .liquidGlassInset(cornerRadius: 10)
                }
                .buttonStyle(.plain)
            }

            HStack {
                Text(alertStatus.notificationDiagnosis).font(.caption.monospacedDigit())
                Spacer()
                Button("系统设置") {
                    if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                }.font(.caption.bold())
            }.foregroundStyle(theme.accent)
            if !alertStatus.alertDeliveryStatus.isEmpty {
                Text(alertStatus.alertDeliveryStatus).font(.caption).foregroundStyle(theme.inkSecondary)
            }
            Text("前台约每分钟核验行情，评分和 RSI 使用日线快照。后台由 iOS 决定唤醒时间，退出后不持续盯盘。定时通知独立运行，Webhook 仅在客户端执行时转发。")
                .font(.system(size: 10))
                .foregroundStyle(theme.inkMuted)
                .lineSpacing(2)
        }
        .radarCard(padding: 13, highlight: hits > 0)
    }

    private var pushScheduleAndWebhookCard: some View {
        let p = store.alertPrefs
        let activeSchedules = [p.morningBriefEnabled, p.dcaWindowEnabled, p.closeRecapEnabled].filter { $0 }.count
        let hasWebhook = !p.webhookURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        return VStack(alignment: .leading, spacing: 10) {
            Button {
                RadarHaptics.selection()
                withAnimation(RadarMotion.snappy) { showPushSettings.toggle() }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "antenna.radiowaves.left.and.right")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(theme.blue)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("定时提醒 · 勿扰 · 触发时转发")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(theme.ink)
                        Text("日历定时 \(activeSchedules)/3 · 夜间勿扰\(p.quietHoursEnabled ? "开" : "关") · Webhook \(hasWebhook ? "已配置" : "未配置")")
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundStyle(theme.inkMuted)
                    }
                    Spacer()
                    Image(systemName: showPushSettings ? "chevron.up" : "chevron.down")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(theme.accent)
                }
            }
            .buttonStyle(.plain)

            if showPushSettings {
                Divider().overlay(theme.hairline)

                VStack(spacing: 8) {
                    Toggle("周一至周五 09:20 开盘提醒（含节假日）", isOn: Binding(
                        get: { store.alertPrefs.morningBriefEnabled },
                        set: { val in
                            var n = store.alertPrefs; n.morningBriefEnabled = val
                            store.updateAlertPrefs(n)
                            if val && store.alertAuthStatus == .notDetermined { store.requestNotificationPermission() }
                        }
                    )).font(.system(size: 12.5, weight: .medium)).tint(theme.accent)

                    Toggle("周一至周五 14:40 尾盘定投（含节假日）", isOn: Binding(
                        get: { store.alertPrefs.dcaWindowEnabled },
                        set: { val in
                            var n = store.alertPrefs; n.dcaWindowEnabled = val
                            store.updateAlertPrefs(n)
                            if val && store.alertAuthStatus == .notDetermined { store.requestNotificationPermission() }
                        }
                    )).font(.system(size: 12.5, weight: .medium)).tint(theme.accent)

                    Toggle("周一至周五 15:10 收盘复盘（含节假日）", isOn: Binding(
                        get: { store.alertPrefs.closeRecapEnabled },
                        set: { val in
                            var n = store.alertPrefs; n.closeRecapEnabled = val
                            store.updateAlertPrefs(n)
                            if val && store.alertAuthStatus == .notDetermined { store.requestNotificationPermission() }
                        }
                    )).font(.system(size: 12.5, weight: .medium)).tint(theme.accent)

                    Toggle("夜间勿扰静音（22:00–08:00 仅记录不响铃）", isOn: Binding(
                        get: { store.alertPrefs.quietHoursEnabled },
                        set: { val in
                            var n = store.alertPrefs; n.quietHoursEnabled = val
                            store.updateAlertPrefs(n)
                        }
                    )).font(.system(size: 12.5, weight: .medium)).tint(theme.blue)
                }

                Divider().overlay(theme.hairline)

                VStack(alignment: .leading, spacing: 7) {
                    let exported = store.exportMonitorRules()
                    if exported.isEmpty {
                        Text("添加并启用沪深北价格或涨跌幅预警后，可导出盯盘规则。")
                            .font(.subheadline).foregroundStyle(theme.inkSecondary)
                    } else {
                        ShareLink(item: exported) {
                            Label("导出独立盯盘规则", systemImage: "square.and.arrow.up")
                        }.font(.subheadline)
                    }
                    Text("仅含已启用的沪深北价格和涨跌幅条件。需在常开电脑配置观潮监控程序与 Bark，修改规则后重新导出。不包含持仓、备注或密钥。")
                        .font(.caption).foregroundStyle(theme.inkSecondary)
                    Text("App 内触发后转发到 Bark、飞书、钉钉或企微")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(theme.inkSecondary)
                    SecureField("https://api.day.app/你的Key/ 或 飞书/钉钉机器人URL", text: $webhookDraft)
                        .font(.system(size: 12, design: .monospaced))
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                        .padding(9)
                        .liquidGlassInset(cornerRadius: 9)

                    HStack(spacing: 8) {
                        Button {
                            RadarHaptics.light()
                            var n = store.alertPrefs
                            n.webhookURL = webhookDraft.trimmingCharacters(in: .whitespacesAndNewlines)
                            store.updateAlertPrefs(n)
                            webhookFeedback = n.webhookURL.isEmpty ? "已清空 Webhook 配置" : "已保存 Webhook 地址"
                        } label: {
                            Text("保存地址")
                                .font(.system(size: 11.5, weight: .bold))
                                .foregroundStyle(theme.ink)
                                .frame(maxWidth: .infinity).padding(.vertical, 7.5)
                                .background(RoundedRectangle(cornerRadius: 9).fill(theme.cardSecondary))
                        }.buttonStyle(.plain)

                        Button {
                            RadarHaptics.medium()
                            var n = store.alertPrefs
                            n.webhookURL = webhookDraft.trimmingCharacters(in: .whitespacesAndNewlines)
                            store.updateAlertPrefs(n)
                            Task {
                                testingWebhook = true
                                let res = await store.testWebhookPush()
                                webhookFeedback = res.detail
                                testingWebhook = false
                            }
                        } label: {
                            HStack(spacing: 4) {
                                if testingWebhook { ProgressView().controlSize(.mini) }
                                Text(testingWebhook ? "发送中…" : "测试 Webhook 推送")
                                    .font(.system(size: 11.5, weight: .bold))
                            }
                            .foregroundStyle(theme.onAccent)
                            .frame(maxWidth: .infinity).padding(.vertical, 7.5)
                            .background(RoundedRectangle(cornerRadius: 9).fill(theme.blue))
                        }
                        .buttonStyle(.plain)
                        .disabled(testingWebhook || webhookDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }

                    if !webhookFeedback.isEmpty {
                        Text(webhookFeedback)
                            .font(.system(size: 10.5, design: .monospaced))
                            .foregroundStyle(webhookFeedback.contains("受理") || webhookFeedback.contains("保存") ? theme.rawGreen : theme.orange)
                    }
                }
            }
        }
        .radarCard(padding: 13)
    }

    private func quickPresetChip(_ title: String, action: @escaping () -> Void) -> some View {
        Button {
            RadarHaptics.light()
            action()
        } label: {
            Label(title, systemImage: "plus")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(theme.accent)
                .padding(.horizontal, 10).padding(.vertical, 6)
                .background(Capsule().fill(theme.accent.opacity(0.12)))
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private var alertHistorySection: some View {
        if store.alertHistory.isEmpty {
            RadarEmptyStateView(
                icon: "clock.badge.checkmark",
                title: "暂无预警触发记录",
                message: "当价格、日涨跌、估值温度或量化评分触及规则阈值时，保留最近 120 条记录，系统受理不代表用户已看到。"
            )
        } else {
            HStack {
                Text("共 \(store.alertHistory.count) 条历史触发记录")
                    .font(.system(size: 11, design: .monospaced)).foregroundStyle(theme.inkMuted)
                Spacer()
                Button("清空记录") { store.clearAlertHistory() }
                    .font(.system(size: 11.5, weight: .semibold)).foregroundStyle(theme.rawRed)
            }
            LazyVStack(spacing: 8) {
                ForEach(store.alertHistory) { rec in
                    Button {
                        dismiss()
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                            if rec.market == "REGIME" || rec.symbol == "all_a_breadth" {
                                router.push(.aShareDeepHub(initialTab: 0))
                            } else if rec.market == "EVA" {
                                router.push(.valuationDetail(code: rec.assetId))
                            } else {
                                router.openSmartAsset(id: rec.symbol.isEmpty ? rec.assetId : rec.symbol)
                            }
                        }
                    } label: {
                        HStack(spacing: 10) {
                            Circle().fill(rec.deliveredSystemNotification ? theme.rawGreen : theme.orange).frame(width: 7.5, height: 7.5)
                            VStack(alignment: .leading, spacing: 2.5) {
                                HStack(spacing: 6) {
                                    Text(rec.assetTitle).font(.system(size: 13.5, weight: .bold)).foregroundStyle(theme.ink)
                                    Text(rec.deliveredSystemNotification ? "系统已受理" : "未提交系统")
                                        .font(.system(size: 9, weight: .bold))
                                        .foregroundStyle(rec.deliveredSystemNotification ? theme.rawGreen : theme.orange)
                                        .padding(.horizontal, 5).padding(.vertical, 1.5)
                                        .background(Capsule().fill((rec.deliveredSystemNotification ? theme.rawGreen : theme.orange).opacity(0.14)))
                                }
                                Text("\(rec.actualText) · 规则 \(rec.conditionText)").font(.system(size: 11, design: .monospaced)).foregroundStyle(theme.inkSecondary)
                                Text(FastDateFmt.ymdHm(Date(timeIntervalSince1970: rec.timestamp)) + (rec.note.isEmpty ? "" : " · \(rec.note)"))
                                    .font(.system(size: 10, design: .monospaced)).foregroundStyle(theme.inkMuted)
                            }
                            Spacer()
                            Image(systemName: "chevron.right").font(.system(size: 10)).foregroundStyle(theme.inkMuted)
                        }
                        .radarCard(padding: 12)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func alertCard(_ alert: PriceAlert) -> some View {
        let snap = store.alertCurrentSnapshot(for: alert)
        let cur = snap.value
        let dayPct = snap.dayPct
        let rawHit = alert.isTriggered(
            currentValue: cur,
            dayPct: dayPct,
            valTemp: snap.valTemp,
            quantScore: snap.quantScore,
            rsi14: snap.rsi14,
            marketBreadth: snap.marketBreadth
        )
        let hit = snap.isFresh && rawHit
        let statusCol: Color = hit ? theme.rawRed : (snap.isFresh ? (alert.enabled ? theme.rawGreen : theme.inkMuted) : theme.orange)
        let condUnit = alert.condition.displayUnit(defaultUnit: alert.unit)
        let shownThreshold = alert.condition == .pctDown ? -abs(alert.threshold) : alert.threshold
        let thresholdDigits = alert.condition.isQuantCondition ? 0 : (alert.market == "ETF" ? 3 : 2)

        let (gapText, progressRatio): (String, Double) = {
            if !snap.isFresh {
                return (rawHit ? "离线参考触线(待连网核验)" : "行情非实时 · 不推送", 0.12)
            }
            if alert.condition.isPctCondition {
                guard let dp = dayPct else { return ("待实时行情", 0.1) }
                let target = alert.condition == .pctUp ? abs(alert.threshold) : -abs(alert.threshold)
                if hit { return ("已触发！日涨跌 \(Fmt.signed(dp, digits: 2, suffix: "%"))", 1.0) }
                let ratio = target != 0 ? min(0.96, max(0.06, dp / target)) : 0.1
                let diff = target - dp
                return ("距触发还差 \(Fmt.signed(diff, digits: 2, suffix: "%"))", ratio)
            } else if alert.condition.isValuationCondition {
                guard let t = snap.valTemp else { return ("待估值数据", 0.1) }
                if hit { return ("已触发！当前温度 \(Fmt.num(t, digits: 1))°", 1.0) }
                let diff = alert.threshold - t
                let ratio = min(0.95, max(0.08, 1.0 - min(abs(diff), 50.0) / 50.0))
                return ("距目标还差 \(Fmt.signed(diff, digits: 1, suffix: "°"))", ratio)
            } else if alert.condition.isQuantCondition {
                guard let q = snap.quantScore else { return ("待量化评分", 0.1) }
                if hit { return ("已触发！量化 \(Fmt.num(q, digits: 0))分", 1.0) }
                return ("当前 \(Fmt.num(q, digits: 0))分 · 目标 \(Fmt.num(alert.threshold, digits: 0))分", min(0.95, max(0.08, q / max(1.0, alert.threshold))))
            } else if alert.condition.isRsiCondition {
                guard let r = snap.rsi14 else { return ("待计算RSI", 0.1) }
                if hit { return ("已触发！RSI(14) = \(Fmt.num(r, digits: 1))", 1.0) }
                let dist = abs(r - alert.threshold)
                return ("距阈值还差 \(Fmt.num(dist, digits: 1))", min(0.95, max(0.08, 1.0 - min(dist, 40.0) / 40.0)))
            } else if alert.condition.isRegimeCondition {
                guard let b = snap.marketBreadth else { return ("待宽度数据", 0.1) }
                if hit { return ("已触发！全A宽度 \(Fmt.num(b, digits: 1))%", 1.0) }
                let dist = max(0, b - alert.threshold)
                return ("距冰点还差 \(Fmt.num(dist, digits: 1))%", min(0.95, max(0.08, 1.0 - min(dist, 50.0) / 50.0)))
            } else {
                guard let c = cur, abs(c) > 1e-6 else { return ("等待最新价", 0.1) }
                let diffPct = (alert.threshold / c - 1.0) * 100.0
                if hit { return ("已触发！当前 \(Fmt.num(c, digits: 2))\(alert.unit)", 1.0) }
                let dist = abs(diffPct)
                let ratio = min(0.95, max(0.08, 1.0 - min(dist, 25.0) / 25.0))
                return ("距目标还差 \(Fmt.signed(diffPct, digits: 2, suffix: "%"))", ratio)
            }
        }()

        let marketTag: String = {
            if alert.condition.isRegimeCondition || alert.market == "REGIME" { return "宽度" }
            if alert.market == "MACRO" { return "宏观" }
            if alert.market == "EVA" { return "估值" }
            return alert.market
        }()

        let metricReadout: String = {
            if alert.condition.isValuationCondition { return "温度 \(Fmt.num(snap.valTemp, digits: 1))°" }
            if alert.condition.isQuantCondition { return "评分 \(Fmt.num(snap.quantScore, digits: 0))分" }
            if alert.condition.isRsiCondition { return "RSI(14) \(Fmt.num(snap.rsi14, digits: 1))" }
            if alert.condition.isRegimeCondition { return "全A宽度 \(Fmt.num(snap.marketBreadth, digits: 1))%" }
            return "现值 \(Fmt.num(cur, digits: alert.market == "ETF" ? 3 : 2))\(alert.unit)"
        }()

        return VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 8) {
                Circle().fill(statusCol).frame(width: 8, height: 8)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(alert.assetTitle)
                            .font(.system(size: 15, weight: .bold))
                            .foregroundStyle(theme.ink)
                            .lineLimit(1)
                        Text(marketTag)
                            .font(.system(size: 9.5, weight: .bold))
                            .foregroundStyle(theme.blue)
                            .padding(.horizontal, 5.5).padding(.vertical, 1.5)
                            .background(Capsule().fill(theme.blue.opacity(0.13)))
                        Text("\(snap.sourceLabel) \(snap.quoteTime)")
                            .font(.system(size: 9, weight: .semibold, design: .monospaced))
                            .foregroundStyle(snap.isFresh ? theme.rawGreen : theme.orange)
                            .padding(.horizontal, 5.5).padding(.vertical, 1.5)
                            .background(Capsule().fill((snap.isFresh ? theme.rawGreen : theme.orange).opacity(0.12)))
                        if hit {
                            Text("已触发")
                                .font(.system(size: 9.5, weight: .heavy))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 6).padding(.vertical, 1.5)
                                .background(Capsule().fill(theme.rawRed))
                        }
                    }
                    Text("条件：\(alert.condition.symbol) \(Fmt.num(shownThreshold, digits: thresholdDigits))\(condUnit)" + (alert.note.isEmpty ? "" : " · \(alert.note)"))
                        .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                        .foregroundStyle(hit ? theme.rawRed : theme.accent)
                        .lineLimit(1)
                }
                Spacer()
                Toggle("", isOn: Binding(get: { alert.enabled }, set: { _ in RadarHaptics.light(); store.toggleAlert(id: alert.id) }))
                    .labelsHidden()
                    .scaleEffect(0.84)
            }

            HStack {
                Text(metricReadout)
                    .font(.system(size: 11.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(theme.inkSecondary)
                if let dp = dayPct, !alert.condition.isValuationCondition && !alert.condition.isQuantCondition && !alert.condition.isRsiCondition && !alert.condition.isRegimeCondition {
                    Text(Fmt.signed(dp, digits: 2, suffix: "%"))
                        .font(.system(size: 11, weight: .semibold, design: .monospaced))
                        .foregroundStyle(dp >= 0 ? theme.upRed : theme.downGreen)
                }
                Spacer()
                Text(gapText)
                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                    .foregroundStyle(hit ? theme.rawRed : theme.inkMuted)
            }

            ProgressBarSlim(ratio: progressRatio, color: hit ? theme.rawRed : theme.accent).frame(height: 5)

            HStack(spacing: 8) {
                Button {
                    let targetId = alert.symbol.isEmpty ? alert.assetId : alert.symbol
                    dismiss()
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                        if alert.condition.isRegimeCondition || alert.market == "REGIME" {
                            router.push(.aShareDeepHub(initialTab: 0))
                        } else if alert.market == "EVA" {
                            router.push(.valuationDetail(code: alert.assetId))
                        } else {
                            router.openSmartAsset(id: targetId)
                        }
                    }
                } label: {
                    Label("看详情", systemImage: "chart.xyaxis.line")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(theme.blue)
                        .padding(.horizontal, 10).padding(.vertical, 5.5)
                        .background(Capsule().fill(theme.blue.opacity(0.12)))
                }.buttonStyle(.plain)

                Button {
                    RadarHaptics.light()
                    activeSheet = .edit(alert)
                } label: {
                    Label("编辑", systemImage: "pencil")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(theme.accent)
                        .padding(.horizontal, 10).padding(.vertical, 5.5)
                        .background(Capsule().fill(theme.accent.opacity(0.12)))
                }.buttonStyle(.plain)

                if alert.lastTriggeredAt > 0 {
                    Button {
                        RadarHaptics.light()
                        store.resetAlertTriggerState(id: alert.id)
                    } label: {
                        Label("重触", systemImage: "arrow.counterclockwise")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(theme.teal)
                            .padding(.horizontal, 9).padding(.vertical, 5.5)
                            .background(Capsule().fill(theme.teal.opacity(0.12)))
                    }.buttonStyle(.plain)
                }

                Spacer()

                Button {
                    RadarHaptics.medium()
                    withAnimation { store.deleteAlert(id: alert.id) }
                } label: {
                    Image(systemName: "trash")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(theme.rawRed)
                        .frame(width: 28, height: 28)
                        .background(Circle().fill(theme.rawRed.opacity(0.12)))
                }.buttonStyle(.plain)
            }
        }
        .radarCard(padding: 13, highlight: hit)
    }
}

struct CreateAlertSheet: View {
    @EnvironmentObject private var store: MarketStore
    @Environment(\.radarTheme) private var theme
    @Environment(\.dismiss) private var dismiss

    let initialAssetId: String
    var editingAlert: PriceAlert? = nil

    @State private var searchQuery: String = ""
    @State private var searchHits: [OmniSearchEntry] = []
    @State private var selectedId: String
    @State private var selectedSymbol: String
    @State private var selectedTitle: String
    @State private var selectedUnit: String
    @State private var selectedMarket: String
    @State private var currentValue: Double? = nil
    @State private var currentQuantScore: Double? = nil
    @State private var currentRsi14: Double? = nil
    @State private var currentBreadth: Double? = nil
    @State private var condition: AlertCondition
    @State private var thresholdStr: String
    @State private var note: String
    @State private var enabled: Bool
    @State private var cooldownMinutes: Int
    @State private var didInit: Bool = false

    init(initialAssetId: String, editingAlert: PriceAlert? = nil) {
        self.initialAssetId = initialAssetId
        self.editingAlert = editingAlert
        _selectedId = State(initialValue: editingAlert?.assetId ?? initialAssetId)
        _selectedSymbol = State(initialValue: editingAlert.flatMap { $0.symbol.isEmpty ? $0.assetId : $0.symbol } ?? initialAssetId)
        _selectedTitle = State(initialValue: editingAlert?.assetTitle ?? "")
        _selectedUnit = State(initialValue: editingAlert?.unit ?? "")
        _selectedMarket = State(initialValue: editingAlert?.market ?? "MACRO")
        _condition = State(initialValue: editingAlert?.condition ?? .above)
        _thresholdStr = State(initialValue: editingAlert.map { String($0.threshold) } ?? "")
        _note = State(initialValue: editingAlert?.note ?? "")
        _enabled = State(initialValue: editingAlert?.enabled ?? true)
        _cooldownMinutes = State(initialValue: editingAlert?.cooldownMinutes ?? 240)
    }

    private var isEditing: Bool { editingAlert != nil }

    private func selectEntry(_ entry: OmniSearchEntry) {
        RadarHaptics.selection()
        currentRsi14 = nil
        currentQuantScore = nil
        currentValue = nil
        currentBreadth = nil
        if !isEditing && (condition == .above || condition == .below) { thresholdStr = "" }
        if entry.kind == .valuation {
            selectedId = entry.code
            selectedSymbol = entry.code
            selectedTitle = entry.name
            selectedMarket = "EVA"
            selectedUnit = "°"
            if !condition.isValuationCondition { condition = .valTempBelow }
        } else {
            selectedId = entry.symbol
            selectedSymbol = entry.symbol
            selectedTitle = entry.name
            selectedMarket = entry.market
            selectedUnit = entry.currency
            if condition.isValuationCondition || condition.isRegimeCondition {
                condition = .above
            }
        }
        searchQuery = ""
        searchHits = []
        Task { await resolveLivePrice(symbol: entry.kind == .valuation ? entry.code : entry.symbol, market: entry.kind == .valuation ? "EVA" : entry.market, fallbackPrice: entry.kind == .valuation ? nil : entry.price) }
    }

    private func resolveLivePrice(symbol: String, market: String, fallbackPrice: Double? = nil) async {
        // 0. 全A市场宽度冰点预警
        if market == "REGIME" || symbol == "all_a_breadth" {
            let b = await Task.detached(priority: .userInitiated) {
                UniverseDB.shared.fetchMarketRegimeHistory(limit: 1).first?.pctAboveMa20
            }.value
            guard !Task.isCancelled, selectedSymbol == symbol else { return }
            selectedId = "all_a_breadth"
            selectedSymbol = "all_a_breadth"
            selectedTitle = "全A站上MA20宽度"
            selectedMarket = "REGIME"
            selectedUnit = "%"
            currentBreadth = b
            currentValue = b
            if !isEditing {
                condition = .regimeBreadthBelow
                thresholdStr = "20.0"
            }
            return
        }

        // 1. 优先识别 57 只指数估值温度标的（ValuationDetailView / DCASimulatorView / Omni-Search 直达）
        if (market == "EVA" || (!isEditing && market == "MACRO" && store.asset(for: symbol) == nil)),
           let evaItem = store.data?.eva.items.first(where: { $0.code.caseInsensitiveCompare(symbol) == .orderedSame }) {
            selectedId = evaItem.code
            selectedSymbol = evaItem.code
            selectedTitle = evaItem.name
            selectedMarket = "EVA"
            selectedUnit = "°"
            let rep = ValuationDCAEngine.analyze(item: evaItem, snapshot: store.data)
            currentValue = rep.temperature
            currentQuantScore = nil
            if !isEditing {
                condition = .valTempBelow
                thresholdStr = rep.temperature > 30.0
                    ? "25.0"
                    : String(format: "%.1f", max(10.0, (rep.temperature - 5.0).rounded()))
            }
            return
        }

        if let dest = store.asset(for: symbol) {
            selectedTitle = dest.title
            selectedUnit = dest.unit
            selectedMarket = "MACRO"
            let val = store.series(for: dest.id).last?.value
            currentValue = val
            currentQuantScore = nil
            if !isEditing, let v = val, !condition.isPctCondition && !condition.isValuationCondition && !condition.isQuantCondition {
                thresholdStr = String(format: "%.\(dest.digits)f", v)
            }
            return
        }
        // 异步补全股票/ETF/全球标的名称、市场、币种、量化评分与 RSI(14)，绝不阻塞主线程
        let symCopy = symbol
        let thresholdAtStart = thresholdStr
        let dbInfo = await Task.detached(priority: .userInitiated) { () -> (title: String, market: String, unit: String, price: Double?, quantScore: Double?, rsi14: Double?, breadth: Double?) in
            let cleanCode = String(symCopy.suffix(6))
            var qScore: Double? = nil
            if let qd = UniverseDB.shared.fetchQuantDeep(code: cleanCode), qd.symbol.caseInsensitiveCompare(symCopy) == .orderedSame || qd.code == symCopy {
                qScore = qd.alphaScore
            } else if let qf = UniverseDB.shared.fetchQuantFactor(code: cleanCode), qf.symbol.caseInsensitiveCompare(symCopy) == .orderedSame || qf.code == symCopy {
                qScore = Double(qf.compositeScore)
            }
            let rsiVal = UniverseDB.shared.fetchKlineBars(symbol: symCopy, limit: 60).rsiSeries(period: 14).last?.value
            let brVal = UniverseDB.shared.fetchMarketRegimeHistory(limit: 1).first?.pctAboveMa20
            if let u = UniverseDB.shared.queryUniverseAssets(market: "ALL", query: symCopy).first(where: { $0.symbol.caseInsensitiveCompare(symCopy) == .orderedSame }) {
                let unit = (u.market == "US" || u.market == "CRYPTO") ? "$" : (u.market == "HK" ? "HK$" : "¥")
                return (u.name, u.market, unit, u.price > 0 ? u.price : nil, qScore ?? (u.barsCount > 0 ? Double(u.trendScore) : nil), rsiVal, brVal)
            }
            if let st = UniverseDB.shared.queryCNStocks(query: symCopy, preset: .hotAmount, sort: .amountDesc, limit: 3).first(where: { $0.symbol.caseInsensitiveCompare(symCopy) == .orderedSame || $0.code == symCopy }) {
                return (st.name, "CN", "¥", st.price > 0 ? st.price : nil, qScore, rsiVal, brVal)
            }
            if let fn = UniverseDB.shared.queryCNFunds(query: symCopy, limit: 3).first(where: { $0.symbol.caseInsensitiveCompare(symCopy) == .orderedSame || $0.code == symCopy }) {
                return (fn.name, "ETF", "¥", fn.price > 0 ? fn.price : nil, qScore, rsiVal, brVal)
            }
            let snap = UniverseDB.shared.fetchCNStockPriceSnapshot(symbolOrCode: symCopy)
            return ("", market, "¥", snap?.price, qScore, rsiVal, brVal)
        }.value

        guard !Task.isCancelled, selectedSymbol == symbol else { return }
        if selectedTitle.isEmpty && !dbInfo.title.isEmpty { selectedTitle = dbInfo.title }
        if !dbInfo.market.isEmpty && (selectedMarket == "MACRO" || selectedMarket.isEmpty) { selectedMarket = dbInfo.market }
        if selectedUnit.isEmpty && !dbInfo.unit.isEmpty { selectedUnit = dbInfo.unit }
        currentQuantScore = dbInfo.quantScore
        currentRsi14 = dbInfo.rsi14
        currentBreadth = dbInfo.breadth

        let targetMarket = selectedMarket.isEmpty ? market : selectedMarket
        await store.refreshLiveBatchQuotes(symbols: [(symbol, targetMarket)], force: true)
        guard !Task.isCancelled, selectedSymbol == symbol else { return }
        if let live = store.liveQuote(for: symbol) {
            currentValue = live.price
        } else if let fp = fallbackPrice, fp > 0 {
            currentValue = fp
        } else if let dp = dbInfo.price, dp > 0 {
            currentValue = dp
        }
        if !isEditing, thresholdStr == thresholdAtStart, let v = currentValue, !condition.isPctCondition && !condition.isValuationCondition && !condition.isQuantCondition && !condition.isRsiCondition && !condition.isRegimeCondition {
            thresholdStr = String(format: selectedMarket == "ETF" ? "%.3f" : "%.2f", v)
        }
    }

    private func applyQuickOffset(_ pct: Double) {
        RadarHaptics.selection()
        if condition.isPctCondition {
            thresholdStr = String(format: "%.1f", abs(pct * 100.0))
            return
        }
        guard let cur = currentValue, cur.isFinite else { return }
        let nextVal = pct == 0 ? cur : cur * (1.0 + pct)
        thresholdStr = String(format: selectedMarket == "ETF" ? "%.3f" : "%.2f", nextVal)
    }

    private var currentMetricLabelText: String {
        if condition.isValuationCondition { return "当前估值温度" }
        if condition.isQuantCondition { return "当前量化分" }
        if condition.isRsiCondition { return "当前 RSI(14)" }
        if condition.isRegimeCondition { return "当前全A宽度" }
        return "参考现值"
    }

    private var currentMetricValueText: String {
        if condition.isValuationCondition {
            return currentValue.map { "\(Fmt.num($0, digits: 1))°" } ?? "—"
        }
        if condition.isQuantCondition {
            return currentQuantScore.map { "\(Fmt.num($0, digits: 0))分" } ?? "—"
        }
        if condition.isRsiCondition {
            return currentRsi14.map { Fmt.num($0, digits: 1) } ?? "—"
        }
        if condition.isRegimeCondition {
            return currentBreadth.map { "\(Fmt.num($0, digits: 1))%" } ?? "—"
        }
        return Fmt.num(currentValue, digits: selectedMarket == "ETF" ? 3 : 2) + selectedUnit
    }

    private var availableConditions: [AlertCondition] {
        AlertCondition.allCases.filter { choice in
            if choice.isRegimeCondition { return true }
            if selectedMarket == "REGIME" { return false }
            if selectedMarket == "EVA" { return choice.isValuationCondition }
            return !choice.isValuationCondition
        }
    }

    private var thresholdValue: Double? {
        let normalized = thresholdStr.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: ",", with: ".")
        guard let value = Double(normalized), value.isFinite else { return nil }
        return value
    }

    private var ruleWarning: String? {
        guard !selectedId.isEmpty else { return "请先选择监控标的。" }
        guard let value = thresholdValue else { return "请输入有效的触发阈值。" }
        if condition.isValuationCondition != (selectedMarket == "EVA") { return "估值条件仅适用于估值指数，请切换标的或条件。" }
        if condition.isRegimeCondition != (selectedMarket == "REGIME") { return "全 A 宽度使用独立规则，切换条件前请先选择其他标的。" }
        if condition.isRsiCondition && currentRsi14 == nil { return "暂无该标的的 RSI 数据，请选择有日线记录的标的。" }
        if condition.isQuantCondition && currentQuantScore == nil { return "暂无该标的的量化评分，请切换条件。" }
        if condition.isValuationCondition || condition.isRegimeCondition || condition.isRsiCondition || condition.isQuantCondition {
            if !(0...100).contains(value) { return "温度、评分、RSI 和宽度阈值须在 0 至 100 之间。" }
        } else {
            if selectedMarket == "CRYPTO" || selectedMarket == "FUT" { return "该市场未接入实时预警，请选择有数据的评分或 RSI 条件。" }
            if condition.isPctCondition && value <= 0 { return "涨跌幅请填写大于零的幅度，方向由触发条件决定。" }
            if selectedMarket != "MACRO" && value <= 0 { return "价格须大于零。" }
        }
        return nil
    }

    private var thresholdFieldTitle: String {
        if condition.isPctCondition { return "日涨跌幅阈值 (%)" }
        if condition.isValuationCondition { return "估值温度阈值 (0–100°)" }
        if condition.isQuantCondition { return "量化评分阈值 (0–100分)" }
        if condition.isRsiCondition { return "Wilder RSI(14) 阈值 (0–100)" }
        if condition.isRegimeCondition { return "全A站上MA20比例阈值 (%)" }
        return "目标价格/数值 (\(selectedUnit.isEmpty ? "数值" : selectedUnit))"
    }

    var body: some View {
        NavigationStack {
            ScrollView(.vertical, showsIndicators: true) {
                VStack(alignment: .leading, spacing: 14) {
                    // 1. 全市场拼音选标器
                    VStack(alignment: .leading, spacing: 9) {
                        Text("选择监控标的（支持全市场 A股/ETF/全球/宏观）")
                            .font(.system(size: 13, weight: .bold)).foregroundStyle(theme.ink)

                        HStack(spacing: 8) {
                            Image(systemName: "magnifyingglass").font(.system(size: 13)).foregroundStyle(theme.inkMuted)
                            TextField("输入代码或拼音缩写（如 zjky、黄金、510300）", text: $searchQuery)
                                .font(.system(size: 13.5)).foregroundStyle(theme.ink)
                                .autocorrectionDisabled().textInputAutocapitalization(.never)
                            if !searchQuery.isEmpty {
                                Button { searchQuery = ""; searchHits = [] } label: {
                                    Image(systemName: "xmark.circle.fill").foregroundStyle(theme.inkMuted)
                                }
                            }
                        }
                        .padding(.horizontal, 11).padding(.vertical, 9)
                        .liquidGlassInset(cornerRadius: 11)

                        if !searchHits.isEmpty {
                            VStack(spacing: 0) {
                                ForEach(Array(searchHits.prefix(8).enumerated()), id: \.element.id) { idx, hit in
                                    Button { selectEntry(hit) } label: {
                                        HStack {
                                            Text(hit.kind.badgeText)
                                                .font(.system(size: 9.5, weight: .bold)).foregroundStyle(theme.accent)
                                                .padding(.horizontal, 5).padding(.vertical, 1.5)
                                                .background(Capsule().fill(theme.accent.opacity(0.14)))
                                            Text(hit.name).font(.system(size: 13.5, weight: .bold)).foregroundStyle(theme.ink)
                                            Text(hit.code).font(.system(size: 11, design: .monospaced)).foregroundStyle(theme.inkMuted)
                                            Spacer()
                                            if hit.price > 0 {
                                                Text("\(hit.currency)\(Fmt.num(hit.price, digits: 2))")
                                                    .font(.system(size: 12, design: .monospaced)).foregroundStyle(theme.inkSecondary)
                                            }
                                        }
                                        .padding(.vertical, 8).padding(.horizontal, 6)
                                        .contentShape(Rectangle())
                                    }.buttonStyle(.plain)
                                    if idx < min(searchHits.count, 8) - 1 { Divider().overlay(theme.hairline) }
                                }
                            }
                            .padding(.horizontal, 6)
                            .liquidGlassInset(cornerRadius: 11)
                        }

                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("已选标的：\(selectedTitle.isEmpty ? selectedId : selectedTitle)")
                                    .font(.system(size: 14, weight: .bold)).foregroundStyle(theme.accent)
                                Text("\(selectedSymbol) · \(selectedMarket)")
                                    .font(.system(size: 11, design: .monospaced)).foregroundStyle(theme.inkMuted)
                            }
                            Spacer()
                            VStack(alignment: .trailing, spacing: 2) {
                                Text(currentMetricLabelText)
                                    .font(.system(size: 10)).foregroundStyle(theme.inkMuted)
                                Text(currentMetricValueText)
                                    .font(.system(size: 15, weight: .bold, design: .monospaced)).foregroundStyle(theme.ink)
                            }
                        }
                        .padding(10)
                        .liquidGlassInset(cornerRadius: 11)
                    }
                    .radarCard(padding: 13)

                    // 2. 触发条件与阈值
                    VStack(alignment: .leading, spacing: 11) {
                        Text("触发条件与阈值").font(.system(size: 13, weight: .bold)).foregroundStyle(theme.ink)
                        if selectedMarket == "REGIME" {
                            Text("全 A 宽度使用日线数据。需要其他条件时，请在上方选择标的。")
                                .font(.caption).foregroundStyle(theme.inkSecondary)
                        }

                        LazyVGrid(columns: [GridItem(.flexible(), spacing: 7), GridItem(.flexible(), spacing: 7)], spacing: 7) {
                            ForEach(availableConditions) { c in
                                let active = condition == c
                                Button {
                                    RadarHaptics.selection()
                                    condition = c
                                    if c.isPctCondition {
                                        thresholdStr = "5.0"
                                    } else if c == .valTempBelow {
                                        thresholdStr = "25.0"
                                    } else if c == .valTempAbove {
                                        thresholdStr = "75.0"
                                    } else if c == .quantScoreAbove {
                                        thresholdStr = "78"
                                    } else if c == .rsiOversold {
                                        thresholdStr = "30"
                                    } else if c == .rsiOverbought {
                                        thresholdStr = "75"
                                    } else if c == .regimeBreadthBelow {
                                        selectedId = "all_a_breadth"
                                        selectedSymbol = "all_a_breadth"
                                        selectedTitle = "全A站上MA20宽度"
                                        selectedMarket = "REGIME"
                                        selectedUnit = "%"
                                        thresholdStr = "20.0"
                                        Task { await resolveLivePrice(symbol: "all_a_breadth", market: "REGIME") }
                                    } else if let cur = currentValue {
                                        thresholdStr = String(format: selectedMarket == "ETF" ? "%.3f" : "%.2f", cur)
                                    }
                                } label: {
                                    Text(c.label)
                                        .font(.system(size: 11.5, weight: active ? .bold : .medium))
                                        .foregroundStyle(active ? theme.onAccent : theme.inkSecondary)
                                        .lineLimit(1).minimumScaleFactor(0.8)
                                        .frame(maxWidth: .infinity).padding(.vertical, 8.5)
                                        .background(RoundedRectangle(cornerRadius: 10).fill(active ? theme.accent : theme.cardSecondary))
                                }.buttonStyle(.plain)
                            }
                        }

                        HStack {
                            Text(thresholdFieldTitle)
                                .font(.system(size: 13)).foregroundStyle(theme.inkSecondary)
                            Spacer()
                            TextField("输入数字", text: $thresholdStr)
                                .keyboardType(.decimalPad)
                                .multilineTextAlignment(.trailing)
                                .font(.system(size: 16, weight: .bold, design: .monospaced))
                                .frame(width: 130)
                                .padding(.horizontal, 10).padding(.vertical, 7)
                                .liquidGlassInset(cornerRadius: 9)
                        }

                        // 快捷偏移按钮
                        HStack(spacing: 6) {
                            if condition.isValuationCondition {
                                quickChip("15°") { RadarHaptics.selection(); thresholdStr = "15.0" }
                                quickChip("25°") { RadarHaptics.selection(); thresholdStr = "25.0" }
                                quickChip("35°") { RadarHaptics.selection(); thresholdStr = "35.0" }
                                quickChip("70°") { RadarHaptics.selection(); thresholdStr = "70.0" }
                                quickChip("80°") { RadarHaptics.selection(); thresholdStr = "80.0" }
                            } else if condition.isQuantCondition {
                                quickChip("70分") { RadarHaptics.selection(); thresholdStr = "70" }
                                quickChip("75分") { RadarHaptics.selection(); thresholdStr = "75" }
                                quickChip("80分") { RadarHaptics.selection(); thresholdStr = "80" }
                                quickChip("85分") { RadarHaptics.selection(); thresholdStr = "85" }
                            } else if condition == .rsiOversold {
                                quickChip("20") { RadarHaptics.selection(); thresholdStr = "20" }
                                quickChip("25") { RadarHaptics.selection(); thresholdStr = "25" }
                                quickChip("30") { RadarHaptics.selection(); thresholdStr = "30" }
                                quickChip("35") { RadarHaptics.selection(); thresholdStr = "35" }
                            } else if condition == .rsiOverbought {
                                quickChip("65") { RadarHaptics.selection(); thresholdStr = "65" }
                                quickChip("70") { RadarHaptics.selection(); thresholdStr = "70" }
                                quickChip("75") { RadarHaptics.selection(); thresholdStr = "75" }
                                quickChip("80") { RadarHaptics.selection(); thresholdStr = "80" }
                            } else if condition.isRegimeCondition {
                                quickChip("15%") { RadarHaptics.selection(); thresholdStr = "15.0" }
                                quickChip("20%") { RadarHaptics.selection(); thresholdStr = "20.0" }
                                quickChip("25%") { RadarHaptics.selection(); thresholdStr = "25.0" }
                                quickChip("30%") { RadarHaptics.selection(); thresholdStr = "30.0" }
                            } else if condition.isPctCondition {
                                quickChip("3%") { applyQuickOffset(0.03) }
                                quickChip("5%") { applyQuickOffset(0.05) }
                                quickChip("7%") { applyQuickOffset(0.07) }
                                quickChip("9.5%") { applyQuickOffset(0.095) }
                            } else {
                                quickChip("-10%") { applyQuickOffset(-0.10) }
                                quickChip("-5%") { applyQuickOffset(-0.05) }
                                quickChip("-3%") { applyQuickOffset(-0.03) }
                                quickChip("现值") { applyQuickOffset(0) }
                                quickChip("+3%") { applyQuickOffset(0.03) }
                                quickChip("+5%") { applyQuickOffset(0.05) }
                                quickChip("+10%") { applyQuickOffset(0.10) }
                            }
                        }

                        TextField("备注提醒策略（如：跌破前低分批加仓）", text: $note)
                            .font(.system(size: 13.5))
                            .padding(10)
                            .liquidGlassInset(cornerRadius: 10)

                        // 冷却间隔
                        HStack(spacing: 6) {
                            Text("重复提醒间隔").font(.system(size: 12, weight: .semibold)).foregroundStyle(theme.inkSecondary)
                            Spacer()
                            ForEach([(0, "仅一次"), (60, "1小时"), (240, "4小时"), (1440, "每日")], id: \.0) { mins, lbl in
                                let active = cooldownMinutes == mins
                                Button {
                                    RadarHaptics.selection()
                                    cooldownMinutes = mins
                                } label: {
                                    Text(lbl)
                                        .font(.system(size: 10.5, weight: active ? .bold : .medium))
                                        .foregroundStyle(active ? theme.onAccent : theme.inkSecondary)
                                        .padding(.horizontal, 8.5).padding(.vertical, 5)
                                        .background(Capsule().fill(active ? theme.blue : theme.cardSecondary))
                                }.buttonStyle(.plain)
                            }
                        }

                        if isEditing {
                            Toggle("启用该预警规则", isOn: $enabled).tint(theme.accent)
                        }
                    }
                    .radarCard(padding: 13)

                    if let warning = ruleWarning {
                        Text(warning).font(.caption).foregroundStyle(theme.orange)
                    }
                    Button {
                        guard ruleWarning == nil, let val = thresholdValue else { return }
                        let titleFinal = selectedTitle.isEmpty ? (store.asset(for: selectedId)?.title ?? selectedId) : selectedTitle
                        if let existing = editingAlert {
                            let updated = PriceAlert(
                                id: existing.id, assetId: selectedId, assetTitle: titleFinal,
                                unit: selectedUnit, condition: condition, threshold: val,
                                enabled: enabled, note: note.trimmingCharacters(in: .whitespacesAndNewlines),
                                market: selectedMarket, symbol: selectedSymbol, createdAt: existing.createdAt,
                                cooldownMinutes: cooldownMinutes, lastTriggeredAt: existing.lastTriggeredAt, triggerCount: existing.triggerCount
                            )
                            store.updateAlert(updated)
                        } else {
                            store.addAlert(PriceAlert(
                                assetId: selectedId, assetTitle: titleFinal,
                                unit: selectedUnit, condition: condition, threshold: val,
                                enabled: true, note: note.trimmingCharacters(in: .whitespacesAndNewlines),
                                market: selectedMarket, symbol: selectedSymbol, createdAt: UserDataVault.isoNow(),
                                cooldownMinutes: cooldownMinutes
                            ))
                        }
                        RadarHaptics.medium()
                        dismiss()
                    } label: {
                        Text(isEditing ? "保存修改" : "添加至智能预警中心")
                            .font(.system(size: 15, weight: .bold))
                            .foregroundStyle(theme.onAccent)
                            .frame(maxWidth: .infinity).padding(.vertical, 13)
                            .background(RoundedRectangle(cornerRadius: 13).fill(theme.accent))
                    }
                    .buttonStyle(ScalePressStyle())
                    .disabled(ruleWarning != nil)
                    .opacity(ruleWarning == nil ? 1 : 0.55)
                }
                .padding(16)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(AmbientCanvasBackground())
            .navigationTitle(isEditing ? "修改智能预警" : "新建智能预警")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) { Button("取消") { dismiss() } }
            }
            .marketTask(id: [searchQuery, String(store.data?.eva.items.count ?? 0)]) {
                let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !q.isEmpty else { searchHits = []; return }
                try? await Task.sleep(nanoseconds: 110_000_000)
                guard !Task.isCancelled else { return }
                let evaSnap = store.data?.eva.items ?? []
                let hits = await Task.detached(priority: .userInitiated) {
                    PinyinSearchEngine.shared.search(query: q, evaItems: evaSnap, tradableOnly: false, limit: 16)
                        .filter { $0.kind != .chapter && $0.kind != .crisis && $0.kind != .industry }
                }.value
                guard !Task.isCancelled else { return }
                searchHits = hits
            }
            .task {
                guard !didInit else { return }
                didInit = true
                await resolveLivePrice(symbol: selectedSymbol, market: selectedMarket)
            }
        }
    }

    private func quickChip(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 11, weight: .bold, design: .monospaced))
                .foregroundStyle(theme.accent)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 6)
                .background(RoundedRectangle(cornerRadius: 8).fill(theme.accent.opacity(0.12)))
        }
        .buttonStyle(.plain)
    }
}

// MARK: - 3. 彭博跨资产叠加对比实验室

struct CompareLabSheet: View {
    @EnvironmentObject private var store: MarketStore
    @Environment(\.radarTheme) private var theme
    @Environment(\.dismiss) private var dismiss

    @State private var lhsId: String
    @State private var rhsId: String
    @State private var range: TimeRange = .y3

    init(initialLhs: String = "gold", initialRhs: String = "realYield") {
        _lhsId = State(initialValue: initialLhs)
        _rhsId = State(initialValue: initialRhs)
    }

    private let presets: [(title: String, a: String, b: String)] = [
        ("黄金 vs 实际利率", "gold", "realYield"),
        ("沪深300 vs 股债ERP", "hs300", "hs300Erp"),
        ("黄金 vs 美元净流动", "gold", "netLiq"),
        ("白银 vs 黄金", "silver", "gold"),
        ("铜 vs 黄金", "copper", "gold"),
        ("BTC vs 纳指100", "btc", "nasdaq"),
        ("沪深300 vs 两融", "hs300", "margin"),
        ("原油 vs 美元DXY", "oil", "dxy")
    ]

    private var lhsAsset: AssetDestination { store.asset(for: lhsId) ?? MarketStore.catalog[0] }
    private var rhsAsset: AssetDestination { store.asset(for: rhsId) ?? MarketStore.catalog[15] }

    var body: some View {
        NavigationStack {
            ScrollView(.vertical, showsIndicators: true) {
                VStack(alignment: .leading, spacing: 14) {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(presets, id: \.title) { p in
                                let active = (lhsId == p.a && rhsId == p.b)
                                Button {
                                    RadarHaptics.selection()
                                    lhsId = p.a; rhsId = p.b
                                } label: {
                                    Text(p.title).font(.system(size: 12, weight: .semibold))
                                        .foregroundStyle(active ? theme.onAccent : theme.inkSecondary)
                                        .padding(.horizontal, 12).padding(.vertical, 7)
                                        .background(Capsule().fill(active ? theme.accent : theme.cardSecondary))
                                }
                            }
                        }
                    }

                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("主标的 A").font(.system(size: 11, weight: .semibold)).foregroundStyle(theme.accent)
                            Picker("标的A", selection: $lhsId) {
                                ForEach(MarketStore.catalog) { item in Text(item.title).tag(item.id) }
                            }.pickerStyle(.menu).frame(maxWidth: .infinity, alignment: .leading)
                        }.padding(10).liquidGlassInset(cornerRadius: 12)

                        VStack(alignment: .leading, spacing: 4) {
                            Text("叠加标的 B").font(.system(size: 11, weight: .semibold)).foregroundStyle(theme.blue)
                            Picker("标的B", selection: $rhsId) {
                                ForEach(MarketStore.catalog) { item in Text(item.title).tag(item.id) }
                            }.pickerStyle(.menu).frame(maxWidth: .infinity, alignment: .leading)
                        }.padding(10).liquidGlassInset(cornerRadius: 12)
                    }

                    ComparisonOverlayChart(
                        lhsTitle: lhsAsset.title, lhsPoints: store.series(for: lhsId), lhsColor: theme.accent,
                        rhsTitle: rhsAsset.title, rhsPoints: store.series(for: rhsId), rhsColor: theme.blue,
                        range: $range, height: 255
                    )
                    .id([lhsId, rhsId])
                    .radarCard()
                }
                .padding(16)
            }
            .background(AmbientCanvasBackground())
            .navigationTitle("彭博跨资产叠加对比")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .navigationBarTrailing) { Button("完成") { dismiss() }.fontWeight(.semibold) } }
        }
    }
}

// MARK: - 4. 今日机构宏观晨报

struct DailyBriefSheet: View {
    @EnvironmentObject private var store: MarketStore
    @Environment(\.radarTheme) private var theme
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Group {
                if let brief = store.buildDailyBrief() {
                    ScrollView(.vertical, showsIndicators: true) {
                        VStack(alignment: .leading, spacing: 14) {
                            VStack(alignment: .leading, spacing: 8) {
                                HStack {
                                    Text("APEX INSTITUTIONAL BRIEF").font(.system(size: 10.5, weight: .bold, design: .monospaced)).foregroundStyle(theme.accent)
                                    Spacer()
                                    Text(brief.generatedDate).font(.system(size: 11, design: .monospaced)).foregroundStyle(theme.inkMuted)
                                }
                                Text(brief.regimeTag).font(.system(size: 13, weight: .bold)).foregroundStyle(theme.accent)
                                    .padding(.horizontal, 10).padding(.vertical, 4).background(Capsule().fill(theme.accent.opacity(0.15)))
                                Text(brief.headline).font(.system(size: 18.5, weight: .bold)).foregroundStyle(theme.ink)
                            }.radarCard(highlight: true)

                            VStack(alignment: .leading, spacing: 12) {
                                ForEach(Array(brief.bullets.enumerated()), id: \.offset) { idx, line in
                                    HStack(alignment: .top, spacing: 10) {
                                        Text("0\(idx + 1)").font(.system(size: 11.5, weight: .bold, design: .monospaced)).foregroundStyle(theme.accent).padding(.top, 2)
                                        Text(line).font(.system(size: 13.5)).lineSpacing(4).foregroundStyle(theme.inkSecondary)
                                    }
                                    if idx < brief.bullets.count - 1 { Divider().overlay(theme.hairline) }
                                }
                            }.radarCard()

                            ShareLink(item: brief.shareText) {
                                HStack {
                                    Image(systemName: "square.and.arrow.up")
                                    Text("分享今日机构晨报").font(.system(size: 14.5, weight: .bold))
                                }
                                .foregroundStyle(theme.onAccent)
                                .frame(maxWidth: .infinity).padding(.vertical, 13)
                                .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(theme.accent))
                            }
                        }.padding(16)
                    }
                    .background(AmbientCanvasBackground())
                    .toolbar {
                        ToolbarItem(placement: .navigationBarLeading) { ShareLink(item: brief.shareText) { Image(systemName: "square.and.arrow.up") } }
                        ToolbarItem(placement: .navigationBarTrailing) { Button("完成") { dismiss() }.fontWeight(.semibold) }
                    }
                } else { ProgressView() }
            }
            .navigationTitle("今日机构晨报")
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}

// MARK: - 5. 旗舰设置（6 大主题 + Apple Liquid Glass 透明度实时调节 + 永久数据备份导入导出 + 26 路同步诊断）

private enum SettingsSubSheet: Identifiable {
    case updateCenter
    case importBackup
    var id: String { self == .updateCenter ? "upd" : "imp" }
}

struct ProSettingsSheet: View {
    @EnvironmentObject private var store: MarketStore
    @EnvironmentObject private var router: AppRouter
    @EnvironmentObject private var updater: AppUpdateManager
    @Environment(\.radarTheme) private var theme
    @Environment(\.dismiss) private var dismiss

    @Binding var themeRaw: String
    @Binding var intlColors: Bool
    @Binding var glassOpacity: Double
    @Binding var followSystem: Bool
    @Binding var preferredLightRaw: String
    @Binding var preferredDarkRaw: String
    @Binding var compactDensity: Bool
    @AppStorage("lr.v5.syncPolicy") private var syncPolicyRaw: String = SyncPolicy.smart15m.rawValue
    @State private var subSheet: SettingsSubSheet? = nil
    @State private var importText: String = ""
    @State private var importError: String? = nil

    var body: some View {
        NavigationStack {
            List {
                Section {
                    VStack(spacing: 14) {
                        appearancePreview
                        Slider(value: $glassOpacity, in: 0.22...0.95, step: 0.01)
                            .tint(theme.accent)
                            .accessibilityLabel("内容面板浓度")
                            .accessibilityValue(glassOpacity.formatted(.percent.precision(.fractionLength(0))))
                        HStack(spacing: 8) {
                            glassPresetBtn("轻透", 0.35)
                            glassPresetBtn("标准", 0.68)
                            glassPresetBtn("浓厚", 0.88)
                        }
                    }
                    .padding(.vertical, 4)
                } header: {
                    Text("玻璃与内容面板")
                } footer: {
                    Text("滑杆调整卡片和列表的底色浓度。导航栏和悬浮控件的材质随系统版本及辅助功能设置变化。")
                }
                .listRowBackground(theme.glassListRow)

                // 2. 视觉主题（Apple 2列真机画廊 + 跟随 iOS 系统深浅自动切换 + 专业排版密度）
                Section {
                    Toggle(isOn: $followSystem) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("跟随 iOS 系统深浅色自动切换").font(.system(size: 14, weight: .bold))
                            Text("日间自动浅色皮肤，夜间自动切换暗色/OLED纯黑")
                                .font(.system(size: 11)).foregroundStyle(theme.inkMuted)
                        }
                    }
                    .tint(theme.accent)

                    if followSystem {
                        HStack(spacing: 10) {
                            VStack(alignment: .leading, spacing: 4) {
                                Label("日间浅色", systemImage: "sun.max.fill")
                                    .font(.system(size: 11, weight: .bold)).foregroundStyle(theme.orange)
                                Picker("日间浅色", selection: $preferredLightRaw) {
                                    Text("iOS 原生白").tag(AppTheme.alpine.rawValue)
                                    Text("金融时报").tag(AppTheme.ivory.rawValue)
                                }.pickerStyle(.menu)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(8).liquidGlassInset(cornerRadius: 10)

                            VStack(alignment: .leading, spacing: 4) {
                                Label("夜间暗色", systemImage: "moon.stars.fill")
                                    .font(.system(size: 11, weight: .bold)).foregroundStyle(theme.blue)
                                Picker("夜间暗色", selection: $preferredDarkRaw) {
                                    Text("极夜纯黑").tag(AppTheme.pureBlack.rawValue)
                                    Text("曜石流金").tag(AppTheme.obsidian.rawValue)
                                    Text("深海蓝鲸").tag(AppTheme.midnight.rawValue)
                                    Text("华尔街翡翠").tag(AppTheme.emerald.rawValue)
                                }.pickerStyle(.menu)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(8).liquidGlassInset(cornerRadius: 10)
                        }
                        .padding(.vertical, 4)
                    } else {
                        LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                            ForEach(AppTheme.allCases) { item in
                                miniPhoneThemeCard(item)
                            }
                        }
                        .padding(.vertical, 6)
                    }

                    Toggle(isOn: $compactDensity) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("紧凑专业终端排版").font(.system(size: 14, weight: .semibold))
                            Text("收紧卡片内边距，同屏展示更多行情与量化因子")
                                .font(.system(size: 11)).foregroundStyle(theme.inkMuted)
                        }
                    }
                    .tint(theme.accent)
                } header: {
                    Text("Apple 级主题画廊与外观适配")
                }
                .listRowBackground(theme.glassListRow)

                // 3. 涨跌色习惯
                Section("行情涨跌色彩习惯") {
                    Toggle(isOn: $intlColors) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(intlColors ? "国际模式：绿涨红跌" : "国内模式：红涨绿跌").font(.system(size: 14.5, weight: .semibold))
                            HStack(spacing: 8) {
                                DeltaPill(text: "+2.35%", direction: 1)
                                DeltaPill(text: "-1.42%", direction: -1)
                            }
                        }
                    }
                }
                .listRowBackground(theme.glassListRow)

                FeedbackPreferences()

                // 4. 永久用户数据保护与备份
                Section {
                    HStack {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Documents 永久保险库已启用")
                                .font(.system(size: 14, weight: .bold)).foregroundStyle(theme.ink)
                            Text("已自动守护：自选 \(store.universalWatchlist.count) · 持仓 \(PortfolioLedgerStore.shared.positions.count) · 预警 \(store.alerts.count) · 定投 \(DCAPlanStore.shared.plans.count)")
                                .font(.system(size: 11, design: .monospaced)).foregroundStyle(theme.inkMuted)
                        }
                        Spacer()
                        Image(systemName: "checkmark.shield.fill").foregroundStyle(theme.rawGreen)
                    }

                    Button {
                        let json = UserDataVault.shared.exportJSONString(
                            universalWatchlist: store.universalWatchlist,
                            watchlistIds: store.watchlistIds,
                            alerts: store.alerts,
                            positions: PortfolioLedgerStore.shared.positions,
                            ledgerAccount: PortfolioLedgerStore.shared.account,
                            dcaPlans: DCAPlanStore.shared.plans
                        )
                        UIPasteboard.general.string = json
                        RadarHaptics.medium()
                        store.showToast("已复制备份，包含账户资金、持仓和流水，请妥善保管")
                    } label: {
                        Label("一键复制全部数据备份 JSON", systemImage: "doc.on.doc.fill")
                            .font(.system(size: 13.5, weight: .semibold)).foregroundStyle(theme.accent)
                    }

                    Button {
                        importText = ""
                        importError = nil
                        subSheet = .importBackup
                    } label: {
                        Label("从备份 JSON 恢复全部数据", systemImage: "square.and.arrow.down.fill")
                            .font(.system(size: 13.5, weight: .semibold)).foregroundStyle(theme.blue)
                    }
                } header: {
                    Text("用户数据防丢与跨签名迁移备份")
                } footer: {
                    Text("覆盖安装新版观潮会自动保留全部数据；若在全能签更换了证书或 Bundle ID，可先复制备份再在新包中一键恢复。")
                        .font(.system(size: 11)).foregroundStyle(theme.inkMuted)
                }
                .listRowBackground(theme.glassListRow)

                // 5. 同步策略
                Section("启动速度与数据同步策略") {
                    ForEach(SyncPolicy.allCases) { p in
                        Button {
                            RadarHaptics.selection()
                            syncPolicyRaw = p.rawValue
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(p.title).font(.system(size: 14, weight: .semibold)).foregroundStyle(theme.ink)
                                    Text(p.subtitle).font(.system(size: 11.5)).foregroundStyle(theme.inkMuted)
                                }
                                Spacer()
                                if syncPolicyRaw == p.rawValue { Image(systemName: "checkmark").foregroundStyle(theme.accent).fontWeight(.bold) }
                            }
                        }
                    }
                }
                .listRowBackground(theme.glassListRow)

                // 6. 通道诊断
                Section {
                    HStack {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("双层 26 路永不停更实时同步").font(.system(size: 14.5, weight: .bold))
                            Text("状态：\(store.lastSyncText)").font(.system(size: 12, design: .monospaced)).foregroundStyle(theme.inkMuted)
                        }
                        Spacer()
                        Button {
                            RadarHaptics.medium()
                            Task { await store.refreshAll(silent: false) }
                        } label: {
                            if store.isSyncing { ProgressView() } else {
                                Text("全量刷新").font(.system(size: 12.5, weight: .bold)).foregroundStyle(theme.onAccent)
                                    .padding(.horizontal, 11).padding(.vertical, 6).background(Capsule().fill(theme.accent))
                            }
                        }
                        .buttonStyle(.borderless)
                        .disabled(store.isSyncing)
                    }

                    Button {
                        router.dismissOverlaysAndPush(.dataHealthCenter)
                    } label: {
                        HStack {
                            Label("打开数据鲜度与 26 路通道诊断中心", systemImage: "checkmark.shield.fill")
                                .font(.system(size: 13.5, weight: .bold)).foregroundStyle(theme.accent)
                            Spacer()
                            Image(systemName: "chevron.right").font(.system(size: 11)).foregroundStyle(theme.inkMuted)
                        }
                    }
                } header: {
                    Text("实时直连通道延迟 (\(store.channels.filter(\.ok).count)/\(max(store.channels.count, 20)))")
                }
                .listRowBackground(theme.glassListRow)

                // 7. 应用更新
                Section("应用更新 · 全能签软件源 & 离线库热更新") {
                    Button {
                        subSheet = .updateCenter
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: "arrow.down.app.fill")
                                .font(.system(size: 18))
                                .foregroundStyle(theme.accent)
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 6) {
                                    Text("检查新版 / 全能签软件源 / 离线库热更新")
                                        .font(.system(size: 14, weight: .bold)).foregroundStyle(theme.ink)
                                    if updater.hasNewerAppVersion {
                                        Text("NEW").font(.system(size: 9.5, weight: .bold, design: .monospaced))
                                            .foregroundStyle(.white)
                                            .padding(.horizontal, 6).padding(.vertical, 2)
                                            .background(Capsule().fill(theme.rawRed))
                                    }
                                }
                                Text(updater.lastCheckMessage)
                                    .font(.system(size: 11.5)).foregroundStyle(theme.inkMuted).lineLimit(1)
                            }
                            Spacer()
                            Image(systemName: "chevron.right").font(.system(size: 11)).foregroundStyle(theme.inkMuted)
                        }
                    }

                    Button {
                        UIPasteboard.general.string = AppUpdateManager.cdnSourceURL
                        RadarHaptics.light()
                        store.showToast("已复制全能签软件源链接，去全能签→软件源粘贴")
                    } label: {
                        Label("一键复制全能签专属软件源链接", systemImage: "doc.on.doc.fill")
                            .font(.system(size: 13.5, weight: .semibold)).foregroundStyle(theme.accent)
                    }
                }
                .listRowBackground(theme.glassListRow)

                Section("维护") {
                    Button(role: .destructive) { store.resetCacheToBundled() } label: {
                        Label("恢复内置行情基线快照（不删自选/持仓）", systemImage: "arrow.counterclockwise")
                    }
                    HStack {
                        Text("版本")
                        Spacer()
                        Text("v\(updater.currentVersion) · SwiftUI").font(.system(size: 13, design: .monospaced)).foregroundStyle(theme.inkMuted)
                    }
                }
                .listRowBackground(theme.glassListRow)
            }
            .scrollContentBackground(.hidden)
            .background(AmbientCanvasBackground())
            .navigationTitle("终端设置与外观")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .navigationBarTrailing) { Button("完成") { dismiss() }.fontWeight(.semibold) } }
            .sheet(item: $subSheet) { mode in
                switch mode {
                case .updateCenter:
                    AppUpdateCenterSheet()
                        .environmentObject(store)
                        .environmentObject(updater)
                        .environment(\.radarTheme, theme)
                        .preferredColorScheme(theme.colorScheme)
                        .liquidGlassSheetBackdrop()
                case .importBackup:
                    importBackupSheet
                        .environment(\.radarTheme, theme)
                        .preferredColorScheme(theme.colorScheme)
                        .liquidGlassSheetBackdrop()
                }
            }
        }
    }

    private func miniPhoneThemeCard(_ item: AppTheme) -> some View {
        let selected = (themeRaw == item.rawValue)
        let preview = RadarThemeTokens(mode: item, intlColors: intlColors, glassOpacity: glassOpacity)
        return Button {
            RadarHaptics.selection()
            withAnimation(.easeInOut(duration: 0.22)) { themeRaw = item.rawValue }
        } label: {
            VStack(alignment: .leading, spacing: 7) {
                // Mini iPhone 屏幕预览
                VStack(alignment: .leading, spacing: 5) {
                    HStack {
                        Capsule().fill(preview.ink.opacity(0.28)).frame(width: 24, height: 3)
                        Spacer()
                        Circle().fill(preview.accent).frame(width: 6, height: 6)
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text("沪深300").font(.system(size: 8.5, weight: .bold)).foregroundStyle(preview.ink)
                            Spacer()
                            Text("+1.6%").font(.system(size: 8, weight: .heavy, design: .monospaced)).foregroundStyle(preview.upRed)
                        }
                        HStack(spacing: 3) {
                            RoundedRectangle(cornerRadius: 2).fill(preview.upRed.opacity(0.85)).frame(height: 5)
                            RoundedRectangle(cornerRadius: 2).fill(preview.accent).frame(height: 5)
                            RoundedRectangle(cornerRadius: 2).fill(preview.downGreen.opacity(0.85)).frame(height: 5)
                        }
                    }
                    .padding(6)
                    .background(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(preview.surfaceElevated)
                            .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(preview.hairline, lineWidth: 0.6))
                    )
                }
                .padding(8)
                .background(
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .fill(preview.bg)
                        .overlay(
                            RoundedRectangle(cornerRadius: 11, style: .continuous)
                                .strokeBorder(selected ? theme.accent : preview.hairline, lineWidth: selected ? 2.0 : 0.8)
                        )
                )

                HStack(spacing: 4) {
                    VStack(alignment: .leading, spacing: 1.5) {
                        Text(item.title)
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(theme.ink)
                            .lineLimit(1)
                        Text(item.styleTag)
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(preview.accent)
                    }
                    Spacer(minLength: 2)
                    if selected {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 15))
                            .foregroundStyle(theme.accent)
                    }
                }
                .padding(.horizontal, 2)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var appearancePreview: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text("面板浓度")
                    .font(.subheadline)
                    .foregroundStyle(theme.inkSecondary)
                Text(glassOpacity, format: .percent.precision(.fractionLength(0)))
                    .font(.title2.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(theme.ink)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .radarCard(padding: 14)
            Image(systemName: "waveform.path.ecg")
                .font(.title2.weight(.medium))
                .foregroundStyle(theme.ink)
                .frame(width: 54, height: 54)
                .radarFloatingGlass(in: Circle())
        }
        .padding(12)
        .background(
            LinearGradient(colors: [theme.accent.opacity(0.40), theme.bg, theme.blue.opacity(0.50)],
                           startPoint: .bottomLeading, endPoint: .topTrailing),
            in: RoundedRectangle(cornerRadius: 28, style: .continuous)
        )
        .accessibilityHidden(true)
    }

    private func glassPresetBtn(_ title: String, _ val: Double) -> some View {
        let active = abs(glassOpacity - val) < 0.04
        return Button {
            RadarHaptics.selection()
            glassOpacity = val
        } label: {
            Text(title)
                .font(.subheadline.weight(active ? .semibold : .regular))
                .foregroundStyle(active ? theme.onAccent : theme.inkSecondary)
                .frame(maxWidth: .infinity)
                .frame(minHeight: 44)
                .background(Capsule().fill(active ? theme.accent : theme.cardSecondary))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(active ? .isSelected : [])
    }

    private var importBackupSheet: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 12) {
                Text("请先导出当前数据。新版备份会整体替换持仓、交易、现金和预约分红，包括空账户。旧版仅恢复非空持仓，原现金不变。其他列表仅恢复非空项。")
                    .font(.system(size: 12.5)).foregroundStyle(theme.inkSecondary)

                TextEditor(text: $importText)
                    .font(.system(size: 11.5, design: .monospaced))
                    .frame(minHeight: 180)
                    .padding(8)
                    .liquidGlassInset(cornerRadius: 12)

                if let err = importError {
                    Text(err).font(.system(size: 12, weight: .semibold)).foregroundStyle(theme.rawRed)
                }

                HStack(spacing: 10) {
                    Button("粘贴剪贴板") {
                        importText = UIPasteboard.general.string ?? ""
                    }
                    .font(.system(size: 13.5, weight: .semibold)).foregroundStyle(theme.inkSecondary)
                    .frame(maxWidth: .infinity).padding(.vertical, 12)
                    .background(RoundedRectangle(cornerRadius: 12).fill(theme.cardSecondary))

                    Button("立即恢复数据") {
                        switch UserDataVault.shared.parseImportJSON(importText) {
                        case .success(let payload):
                        if payload.ledgerAccount != nil || !payload.positions.isEmpty {
                            let book = PortfolioLedgerStore.shared
                            guard book.replaceAll(payload.positions, account: payload.ledgerAccount) else {
                                importError = book.failure
                                return
                            }
                        }
                        store.applyBackupPayload(payload)
                            if !payload.dcaPlans.isEmpty || !payload.executions.isEmpty {
                                let plans = DCAPlanStore.shared
                                plans.replaceAllPlans(payload.dcaPlans.isEmpty ? plans.plans : payload.dcaPlans, executions: payload.executions)
                            }
                            if let limit = payload.monthlyDCALimit { DCAPlanStore.shared.setMonthlyLimit(limit) }
                            if let go = payload.glassOpacity { glassOpacity = go }
                            if let th = payload.themeRaw { themeRaw = th }
                            if let ic = payload.intlColors { intlColors = ic }
                            RadarHaptics.medium()
                            store.showToast("数据恢复成功！自选 \(payload.universalWatchlist.count) · 持仓 \(payload.positions.count) · 预警 \(payload.alerts.count) · 定投 \(payload.dcaPlans.count)")
                            subSheet = nil
                        case .failure(let err):
                            importError = err.localizedDescription
                        }
                    }
                    .font(.system(size: 13.5, weight: .bold)).foregroundStyle(theme.onAccent)
                    .frame(maxWidth: .infinity).padding(.vertical, 12)
                    .background(RoundedRectangle(cornerRadius: 12).fill(theme.accent))
                }
                Spacer()
            }
            .padding(16)
            .background(AmbientCanvasBackground())
            .navigationTitle("导入备份恢复")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) { Button("关闭") { subSheet = nil } }
            }
        }
    }
}
