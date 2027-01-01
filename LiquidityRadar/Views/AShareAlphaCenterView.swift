import SwiftUI
import Charts

// MARK: - 观潮 v13.0 A 股机构量化阿尔法中心（自定义多因子 × 因子IC/Top30实证 × 129行业RRG轮动 × 北向研报 × 杜邦现金流）

struct AShareAlphaCenterView: View {
    @EnvironmentObject var store: MarketStore
    @State var poolRevision = -1
    @EnvironmentObject var router: AppRouter
    @Environment(\.radarTheme) var theme

    var initialTab: Int = 0
    var hidesDock: Bool = true

    @State var tab: Int = 0 // 0=量化选股, 1=因子实证, 2=行业RRG, 3=北向研报, 4=现金杜邦
    @State var query: String = ""
    @State var strategyTag: String = "全部"
    @State var quantSort: String = "composite"
    @State var rrgQuadrant: String = "全部"
    @State var rrgSort: String = "rs60"
    @State var cfGrade: String = "顶级现金奶牛"
    @State var didInit: Bool = false

    // 自定义 5 因子权重实验台
    @State var showCustomLab: Bool = false
    @State var observations: [String: RiskObservation] = [:]
    @State var minLiquidity = 0.0
    @State var requireInflow = false
    @State var diversify = true
    @State var wValue: Double = 25
    @State var wQuality: Double = 30
    @State var wMomentum: Double = 15
    @State var wSmart: Double = 15
    @State var wSafety: Double = 15
    @State var customRanked: [(item: AShareQuantDeepItem, customScore: Double)] = []
    @State var allDeepPool: [AShareQuantDeepItem] = []

    // GC-025: 后台异步加载 SQLite 结果并缓存于 @State，避免 SwiftUI body 同步查库卡顿
    @State var quantRows: [AShareQuantFactorItem] = []
    @State var factorICRows: [AShareFactorICItem] = []
    @State var strategySummaries: [AShareStrategySummary] = []
    @State var selectedStrategyKey: String = "alpha_top30"
    @State var rotationRows: [AShareSectorRotationItem] = []
    @State var instRows: [AShareInstHoldingItem] = []
    @State var cashflowRows: [AShareCashflowQualityItem] = []

    var reloadKey: String {
        "\(tab)|\(query)|\(strategyTag)|\(quantSort)|\(rrgQuadrant)|\(rrgSort)|\(cfGrade)"
    }

    var customWeightKey: String {
        "\(showCustomLab)|\(Int(wValue))|\(Int(wQuality))|\(Int(wMomentum))|\(Int(wSmart))|\(Int(wSafety))|\(query)|\(allDeepPool.count)|\(requireInflow)|\(diversify)|\(minLiquidity)|\(tab)"
    }

    private let strategies = ["全部", "机构抱团", "绩优高增", "红利价值", "筹码集中", "盈利拐点", "多头突破", "超跌掘金", "现金奶牛", "高危排雷"]
    private let cfGrades = ["顶级现金奶牛", "优质稳健盈利", "纸面利润预警", "盈利承压亏损", "现金流待披露", "全部"]

    var body: some View {
        ScrollView(.vertical, showsIndicators: true) {
            VStack(alignment: .leading, spacing: 13) {
                FluidSegmentedBar(
                    options: [(0, "量化选股"), (1, "因子实证"), (2, "行业RRG"), (3, "北向研报"), (4, "现金杜邦")],
                    selection: $tab
                )

                if tab != 1 {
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
                }

                if tab == 0 {
                    quantAlphaSection
                } else if tab == 1 {
                    factorValidationSection
                } else if tab == 2 {
                    sectorRRGSection
                } else if tab == 3 {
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
        .marketTask(id: reloadKey) {
            if !query.isEmpty { try? await Task.sleep(nanoseconds: 140_000_000) }
            guard !Task.isCancelled else { return }
            let curTab = tab, q = query, st = strategyTag, qs = quantSort, rq = rrgQuadrant, rs = rrgSort, cg = cfGrade
            if curTab == 0 {
                let res = await Task.detached(priority: .userInitiated) {
                    UniverseDB.shared.queryQuantAlphaStocks(strategyTag: st, query: q, sortBy: qs, limit: 60)
                }.value
                guard !Task.isCancelled else { return }
                quantRows = res
            } else if curTab == 1 {
                do {
                    let (ics, strats) = await Task.detached(priority: .userInitiated) {
                        (UniverseDB.shared.fetchFactorICList(), UniverseDB.shared.fetchStrategyCurves())
                    }.value
                    guard !Task.isCancelled else { return }
                    factorICRows = ics
                    strategySummaries = strats
                    if let first = strats.first, !strats.contains(where: { $0.strategyKey == selectedStrategyKey }) {
                        selectedStrategyKey = first.strategyKey
                    }
                }
            } else if curTab == 2 {
                let res = await Task.detached(priority: .userInitiated) {
                    UniverseDB.shared.fetchSectorRotation(query: q, quadrant: rq, sortBy: rs)
                }.value
                guard !Task.isCancelled else { return }
                rotationRows = res
            } else if curTab == 3 {
                let res = await Task.detached(priority: .userInitiated) {
                    UniverseDB.shared.fetchInstHoldings(query: q, limit: 120)
                }.value
                guard !Task.isCancelled else { return }
                instRows = res
            } else {
                let res = await Task.detached(priority: .userInitiated) {
                    UniverseDB.shared.queryCashflowQualityList(gradeFilter: cg, query: q, limit: 100)
                }.value
                guard !Task.isCancelled else { return }
                cashflowRows = res
            }
        }
        .marketTask(id: customWeightKey) {
            guard showCustomLab && tab == 0 else { return }
            try? await Task.sleep(nanoseconds: 100_000_000)
            guard !Task.isCancelled else { return }
            if allDeepPool.isEmpty || poolRevision != store.dataRevision {
                let pool = await Task.detached(priority: .userInitiated) {
                    UniverseDB.shared.queryQuantDeepRadar(preset: "全部", query: "", minFScore: 0, maxIndustryPePct: 100, minSmartMoney: 0, onlySafe: false, sortBy: "alpha", limit: 6000)
                }.value
                guard !Task.isCancelled else { return }
                let obs = await Task.detached(priority: .userInitiated) { UniverseDB.shared.riskObservations() }.value
                guard !Task.isCancelled else { return }
                observations = obs
                poolRevision = store.dataRevision
                allDeepPool = pool
            }
            let pool = allDeepPool
            let wV = wValue, wQ = wQuality, wM = wMomentum, wS = wSmart, wSafe = wSafety
            let qText = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let obs = observations, needFlow = requireInflow, capIndustry = diversify, minAmt = minLiquidity
            let totalW = wV + wQ + wM + wS + wSafe
            guard totalW > 0 else { customRanked = []; return }
            let ranked = await Task.detached(priority: .userInitiated) { () -> [(AShareQuantDeepItem, Double)] in
                var out: [(AShareQuantDeepItem, Double)] = []
                out.reserveCapacity(pool.count)
                for item in pool {
                    if !qText.isEmpty {
                        let hay = "\(item.code) \(item.name) \(item.industry) \(item.catalystTags)".lowercased()
                        if !hay.contains(qText) { continue }
                    }
                    let lens = obs[item.code]
                    if minAmt > 0 && (lens?.amount ?? 0) < minAmt { continue }
                    if needFlow && (lens?.net ?? 0) <= 0 { continue }
                    if wSafe > 0 && lens == nil { continue }
                    let sVal = max(0.0, min(100.0, 100.0 - item.industryPePct))
                    let sQual = max(0.0, min(100.0, Double(item.piotroskiF) / 9.0 * 65.0 + item.industryRoePct * 0.35))
                    let sMom = max(0.0, min(100.0, 50.0 + item.mom12_1 * 0.55))
                    let sSmart = Double(item.smartMoneyScore)
                    let sSafe = lens?.defense ?? 0
                    let score = (sVal * wV + sQual * wQ + sMom * wM + sSmart * wS + sSafe * wSafe) / totalW
                    out.append((item, (score * 10).rounded() / 10))
                }
                out.sort { $0.1 == $1.1 ? $0.0.code < $1.0.code : $0.1 > $1.1 }
                var sectors: [String: Int] = [:]
                var selected: [(AShareQuantDeepItem, Double)] = []
                for entry in out {
                    let sector = entry.0.industry
                    if capIndustry && sectors[sector, default: 0] >= 3 { continue }
                    sectors[sector, default: 0] += 1
                    selected.append(entry)
                    if selected.count == 50 { break }
                }
                return selected
            }.value
            guard !Task.isCancelled else { return }
            customRanked = ranked
        }
    }

    var searchPlaceholder: String {
        switch tab {
        case 0: return "搜 5,504 只 A 股代码、名称或所属行业…"
        case 2: return "搜 129 个申万二级行业或领涨龙头…"
        case 3: return "搜机构/北向重仓股代码或名称…"
        default: return "搜现金流与杜邦分析标的…"
        }
    }

    // MARK: Tab 0 — 5,504 A股 32 维量化多因子选股雷达

    @ViewBuilder
    var quantAlphaSection: some View {
        let rows = quantRows

        // 自定义 5 因子权重实验台（实时对 5,504 只 A 股毫秒级加权重算）
        VStack(alignment: .leading, spacing: 9) {
            Button {
                RadarHaptics.selection()
                withAnimation(RadarMotion.snappy) { showCustomLab.toggle() }
            } label: {
                HStack(spacing: 7) {
                    Image(systemName: "slider.horizontal.3").font(.system(size: 13.5, weight: .bold)).foregroundStyle(theme.accent)
                    Text("自定义 5 因子加权选股实验台")
                        .font(.system(size: 13.5, weight: .bold)).foregroundStyle(theme.ink)
                    Spacer()
                    Text(showCustomLab ? "已启用" : "展开配权")
                        .font(.system(size: 10.5, weight: .bold)).foregroundStyle(showCustomLab ? theme.rawGreen : theme.accent)
                    Image(systemName: showCustomLab ? "chevron.up" : "chevron.down").font(.system(size: 10.5)).foregroundStyle(theme.inkMuted)
                }
            }.buttonStyle(.plain)

            if showCustomLab {
                VStack(spacing: 6) {
                    weightSliderRow("估值折价 (行业PE分位)", $wValue, theme.rawGreen)
                    weightSliderRow("盈利质量 (Piotroski F+ROE)", $wQuality, theme.accent)
                    weightSliderRow("价格动量 (12-1月趋势)", $wMomentum, theme.upRed)
                    weightSliderRow("聪明钱共振 (北向/机构/融资)", $wSmart, theme.purple)
                    weightSliderRow("防御分位 (Beta / 尾损 / 下行波动)", $wSafety, theme.blue)
                }
                Toggle("每行业最多 3 只", isOn: $diversify).font(.subheadline)
                Toggle("仅同日主力净流入", isOn: $requireInflow).font(.subheadline)
                weightSliderRow("20 日成交额中位下限（约亿元）", $minLiquidity, theme.blue)
                Text("风险样本 \(observations.count) 只 · 同步沪深300的近 120 日，至少 60 日。尾损为最差 5% 交易日的平均涨跌。资金为东财快照，缺失不视作流出。")
                    .font(.system(size: 10.5, design: .monospaced)).foregroundStyle(theme.inkMuted)
            }
        }
        .radarCard(padding: 12, highlight: showCustomLab)

        if showCustomLab {
            if customRanked.isEmpty {
                Text(allDeepPool.isEmpty ? "正在读取样本…" : "没有匹配结果，请放宽筛选或设置非零权重。").font(.callout).foregroundStyle(theme.inkMuted)
            } else {
                LazyVStack(spacing: 8) {
                    ForEach(Array(customRanked.enumerated()), id: \.element.item.id) { idx, pair in
                        let r = pair.item
                        Button {
                            router.push(.universeStockDetail(
                                symbol: r.symbol, title: r.name,
                                subtitle: "A股 \(r.code) · \(r.industry) · 自定义 #\(idx + 1)",
                                market: "CN", currency: "¥", price: 0, pct: 0
                            ))
                        } label: {
                            HStack(spacing: 8) {
                                Text("#\(idx + 1)").font(.system(size: 11, weight: .heavy, design: .monospaced)).foregroundStyle(idx < 3 ? theme.accent : theme.inkMuted).frame(width: 28, alignment: .leading)
                                VStack(alignment: .leading, spacing: 2) {
                                    HStack(spacing: 5) {
                                        Text(r.name).font(.system(size: 14, weight: .bold)).foregroundStyle(theme.ink)
                                        Text(r.code).font(.system(size: 10.5, design: .monospaced)).foregroundStyle(theme.inkMuted)
                                        Text(r.industry).font(.system(size: 9.5, weight: .semibold)).foregroundStyle(theme.blue)
                                            .padding(.horizontal, 5).padding(.vertical, 1.5).background(Capsule().fill(theme.blue.opacity(0.12)))
                                    }
                                    if let obs = observations[r.code] {
                                        RiskReadout(obs: obs)
                                    }
                                    Text("F-\(r.piotroskiF) · 行业PE分位 \(Int(r.industryPePct))% · 聪明钱 \(r.smartMoneyScore) · 12-1动量 \(Fmt.signed(r.mom12_1, digits: 0, suffix: "%"))")
                                        .font(.system(size: 10, design: .monospaced)).foregroundStyle(theme.inkMuted).lineLimit(1)
                                }
                                Spacer()
                                Text("\(Fmt.num(pair.customScore, digits: 1))")
                                    .font(.system(size: 14, weight: .heavy, design: .monospaced)).foregroundStyle(theme.onAccent)
                                    .padding(.horizontal, 8).padding(.vertical, 3.5)
                                    .background(Capsule().fill(theme.accent))
                            }
                            .radarCard(padding: 11)
                        }.buttonStyle(.plain)
                    }
                }
            }
        } else {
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
                Text("命中 Top \(rows.count) 只 · 日线、财务、成交与风险联合筛选")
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
    }

    func weightSliderRow(_ title: String, _ val: Binding<Double>, _ col: Color) -> some View {
        VStack(spacing: 2) {
            HStack {
                Text(title).font(.system(size: 11, weight: .semibold)).foregroundStyle(theme.inkSecondary)
                Spacer()
                Text("\(Int(val.wrappedValue))%").font(.system(size: 11, weight: .bold, design: .monospaced)).foregroundStyle(col)
            }
            Slider(value: val, in: 0...100, step: 5).tint(col)
        }
    }

    func quantStockCard(_ r: AShareQuantFactorItem) -> some View {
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
                                let isUncoveredRisk = riskLabel.contains("未覆盖") || riskLabel.contains("待补充") || riskLabel.contains("待核查")
                                let riskColor: Color = r.riskFlags > 0 ? theme.rawRed : (isUncoveredRisk ? theme.inkMuted : theme.rawGreen)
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

}

struct RiskReadout: View {
    @Environment(\.radarTheme) private var theme
    let obs: RiskObservation
    var body: some View {
        let flow = obs.net.map { Fmt.signed($0, digits: 0, suffix: "万") } ?? "—"
        VStack(alignment: .leading, spacing: 2) {
            Text("β \(Fmt.num(obs.beta, digits: 2))  ·  尾损 \(Fmt.signed(obs.tail, digits: 1, suffix: "%"))  ·  下行波动 \(Fmt.num(obs.downside, digits: 1))%")
            Text("60 日超额 \(Fmt.signed(obs.excess, digits: 1, suffix: "%"))  ·  净流入 \(flow)")
            Text("\(obs.day)  ·  防御分位 \(Fmt.num(obs.defense, digits: 0))  ·  日额约 \(Fmt.num(obs.amount, digits: 1)) 亿")
        }.font(.caption2.monospacedDigit()).foregroundStyle(theme.inkSecondary)
    }
}
