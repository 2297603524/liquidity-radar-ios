import SwiftUI

// MARK: - 观潮 v11.0 A 股机构量化阿尔法中心（5,504 股 32 维因子 × 129 申万行业 × 机构重仓 × 杜邦现金流排雷）

struct AShareAlphaCenterView: View {
    @EnvironmentObject private var store: MarketStore
    @EnvironmentObject private var router: AppRouter
    @Environment(\.radarTheme) private var theme

    var initialTab: Int = 0
    var hidesDock: Bool = true

    @State private var tab: Int = 0 // 0=量化策略, 1=129行业, 2=机构重仓, 3=现金流杜邦
    @State private var query: String = ""
    @State private var strategyTag: String = "全部"
    @State private var quantSort: String = "composite"
    @State private var indSort: String = "score"
    @State private var cfGrade: String = "顶级现金奶牛"
    @State private var didInit: Bool = false
    // GC-025: 后台异步加载 SQLite 结果并缓存于 @State，避免 SwiftUI body 同步查库卡顿
    @State private var quantRows: [AShareQuantFactorItem] = []
    @State private var industryRows: [AShareIndustryStatItem] = []
    @State private var instRows: [AShareInstHoldingItem] = []
    @State private var cashflowRows: [AShareCashflowQualityItem] = []

    private var reloadKey: String {
        "\(tab)|\(query)|\(strategyTag)|\(quantSort)|\(indSort)|\(cfGrade)"
    }

    private let strategies = ["全部", "机构抱团", "绩优高增", "红利价值", "筹码集中", "盈利拐点", "多头突破", "超跌掘金", "现金奶牛", "高危排雷"]
    private let cfGrades = ["顶级现金奶牛", "优质稳健盈利", "纸面利润预警", "盈利承压亏损", "现金流待披露", "全部"]

    var body: some View {
        ScrollView(.vertical, showsIndicators: true) {
            LazyVStack(alignment: .leading, spacing: 13) {
                FluidSegmentedBar(
                    options: [(0, "量化选股"), (1, "129行业"), (2, "北向研报"), (3, "现金杜邦")],
                    selection: $tab
                )

                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass").font(.system(size: 13)).foregroundStyle(theme.inkMuted)
                    TextField(searchPlaceholder, text: $query)
                        .font(.system(size: 13)).foregroundStyle(theme.ink).autocorrectionDisabled()
                    if !query.isEmpty {
                        Button { query = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(theme.inkMuted) }
                    }
                }
                .padding(.horizontal, 11).padding(.vertical, 9.5)
                .liquidGlassInset(cornerRadius: 12)

                if tab == 0 {
                    quantAlphaSection
                } else if tab == 1 {
                    industryHeatmapSection
                } else if tab == 2 {
                    instHoldingsSection
                } else {
                    cashflowDupontSection
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 10)
            .padding(.bottom, hidesDock ? 36 : 98)
        }
        .background(AmbientCanvasBackground())
        .navigationTitle("A 股量化阿尔法中心")
        .navigationBarTitleDisplayMode(.large)
        .hidesFloatingDock(hidesDock)
        .onAppear {
            if !didInit { didInit = true; tab = initialTab }
        }
        .task(id: reloadKey) {
            let curTab = tab, q = query, st = strategyTag, qs = quantSort, isrt = indSort, cg = cfGrade
            if curTab == 0 {
                let res = await Task.detached(priority: .userInitiated) {
                    UniverseDB.shared.queryQuantAlphaStocks(strategyTag: st, query: q, sortBy: qs, limit: 60)
                }.value
                quantRows = res
            } else if curTab == 1 {
                let res = await Task.detached(priority: .userInitiated) {
                    UniverseDB.shared.fetchIndustryStats(query: q, sortBy: isrt, limit: 129)
                }.value
                industryRows = res
            } else if curTab == 2 {
                let res = await Task.detached(priority: .userInitiated) {
                    UniverseDB.shared.fetchInstHoldings(query: q, limit: 120)
                }.value
                instRows = res
            } else {
                let res = await Task.detached(priority: .userInitiated) {
                    UniverseDB.shared.queryCashflowQualityList(gradeFilter: cg, query: q, limit: 100)
                }.value
                cashflowRows = res
            }
        }
    }

    private var searchPlaceholder: String {
        switch tab {
        case 0: return "搜 5,504 只 A 股代码、名称或所属行业…"
        case 1: return "搜 129 个申万二级行业或领涨龙头…"
        case 2: return "搜机构/北向重仓股代码或名称…"
        default: return "搜现金流与杜邦分析标的…"
        }
    }

    // MARK: Tab 0 — 5,504 A股 32 维量化多因子选股雷达

    @ViewBuilder
    private var quantAlphaSection: some View {
        let rows = quantRows

        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(strategies, id: \.self) { tag in
                    let active = strategyTag == tag
                    let tint: Color = tag == "高危排雷" ? theme.rawRed : theme.accent
                    Button {
                        RadarHaptics.selection()
                        strategyTag = tag
                        if tag == "高危排雷" { quantSort = "risk" }
                        else if quantSort == "risk" { quantSort = "composite" }
                    } label: {
                        Text(tag)
                            .font(.system(size: 11.5, weight: active ? .bold : .medium))
                            .foregroundStyle(active ? theme.onAccent : (tag == "高危排雷" ? theme.rawRed : theme.inkSecondary))
                            .padding(.horizontal, 10.5).padding(.vertical, 6)
                            .background(Capsule().fill(active ? tint : theme.cardSecondary))
                    }.buttonStyle(.plain)
                }
            }
        }

        HStack {
            Text("命中 Top \(rows.count) 只 · 基于 528 万根日K + 12季财报 + 全维排雷")
                .font(.system(size: 10.5, design: .monospaced)).foregroundStyle(theme.inkMuted)
            Spacer()
            Menu {
                Button("六维总分（高→低）") { quantSort = "composite" }
                Button("成长加速（高→低）") { quantSort = "growth" }
                Button("行业折价估值（高→低）") { quantSort = "val" }
                Button("券商一致空间（高→低）") { quantSort = "upside" }
                Button("筹码集中度（高→低）") { quantSort = "chip" }
                Button("高危风险排雷") { quantSort = "risk" }
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "arrow.up.arrow.down")
                    Text("排序")
                }
                .font(.system(size: 11.5, weight: .bold)).foregroundStyle(theme.accent)
            }
        }

        if rows.isEmpty {
            RadarEmptyStateView(icon: "sparkles.rectangle.stack", title: "无匹配量化标的", message: "可放宽搜索词或切换其他量化策略标签。", primaryTitle: "重置条件") {
                query = ""; strategyTag = "全部"; quantSort = "composite"
            }
        } else {
            LazyVStack(spacing: 9) {
                ForEach(rows) { r in
                    quantStockCard(r)
                }
            }
        }
    }

    private func quantStockCard(_ r: AShareQuantFactorItem) -> some View {
        let live = store.liveQuote(for: r.symbol)
        let px = live?.price ?? r.price
        let pct = live?.pct ?? r.pct
        let scCol: Color = r.compositeScore >= 72 ? theme.upRed : (r.compositeScore <= 44 ? theme.downGreen : theme.accent)
        let watchItem = UniversalWatchItem(
            kind: .stock, key: r.symbol, title: r.name,
            subtitle: "A股 \(r.code) · \(r.industry) · 量化 \(r.compositeScore)分",
            market: "CN", currency: "¥", extraCode: r.code
        )
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Button {
                    router.push(.universeStockDetail(
                        symbol: r.symbol, title: r.name,
                        subtitle: "A股 \(r.code) · \(r.industry) · 市值 \(Fmt.num(r.mktcapYi, digits: 0))亿",
                        market: "CN", currency: "¥", price: px, pct: pct
                    ))
                } label: {
                    HStack(spacing: 8) {
                        VStack(alignment: .leading, spacing: 2.5) {
                            HStack(spacing: 5) {
                                Text(r.name).font(.system(size: 15, weight: .bold)).foregroundStyle(theme.ink)
                                Text(r.code).font(.system(size: 10.5, design: .monospaced)).foregroundStyle(theme.inkMuted)
                                Text(r.industry).font(.system(size: 9.5, weight: .semibold)).foregroundStyle(theme.blue)
                                    .padding(.horizontal, 5.5).padding(.vertical, 1.5).background(Capsule().fill(theme.blue.opacity(0.12)))
                            }
                            HStack(spacing: 6) {
                                Text(r.trendState).font(.system(size: 10.5, weight: .bold)).foregroundStyle(theme.accent)
                                Text("·").foregroundStyle(theme.inkMuted)
                                let riskLabel = r.riskSummary.isEmpty ? "样本未覆盖(待核查)" : r.riskSummary
                                let riskColor: Color = r.riskFlags > 0 ? theme.rawRed : (riskLabel.contains("未覆盖") ? theme.inkMuted : theme.rawGreen)
                                Text(riskLabel)
                                    .font(.system(size: 10.5, weight: r.riskFlags > 0 ? .bold : .regular))
                                    .foregroundStyle(riskColor)
                                    .lineLimit(1)
                            }
                        }
                        Spacer(minLength: 4)
                        VStack(alignment: .trailing, spacing: 2) {
                            HStack(spacing: 5) {
                                Text("¥\(Fmt.num(px, digits: 2))").font(.system(size: 14, weight: .bold, design: .monospaced)).foregroundStyle(theme.ink)
                                Text("\(r.compositeScore)分")
                                    .font(.system(size: 12, weight: .heavy, design: .monospaced))
                                    .foregroundStyle(theme.onAccent)
                                    .padding(.horizontal, 6.5).padding(.vertical, 2)
                                    .background(Capsule().fill(scCol))
                            }
                            DeltaPill(text: Fmt.signed(pct, digits: 2, suffix: "%"), direction: pct > 0 ? 1 : (pct < 0 ? -1 : 0))
                        }
                    }
                    .contentShape(Rectangle())
                }.buttonStyle(.plain)

                UniversalWatchStarButton(item: watchItem)
            }

            HStack(spacing: 6) {
                miniStat("PE/PB", "\(r.pe > 0 ? Fmt.num(r.pe, digits: 1) : "亏")/\(Fmt.num(r.pb, digits: 1))", theme.ink)
                miniStat("年报ROE", "\(Fmt.num(r.roe3yAvg, digits: 1))%", r.roe3yAvg >= 12 ? theme.upRed : theme.inkSecondary)
                miniStat("盈利加速", Fmt.signed(r.profitAccel, digits: 0, suffix: "pct"), r.profitAccel >= 10 ? theme.upRed : theme.inkSecondary)
                miniStat("OCF/EPS", r.ocfToProfit != 0 ? "\(Fmt.num(r.ocfToProfit, digits: 0))%" : "—", r.ocfToProfit >= 100 ? theme.rawGreen : theme.inkSecondary)
                miniStat("一致空间", r.upsidePct != 0 ? Fmt.signed(r.upsidePct, digits: 0, suffix: "%") : "—", r.upsidePct > 15 ? theme.upRed : theme.inkMuted)
            }
        }
        .radarCard(padding: 12)
    }

    // MARK: Tab 1 — 129 申万二级行业全维估值与景气热力榜

    @ViewBuilder
    private var industryHeatmapSection: some View {
        let rows = industryRows

        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach([("score", "量化均分↓"), ("pct", "今日涨幅↓"), ("peAsc", "低估PE↑"), ("roe", "高ROE↓"), ("mktcap", "总市值↓"), ("amount", "成交额↓")], id: \.0) { k, lbl in
                    let active = indSort == k
                    Button {
                        RadarHaptics.selection()
                        indSort = k
                    } label: {
                        Text(lbl)
                            .font(.system(size: 11.5, weight: active ? .bold : .medium))
                            .foregroundStyle(active ? theme.onAccent : theme.inkSecondary)
                            .padding(.horizontal, 10.5).padding(.vertical, 6)
                            .background(Capsule().fill(active ? theme.accent : theme.cardSecondary))
                    }.buttonStyle(.plain)
                }
            }
        }

        Text("共 \(rows.count) 个申万二级行业（聚合全市场 5,504 股）· 点入查看真实成分股与估值剖析")
            .font(.system(size: 10.5, design: .monospaced)).foregroundStyle(theme.inkMuted)

        LazyVStack(spacing: 9) {
            ForEach(rows) { ind in
                let upRatio = ind.stockCount > 0 ? Double(ind.upCount) / Double(ind.stockCount) : 0.5
                let watchItem = UniversalWatchItem(
                    kind: .sector, key: ind.industry, title: ind.industry,
                    subtitle: "\(ind.stockCount)股 · 中位PE \(Fmt.num(ind.medianPe, digits: 1)) · 均ROE \(Fmt.num(ind.avgRoe, digits: 1))%",
                    market: "SECTOR", currency: "", extraCode: ind.industry, isConcept: false
                )
                VStack(alignment: .leading, spacing: 7) {
                    HStack(spacing: 8) {
                        Button {
                            router.push(.sectorDetail(code: ind.industry, name: ind.industry, isConcept: false))
                        } label: {
                            HStack(spacing: 8) {
                                VStack(alignment: .leading, spacing: 2) {
                                    HStack(spacing: 6) {
                                        Text(ind.industry).font(.system(size: 15, weight: .bold)).foregroundStyle(theme.ink)
                                        Text("\(ind.stockCount)股").font(.system(size: 10, design: .monospaced)).foregroundStyle(theme.inkMuted)
                                        Text("均分 \(Fmt.num(ind.avgScore, digits: 0))")
                                            .font(.system(size: 10, weight: .bold, design: .monospaced))
                                            .foregroundStyle(theme.accent)
                                            .padding(.horizontal, 5.5).padding(.vertical, 1.5)
                                            .background(Capsule().fill(theme.accent.opacity(0.14)))
                                    }
                                    Text("领涨 \(ind.leadName) \(Fmt.signed(ind.leadPct, digits: 2, suffix: "%")) · 总市值 \(Fmt.num(ind.totalMktcapYi / 10000.0, digits: 2))万亿")
                                        .font(.system(size: 10.5, design: .monospaced)).foregroundStyle(theme.inkMuted).lineLimit(1)
                                }
                                Spacer(minLength: 4)
                                DeltaPill(text: Fmt.signed(ind.avgPct, digits: 2, suffix: "%"), direction: ind.avgPct > 0 ? 1 : (ind.avgPct < 0 ? -1 : 0))
                            }
                            .contentShape(Rectangle())
                        }.buttonStyle(.plain)

                        UniversalWatchStarButton(item: watchItem)
                    }

                    HStack(spacing: 6) {
                        miniStat("中位PE", ind.medianPe > 0 ? "\(Fmt.num(ind.medianPe, digits: 1))x" : "—", ind.medianPe > 0 && ind.medianPe < 20 ? theme.rawGreen : theme.ink)
                        miniStat("中位PB", "\(Fmt.num(ind.medianPb, digits: 2))x", theme.ink)
                        miniStat("均ROE", "\(Fmt.num(ind.avgRoe, digits: 1))%", ind.avgRoe >= 10 ? theme.upRed : theme.inkSecondary)
                        miniStat("均净利", Fmt.signed(ind.avgProfitYoy, digits: 0, suffix: "%"), ind.avgProfitYoy >= 15 ? theme.upRed : theme.inkSecondary)
                        miniStat("上涨比", "\(Int(upRatio * 100))%", upRatio >= 0.55 ? theme.upRed : theme.downGreen)
                    }
                    ProgressBarSlim(ratio: upRatio, color: upRatio >= 0.5 ? theme.upRed : theme.downGreen).frame(height: 4.5)
                }
                .radarCard(padding: 12)
            }
        }
    }

    // MARK: Tab 2 — 北向真实重仓与券商研报覆盖（分口径透明披露，严禁市值比例估算填充）

    @ViewBuilder
    private var instHoldingsSection: some View {
        let rows = instRows
        Text("真实披露口径：北向沪深股通持仓 × 券商一致预期覆盖 Top \(rows.count)（不含估算数据）")
            .font(.system(size: 10.5, design: .monospaced)).foregroundStyle(theme.inkMuted)

        LazyVStack(spacing: 9) {
            ForEach(rows) { r in
                let watchItem = UniversalWatchItem(
                    kind: .stock, key: r.symbol, title: r.name,
                    subtitle: "北向重仓 \(r.code) · 研报覆盖 \(r.orgCount) 家",
                    market: "CN", currency: "¥", extraCode: r.code
                )
                HStack(spacing: 8) {
                    Button {
                        router.push(.universeStockDetail(
                            symbol: r.symbol, title: r.name,
                            subtitle: "北向重仓 \(r.code) · 持仓 \(Fmt.num(r.holdMvYi, digits: 1))亿",
                            market: "CN", currency: "¥", price: 0, pct: 0
                        ))
                    } label: {
                        HStack(spacing: 10) {
                            VStack(alignment: .leading, spacing: 3) {
                                HStack(spacing: 5) {
                                    Text(r.name).font(.system(size: 14.5, weight: .bold)).foregroundStyle(theme.ink)
                                    Text(r.code).font(.system(size: 10.5, design: .monospaced)).foregroundStyle(theme.inkMuted)
                                    if r.orgCount > 0 {
                                        Text("\(r.orgCount)家研报")
                                            .font(.system(size: 10, weight: .bold))
                                            .foregroundStyle(theme.purple)
                                            .padding(.horizontal, 6).padding(.vertical, 1.5)
                                            .background(Capsule().fill(theme.purple.opacity(0.14)))
                                    }
                                }
                                Text("北向占流通 \(Fmt.num(r.floatRatioPct, digits: 2))% · 买入评级 \(r.fundCount) 家 · 日期 \(r.reportDate.isEmpty ? "待披露" : r.reportDate)")
                                    .font(.system(size: 10.5, design: .monospaced)).foregroundStyle(theme.inkMuted)
                            }
                            Spacer()
                            VStack(alignment: .trailing, spacing: 2) {
                                Text("\(Fmt.num(r.holdMvYi, digits: 1))亿")
                                    .font(.system(size: 14, weight: .bold, design: .monospaced)).foregroundStyle(theme.accent)
                                Text("北向持仓").font(.system(size: 10)).foregroundStyle(theme.inkMuted)
                            }
                        }
                        .contentShape(Rectangle())
                    }.buttonStyle(.plain)

                    UniversalWatchStarButton(item: watchItem)
                }
                .radarCard(padding: 12)
            }
        }
    }

    // MARK: Tab 3 — 全 A 股现金流含金量 & 杜邦财务三拆解排雷榜

    @ViewBuilder
    private var cashflowDupontSection: some View {
        let rows = cashflowRows

        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(cfGrades, id: \.self) { g in
                    let active = cfGrade == g
                    let col: Color = g == "纸面利润预警" || g == "盈利承压亏损" ? theme.rawRed : theme.rawGreen
                    Button {
                        RadarHaptics.selection()
                        cfGrade = g
                    } label: {
                        Text(g)
                            .font(.system(size: 11.5, weight: active ? .bold : .medium))
                            .foregroundStyle(active ? theme.onAccent : theme.inkSecondary)
                            .padding(.horizontal, 10.5).padding(.vertical, 6)
                            .background(Capsule().fill(active ? col : theme.cardSecondary))
                    }.buttonStyle(.plain)
                }
            }
        }

        Text("杜邦恒等式：ROE = 净利率 × 资产周转率 × 权益乘数 · OCF/净利 ≥ 100% 为真金白银盈利")
            .font(.system(size: 10.5)).foregroundStyle(theme.inkMuted)

        LazyVStack(spacing: 9) {
            ForEach(rows) { r in
                let isWarn = r.qualityGrade.contains("预警") || r.qualityGrade.contains("亏损")
                let badgeCol = isWarn ? theme.rawRed : theme.rawGreen
                let watchItem = UniversalWatchItem(
                    kind: .stock, key: r.symbol, title: r.name,
                    subtitle: "\(r.code) · \(r.qualityGrade)",
                    market: "CN", currency: "¥", extraCode: r.code
                )
                VStack(alignment: .leading, spacing: 7) {
                    HStack(spacing: 8) {
                        Button {
                            router.push(.universeStockDetail(
                                symbol: r.symbol, title: r.name,
                                subtitle: "\(r.code) · \(r.qualityGrade) · ROE \(Fmt.num(r.roe, digits: 1))%",
                                market: "CN", currency: "¥", price: 0, pct: 0
                            ))
                        } label: {
                            HStack(spacing: 6) {
                                Text(r.name).font(.system(size: 14.5, weight: .bold)).foregroundStyle(theme.ink)
                                Text(r.code).font(.system(size: 10.5, design: .monospaced)).foregroundStyle(theme.inkMuted)
                                Text(r.qualityGrade)
                                    .font(.system(size: 9.5, weight: .bold)).foregroundStyle(badgeCol)
                                    .padding(.horizontal, 6).padding(.vertical, 2)
                                    .background(Capsule().fill(badgeCol.opacity(0.14)))
                                Spacer()
                                Text("ROE \(Fmt.num(r.roe, digits: 1))%")
                                    .font(.system(size: 13, weight: .heavy, design: .monospaced))
                                    .foregroundStyle(r.roe >= 12 ? theme.upRed : theme.ink)
                            }
                            .contentShape(Rectangle())
                        }.buttonStyle(.plain)

                        UniversalWatchStarButton(item: watchItem)
                    }

                    HStack(spacing: 6) {
                        let ocfValid = r.ocfToProfit != 0 && !r.qualityGrade.contains("亏损") && !r.qualityGrade.contains("待披露")
                        miniStat("OCF/EPS", ocfValid ? "\(Fmt.num(r.ocfToProfit, digits: 0))%" : "—", ocfValid ? (r.ocfToProfit >= 100 ? theme.rawGreen : (r.ocfToProfit < 40 ? theme.rawRed : theme.ink)) : theme.inkMuted)
                        miniStat("净利率", "\(Fmt.num(r.netMargin, digits: 1))%", theme.ink)
                        miniStat("资产周转", "\(Fmt.num(r.assetTurnover, digits: 2))x", theme.blue)
                        miniStat("权益乘数", "\(Fmt.num(r.equityMultiplier, digits: 2))x", r.equityMultiplier > 4 ? theme.orange : theme.inkSecondary)
                    }
                }
                .radarCard(padding: 12)
            }
        }
    }

    private func miniStat(_ t: String, _ v: String, _ col: Color) -> some View {
        VStack(alignment: .leading, spacing: 1.5) {
            Text(t).font(.system(size: 9)).foregroundStyle(theme.inkMuted).lineLimit(1)
            Text(v).font(.system(size: 10.8, weight: .bold, design: .monospaced)).foregroundStyle(col).lineLimit(1).minimumScaleFactor(0.72)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 6).padding(.vertical, 5.5)
        .liquidGlassInset(cornerRadius: 8)
    }
}
