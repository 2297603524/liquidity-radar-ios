import SwiftUI
import UIKit

// MARK: - 1. L2 全屏 Push：A 股全行业 (50) & 热门概念 (30) 主力资金板 + 高级筛选抽屉 + 空状态

struct SectorBoardView: View {
    @EnvironmentObject private var store: MarketStore
    @EnvironmentObject private var router: AppRouter
    @Environment(\.radarTheme) private var theme

    var initialIsConcept: Bool = false

    @State private var isConcept: Bool = false
    @State private var query: String = ""
    @State private var dirFilter: Int = 0 // 0=全部, 1=仅净流入, 2=仅净流出
    @State private var sortMode: Int = 0  // 0=净额↓, 1=涨幅↓, 2=主力占比↓
    @State private var showFilterSheet: Bool = false
    @State private var didInit: Bool = false

    private var rawRows: [TitanSectorRow] {
        guard let tf = store.data?.capital.titanFlow else { return [] }
        return isConcept ? tf.concepts : tf.industriesAll
    }

    private var filtered: [TitanSectorRow] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let base = rawRows.filter { r in
            let dirOk = dirFilter == 0 || (dirFilter == 1 && r.netYi > 0) || (dirFilter == 2 && r.netYi < 0)
            let qOk = q.isEmpty || r.name.lowercased().contains(q) || (r.leadStock?.lowercased().contains(q) ?? false)
            return dirOk && qOk
        }
        switch sortMode {
        case 1: return base.sorted { $0.pct > $1.pct }
        case 2: return base.sorted { $0.netPct > $1.netPct }
        default: return base.sorted { $0.netYi > $1.netYi }
        }
    }

    private var activeFilterCount: Int { (dirFilter != 0 ? 1 : 0) + (sortMode != 0 ? 1 : 0) }

    var body: some View {
        let maxAbs = max(filtered.map { abs($0.netYi) }.max() ?? 1.0, 1.0)
        ScrollView(.vertical, showsIndicators: true) {
            LazyVStack(alignment: .leading, spacing: 13) {
                FluidSegmentedBar(
                    options: [(false, "全部行业 (\(store.data?.capital.titanFlow?.industriesAll.count ?? 0))"),
                              (true, "热门概念 (\(store.data?.capital.titanFlow?.concepts.count ?? 0))")],
                    selection: $isConcept
                )

                HStack(spacing: 8) {
                    HStack(spacing: 7) {
                        Image(systemName: "magnifyingglass").font(.system(size: 13)).foregroundStyle(theme.inkMuted)
                        TextField("搜索行业、概念或领涨龙头股…", text: $query)
                            .font(.system(size: 13)).foregroundStyle(theme.ink).autocorrectionDisabled()
                        if !query.isEmpty { Button { query = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(theme.inkMuted) } }
                    }
                    .padding(.horizontal, 11).padding(.vertical, 9)
                    .background(RoundedRectangle(cornerRadius: 12).fill(theme.card).overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(theme.hairline, lineWidth: 1)))

                    FilterTriggerButton(title: "筛选", activeCount: activeFilterCount) { showFilterSheet = true }
                }

                ActiveFilterChipsBar(
                    chips: [
                        dirFilter == 1 ? ActiveFilterChip(id: "d1", label: "仅净流入") { dirFilter = 0 } : nil,
                        dirFilter == 2 ? ActiveFilterChip(id: "d2", label: "仅净流出") { dirFilter = 0 } : nil,
                        sortMode == 1 ? ActiveFilterChip(id: "s1", label: "按涨幅降序") { sortMode = 0 } : nil,
                        sortMode == 2 ? ActiveFilterChip(id: "s2", label: "按主力占比降序") { sortMode = 0 } : nil
                    ].compactMap { $0 }
                ) { dirFilter = 0; sortMode = 0; query = "" }

                Text("共命中 \(filtered.count) 个板块 · 点击进入 L3 板块全景与成分股 K 线")
                    .font(.system(size: 11, design: .monospaced)).foregroundStyle(theme.inkMuted)

                if filtered.isEmpty {
                    RadarEmptyStateView(
                        icon: "chart.bar.xaxis",
                        title: "没有匹配的行业或概念板块",
                        message: "当前搜索词或流向筛选下没有命中板块，可清空条件查看全市场主力资金全景。",
                        primaryTitle: "重置筛选条件",
                        primaryAction: { query = ""; dirFilter = 0; sortMode = 0 }
                    )
                } else {
                    LazyVStack(spacing: 9) {
                        ForEach(Array(filtered.enumerated()), id: \.element.id) { idx, r in
                            let col = r.netYi >= 0 ? theme.upRed : theme.downGreen
                            Button {
                                router.push(.sectorDetail(code: r.code, name: r.name, isConcept: isConcept))
                            } label: {
                                VStack(alignment: .leading, spacing: 6) {
                                    HStack(spacing: 6) {
                                        Text("#\(idx + 1)").font(.system(size: 10.5, weight: .bold, design: .monospaced))
                                            .foregroundStyle(idx < 3 ? theme.accent : theme.inkMuted).frame(width: 26, alignment: .leading)
                                        Text(r.name).font(.system(size: 14.5, weight: .bold)).foregroundStyle(theme.ink)
                                        DeltaPill(text: Fmt.signed(r.pct, digits: 2, suffix: "%"), direction: r.pct > 0 ? 1 : (r.pct < 0 ? -1 : 0))
                                        if let lead = r.leadStock, !lead.isEmpty {
                                            Text("领 \(lead)").font(.system(size: 10, weight: .medium)).foregroundStyle(theme.inkMuted)
                                                .padding(.horizontal, 6).padding(.vertical, 2).background(Capsule().fill(theme.cardSecondary)).lineLimit(1)
                                        }
                                        Spacer(minLength: 4)
                                        Text(Fmt.signed(r.netYi, digits: 2, suffix: " 亿"))
                                            .font(.system(size: 13.5, weight: .bold, design: .monospaced)).foregroundStyle(col)
                                        Image(systemName: "chevron.right").font(.system(size: 9.5)).foregroundStyle(theme.inkMuted.opacity(0.6))
                                    }
                                    ProgressBarSlim(ratio: abs(r.netYi) / maxAbs, color: col).frame(height: 5)
                                }.radarCard(padding: 12)
                            }.buttonStyle(ScalePressStyle())
                        }
                    }
                }
            }
            .padding(.horizontal, 16).padding(.top, 10).padding(.bottom, 36)
        }
        .refreshable { await store.refreshAll(silent: false) }
        .background(AmbientCanvasBackground())
        .navigationTitle(isConcept ? "热门概念主力资金" : "A 股全行业资金榜")
        .navigationBarTitleDisplayMode(.large)
        .onAppear {
            if !didInit { didInit = true; isConcept = initialIsConcept }
        }
        .sheet(isPresented: $showFilterSheet) {
            NavigationStack {
                VStack(alignment: .leading, spacing: 15) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("主力资金方向").font(.system(size: 14, weight: .bold)).foregroundStyle(theme.ink)
                        FluidSegmentedBar(options: [(0, "全部板块"), (1, "仅净流入"), (2, "仅净流出")], selection: $dirFilter)
                    }.radarCard()
                    VStack(alignment: .leading, spacing: 8) {
                        Text("排序维度").font(.system(size: 14, weight: .bold)).foregroundStyle(theme.ink)
                        FluidSegmentedBar(options: [(0, "主力净额"), (1, "板块涨幅"), (2, "主力占比")], selection: $sortMode)
                    }.radarCard()
                    HStack(spacing: 10) {
                        Button("重置") { dirFilter = 0; sortMode = 0 }
                            .font(.system(size: 14, weight: .bold)).foregroundStyle(theme.inkSecondary)
                            .frame(maxWidth: .infinity).padding(.vertical, 12).background(RoundedRectangle(cornerRadius: 12).fill(theme.cardSecondary))
                        Button("查看 \(filtered.count) 个板块") { showFilterSheet = false }
                            .font(.system(size: 14, weight: .bold)).foregroundStyle(theme.onAccent)
                            .frame(maxWidth: .infinity).padding(.vertical, 12).background(RoundedRectangle(cornerRadius: 12).fill(theme.accent))
                    }
                    Spacer()
                }
                .padding(16)
                .background(AmbientCanvasBackground())
                .navigationTitle("板块高级筛选")
                .navigationBarTitleDisplayMode(.inline)
            }
            .environment(\.radarTheme, theme)
            .preferredColorScheme(theme.colorScheme)
            .presentationDetents([.medium])
            .presentationDragIndicator(.visible)
        }
    }
}

// MARK: - 2. L3 全屏 Push：单行业/概念深度详情页（衔接 L4 个股 K 线与 L5 策略回测！）

struct SectorDetailView: View {
    @EnvironmentObject private var store: MarketStore
    @EnvironmentObject private var router: AppRouter
    @Environment(\.radarTheme) private var theme

    let sectorCode: String
    let sectorName: String
    let isConcept: Bool

    private var allPeers: [TitanSectorRow] {
        guard let tf = store.data?.capital.titanFlow else { return [] }
        return isConcept ? tf.concepts : tf.industriesAll
    }

    private var row: TitanSectorRow? {
        allPeers.first { $0.code == sectorCode || $0.name == sectorName }
    }

    /// 自动从 5,584 只 A 股 SQLite 数据库 + 426 全球旗舰库检索该板块领涨龙头与核心关联股
    private var relatedStocks: [CNStockItem] {
        var found: [CNStockItem] = []
        var seen = Set<String>()
        if let lead = row?.leadStock, !lead.isEmpty {
            for s in UniverseDB.shared.queryCNStocks(query: lead, preset: .hotAmount, sort: .amountDesc, limit: 5) {
                if seen.insert(s.symbol).inserted { found.append(s) }
            }
        }
        // 按板块关键字匹配核心代表个股（取前 2 字关键词）
        let kw = String(sectorName.prefix(2))
        if kw.count >= 2 {
            for s in UniverseDB.shared.queryCNStocks(query: kw, preset: .hotAmount, sort: .amountDesc, limit: 10) {
                if seen.insert(s.symbol).inserted { found.append(s) }
            }
        }
        // 从旗舰池按 sector 字段匹配并回查 stocks_cn
        let uMatches = UniverseDB.shared.queryUniverseAssets(market: "CN", query: kw, sortBy: "trend")
        for u in uMatches.prefix(10) {
            if let st = UniverseDB.shared.queryCNStocks(query: u.symbol, preset: .hotAmount, sort: .amountDesc, limit: 1).first,
               seen.insert(st.symbol).inserted {
                found.append(st)
            }
        }
        if found.isEmpty {
            return UniverseDB.shared.queryCNStocks(query: "", preset: .hotAmount, sort: .amountDesc, limit: 8)
        }
        return Array(found.prefix(15))
    }

    var body: some View {
        ScrollView(.vertical, showsIndicators: true) {
            LazyVStack(alignment: .leading, spacing: 14) {
                if let r = row {
                    let rank = (allPeers.firstIndex(where: { $0.id == r.id }) ?? 0) + 1
                    let col = r.netYi >= 0 ? theme.upRed : theme.downGreen

                    VStack(alignment: .leading, spacing: 11) {
                        HStack {
                            Text(isConcept ? "A 股热门概念板块" : "A 股细分行业板块")
                                .font(.system(size: 11.5, weight: .bold)).foregroundStyle(theme.accent)
                                .padding(.horizontal, 8).padding(.vertical, 3).background(Capsule().fill(theme.accent.opacity(0.15)))
                            Spacer()
                            Text("全市场排名 #\(rank) / \(allPeers.count)")
                                .font(.system(size: 12, weight: .bold, design: .monospaced)).foregroundStyle(theme.inkSecondary)
                        }
                        HStack(alignment: .firstTextBaseline, spacing: 10) {
                            Text(Fmt.signed(r.netYi, digits: 2, suffix: " 亿"))
                                .font(.system(size: 32, weight: .bold, design: .monospaced)).foregroundStyle(col)
                            DeltaPill(text: "板块 \(Fmt.signed(r.pct, digits: 2, suffix: "%"))", direction: r.pct > 0 ? 1 : (r.pct < 0 ? -1 : 0))
                        }
                        LazyVGrid(columns: [GridItem(.flexible(), spacing: 9), GridItem(.flexible(), spacing: 9)], spacing: 9) {
                            StatTile(title: "主力净额占比", value: Fmt.signed(r.netPct, digits: 2), suffix: "%")
                            StatTile(title: "板块领涨龙头", value: r.leadStock ?? "—", suffix: r.leadPct.map { Fmt.signed($0, digits: 1, suffix: "%") } ?? "")
                        }
                    }.radarCard(highlight: true)

                    // L3 → L4：关联龙头与核心成分股（点入直接进入 10 年 K 线与策略回测）
                    VStack(alignment: .leading, spacing: 10) {
                        SectionHeaderRow(title: "板块龙头与核心关联个股", trailing: "点入 L4 看真 K 线")
                        LazyVStack(spacing: 8) {
                            ForEach(relatedStocks) { st in
                                let live = store.liveQuote(for: st.symbol)
                                let px = live?.price ?? st.price
                                let pct = live?.pct ?? st.pct
                                Button {
                                    router.push(.universeStockDetail(
                                        symbol: st.symbol, title: st.name,
                                        subtitle: "A股 \(st.code) · 总市值 \(Fmt.num(st.mktcapYi, digits: 0))亿",
                                        market: "CN", currency: "¥", price: px, pct: pct
                                    ))
                                } label: {
                                    HStack(spacing: 10) {
                                        VStack(alignment: .leading, spacing: 2) {
                                            HStack(spacing: 5) {
                                                Text(st.name).font(.system(size: 14, weight: .bold)).foregroundStyle(theme.ink)
                                                Text(st.code).font(.system(size: 10.5, design: .monospaced)).foregroundStyle(theme.inkMuted)
                                            }
                                            Text("市值 \(Fmt.num(st.mktcapYi, digits: 0))亿 · PE \(st.pe > 0 ? Fmt.num(st.pe, digits: 1) : "亏") · 成交 \(Fmt.num(st.amountYi, digits: 1))亿")
                                                .font(.system(size: 10.5, design: .monospaced)).foregroundStyle(theme.inkSecondary)
                                        }
                                        Spacer()
                                        VStack(alignment: .trailing, spacing: 2) {
                                            Text("¥\(Fmt.num(px, digits: 2))").font(.system(size: 14, weight: .bold, design: .monospaced)).foregroundStyle(theme.ink)
                                            DeltaPill(text: Fmt.signed(pct, digits: 2, suffix: "%"), direction: pct > 0 ? 1 : (pct < 0 ? -1 : 0))
                                        }
                                        Image(systemName: "chevron.right").font(.system(size: 9.5)).foregroundStyle(theme.inkMuted.opacity(0.6))
                                    }.radarCard(padding: 11)
                                }.buttonStyle(ScalePressStyle())
                            }
                        }
                    }

                    // 同梯队相邻板块横向对照（支持 L3 → L3 跨板块切换）
                    let start = max(0, rank - 4), end = min(allPeers.count, rank + 3)
                    let neighbors = Array(allPeers[start..<end])
                    let maxAbs = max(neighbors.map { abs($0.netYi) }.max() ?? 1.0, 1.0)
                    VStack(alignment: .leading, spacing: 9) {
                        SectionHeaderRow(title: "同梯队相邻板块对比", trailing: "点任意板块切换")
                        ForEach(Array(neighbors.enumerated()), id: \.element.id) { idx, p in
                            let aRank = start + idx + 1
                            let isMe = p.id == r.id
                            let c = p.netYi >= 0 ? theme.upRed : theme.downGreen
                            Button {
                                if !isMe { router.push(.sectorDetail(code: p.code, name: p.name, isConcept: isConcept)) }
                            } label: {
                                VStack(alignment: .leading, spacing: 4) {
                                    HStack {
                                        Text("#\(aRank)").font(.system(size: 11, weight: .bold, design: .monospaced)).foregroundStyle(isMe ? theme.accent : theme.inkMuted).frame(width: 28, alignment: .leading)
                                        Text(p.name).font(.system(size: 13.5, weight: isMe ? .bold : .medium)).foregroundStyle(isMe ? theme.accent : theme.ink)
                                        Spacer()
                                        Text(Fmt.signed(p.netYi, digits: 2, suffix: "亿")).font(.system(size: 12.5, weight: .bold, design: .monospaced)).foregroundStyle(c)
                                        if !isMe { Image(systemName: "chevron.right").font(.system(size: 9)).foregroundStyle(theme.inkMuted) }
                                    }
                                    ProgressBarSlim(ratio: abs(p.netYi) / maxAbs, color: isMe ? theme.accent : c).frame(height: 4.5)
                                }.padding(.vertical, 3)
                            }.buttonStyle(.plain)
                        }
                    }.radarCard()
                } else {
                    RadarEmptyStateView(icon: "chart.bar.xaxis", title: "板块数据待同步", message: "未找到「\(sectorName)」实时主力资金数据，请前往全市场选股器直接检索个股。", primaryTitle: "打开 5,500 股选股器") {
                        router.push(.stockScreener(initialMode: 0, initialPreset: "成交活跃"))
                    }
                }
            }
            .padding(.horizontal, 16).padding(.top, 10).padding(.bottom, 36)
        }
        .background(AmbientCanvasBackground())
        .navigationTitle(sectorName)
        .navigationBarTitleDisplayMode(.large)
    }
}

// MARK: - 3. L2 全屏 Push：公募重仓 27 行业全景板 + 搜索筛选

struct FundIndustryBoardView: View {
    @EnvironmentObject private var store: MarketStore
    @EnvironmentObject private var router: AppRouter
    @Environment(\.radarTheme) private var theme

    @State private var query: String = ""
    @State private var sortMode: Int = 0 // 0=市值, 1=同比, 2=PE低分位

    private var filtered: [FundIndRow] {
        let rows = store.data?.capital.fundInd.rows ?? []
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let base = rows.filter { q.isEmpty || $0.name.lowercased().contains(q) || $0.top.lowercased().contains(q) }
        switch sortMode {
        case 1: return base.sorted { ($0.yoy ?? -999) > ($1.yoy ?? -999) }
        case 2: return base.sorted { ($0.pePct ?? 999) < ($1.pePct ?? 999) }
        default: return base.sorted { $0.mv > $1.mv }
        }
    }

    var body: some View {
        let pack = store.data?.capital.fundInd
        let maxRatio = pack?.rows.map(\.ratio).max() ?? 35.0
        ScrollView(.vertical, showsIndicators: true) {
            LazyVStack(alignment: .leading, spacing: 13) {
                HStack(spacing: 7) {
                    Image(systemName: "magnifyingglass").font(.system(size: 13)).foregroundStyle(theme.inkMuted)
                    TextField("搜索公募重仓行业或第一重仓龙头股…", text: $query)
                        .font(.system(size: 13)).foregroundStyle(theme.ink).autocorrectionDisabled()
                    if !query.isEmpty { Button { query = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(theme.inkMuted) } }
                }
                .padding(.horizontal, 11).padding(.vertical, 9)
                .background(RoundedRectangle(cornerRadius: 12).fill(theme.card).overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(theme.hairline, lineWidth: 1)))

                FluidSegmentedBar(options: [(0, "按重仓市值"), (1, "按同比增仓"), (2, "按PE低分位")], selection: $sortMode)

                if filtered.isEmpty {
                    RadarEmptyStateView(icon: "building.2", title: "未找到匹配的公募行业", message: "可清空关键词查看全部 27 个公募重仓行业分布。", primaryTitle: "清空搜索") {
                        query = ""
                    }
                } else {
                    LazyVStack(spacing: 9) {
                        ForEach(filtered) { row in
                            Button {
                                if let p = pack {
                                    router.presentSheet(.drillDown(.fundIndustry(row: row, totalMv: p.totalMv, reportDate: p.date, allRows: p.rows)))
                                }
                            } label: {
                                VStack(alignment: .leading, spacing: 7) {
                                    HStack {
                                        Text(row.name).font(.system(size: 14.5, weight: .bold)).foregroundStyle(theme.ink)
                                        Text("龙头 \(row.top)").font(.system(size: 10.5)).foregroundStyle(theme.inkMuted)
                                            .padding(.horizontal, 7).padding(.vertical, 2).background(Capsule().fill(theme.cardSecondary))
                                        Spacer()
                                        Text("\(Fmt.num(row.ratio, digits: 2))%").font(.system(size: 14, weight: .bold, design: .monospaced)).foregroundStyle(theme.accent)
                                        Image(systemName: "chevron.right").font(.system(size: 9.5)).foregroundStyle(theme.inkMuted)
                                    }
                                    ProgressBarSlim(ratio: row.ratio / max(maxRatio, 1.0), color: theme.accent).frame(height: 5.5)
                                    HStack {
                                        Text("\(Fmt.num(row.mv, digits: 0)) 亿 · \(row.cnt) 股").font(.system(size: 11, design: .monospaced)).foregroundStyle(theme.inkSecondary)
                                        Spacer()
                                        if let yoy = row.yoy { DeltaPill(text: "同比 \(Fmt.signed(yoy, digits: 1, suffix: "%"))", direction: yoy > 0 ? 1 : (yoy < 0 ? -1 : 0)) }
                                    }
                                }.radarCard(padding: 13)
                            }.buttonStyle(ScalePressStyle())
                        }
                    }
                }
            }.padding(.horizontal, 16).padding(.top, 10).padding(.bottom, 36)
        }
        .background(AmbientCanvasBackground())
        .navigationTitle("公募重仓 27 行业")
        .navigationBarTitleDisplayMode(.large)
    }
}

// MARK: - 4. L2 全屏 Push：全球跨资产盘口总览板（含地区筛选 + 涨跌筛选 + 空状态 + L3 直达）

struct GlobalQuotesBoardView: View {
    @EnvironmentObject private var store: MarketStore
    @EnvironmentObject private var router: AppRouter
    @Environment(\.radarTheme) private var theme

    var initialRegion: String = "全部"
    @State private var region: String = "全部"
    @State private var dirFilter: Int = 0 // 0=全部, 1=上涨, 2=下跌
    @State private var query: String = ""
    @State private var didInit: Bool = false

    private var allQuotes: [GlobalIdxRow] { store.data?.markets.quotes ?? [] }
    private var regions: [String] {
        var out = ["全部"]
        for q in allQuotes { if !q.region.isEmpty && !out.contains(q.region) { out.append(q.region) } }
        return out
    }

    private var filtered: [GlobalIdxRow] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return allQuotes.filter { row in
            (region == "全部" || row.region == region) &&
            (dirFilter == 0 || (dirFilter == 1 && row.pct > 0) || (dirFilter == 2 && row.pct < 0)) &&
            (q.isEmpty || row.name.lowercased().contains(q) || row.code.lowercased().contains(q))
        }.sorted { $0.pct > $1.pct }
    }

    var body: some View {
        ScrollView(.vertical, showsIndicators: true) {
            LazyVStack(alignment: .leading, spacing: 13) {
                HStack(spacing: 7) {
                    Image(systemName: "magnifyingglass").font(.system(size: 13)).foregroundStyle(theme.inkMuted)
                    TextField("搜索全球股指、大宗、外汇代码或名称…", text: $query)
                        .font(.system(size: 13)).foregroundStyle(theme.ink).autocorrectionDisabled()
                    if !query.isEmpty { Button { query = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(theme.inkMuted) } }
                }
                .padding(.horizontal, 11).padding(.vertical, 9)
                .background(RoundedRectangle(cornerRadius: 12).fill(theme.card).overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(theme.hairline, lineWidth: 1)))

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 7) {
                        ForEach(regions, id: \.self) { r in
                            let active = region == r
                            Button { region = r } label: {
                                Text(r).font(.system(size: 12, weight: .bold))
                                    .foregroundStyle(active ? theme.onAccent : theme.inkSecondary)
                                    .padding(.horizontal, 12).padding(.vertical, 6.5)
                                    .background(Capsule().fill(active ? theme.accent : theme.cardSecondary))
                            }
                        }
                    }
                }

                FluidSegmentedBar(options: [(0, "全部方向"), (1, "仅上涨"), (2, "仅下跌")], selection: $dirFilter)

                if filtered.isEmpty {
                    RadarEmptyStateView(icon: "globe", title: "没有符合条件的全球盘口", message: "切换地区或方向筛选查看全球 15 大跨资产实时行情。", primaryTitle: "重置筛选") {
                        region = "全部"; dirFilter = 0; query = ""
                    }
                } else {
                    VStack(spacing: 0) {
                        ForEach(Array(filtered.enumerated()), id: \.element.id) { idx, row in
                            Button {
                                if let aid = store.assetId(forQuoteCode: row.code) {
                                    router.push(.assetDetail(id: aid))
                                } else {
                                    router.presentSheet(.drillDown(.globalQuote(row)))
                                }
                            } label: {
                                HStack(spacing: 10) {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(row.name).font(.system(size: 14.5, weight: .bold)).foregroundStyle(theme.ink)
                                        Text("\(row.region) · \(row.code)").font(.system(size: 10.5, design: .monospaced)).foregroundStyle(theme.inkMuted)
                                    }
                                    Spacer()
                                    Text(Fmt.num(row.price, digits: row.price < 20 ? 4 : 2))
                                        .font(.system(size: 14, weight: .semibold, design: .monospaced)).foregroundStyle(theme.ink)
                                    DeltaPill(text: Fmt.signed(row.pct, digits: 2, suffix: "%"), direction: row.pct > 0 ? 1 : (row.pct < 0 ? -1 : 0))
                                        .frame(minWidth: 72, alignment: .trailing)
                                    Image(systemName: "chevron.right").font(.system(size: 9.5)).foregroundStyle(theme.inkMuted.opacity(0.6))
                                }.padding(.vertical, 11).padding(.horizontal, 14).contentShape(Rectangle())
                            }.buttonStyle(.plain)
                            if idx < filtered.count - 1 { Divider().overlay(theme.hairline).padding(.leading, 14) }
                        }
                    }.radarCard(padding: 4)
                }
            }.padding(.horizontal, 16).padding(.top, 10).padding(.bottom, 36)
        }
        .refreshable { await store.refreshAll(silent: false) }
        .background(AmbientCanvasBackground())
        .navigationTitle("全球跨资产实时盘口")
        .navigationBarTitleDisplayMode(.large)
        .onAppear { if !didInit { didInit = true; region = initialRegion } }
    }
}
