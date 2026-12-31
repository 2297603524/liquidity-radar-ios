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
            VStack(alignment: .leading, spacing: 13) {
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
                    .liquidGlassInset(cornerRadius: 12)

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
            .liquidGlassSheetBackdrop()
        }
    }
}

// MARK: - 2. L3 全屏 Push：单行业/概念超详机构详情页（真实 129 行业成分股 + 动态景气研判 + 估值/宽度 + 一键自选）

struct SectorDetailView: View {
    @EnvironmentObject private var store: MarketStore
    @EnvironmentObject private var router: AppRouter
    @Environment(\.radarTheme) private var theme

    let sectorCode: String
    let sectorName: String
    let isConcept: Bool

    @State private var memberSort: String = "composite" // composite / mktcap / growth / val
    @State private var industryStat: AShareIndustryStatItem? = nil
    @State private var realMembers: [AShareQuantFactorItem] = []

    private var allPeers: [TitanSectorRow] {
        guard let tf = store.data?.capital.titanFlow else { return [] }
        return isConcept ? tf.concepts : tf.industriesAll
    }

    private var row: TitanSectorRow? {
        allPeers.first { $0.code == sectorCode || $0.name == sectorName }
    }

    var body: some View {
        let r = row
        let stat = industryStat
        let members = realMembers
        let rank = r.flatMap { cur in allPeers.firstIndex(where: { $0.id == cur.id }).map { $0 + 1 } } ?? 0
        let dynReport = DynamicAnalysisEngine.analyzeSector(row: r, stat: stat, rank: max(1, rank), totalPeers: allPeers.count)
        let dynColor: Color = dynReport.tone > 0 ? theme.upRed : (dynReport.tone < 0 ? theme.downGreen : theme.accent)

        ScrollView(.vertical, showsIndicators: true) {
            VStack(alignment: .leading, spacing: 14) {
                // 1) 头部资金与行业体量总览卡
                VStack(alignment: .leading, spacing: 11) {
                    HStack(spacing: 6) {
                        Text(isConcept ? "A 股热门概念板块" : "A 股细分行业板块")
                            .font(.system(size: 11, weight: .bold)).foregroundStyle(theme.accent)
                            .padding(.horizontal, 8).padding(.vertical, 3).background(Capsule().fill(theme.accent.opacity(0.15)))
                        Text(dynReport.valuationTag)
                            .font(.system(size: 10.5, weight: .bold)).foregroundStyle(theme.blue)
                            .padding(.horizontal, 7).padding(.vertical, 3).background(Capsule().fill(theme.blue.opacity(0.14)))
                        Spacer()
                        if rank > 0 {
                            Text("资金排名 #\(rank)/\(allPeers.count)")
                                .font(.system(size: 11.5, weight: .bold, design: .monospaced)).foregroundStyle(theme.inkSecondary)
                        } else if let s = stat {
                            Text("共 \(s.stockCount) 只成分股")
                                .font(.system(size: 11.5, weight: .bold, design: .monospaced)).foregroundStyle(theme.inkSecondary)
                        }
                    }

                    Text(sectorName).font(.system(size: 19, weight: .bold)).foregroundStyle(theme.ink).lineLimit(2)

                    if let r = r {
                        let col = r.netYi >= 0 ? theme.upRed : theme.downGreen
                        HStack(alignment: .firstTextBaseline, spacing: 10) {
                            Text(Fmt.signed(r.netYi, digits: 2, suffix: " 亿"))
                                .font(.system(size: 30, weight: .heavy, design: .monospaced)).foregroundStyle(col)
                            DeltaPill(text: "板块 \(Fmt.signed(r.pct, digits: 2, suffix: "%"))", direction: r.pct > 0 ? 1 : (r.pct < 0 ? -1 : 0))
                        }
                    } else if let s = stat {
                        HStack(alignment: .firstTextBaseline, spacing: 10) {
                            Text(Fmt.signed(s.avgPct, digits: 2, suffix: "%"))
                                .font(.system(size: 30, weight: .heavy, design: .monospaced))
                                .foregroundStyle(s.avgPct >= 0 ? theme.upRed : theme.downGreen)
                            Text("总市值 \(Fmt.num(s.totalMktcapYi / 10000.0, digits: 2)) 万亿")
                                .font(.system(size: 12.5, weight: .semibold, design: .monospaced)).foregroundStyle(theme.inkSecondary)
                        }
                    }

                    // 行业估值/盈利/宽度 4 宫格
                    if let s = stat {
                        let upRatio = s.stockCount > 0 ? Double(s.upCount) / Double(s.stockCount) : 0.5
                        HStack(spacing: 6) {
                            sectorMini("中位 PE", s.medianPe > 0 ? "\(Fmt.num(s.medianPe, digits: 1))x" : "—", s.medianPe > 0 && s.medianPe < 20 ? theme.rawGreen : theme.ink)
                            sectorMini("中位 PB", "\(Fmt.num(s.medianPb, digits: 2))x", theme.ink)
                            sectorMini("均 ROE", "\(Fmt.num(s.avgRoe, digits: 1))%", s.avgRoe >= 10 ? theme.upRed : theme.inkSecondary)
                            sectorMini("均净利", Fmt.signed(s.avgProfitYoy, digits: 0, suffix: "%"), s.avgProfitYoy >= 15 ? theme.upRed : theme.inkSecondary)
                        }
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text("成分股赚钱宽度：上涨 \(s.upCount) / \(s.stockCount) 只 (\(Int(upRatio * 100))%)")
                                    .font(.system(size: 11, weight: .semibold)).foregroundStyle(theme.inkSecondary)
                                Spacer()
                                Text("领涨 \(s.leadName) \(Fmt.signed(s.leadPct, digits: 1, suffix: "%"))")
                                    .font(.system(size: 10.5, weight: .bold, design: .monospaced)).foregroundStyle(theme.upRed)
                            }
                            ProgressBarSlim(ratio: upRatio, color: upRatio >= 0.5 ? theme.upRed : theme.downGreen).frame(height: 5.5)
                        }
                    } else if let r = r {
                        LazyVGrid(columns: [GridItem(.flexible(), spacing: 9), GridItem(.flexible(), spacing: 9)], spacing: 9) {
                            StatTile(title: "主力净额占比", value: Fmt.signed(r.netPct, digits: 2), suffix: "%")
                            StatTile(title: "板块领涨龙头", value: r.leadStock ?? "—", suffix: r.leadPct.map { Fmt.signed($0, digits: 1, suffix: "%") } ?? "")
                        }
                    }
                }.radarCard(padding: 14, highlight: true)

                // 2) 实时板块动态景气度研判卡
                VStack(alignment: .leading, spacing: 9) {
                    HStack {
                        HStack(spacing: 6) {
                            Image(systemName: "sparkles.rectangle.stack.fill").font(.system(size: 13.5, weight: .bold)).foregroundStyle(theme.accent)
                            Text("实时板块景气度动态研判").font(.system(size: 14.5, weight: .bold)).foregroundStyle(theme.ink)
                        }
                        Spacer()
                        Text("\(dynReport.stanceLabel) · \(dynReport.score)分")
                            .font(.system(size: 11, weight: .bold, design: .monospaced)).foregroundStyle(dynColor)
                            .padding(.horizontal, 8).padding(.vertical, 3).background(Capsule().fill(dynColor.opacity(0.15)))
                    }
                    ProgressBarSlim(ratio: Double(dynReport.score) / 100.0, color: dynColor).frame(height: 5)
                    Text(dynReport.verdict).font(.system(size: 12)).foregroundStyle(theme.inkSecondary).lineSpacing(3)
                    ForEach(Array(dynReport.bullets.enumerated()), id: \.offset) { _, line in
                        HStack(alignment: .top, spacing: 6) {
                            Circle().fill(theme.accent).frame(width: 4.5, height: 4.5).padding(.top, 5.5)
                            Text(line).font(.system(size: 11.5)).foregroundStyle(theme.inkSecondary).lineSpacing(2.5)
                        }
                    }
                }.radarCard(padding: 13)

                // 3) 真实行业成分股与龙头梯队（支持按量化总分 / 总市值 / 成长 / 低估排序 + 一键加自选）
                VStack(alignment: .leading, spacing: 10) {
                    SectionHeaderRow(title: "板块核心成分股 (\(members.count))", trailing: "点入看六维诊股与K线")
                    FluidSegmentedBar(
                        options: [("composite", "量化总分"), ("mktcap", "龙头市值"), ("growth", "成长加速"), ("val", "低估价值")],
                        selection: $memberSort
                    )

                    if members.isEmpty {
                        RadarEmptyStateView(icon: "magnifyingglass", title: "暂无精确成分股映射", message: "可前往 5,504 股全市场选股器直接检索相关主题标的。", primaryTitle: "打开全市场选股器") {
                            router.push(.stockScreener(initialMode: 0, initialPreset: "成交活跃"))
                        }
                    } else {
                        LazyVStack(spacing: 8) {
                            ForEach(members) { st in
                                let live = store.liveQuote(for: st.symbol)
                                let px = live?.price ?? st.price
                                let pct = live?.pct ?? st.pct
                                let scCol: Color = st.compositeScore >= 72 ? theme.upRed : (st.compositeScore <= 44 ? theme.downGreen : theme.accent)
                                let watchItem = UniversalWatchItem(
                                    kind: .stock, key: st.symbol, title: st.name,
                                    subtitle: "A股 \(st.code) · \(st.industry) · 量化 \(st.compositeScore)分",
                                    market: "CN", currency: "¥", extraCode: st.code
                                )
                                HStack(spacing: 8) {
                                    Button {
                                        router.push(.universeStockDetail(
                                            symbol: st.symbol, title: st.name,
                                            subtitle: "A股 \(st.code) · \(st.industry) · 总市值 \(Fmt.num(st.mktcapYi, digits: 0))亿",
                                            market: "CN", currency: "¥", price: px, pct: pct
                                        ))
                                    } label: {
                                        HStack(spacing: 8) {
                                            VStack(alignment: .leading, spacing: 2.5) {
                                                HStack(spacing: 5) {
                                                    Text(st.name).font(.system(size: 14, weight: .bold)).foregroundStyle(theme.ink)
                                                    Text(st.code).font(.system(size: 10.5, design: .monospaced)).foregroundStyle(theme.inkMuted)
                                                    Text("\(st.compositeScore)分")
                                                        .font(.system(size: 10, weight: .heavy, design: .monospaced))
                                                        .foregroundStyle(theme.onAccent)
                                                        .padding(.horizontal, 5.5).padding(.vertical, 1.5)
                                                        .background(Capsule().fill(scCol))
                                                }
                                                Text("市值 \(Fmt.num(st.mktcapYi, digits: 0))亿 · PE \(st.pe > 0 ? Fmt.num(st.pe, digits: 1) : "亏") · ROE \(Fmt.num(st.roe3yAvg, digits: 1))% · \(st.trendState)")
                                                    .font(.system(size: 10.5, design: .monospaced)).foregroundStyle(theme.inkSecondary).lineLimit(1)
                                            }
                                            Spacer(minLength: 4)
                                            VStack(alignment: .trailing, spacing: 2) {
                                                Text("¥\(Fmt.num(px, digits: 2))").font(.system(size: 13.5, weight: .bold, design: .monospaced)).foregroundStyle(theme.ink)
                                                DeltaPill(text: Fmt.signed(pct, digits: 2, suffix: "%"), direction: pct > 0 ? 1 : (pct < 0 ? -1 : 0))
                                            }
                                        }
                                        .contentShape(Rectangle())
                                    }.buttonStyle(.plain)

                                    UniversalWatchStarButton(item: watchItem)
                                }
                                .radarCard(padding: 11)
                            }
                        }
                    }
                }

                // 4) 同梯队相邻板块横向对照
                if let r = r, rank > 0 {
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
                }
            }
            .padding(.horizontal, 16).padding(.top, 10).padding(.bottom, 36)
        }
        .background(AmbientCanvasBackground())
        .navigationTitle(sectorName)
        .navigationBarTitleDisplayMode(.inline)
        .marketTask(id: memberSort) {
            let name = sectorName
            let sort = memberSort
            let lead = row?.leadStock ?? ""
            let pack = await Task.detached(priority: .userInitiated) { () -> (AShareIndustryStatItem?, [AShareQuantFactorItem]) in
                let st = UniverseDB.shared.fetchIndustryStat(industry: name)
                var found = UniverseDB.shared.fetchIndustryMembers(industry: name, sortBy: sort, limit: 35)
                if found.isEmpty, !lead.isEmpty {
                    found = UniverseDB.shared.queryQuantAlphaStocks(strategyTag: "全部", query: lead, sortBy: sort, limit: 15)
                }
                return (st, found)
            }.value
            guard !Task.isCancelled else { return }
            industryStat = pack.0
            realMembers = pack.1
        }
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                UniversalWatchStarButton(item: UniversalWatchItem(
                    kind: .sector, key: sectorName, title: sectorName,
                    subtitle: isConcept ? "热门概念板块" : "申万行业板块",
                    market: "SECTOR", currency: "", extraCode: sectorCode, isConcept: isConcept
                ))
            }
        }
    }

    private func sectorMini(_ t: String, _ v: String, _ col: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(t).font(.system(size: 9.5)).foregroundStyle(theme.inkMuted).lineLimit(1)
            Text(v).font(.system(size: 12, weight: .bold, design: .monospaced)).foregroundStyle(col).lineLimit(1).minimumScaleFactor(0.75)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 7).padding(.vertical, 6.5)
        .liquidGlassInset(cornerRadius: 9)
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
            VStack(alignment: .leading, spacing: 13) {
                HStack(spacing: 7) {
                    Image(systemName: "magnifyingglass").font(.system(size: 13)).foregroundStyle(theme.inkMuted)
                    TextField("搜索公募重仓行业或第一重仓龙头股…", text: $query)
                        .font(.system(size: 13)).foregroundStyle(theme.ink).autocorrectionDisabled()
                    if !query.isEmpty { Button { query = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(theme.inkMuted) } }
                }
                .padding(.horizontal, 11).padding(.vertical, 9)
                .liquidGlassInset(cornerRadius: 12)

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
            VStack(alignment: .leading, spacing: 13) {
                HStack(spacing: 7) {
                    Image(systemName: "magnifyingglass").font(.system(size: 13)).foregroundStyle(theme.inkMuted)
                    TextField("搜索全球股指、大宗、外汇代码或名称…", text: $query)
                        .font(.system(size: 13)).foregroundStyle(theme.ink).autocorrectionDisabled()
                    if !query.isEmpty { Button { query = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(theme.inkMuted) } }
                }
                .padding(.horizontal, 11).padding(.vertical, 9)
                .liquidGlassInset(cornerRadius: 12)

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
