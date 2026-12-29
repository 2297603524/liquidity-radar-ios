import SwiftUI
import Charts
import UIKit

// MARK: - 通用深度钻取路由目标（让 App 内每一张卡片都可点入看细分数据）

struct MetricDrillData {
    let title: String
    let subtitle: String
    let series: [TimePoint]
    let unit: String
    let digits: Int
    let colorKey: String
    let isStep: Bool
    let refLines: [ChartRefLine]
    let formula: String
    let insight: String
    let linkedAssetId: String?
}

struct PortfolioMetricDrill {
    let title: String
    let value: String
    let formula: String
    let grade: String
    let insight: String
    let breakdown: [(name: String, weightPct: Double, metricText: String)]
}

struct DCAYearRow: Identifiable {
    let id: String
    let year: String
    let normInv: Double
    let normVal: Double
    let smartInv: Double
    let smartVal: Double
    var avgTempPct: Double = 50.0
    var realizedCash: Double = 0.0
}

enum DrillDownTarget: Identifiable {
    case marketSessions
    case fearGreed
    case breadthAndSouthbound
    case globalQuote(GlobalIdxRow)
    case pillar(indexTitle: String, pillar: LiquidityPillarItem, allFactors: [LiquidityFactorItem])
    case factor(factor: LiquidityFactorItem, indexName: String)
    case metric(MetricDrillData)
    case sector(row: TitanSectorRow, isConcept: Bool, rank: Int, total: Int, peers: [TitanSectorRow])
    case stockFlow(row: StockFlowRow, isOutflow: Bool, rank: Int, peers: [StockFlowRow])
    case hkActive(row: HKTop10Row, rank: Int, allRows: [HKTop10Row])
    case etfSector(flow: EtfSectorFlowRow, funds: [EtfFund])
    case chipStock(row: ChipStockRow, median: Double, marketRatio: Double, totalStocks: Int, trend: [TimePoint])
    case fundIndustry(row: FundIndRow, totalMv: Double, reportDate: String, allRows: [FundIndRow])
    case tipsCurve(selectedTerm: String)
    case fedTurn(turn: FedTurn, allTurns: [FedTurn])
    case portfolioMetric(PortfolioMetricDrill)
    case macroClockAsset(assetName: String, assetId: String?, regimes: [RegimeBucketRow])
    case dcaBreakdown(indexName: String, rows: [DCAYearRow])
    case playbookChapter(PlaybookChapter)

    var id: String {
        switch self {
        case .marketSessions: return "sessions"
        case .fearGreed: return "fearGreed"
        case .breadthAndSouthbound: return "breadth"
        case .globalQuote(let r): return "quote_\(r.code)"
        case .pillar(let t, let p, _): return "pillar_\(t)_\(p.pillar)"
        case .factor(let f, let n): return "factor_\(n)_\(f.key)"
        case .metric(let m): return "metric_\(m.title)"
        case .sector(let r, let c, _, _, _): return "sec_\(c)_\(r.id)"
        case .stockFlow(let r, let o, _, _): return "stk_\(o)_\(r.code)"
        case .hkActive(let r, _, _): return "hk_\(r.code)"
        case .etfSector(let f, _): return "etfsec_\(f.name)"
        case .chipStock(let r, _, _, _, _): return "chip_\(r.code)"
        case .fundIndustry(let r, _, _, _): return "fundind_\(r.name)"
        case .tipsCurve(let t): return "tips_\(t)"
        case .fedTurn(let t, _): return "fed_\(t.id)"
        case .portfolioMetric(let m): return "pm_\(m.title)"
        case .macroClockAsset(let n, _, _): return "clock_\(n)"
        case .dcaBreakdown(let n, _): return "dca_\(n)"
        case .playbookChapter(let c): return "pb_\(c.id)"
        }
    }
}

// MARK: - 通用钻取 Sheet 入口容器

struct DrillDownSheetView: View {
    @EnvironmentObject private var store: MarketStore
    @EnvironmentObject private var router: AppRouter
    @Environment(\.radarTheme) private var theme
    @Environment(\.dismiss) private var dismiss

    let target: DrillDownTarget

    var body: some View {
        NavigationStack {
            ScrollView(.vertical, showsIndicators: true) {
                VStack(alignment: .leading, spacing: 14) {
                    contentView
                }
                .padding(.horizontal, 16)
                .padding(.top, 10)
                .padding(.bottom, 34)
            }
            .background(AmbientCanvasBackground())
            .navigationTitle(navTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("完成") { dismiss() }
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(theme.accent)
                }
            }
        }
    }

    private var navTitle: String {
        switch target {
        case .marketSessions: return "全球交易时段 & 实时通道"
        case .fearGreed: return "市场恐贪情绪拆解"
        case .breadthAndSouthbound: return "A 股宽度与南向明细"
        case .globalQuote(let r): return r.name
        case .pillar(let idx, let p, _): return "\(idx) · \(p.pillar)"
        case .factor(let f, _): return f.name
        case .metric(let m): return m.title
        case .sector(let r, _, _, _, _): return r.name
        case .stockFlow(let r, _, _, _): return "\(r.name) 主力资金"
        case .hkActive(let r, _, _): return "\(r.name) 港股通明细"
        case .etfSector(let f, _): return "\(f.name) 板块 ETF"
        case .chipStock(let r, _, _, _, _): return "\(r.name) 筹码明细"
        case .fundIndustry(let r, _, _, _): return "\(r.name) 公募重仓"
        case .tipsCurve: return "美国 TIPS 实际利率期限结构"
        case .fedTurn(let t, _): return "美联储政策拐点 · \(t.date)"
        case .portfolioMetric(let m): return "\(m.title) 指标拆解"
        case .macroClockAsset(let n, _, _): return "\(n) · 四象限胜率对比"
        case .dcaBreakdown(let n, _): return "\(n) · 定投逐年明细"
        case .playbookChapter(let c): return "机构投研精读 · \(c.id.uppercased())"
        }
    }

    @ViewBuilder
    private var contentView: some View {
        switch target {
        case .marketSessions:
            marketSessionsBody
        case .fearGreed:
            fearGreedBody
        case .breadthAndSouthbound:
            breadthBody
        case .globalQuote(let r):
            globalQuoteBody(r)
        case .pillar(let idx, let p, let all):
            pillarBody(indexTitle: idx, pillar: p, allFactors: all)
        case .factor(let f, let idxName):
            factorBody(f, indexName: idxName)
        case .metric(let m):
            metricBody(m)
        case .sector(let row, let isConcept, let rank, let total, let peers):
            sectorBody(row: row, isConcept: isConcept, rank: rank, total: total, peers: peers)
        case .stockFlow(let row, let isOutflow, let rank, let peers):
            stockFlowBody(row: row, isOutflow: isOutflow, rank: rank, peers: peers)
        case .hkActive(let row, let rank, let all):
            hkActiveBody(row: row, rank: rank, allRows: all)
        case .etfSector(let flow, let funds):
            etfSectorBody(flow: flow, funds: funds)
        case .chipStock(let row, let med, let ratio, let total, let trend):
            chipStockBody(row: row, median: med, marketRatio: ratio, total: total, trend: trend)
        case .fundIndustry(let row, let totalMv, let date, let allRows):
            fundIndustryBody(row: row, totalMv: totalMv, reportDate: date, allRows: allRows)
        case .tipsCurve(let term):
            tipsCurveBody(selectedTerm: term)
        case .fedTurn(let turn, let all):
            fedTurnBody(turn: turn, allTurns: all)
        case .portfolioMetric(let m):
            portfolioMetricBody(m)
        case .macroClockAsset(let name, let aid, let regimes):
            macroClockAssetBody(assetName: name, assetId: aid, regimes: regimes)
        case .dcaBreakdown(let name, let rows):
            dcaBreakdownBody(indexName: name, rows: rows)
        case .playbookChapter(let ch):
            playbookBody(ch)
        }
    }

    // MARK: - 1. 全球交易时段 & 13 路实时直连通道

    @ViewBuilder
    private var marketSessionsBody: some View {
        let sessions = MarketSessionStatus.currentSessions()
        let scheduleMap: [String: String] = [
            "cn": "周一至周五 09:30–11:30 / 13:00–15:00 (北京时间)",
            "hk": "周一至周五 09:30–12:00 / 13:00–16:00 (北京时间)",
            "us": "周一至周五 09:30–16:00 (美东时间 EST/EDT)",
            "btc": "全年 7×24 小时不间断连续交易"
        ]
        VStack(alignment: .leading, spacing: 10) {
            Text("全球四大核心市场交易时段").font(.system(size: 15, weight: .bold)).foregroundStyle(theme.ink)
            ForEach(sessions) { s in
                HStack(spacing: 10) {
                    Circle().fill(s.isOpen ? theme.rawGreen : theme.inkMuted.opacity(0.5)).frame(width: 9, height: 9)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(s.name).font(.system(size: 14, weight: .bold)).foregroundStyle(theme.ink)
                        Text(scheduleMap[s.id] ?? "").font(.system(size: 11)).foregroundStyle(theme.inkMuted)
                    }
                    Spacer()
                    Text(s.statusText).font(.system(size: 12, weight: .bold))
                        .foregroundStyle(s.isOpen ? theme.rawGreen : theme.inkMuted)
                        .padding(.horizontal, 9).padding(.vertical, 4)
                        .background(Capsule().fill((s.isOpen ? theme.rawGreen : theme.inkMuted).opacity(0.15)))
                }
                .padding(.vertical, 4)
            }
        }.radarCard(highlight: true)

        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("13 路原生直连数据通道健康度").font(.system(size: 15, weight: .bold)).foregroundStyle(theme.ink)
                Spacer()
                Text(store.lastSyncText).font(.system(size: 11, design: .monospaced)).foregroundStyle(theme.inkMuted)
            }
            ForEach(store.channels) { ch in
                HStack(spacing: 9) {
                    Circle().fill(ch.ok ? theme.rawGreen : theme.accent).frame(width: 7.5, height: 7.5)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(ch.name).font(.system(size: 13, weight: .semibold)).foregroundStyle(theme.ink)
                        Text(ch.note).font(.system(size: 10.5)).foregroundStyle(theme.inkMuted)
                    }
                    Spacer()
                    VStack(alignment: .trailing, spacing: 2) {
                        Text(ch.updated).font(.system(size: 11, weight: .semibold, design: .monospaced)).foregroundStyle(theme.inkSecondary)
                        Text("\(ch.latencyMs)ms").font(.system(size: 10, design: .monospaced)).foregroundStyle(theme.inkMuted)
                    }
                }
                .padding(.vertical, 3)
            }
        }.radarCard()
    }

    // MARK: - 2. 市场恐贪情绪拆解

    @ViewBuilder
    private var fearGreedBody: some View {
        if let d = store.data {
            let fg = d.fearGreed
            let col = fg.score >= 60 ? theme.upRed : (fg.score <= 35 ? theme.downGreen : theme.blue)
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 14) {
                    RadialLiquidityGauge(title: "综合恐贪", value: fg.score, tag: fg.label, customColor: col)
                        .frame(width: 116)
                    VStack(alignment: .leading, spacing: 6) {
                        Text("情绪温度：\(fg.label)").font(.system(size: 17, weight: .bold)).foregroundStyle(theme.ink)
                        Text("由海外波动率（VIX）、A股杠杆情绪、筹码集中度、宽基动量与南向风险偏好加权合成，0=极端恐慌，100=极端贪婪。")
                            .font(.system(size: 12)).lineSpacing(3).foregroundStyle(theme.inkSecondary)
                    }
                }
            }.radarCard(highlight: true)

            VStack(alignment: .leading, spacing: 10) {
                Text("分项情绪因子权重与实时得分").font(.system(size: 15, weight: .bold)).foregroundStyle(theme.ink)
                ForEach(fg.components) { comp in
                    let cCol = comp.score >= 60 ? theme.upRed : (comp.score <= 35 ? theme.downGreen : theme.accent)
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text(comp.name).font(.system(size: 13.5, weight: .bold)).foregroundStyle(theme.ink)
                            Spacer()
                            Text("权重 \(Fmt.num(comp.weight, digits: 0))%").font(.system(size: 11, design: .monospaced)).foregroundStyle(theme.inkMuted)
                            Text("\(Fmt.num(comp.score, digits: 1)) 分").font(.system(size: 13, weight: .bold, design: .monospaced)).foregroundStyle(cCol)
                        }
                        ProgressBarSlim(ratio: comp.score / 100.0, color: cCol).frame(height: 6)
                    }
                    .padding(.vertical, 3)
                }
            }.radarCard()

            // 关联核心情绪标的一键直达
            VStack(alignment: .leading, spacing: 8) {
                Text("关联底层情绪指标（点入看全历史曲线）").font(.system(size: 14, weight: .bold)).foregroundStyle(theme.ink)
                ForEach(["vix", "margin", "btc", "hs300"], id: \.self) { aid in
                    if let asset = store.asset(for: aid) {
                        linkedAssetRow(asset)
                    }
                }
            }.radarCard()
        }
    }

    // MARK: - 3. A 股实时宽度 & 南向资金深度明细

    @ViewBuilder
    private var breadthBody: some View {
        if let d = store.data {
            let br = d.capital.breadth, sb = d.capital.southbound
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                StatTile(title: "沪深两市成交额", value: Fmt.num(br.turnoverYi, digits: 0), suffix: "亿元")
                StatTile(title: "上涨家数占比", value: Fmt.num(br.upRatio, digits: 1), suffix: "%")
                StatTile(title: "南向资金单日", value: Fmt.signed(sb.netYi, digits: 2), suffix: "亿元")
                StatTile(title: "南向近20日累计", value: Fmt.signed(sb.sum20Yi, digits: 1), suffix: "亿元")
            }

            VStack(alignment: .leading, spacing: 10) {
                Text("全市场涨跌分布（\(br.updated)）").font(.system(size: 15, weight: .bold)).foregroundStyle(theme.ink)
                HStack {
                    Text("上涨 \(br.up) 家").font(.system(size: 12.5, weight: .bold, design: .monospaced)).foregroundStyle(theme.upRed)
                    Spacer()
                    Text("平盘 \(br.flat) 家").font(.system(size: 12, design: .monospaced)).foregroundStyle(theme.inkMuted)
                    Spacer()
                    Text("下跌 \(br.down) 家").font(.system(size: 12.5, weight: .bold, design: .monospaced)).foregroundStyle(theme.downGreen)
                }
                Canvas { ctx, size in
                    let upRatio = min(max(br.upRatio / 100.0, 0.05), 0.95)
                    let gap: CGFloat = 2
                    let upW = max(8, (size.width - gap) * CGFloat(upRatio))
                    let downW = max(8, size.width - gap - upW)
                    ctx.fill(Path(roundedRect: CGRect(x: 0, y: 0, width: upW, height: size.height), cornerRadius: size.height / 2), with: .color(theme.upRed))
                    ctx.fill(Path(roundedRect: CGRect(x: upW + gap, y: 0, width: downW, height: size.height), cornerRadius: size.height / 2), with: .color(theme.downGreen))
                }.frame(height: 9)

                if !br.indices.isEmpty {
                    Divider().overlay(theme.hairline).padding(.vertical, 4)
                    Text("核心宽基盘口（点击看全量日 K 线）").font(.system(size: 12.5, weight: .semibold)).foregroundStyle(theme.inkSecondary)
                    ForEach(br.indices) { ix in
                        let aid = breadthCodeToAssetId(ix.code)
                        if let aid = aid, let dest = store.asset(for: aid) {
                            Button {
                                dismiss()
                                router.dismissOverlaysAndPush(.assetDetail(id: dest.id))
                            } label: {
                                breadthIdxRow(ix, linked: true)
                            }.buttonStyle(.plain)
                        } else {
                            breadthIdxRow(ix, linked: false)
                        }
                    }
                }
            }.radarCard()

            if !sb.series.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    Text("港股通南向每日净买入走势 (60日)").font(.system(size: 15, weight: .bold)).foregroundStyle(theme.ink)
                    DivergingBarChart(points: sb.series, unit: "亿元", digits: 2, defaultRange: .m3, height: 180)
                }.radarCard()

                recentSeriesTable(title: "最近 15 个交易日南向资金流水", points: sb.series, unit: "亿元", digits: 2, signedVal: true, limit: 15)
            }
        }
    }

    private func breadthCodeToAssetId(_ code: String) -> String? {
        switch code {
        case "000001": return "sh000001"
        case "399006": return "sz399006"
        case "000688": return "sh000688"
        case "000300": return "hs300"
        default: return nil
        }
    }

    private func breadthIdxRow(_ ix: BreadthIndexRow, linked: Bool) -> some View {
        let pct = ix.pct ?? 0
        return HStack {
            VStack(alignment: .leading, spacing: 1) {
                Text(ix.name).font(.system(size: 13.5, weight: .bold)).foregroundStyle(theme.ink)
                Text(ix.code).font(.system(size: 10.5, design: .monospaced)).foregroundStyle(theme.inkMuted)
            }
            Spacer()
            Text(Fmt.num(ix.price, digits: 2)).font(.system(size: 13.5, weight: .semibold, design: .monospaced)).foregroundStyle(theme.ink)
            DeltaPill(text: Fmt.signed(pct, digits: 2, suffix: "%"), direction: pct > 0 ? 1 : (pct < 0 ? -1 : 0))
            if linked { Image(systemName: "chevron.right").font(.system(size: 10)).foregroundStyle(theme.inkMuted) }
        }.padding(.vertical, 5)
    }

    // MARK: - 4. 全球 15 跨资产盘口细分剖面（无历史曲线的海外盘口也全可点）

    @ViewBuilder
    private func globalQuoteBody(_ row: GlobalIdxRow) -> some View {
        let all = store.data?.markets.quotes ?? []
        let sorted = all.sorted { $0.pct > $1.pct }
        let rank = (sorted.firstIndex(where: { $0.code == row.code }) ?? 0) + 1
        let sameRegion = all.filter { $0.region == row.region }

        VStack(alignment: .leading, spacing: 11) {
            HStack {
                Text("\(row.region) · \(row.code)").font(.system(size: 12, weight: .bold, design: .monospaced)).foregroundStyle(theme.accent)
                    .padding(.horizontal, 8).padding(.vertical, 3).background(Capsule().fill(theme.accent.opacity(0.15)))
                Spacer()
                Text("全球 15 资产日内排第 \(rank) 名").font(.system(size: 11.5, weight: .bold)).foregroundStyle(theme.inkSecondary)
            }
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(Fmt.num(row.price, digits: row.price < 20 ? 4 : 2))
                    .font(.system(size: 32, weight: .bold, design: .monospaced)).monospacedDigit().foregroundStyle(theme.ink)
                DeltaPill(text: Fmt.signed(row.pct, digits: 2, suffix: "%"), direction: row.pct > 0 ? 1 : (row.pct < 0 ? -1 : 0))
            }
            Text("实时直连全球交易所盘口，与欧美亚核心基准同步比对日内强弱分化。").font(.system(size: 12)).foregroundStyle(theme.inkMuted)
        }.radarCard(highlight: true)

        if !sameRegion.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text("同区域市场横向对照（\(row.region)）").font(.system(size: 14.5, weight: .bold)).foregroundStyle(theme.ink)
                ForEach(sameRegion) { item in
                    HStack {
                        Text(item.name).font(.system(size: 13.5, weight: item.code == row.code ? .bold : .medium))
                            .foregroundStyle(item.code == row.code ? theme.accent : theme.ink)
                        Spacer()
                        Text(Fmt.num(item.price, digits: item.price < 20 ? 4 : 2)).font(.system(size: 13, design: .monospaced)).foregroundStyle(theme.inkSecondary)
                        DeltaPill(text: Fmt.signed(item.pct, digits: 2, suffix: "%"), direction: item.pct > 0 ? 1 : (item.pct < 0 ? -1 : 0))
                    }.padding(.vertical, 4)
                }
            }.radarCard()
        }

        VStack(alignment: .leading, spacing: 8) {
            Text("全球 15 资产今日涨跌总榜").font(.system(size: 14.5, weight: .bold)).foregroundStyle(theme.ink)
            ForEach(Array(sorted.enumerated()), id: \.element.id) { i, item in
                HStack {
                    Text("#\(i + 1)").font(.system(size: 11, weight: .bold, design: .monospaced)).foregroundStyle(theme.inkMuted).frame(width: 26, alignment: .leading)
                    Text(item.name).font(.system(size: 13, weight: item.code == row.code ? .bold : .regular))
                        .foregroundStyle(item.code == row.code ? theme.accent : theme.ink)
                    Spacer()
                    DeltaPill(text: Fmt.signed(item.pct, digits: 2, suffix: "%"), direction: item.pct > 0 ? 1 : (item.pct < 0 ? -1 : 0))
                }.padding(.vertical, 3)
            }
        }.radarCard()
    }

    // MARK: - 5. GLI / CLI 单维度支柱因子拆解

    @ViewBuilder
    private func pillarBody(indexTitle: String, pillar: LiquidityPillarItem, allFactors: [LiquidityFactorItem]) -> some View {
        let matched = allFactors.filter { $0.pillar == pillar.pillar }
        let pCol = pillar.avgEase >= 55 ? theme.rawGreen : (pillar.avgEase <= 35 ? theme.rawRed : theme.accent)

        VStack(alignment: .leading, spacing: 11) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("\(indexTitle) · \(pillar.pillar)支柱").font(.system(size: 16, weight: .bold)).foregroundStyle(theme.ink)
                    Text("包含 \(matched.count) 个底层正交因子 · 总权重 \(Fmt.num(pillar.weight, digits: 1))%").font(.system(size: 12)).foregroundStyle(theme.inkMuted)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    Text("\(Fmt.num(pillar.avgEase, digits: 1)) 分").font(.system(size: 22, weight: .bold, design: .monospaced)).foregroundStyle(pCol)
                    Text("总分贡献 +\(Fmt.num(pillar.contribution, digits: 1))").font(.system(size: 11, weight: .semibold, design: .monospaced)).foregroundStyle(theme.inkSecondary)
                }
            }
            ProgressBarSlim(ratio: pillar.avgEase / 100.0, color: pCol).frame(height: 7)
        }.radarCard(highlight: true)

        Text("支柱成分因子明细（点击任意因子看底层历史曲线）").font(.system(size: 13, weight: .bold)).foregroundStyle(theme.inkSecondary)
        ForEach(matched) { f in
            if let aid = factorToAssetId(f.key), let dest = store.asset(for: aid) {
                Button {
                    dismiss()
                    router.dismissOverlaysAndPush(.assetDetail(id: dest.id))
                } label: {
                    pillarFactorCard(f, showChevron: true)
                }.buttonStyle(ScalePressStyle())
            } else {
                NavigationLink {
                    ScrollView { VStack(alignment: .leading, spacing: 14) { factorBody(f, indexName: indexTitle) }.padding(16) }
                        .background(AmbientCanvasBackground()).navigationTitle(f.name)
                } label: {
                    pillarFactorCard(f, showChevron: true)
                }.buttonStyle(ScalePressStyle())
            }
        }
    }

    private func pillarFactorCard(_ f: LiquidityFactorItem, showChevron: Bool) -> some View {
        let ease = f.ease ?? 50
        let col = ease >= 60 ? theme.rawGreen : (ease <= 35 ? theme.rawRed : theme.accent)
        return VStack(alignment: .leading, spacing: 7) {
            HStack {
                Text(f.name).font(.system(size: 14.5, weight: .bold)).foregroundStyle(theme.ink)
                Text(f.direction > 0 ? "正向" : "反向").font(.system(size: 10, weight: .bold))
                    .foregroundStyle(f.direction > 0 ? theme.rawGreen : theme.rawRed)
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background(Capsule().fill((f.direction > 0 ? theme.rawGreen : theme.rawRed).opacity(0.14)))
                Spacer()
                Text("权重 \(Fmt.num(f.weight, digits: 0))%").font(.system(size: 11.5, weight: .bold, design: .monospaced)).foregroundStyle(theme.accent)
                if showChevron { Image(systemName: "chevron.right").font(.system(size: 10)).foregroundStyle(theme.inkMuted) }
            }
            HStack(spacing: 8) {
                Text("现值 \(f.value.map { Fmt.num($0, digits: 2) + f.unit } ?? "—")").font(.system(size: 12, design: .monospaced)).foregroundStyle(theme.inkSecondary)
                ProgressBarSlim(ratio: ease / 100.0, color: col).frame(height: 5.5)
                Text("\(Fmt.num(ease, digits: 1))分 · +\(Fmt.num(f.contribution, digits: 1))").font(.system(size: 11.5, weight: .bold, design: .monospaced)).foregroundStyle(col)
            }
            Text(f.why).font(.system(size: 11.5)).foregroundStyle(theme.inkMuted).lineSpacing(2.5)
        }.radarCard(padding: 13)
    }

    // MARK: - 6. 单因子透明剖析（覆盖无独立 K 线的宏观因子）

    private func factorToAssetId(_ key: String) -> String? {
        switch key {
        case "netliq":    return "netLiq"
        case "realyield": return "realYield"
        case "us_spread": return "usSpread"
        case "tlt":       return "tlt"
        case "vix":       return "vix"
        case "hyg":       return "hyg"
        case "uup":       return "dxy"
        case "jpy":       return "jpy"
        case "qqq":       return "nasdaq"
        case "btc":       return "btc"
        case "gold":      return "gold"
        case "copper":    return "copper"
        case "cn10":      return "bondCn10"
        case "cnh":       return "usdcnh"
        case "margin":    return "margin"
        default:          return nil
        }
    }

    private func seriesForMacroFactor(_ key: String) -> [TimePoint] {
        guard let d = store.data else { return [] }
        switch key {
        case "fed_rate", "fed": return d.fed.series
        case "rrr": return d.cnMacro.rrr
        case "m1": return d.cnMacro.m1yoy
        case "m2": return d.cnMacro.m2yoy
        case "m1_m2", "scissor":
            var map2: [String: Double] = [:]
            for p in d.cnMacro.m2yoy { map2[p.dateStr] = p.value }
            return d.cnMacro.m1yoy.compactMap { p1 in
                guard let v2 = map2[p1.dateStr] else { return nil }
                return TimePoint(dateStr: p1.dateStr, value: ((p1.value - v2) * 100).rounded() / 100)
            }
        case "cn_spread": return d.cnMacro.bondSpread.series
        case "us_cn": return d.cnMacro.usCnSpread?.series ?? []
        case "erp": return d.cnMacro.hs300Erp?.series ?? []
        case "etf", "etf_flow": return d.capital.etf.funds.first?.series ?? []
        case "sb", "southbound": return d.capital.southbound.series
        default:
            if let aid = factorToAssetId(key) { return store.series(for: aid) }
            return []
        }
    }

    @ViewBuilder
    private func factorBody(_ f: LiquidityFactorItem, indexName: String) -> some View {
        let ease = f.ease ?? 50
        let col = ease >= 60 ? theme.rawGreen : (ease <= 35 ? theme.rawRed : theme.accent)
        let pts = seriesForMacroFactor(f.key)

        VStack(alignment: .leading, spacing: 11) {
            HStack {
                Text("\(indexName) · \(f.pillar)").font(.system(size: 11.5, weight: .bold)).foregroundStyle(theme.accent)
                    .padding(.horizontal, 8).padding(.vertical, 3).background(Capsule().fill(theme.accent.opacity(0.15)))
                Text(f.direction > 0 ? "正向因子（越高越宽）" : "反向因子（越低越宽）")
                    .font(.system(size: 11, weight: .semibold)).foregroundStyle(f.direction > 0 ? theme.rawGreen : theme.rawRed)
                Spacer()
            }
            Text(f.why).font(.system(size: 13.5)).lineSpacing(3.5).foregroundStyle(theme.inkSecondary)
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 9), GridItem(.flexible(), spacing: 9)], spacing: 9) {
                StatTile(title: "最新原始值", value: f.value.map { Fmt.num($0, digits: 2) } ?? "—", suffix: f.unit)
                StatTile(title: "模型宽松得分", value: Fmt.num(ease, digits: 1), suffix: "/ 100")
                StatTile(title: "因子配置权重", value: Fmt.num(f.weight, digits: 1), suffix: "%")
                StatTile(title: "对总分实际贡献", value: "+\(Fmt.num(f.contribution, digits: 2))", suffix: "分")
            }
            ProgressBarSlim(ratio: ease / 100.0, color: col).frame(height: 7)
        }.radarCard(highlight: true)

        if pts.count >= 4 {
            VStack(alignment: .leading, spacing: 10) {
                Text("底层历史时间序列（长按拖动读取精确历史值）").font(.system(size: 14.5, weight: .bold)).foregroundStyle(theme.ink)
                InteractiveSeriesChart(
                    points: pts, accentColor: col, unit: f.unit, digits: 2,
                    defaultRange: .y3, isStep: (f.key == "fed_rate" || f.key == "rrr"),
                    height: 220, showIndicators: (f.key != "fed_rate" && f.key != "rrr"), showPeriodStats: true, chartTitle: f.name
                )
            }.radarCard()

            recentSeriesTable(title: "最近 18 期原始历史读数", points: pts, unit: f.unit, digits: 2, signedVal: false, limit: 18)
        }
    }

    // MARK: - 7. 通用单指标深度钻取（净流动性/TGA/RRP/M1/M2/两融/PMI/CPI/PPI/LPR 等全部 StatTile）

    @ViewBuilder
    private func metricBody(_ m: MetricDrillData) -> some View {
        let col = theme.semanticColor(m.colorKey)
        let pts = m.series
        let vals = pts.map(\.value)
        let avg = vals.isEmpty ? nil : (vals.reduce(0, +) / Double(vals.count))
        let pctRank = pts.latestPercentile()

        VStack(alignment: .leading, spacing: 10) {
            Text(m.subtitle).font(.system(size: 12.5)).foregroundStyle(theme.inkSecondary)
            if pts.count >= 2 {
                InteractiveSeriesChart(
                    points: pts, accentColor: col, unit: m.unit, digits: m.digits,
                    defaultRange: pts.count > 400 ? .y3 : .all, referenceLines: m.refLines,
                    isStep: m.isStep, height: 230, showIndicators: !m.isStep, showPeriodStats: true, chartTitle: m.title
                )
            }
        }.radarCard(highlight: true)

        LazyVGrid(columns: [GridItem(.flexible(), spacing: 9), GridItem(.flexible(), spacing: 9)], spacing: 9) {
            StatTile(title: "最新读数", value: Fmt.num(pts.last?.value, digits: m.digits), suffix: m.unit)
            StatTile(title: "较上期变化", value: Fmt.signed(pts.dayDelta, digits: m.digits), suffix: m.unit)
            StatTile(title: "全历史分位", value: pctRank.map { Fmt.num($0, digits: 1) } ?? "—", suffix: "%")
            StatTile(title: "历史均值", value: Fmt.num(avg, digits: m.digits), suffix: m.unit)
            StatTile(title: "全周期最高", value: Fmt.num(vals.max(), digits: m.digits), suffix: m.unit)
            StatTile(title: "全周期最低", value: Fmt.num(vals.min(), digits: m.digits), suffix: m.unit)
        }

        if !m.formula.isEmpty || !m.insight.isEmpty {
            VStack(alignment: .leading, spacing: 7) {
                if !m.formula.isEmpty {
                    Label("计算口径：\(m.formula)", systemImage: "function").font(.system(size: 12, weight: .bold, design: .monospaced)).foregroundStyle(theme.accent)
                }
                if !m.insight.isEmpty {
                    Text(m.insight).font(.system(size: 13)).lineSpacing(3.5).foregroundStyle(theme.inkSecondary)
                }
            }.frame(maxWidth: .infinity, alignment: .leading).radarCard(padding: 13)
        }

        if let aid = m.linkedAssetId, let dest = store.asset(for: aid) {
            Button {
                dismiss()
                router.dismissOverlaysAndPush(.assetDetail(id: dest.id))
            } label: {
                HStack {
                    Image(systemName: "chart.xyaxis.line").foregroundStyle(theme.accent)
                    Text("进入全屏 K 线 / 叠加对比 / 设预警").font(.system(size: 13.5, weight: .bold)).foregroundStyle(theme.ink)
                    Spacer()
                    Image(systemName: "chevron.right").font(.system(size: 11)).foregroundStyle(theme.inkMuted)
                }.radarCard(padding: 13)
            }.buttonStyle(ScalePressStyle())
        }

        if !pts.isEmpty {
            recentSeriesTable(title: "最近 24 期历史明细数据", points: pts, unit: m.unit, digits: m.digits, signedVal: false, limit: 24)
        }
    }

    // MARK: - 8. 48 行业 & 30 热门概念板块深度剖面

    @ViewBuilder
    private func sectorBody(row: TitanSectorRow, isConcept: Bool, rank: Int, total: Int, peers: [TitanSectorRow]) -> some View {
        let col = row.netYi >= 0 ? theme.upRed : theme.downGreen
        let start = max(0, rank - 4), end = min(peers.count, rank + 3)
        let neighborSlice = Array(peers[start..<end])
        let maxAbs = max(neighborSlice.map { abs($0.netYi) }.max() ?? 1.0, 1.0)

        VStack(alignment: .leading, spacing: 11) {
            HStack {
                Text(isConcept ? "A 股热门概念板块" : "A 股细分行业板块").font(.system(size: 11.5, weight: .bold)).foregroundStyle(theme.accent)
                    .padding(.horizontal, 8).padding(.vertical, 3).background(Capsule().fill(theme.accent.opacity(0.15)))
                Spacer()
                Text("资金净流排名 #\(rank) / \(total)").font(.system(size: 12, weight: .bold, design: .monospaced)).foregroundStyle(theme.inkSecondary)
            }
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(Fmt.signed(row.netYi, digits: 2, suffix: " 亿")).font(.system(size: 30, weight: .bold, design: .monospaced)).foregroundStyle(col)
                DeltaPill(text: "板块 \(Fmt.signed(row.pct, digits: 2, suffix: "%"))", direction: row.pct > 0 ? 1 : (row.pct < 0 ? -1 : 0))
            }
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 9), GridItem(.flexible(), spacing: 9)], spacing: 9) {
                StatTile(title: "主力净额占比", value: Fmt.signed(row.netPct, digits: 2), suffix: "%")
                StatTile(title: "板块领涨龙头", value: row.leadStock ?? "—", suffix: row.leadPct.map { Fmt.signed($0, digits: 1, suffix: "%") } ?? "")
            }
        }.radarCard(highlight: true)

        VStack(alignment: .leading, spacing: 10) {
            Text("同梯队相邻板块资金流横向对照").font(.system(size: 14.5, weight: .bold)).foregroundStyle(theme.ink)
            ForEach(Array(neighborSlice.enumerated()), id: \.element.id) { idx, p in
                let actualRank = start + idx + 1
                let isMe = p.id == row.id
                let c = p.netYi >= 0 ? theme.upRed : theme.downGreen
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("#\(actualRank)").font(.system(size: 11, weight: .bold, design: .monospaced)).foregroundStyle(isMe ? theme.accent : theme.inkMuted).frame(width: 28, alignment: .leading)
                        Text(p.name).font(.system(size: 13.5, weight: isMe ? .bold : .medium)).foregroundStyle(isMe ? theme.accent : theme.ink)
                        if let l = p.leadStock, !l.isEmpty { Text("领 \(l)").font(.system(size: 10)).foregroundStyle(theme.inkMuted) }
                        Spacer()
                        Text(Fmt.signed(p.netYi, digits: 2, suffix: "亿")).font(.system(size: 12.5, weight: .bold, design: .monospaced)).foregroundStyle(c)
                    }
                    ProgressBarSlim(ratio: abs(p.netYi) / maxAbs, color: isMe ? theme.accent : c).frame(height: 4.5)
                }.padding(.vertical, 2)
            }
        }.radarCard()
    }

    // MARK: - 9. 个股主力资金 Top 20 细分剖面

    @ViewBuilder
    private func stockFlowBody(row: StockFlowRow, isOutflow: Bool, rank: Int, peers: [StockFlowRow]) -> some View {
        let col = row.netYi >= 0 ? theme.upRed : theme.downGreen
        let mainAbs = abs(row.netYi)
        let otherAmt = max(0, row.amountYi - mainAbs)
        let mainRatioClamped = min(max(abs(row.mainRatio) / 100.0, 0.04), 0.96)

        VStack(alignment: .leading, spacing: 11) {
            HStack {
                Text("\(row.code) · \(isOutflow ? "主力净流出" : "主力净流入")第 #\(rank) 名")
                    .font(.system(size: 11.5, weight: .bold, design: .monospaced)).foregroundStyle(col)
                    .padding(.horizontal, 8).padding(.vertical, 3).background(Capsule().fill(col.opacity(0.15)))
                Spacer()
                DeltaPill(text: Fmt.signed(row.pct, digits: 2, suffix: "%"), direction: row.pct > 0 ? 1 : (row.pct < 0 ? -1 : 0))
            }
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(Fmt.signed(row.netYi, digits: 2, suffix: " 亿")).font(.system(size: 30, weight: .bold, design: .monospaced)).foregroundStyle(col)
                Text("现价 ¥\(Fmt.num(row.price, digits: 2))").font(.system(size: 14, weight: .semibold, design: .monospaced)).foregroundStyle(theme.inkSecondary)
            }

            VStack(alignment: .leading, spacing: 5) {
                HStack {
                    Text("主力大单净额占成交比 \(Fmt.num(row.mainRatio, digits: 1))%").font(.system(size: 11.5, weight: .semibold)).foregroundStyle(theme.inkSecondary)
                    Spacer()
                    Text("总成交 \(Fmt.num(row.amountYi, digits: 1)) 亿").font(.system(size: 11.5, design: .monospaced)).foregroundStyle(theme.inkMuted)
                }
                Canvas { ctx, size in
                    let gap: CGFloat = 2
                    let usableW = max(1, size.width - gap)
                    let leftW = max(10, usableW * CGFloat(mainRatioClamped))
                    let rightW = max(2, usableW - leftW)
                    ctx.fill(Path(roundedRect: CGRect(x: 0, y: 0, width: leftW, height: size.height), cornerRadius: size.height / 2), with: .color(col))
                    ctx.fill(Path(roundedRect: CGRect(x: leftW + gap, y: 0, width: rightW, height: size.height), cornerRadius: size.height / 2), with: .color(theme.cardSecondary))
                }.frame(height: 8)
            }

            LazyVGrid(columns: [GridItem(.flexible(), spacing: 9), GridItem(.flexible(), spacing: 9)], spacing: 9) {
                StatTile(title: "总成交额", value: Fmt.num(row.amountYi, digits: 2), suffix: "亿元")
                StatTile(title: "其余成交估算", value: Fmt.num(otherAmt, digits: 2), suffix: "亿元")
            }

            Button {
                let sym = row.code.hasPrefix("sh") || row.code.hasPrefix("sz") ? row.code : ((row.code.hasPrefix("6") ? "sh" : "sz") + row.code)
                router.dismissOverlaysAndPush(.universeStockDetail(symbol: sym, title: row.name, subtitle: "A股主力榜 \(row.code)", market: "CN", currency: "¥", price: row.price, pct: row.pct))
            } label: {
                HStack {
                    Image(systemName: "chart.xyaxis.line").foregroundStyle(theme.onAccent)
                    Text("进入全屏真 K 线与策略回测").font(.system(size: 13.5, weight: .bold)).foregroundStyle(theme.onAccent)
                }
                .frame(maxWidth: .infinity).padding(.vertical, 10.5)
                .background(RoundedRectangle(cornerRadius: 11).fill(theme.accent))
            }.buttonStyle(ScalePressStyle())
        }.radarCard(highlight: true)

        VStack(alignment: .leading, spacing: 8) {
            Text(isOutflow ? "主力净流出 Top 10 对照" : "主力净流入 Top 10 对照").font(.system(size: 14.5, weight: .bold)).foregroundStyle(theme.ink)
            ForEach(Array(peers.prefix(10).enumerated()), id: \.element.id) { idx, p in
                HStack {
                    Text("#\(idx + 1)").font(.system(size: 11, weight: .bold, design: .monospaced)).foregroundStyle(theme.inkMuted).frame(width: 24, alignment: .leading)
                    Text(p.name).font(.system(size: 13, weight: p.code == row.code ? .bold : .regular)).foregroundStyle(p.code == row.code ? theme.accent : theme.ink)
                    Spacer()
                    Text(Fmt.signed(p.netYi, digits: 2, suffix: "亿")).font(.system(size: 12.5, weight: .bold, design: .monospaced)).foregroundStyle(p.netYi >= 0 ? theme.upRed : theme.downGreen)
                }.padding(.vertical, 3)
            }
        }.radarCard()
    }

    // MARK: - 10. 港股通十大活跃股资金剖面

    @ViewBuilder
    private func hkActiveBody(row: HKTop10Row, rank: Int, allRows: [HKTop10Row]) -> some View {
        let col = row.netBuyYi >= 0 ? theme.upRed : theme.downGreen
        let buyShare = (row.buyYi + row.sellYi) > 0 ? (row.buyYi / (row.buyYi + row.sellYi)) : 0.5
        let conviction = row.dealYi > 0 ? (row.netBuyYi / row.dealYi * 100.0) : 0.0

        VStack(alignment: .leading, spacing: 11) {
            HStack {
                Text("HK \(row.code) · 港股通活跃榜 #\(rank) (\(row.date))").font(.system(size: 11.5, weight: .bold, design: .monospaced)).foregroundStyle(theme.accent)
                Spacer()
                DeltaPill(text: Fmt.signed(row.pct, digits: 2, suffix: "%"), direction: row.pct > 0 ? 1 : (row.pct < 0 ? -1 : 0))
            }
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(Fmt.signed(row.netBuyYi, digits: 2, suffix: " 亿港元")).font(.system(size: 28, weight: .bold, design: .monospaced)).foregroundStyle(col)
                Text("净买占比 \(Fmt.signed(conviction, digits: 1, suffix: "%"))").font(.system(size: 12, weight: .semibold, design: .monospaced)).foregroundStyle(theme.inkSecondary)
            }

            VStack(alignment: .leading, spacing: 5) {
                HStack {
                    Text("南向买入 \(Fmt.num(row.buyYi, digits: 2))亿 (\(Fmt.num(buyShare * 100, digits: 1))%)").font(.system(size: 11.5, weight: .bold, design: .monospaced)).foregroundStyle(theme.upRed)
                    Spacer()
                    Text("卖出 \(Fmt.num(row.sellYi, digits: 2))亿").font(.system(size: 11.5, weight: .bold, design: .monospaced)).foregroundStyle(theme.downGreen)
                }
                Canvas { ctx, size in
                    let clampedBuy = min(max(buyShare, 0.06), 0.94)
                    let gap: CGFloat = 2
                    let usableW = max(1, size.width - gap)
                    let leftW = max(8, usableW * CGFloat(clampedBuy))
                    let rightW = max(2, usableW - leftW)
                    ctx.fill(Path(roundedRect: CGRect(x: 0, y: 0, width: leftW, height: size.height), cornerRadius: size.height / 2), with: .color(theme.upRed))
                    ctx.fill(Path(roundedRect: CGRect(x: leftW + gap, y: 0, width: rightW, height: size.height), cornerRadius: size.height / 2), with: .color(theme.downGreen))
                }.frame(height: 8)
            }

            LazyVGrid(columns: [GridItem(.flexible(), spacing: 9), GridItem(.flexible(), spacing: 9)], spacing: 9) {
                StatTile(title: "南向总成交额", value: Fmt.num(row.dealYi, digits: 2), suffix: "亿港元")
                StatTile(title: "收盘参考价", value: Fmt.num(row.price, digits: 2), suffix: "HK$")
            }

            Button {
                let padCode = row.code.count < 5 ? String(repeating: "0", count: 5 - row.code.count) + row.code : row.code
                let sym = padCode.hasPrefix("hk") ? padCode : "hk" + padCode
                router.dismissOverlaysAndPush(.universeStockDetail(symbol: sym, title: row.name, subtitle: "港股通活跃 \(padCode)", market: "HK", currency: "HK$", price: row.price, pct: row.pct))
            } label: {
                HStack {
                    Image(systemName: "chart.xyaxis.line").foregroundStyle(theme.onAccent)
                    Text("进入全屏港股 K 线与策略回测").font(.system(size: 13.5, weight: .bold)).foregroundStyle(theme.onAccent)
                }
                .frame(maxWidth: .infinity).padding(.vertical, 10.5)
                .background(RoundedRectangle(cornerRadius: 11).fill(theme.accent))
            }.buttonStyle(ScalePressStyle())
        }.radarCard(highlight: true)

        VStack(alignment: .leading, spacing: 8) {
            Text("同日沪深港股通活跃股全对比").font(.system(size: 14.5, weight: .bold)).foregroundStyle(theme.ink)
            ForEach(Array(allRows.enumerated()), id: \.element.id) { idx, item in
                HStack {
                    Text("#\(idx + 1)").font(.system(size: 11, design: .monospaced)).foregroundStyle(theme.inkMuted).frame(width: 24, alignment: .leading)
                    Text(item.name).font(.system(size: 13, weight: item.code == row.code ? .bold : .regular)).foregroundStyle(item.code == row.code ? theme.accent : theme.ink)
                    Spacer()
                    Text("成交 \(Fmt.num(item.dealYi, digits: 1))亿").font(.system(size: 11, design: .monospaced)).foregroundStyle(theme.inkMuted)
                    Text(Fmt.signed(item.netBuyYi, digits: 2, suffix: "亿")).font(.system(size: 12.5, weight: .bold, design: .monospaced)).foregroundStyle(item.netBuyYi >= 0 ? theme.upRed : theme.downGreen).frame(width: 68, alignment: .trailing)
                }.padding(.vertical, 3)
            }
        }.radarCard()
    }

    // MARK: - 11. 板块 ETF 20日净流明细

    @ViewBuilder
    private func etfSectorBody(flow: EtfSectorFlowRow, funds: [EtfFund]) -> some View {
        let col = flow.net20Yi >= 0 ? theme.upRed : theme.downGreen
        let matched = funds.filter { $0.cat.contains(flow.name) || flow.name.contains($0.cat) || $0.name.contains(flow.name) }
        let displayFunds = matched.isEmpty ? funds : matched

        VStack(alignment: .leading, spacing: 10) {
            Text("\(flow.name) 板块 ETF 配置资金风向").font(.system(size: 16, weight: .bold)).foregroundStyle(theme.ink)
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                StatTile(title: "近 20 日累计净流", value: Fmt.signed(flow.net20Yi, digits: 2), suffix: "亿元")
                StatTile(title: "最新单日净流", value: Fmt.signed(flow.lastYi, digits: 2), suffix: "亿元")
            }
            Text(flow.net20Yi >= 0 ? "长线配置资金近一月呈净申购状态，机构逢低承接意愿较强。" : "近一月该方向出现阶段性资金赎回，建议结合估值分位观察企稳信号。")
                .font(.system(size: 12.5)).foregroundStyle(col)
        }.radarCard(highlight: true)

        VStack(alignment: .leading, spacing: 8) {
            Text(matched.isEmpty ? "全市场追踪 ETF（点入看份额曲线）" : "\(flow.name) 代表性 ETF 份额明细").font(.system(size: 14.5, weight: .bold)).foregroundStyle(theme.ink)
            ForEach(displayFunds) { f in
                let latest = f.series.last?.value
                let chg20: Double? = (f.series.count >= 21 ? latest.map { $0 - f.series[f.series.count - 21].value } : nil)
                Button {
                    dismiss()
                    router.dismissOverlaysAndPush(.etfDetail(code: f.code))
                } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(f.name).font(.system(size: 13.5, weight: .bold)).foregroundStyle(theme.ink)
                            Text("\(f.code) · \(f.cat)").font(.system(size: 10.5, design: .monospaced)).foregroundStyle(theme.inkMuted)
                        }
                        Spacer()
                        VStack(alignment: .trailing, spacing: 2) {
                            Text("\(Fmt.num(latest, digits: 2)) 亿份").font(.system(size: 13, weight: .bold, design: .monospaced)).foregroundStyle(theme.ink)
                            if let c = chg20 { DeltaPill(text: "20日 \(Fmt.signed(c, digits: 1))", direction: c > 0 ? 1 : (c < 0 ? -1 : 0)) }
                        }
                        Image(systemName: "chevron.right").font(.system(size: 10)).foregroundStyle(theme.inkMuted)
                    }.padding(.vertical, 6)
                }.buttonStyle(.plain)
            }
        }.radarCard()
    }

    // MARK: - 12. 个股筹码集中度明细

    @ViewBuilder
    private func chipStockBody(row: ChipStockRow, median: Double, marketRatio: Double, total: Int, trend: [TimePoint]) -> some View {
        let isConc = row.chg < 0
        let col = isConc ? theme.rawGreen : theme.rawRed
        let vsMedian = row.chg - median

        VStack(alignment: .leading, spacing: 11) {
            HStack {
                Text("\(row.code) · \(isConc ? "主力高度吸筹集中" : "筹码显著分散派发")")
                    .font(.system(size: 11.5, weight: .bold)).foregroundStyle(col)
                    .padding(.horizontal, 9).padding(.vertical, 4).background(Capsule().fill(col.opacity(0.15)))
                Spacer()
                if let px = row.price, px > 0 {
                    Text("¥\(Fmt.num(px, digits: 2))").font(.system(size: 16, weight: .bold, design: .monospaced)).foregroundStyle(theme.ink)
                }
            }
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(Fmt.signed(row.chg, digits: 2, suffix: "%")).font(.system(size: 32, weight: .bold, design: .monospaced)).foregroundStyle(col)
                Text("较上期股东户数变动").font(.system(size: 12)).foregroundStyle(theme.inkMuted)
            }
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 9), GridItem(.flexible(), spacing: 9)], spacing: 9) {
                StatTile(title: "最新股东总户数", value: "\(row.holders)", suffix: "户")
                StatTile(title: "偏离全市场中位数", value: Fmt.signed(vsMedian, digits: 2), suffix: "pct")
                StatTile(title: "全市场集中率", value: Fmt.num(marketRatio, digits: 1), suffix: "%")
                StatTile(title: "全市场样本数", value: "\(total)", suffix: "只")
            }
            Text(isConc ? "股东户数大幅减少代表筹码从散户向机构/大资金集中，通常具备较强中线锁仓特征；需结合业绩与估值交叉验证。" : "股东户数短期大幅增加代表筹码趋于分散，上方套牢或获利派发压力可能增大。")
                .font(.system(size: 12.5)).lineSpacing(3).foregroundStyle(theme.inkSecondary)

            Button {
                let sym = (row.code.hasPrefix("6") ? "sh" : "sz") + row.code
                router.dismissOverlaysAndPush(.universeStockDetail(symbol: sym, title: row.name, subtitle: "筹码集中度 \(row.code)", market: "CN", currency: "¥", price: row.price ?? 0, pct: 0))
            } label: {
                HStack {
                    Image(systemName: "chart.xyaxis.line").foregroundStyle(theme.onAccent)
                    Text("打开 \(row.name) 全屏日 K 线").font(.system(size: 13.5, weight: .bold)).foregroundStyle(theme.onAccent)
                }
                .frame(maxWidth: .infinity).padding(.vertical, 10.5)
                .background(RoundedRectangle(cornerRadius: 11).fill(theme.accent))
            }.buttonStyle(ScalePressStyle())
        }.radarCard(highlight: true)

        if trend.count >= 2 {
            VStack(alignment: .leading, spacing: 8) {
                Text("全市场筹码集中比例历史趋势（%）").font(.system(size: 14.5, weight: .bold)).foregroundStyle(theme.ink)
                InteractiveSeriesChart(points: trend, accentColor: theme.accent, unit: "%", digits: 1, defaultRange: .all, height: 175)
            }.radarCard()
        }
    }

    // MARK: - 13. 公募 27 行业重仓剖面

    @ViewBuilder
    private func fundIndustryBody(row: FundIndRow, totalMv: Double, reportDate: String, allRows: [FundIndRow]) -> some View {
        let byMv = allRows.sorted { $0.mv > $1.mv }
        let byYoy = allRows.sorted { ($0.yoy ?? -999) > ($1.yoy ?? -999) }
        let mvRank = (byMv.firstIndex(where: { $0.name == row.name }) ?? 0) + 1
        let yoyRank = (byYoy.firstIndex(where: { $0.name == row.name }) ?? 0) + 1

        VStack(alignment: .leading, spacing: 11) {
            HStack {
                Text("报告期 \(reportDate) · 公募规模第 #\(mvRank)/\(allRows.count)")
                    .font(.system(size: 11.5, weight: .bold, design: .monospaced)).foregroundStyle(theme.accent)
                Spacer()
                Text("龙头：\(row.top)").font(.system(size: 11.5, weight: .bold)).foregroundStyle(theme.inkSecondary)
                    .padding(.horizontal, 8).padding(.vertical, 3).background(Capsule().fill(theme.cardSecondary))
            }
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text("\(Fmt.num(row.ratio, digits: 2))%").font(.system(size: 32, weight: .bold, design: .monospaced)).foregroundStyle(theme.accent)
                Text("占公募总重仓（\(Fmt.num(totalMv, digits: 0))亿）").font(.system(size: 12)).foregroundStyle(theme.inkMuted)
            }
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 9), GridItem(.flexible(), spacing: 9)], spacing: 9) {
                StatTile(title: "重仓总市值", value: Fmt.num(row.mv, digits: 0), suffix: "亿元")
                StatTile(title: "重仓持股数量", value: "\(row.cnt)", suffix: "只")
                StatTile(title: "持仓同比增速", value: row.yoy.map { Fmt.signed($0, digits: 1) } ?? "—", suffix: "% (第#\(yoyRank))")
                StatTile(title: "行业 PE / 分位", value: row.pe.map { Fmt.num($0, digits: 1) } ?? "—", suffix: row.pePct.map { "(\(Fmt.num($0, digits: 0))%)" } ?? "")
            }
        }.radarCard(highlight: true)

        let start = max(0, mvRank - 4), end = min(byMv.count, mvRank + 3)
        let slice = Array(byMv[start..<end])
        let maxR = max(byMv.first?.ratio ?? 30.0, 1.0)
        VStack(alignment: .leading, spacing: 9) {
            Text("相邻持仓规模行业横向对比").font(.system(size: 14.5, weight: .bold)).foregroundStyle(theme.ink)
            ForEach(Array(slice.enumerated()), id: \.element.id) { i, r in
                let isMe = r.name == row.name
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("#\(start + i + 1) \(r.name)").font(.system(size: 13.5, weight: isMe ? .bold : .regular)).foregroundStyle(isMe ? theme.accent : theme.ink)
                        Spacer()
                        Text("\(Fmt.num(r.mv, digits: 0))亿 · \(Fmt.num(r.ratio, digits: 2))%").font(.system(size: 12, weight: .semibold, design: .monospaced)).foregroundStyle(theme.inkSecondary)
                    }
                    ProgressBarSlim(ratio: r.ratio / maxR, color: isMe ? theme.accent : theme.blue).frame(height: 5)
                }
            }
        }.radarCard()
    }

    // MARK: - 14. 美国 TIPS 实际收益率全期限结构分析

    @ViewBuilder
    private func tipsCurveBody(selectedTerm: String) -> some View {
        if let us = store.data?.usMacro {
            let curve = us.tipsCurve
            let y5 = curve.first(where: { $0.term == "5Y" })?.yield
            let y10 = curve.first(where: { $0.term == "10Y" })?.yield ?? us.realYield.series.last?.value
            let y30 = curve.first(where: { $0.term == "30Y" })?.yield
            let slope: Double? = {
                guard let a = y30, let b = y5 else { return nil }
                return a - b
            }()

            VStack(alignment: .leading, spacing: 11) {
                Text("美国 TIPS 实际收益率期限结构 (5Y → 30Y)").font(.system(size: 15.5, weight: .bold)).foregroundStyle(theme.ink)
                Chart(curve) { node in
                    BarMark(x: .value("期限", node.term), y: .value("实际利率", node.yield))
                        .foregroundStyle(node.term == selectedTerm ? theme.accent : theme.blue.opacity(0.65))
                        .cornerRadius(6)
                    PointMark(x: .value("期限", node.term), y: .value("实际利率", node.yield))
                        .foregroundStyle(theme.ink)
                }
                .chartYAxis { AxisMarks(position: .trailing) { _ in AxisGridLine().foregroundStyle(theme.hairline); AxisValueLabel().font(.system(size: 10, design: .monospaced)).foregroundStyle(theme.inkMuted) } }
                .frame(height: 185)

                LazyVGrid(columns: [GridItem(.flexible(), spacing: 9), GridItem(.flexible(), spacing: 9)], spacing: 9) {
                    StatTile(title: "美债 10Y 名义利率", value: Fmt.num(us.us10.series.last?.value, digits: 2), suffix: "%")
                    StatTile(title: "10Y TIPS 实际利率", value: Fmt.num(y10, digits: 2), suffix: "%")
                    StatTile(title: "10Y 通胀预期 BE", value: Fmt.num(us.breakeven.series.last?.value, digits: 2), suffix: "%")
                    StatTile(title: "30Y−5Y 实际斜率", value: Fmt.signed(slope, digits: 2), suffix: "%")
                }
                Text("费雪分解公式：美债名义利率 ≈ TIPS 实际利率 + 市场通胀预期（Breakeven）。实际利率越高，对黄金与高久期科技股估值的折现压制越强。")
                    .font(.system(size: 12.5)).lineSpacing(3).foregroundStyle(theme.inkSecondary)
            }.radarCard(highlight: true)

            VStack(alignment: .leading, spacing: 9) {
                Text("10Y TIPS 实际利率 5 年历史曲线").font(.system(size: 14.5, weight: .bold)).foregroundStyle(theme.ink)
                InteractiveSeriesChart(points: us.realYield.series, accentColor: theme.rawRed, unit: "%", digits: 2, defaultRange: .y5, height: 205, showIndicators: true)
            }.radarCard()
        }
    }

    // MARK: - 15. 美联储历史政策拐点档案

    @ViewBuilder
    private func fedTurnBody(turn: FedTurn, allTurns: [FedTurn]) -> some View {
        let isCut = turn.change < 0
        let col = isCut ? theme.rawGreen : theme.rawRed
        VStack(alignment: .leading, spacing: 11) {
            HStack {
                Text(turn.date).font(.system(size: 14, weight: .bold, design: .monospaced)).foregroundStyle(theme.ink)
                DeltaPill(text: "\(turn.change > 0 ? "加息 +" : "降息 ")\(Int(turn.change))bp", direction: isCut ? -1 : 1)
                Spacer()
                Text("目标利率 \(turn.level)%").font(.system(size: 14, weight: .bold, design: .monospaced)).foregroundStyle(col)
            }
            Text(turn.reason).font(.system(size: 14)).lineSpacing(4).foregroundStyle(theme.ink)
            Text(isCut ? "降息拐点规律：首次降息初期若伴随经济硬着陆预期，风险资产常先震荡后受益于流动性释放；黄金与长债通常率先反应。" : "加息周期规律：利率快速上行阶段会系统性压低长久期权益估值，直到通胀见顶且 10Y TIPS 回落。")
                .font(.system(size: 12)).lineSpacing(3).foregroundStyle(theme.inkMuted)
                .padding(10).background(RoundedRectangle(cornerRadius: 10).fill(theme.cardSecondary.opacity(0.8)))
        }.radarCard(highlight: true)

        if let fed = store.data?.fed {
            VStack(alignment: .leading, spacing: 9) {
                Text("美联储 35 年联邦基金利率全周期").font(.system(size: 14.5, weight: .bold)).foregroundStyle(theme.ink)
                InteractiveSeriesChart(points: fed.series, accentColor: theme.accent, unit: "%", digits: 2, defaultRange: .all, isStep: true, height: 190)
            }.radarCard()
        }

        VStack(alignment: .leading, spacing: 7) {
            Text("35 年全部 \(allTurns.count) 次关键拐点速览").font(.system(size: 14.5, weight: .bold)).foregroundStyle(theme.ink)
            ForEach(allTurns.reversed()) { t in
                let isMe = t.id == turn.id
                HStack {
                    Text(t.date).font(.system(size: 12, weight: isMe ? .bold : .medium, design: .monospaced)).foregroundStyle(isMe ? theme.accent : theme.inkSecondary).frame(width: 78, alignment: .leading)
                    Text("\(t.change > 0 ? "+" : "")\(Int(t.change))bp → \(t.level)%").font(.system(size: 12, weight: .bold, design: .monospaced)).foregroundStyle(t.change < 0 ? theme.rawGreen : theme.rawRed)
                    Spacer()
                    if isMe { Text("当前查看").font(.system(size: 10, weight: .bold)).foregroundStyle(theme.accent) }
                }.padding(.vertical, 3)
            }
        }.radarCard()
    }

    // MARK: - 16. 组合风控指标深度拆解

    @ViewBuilder
    private func portfolioMetricBody(_ m: PortfolioMetricDrill) -> some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack {
                Text(m.title).font(.system(size: 16, weight: .bold)).foregroundStyle(theme.ink)
                Spacer()
                Text(m.grade).font(.system(size: 12, weight: .bold)).foregroundStyle(theme.accent)
                    .padding(.horizontal, 9).padding(.vertical, 4).background(Capsule().fill(theme.accent.opacity(0.16)))
            }
            Text(m.value).font(.system(size: 34, weight: .bold, design: .monospaced)).foregroundStyle(theme.ink)
            Label("机构算法：\(m.formula)", systemImage: "function").font(.system(size: 12, weight: .semibold, design: .monospaced)).foregroundStyle(theme.accent)
            Text(m.insight).font(.system(size: 13)).lineSpacing(3.5).foregroundStyle(theme.inkSecondary)
        }.radarCard(highlight: true)

        if !m.breakdown.isEmpty {
            VStack(alignment: .leading, spacing: 9) {
                Text("当前持仓资产权重与单资产表现拆解").font(.system(size: 14.5, weight: .bold)).foregroundStyle(theme.ink)
                ForEach(Array(m.breakdown.enumerated()), id: \.offset) { _, item in
                    HStack {
                        Text(item.name).font(.system(size: 13.5, weight: .semibold)).foregroundStyle(theme.ink)
                        Spacer()
                        Text("权重 \(Fmt.num(item.weightPct, digits: 1))%").font(.system(size: 12, design: .monospaced)).foregroundStyle(theme.inkMuted)
                        Text(item.metricText).font(.system(size: 12.5, weight: .bold, design: .monospaced)).foregroundStyle(theme.accent).frame(width: 82, alignment: .trailing)
                    }.padding(.vertical, 3)
                }
            }.radarCard()
        }
    }

    // MARK: - 17. 单资产四象限宏观胜率全对比

    @ViewBuilder
    private func macroClockAssetBody(assetName: String, assetId: String?, regimes: [RegimeBucketRow]) -> some View {
        VStack(alignment: .leading, spacing: 11) {
            Text("\(assetName) · 四大流动性象限 60 日实测胜率全览").font(.system(size: 15.5, weight: .bold)).foregroundStyle(theme.ink)
            Text("统计 2021–2026 年每天所处的 GLI×CLI 象限后，持有该资产未来 60 个交易日的真实胜率与平均回报。").font(.system(size: 12)).foregroundStyle(theme.inkMuted)

            ForEach(regimes) { reg in
                if let stat = reg.assets.first(where: { $0.name == assetName }) {
                    let col = stat.avgRet60d >= 0 ? theme.upRed : theme.downGreen
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            HStack(spacing: 5) {
                                if reg.isCurrent { Circle().fill(theme.accent).frame(width: 7, height: 7) }
                                Text(reg.regime).font(.system(size: 14, weight: .bold)).foregroundStyle(reg.isCurrent ? theme.accent : theme.ink)
                                if reg.isCurrent { Text("当前").font(.system(size: 10, weight: .bold)).foregroundStyle(theme.accent) }
                            }
                            Spacer()
                            Text("样本 \(stat.samples) 日").font(.system(size: 10.5, design: .monospaced)).foregroundStyle(theme.inkMuted)
                            Text(Fmt.signed(stat.avgRet60d, digits: 1, suffix: "%")).font(.system(size: 14, weight: .bold, design: .monospaced)).foregroundStyle(col)
                        }
                        HStack(spacing: 8) {
                            ProgressBarSlim(ratio: stat.winRate / 100.0, color: stat.winRate >= 60 ? theme.rawGreen : (stat.winRate <= 40 ? theme.rawRed : theme.accent)).frame(height: 6)
                            Text("胜率 \(Fmt.num(stat.winRate, digits: 0))%").font(.system(size: 11.5, weight: .bold, design: .monospaced)).foregroundStyle(theme.inkSecondary).frame(width: 66, alignment: .trailing)
                        }
                    }
                    .padding(11)
                    .background(RoundedRectangle(cornerRadius: 12).fill(theme.cardSecondary.opacity(0.8))
                        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(reg.isCurrent ? theme.accent.opacity(0.45) : theme.hairline, lineWidth: 0.9)))
                }
            }
        }.radarCard(highlight: true)

        if let aid = assetId, let dest = store.asset(for: aid) {
            linkedAssetRow(dest)
        }
    }

    // MARK: - 18. 10年估值智能定投逐年明细表

    @ViewBuilder
    private func dcaBreakdownBody(indexName: String, rows: [DCAYearRow]) -> some View {
        let hasCash = rows.contains { $0.realizedCash > 100 }
        VStack(alignment: .leading, spacing: 10) {
            Text("\(indexName) · 逐年定投本金、总资产与温度对照").font(.system(size: 15.5, weight: .bold)).foregroundStyle(theme.ink)
            Text("单位：万元 · 严格无未来函数（仅使用当月及之前历史估值分位决定扣款与止盈）\(hasCash ? " · 智能总值已含落袋现金池" : "")")
                .font(.system(size: 11)).foregroundStyle(theme.inkMuted).lineSpacing(2.5)

            HStack {
                Text("年份").frame(width: 40, alignment: .leading)
                Text("均温").frame(width: 38, alignment: .trailing)
                Text("智能本/值").frame(maxWidth: .infinity, alignment: .trailing)
                Text("普通本/值").frame(maxWidth: .infinity, alignment: .trailing)
                Text("超额").frame(width: 54, alignment: .trailing)
            }
            .font(.system(size: 10, weight: .bold)).foregroundStyle(theme.inkMuted)
            .padding(.bottom, 4)

            ForEach(rows) { r in
                let sRet = r.smartInv > 0 ? (r.smartVal / r.smartInv - 1) * 100 : 0
                let nRet = r.normInv > 0 ? (r.normVal / r.normInv - 1) * 100 : 0
                let alpha = sRet - nRet
                let tCol: Color = r.avgTempPct < 30 ? theme.rawGreen : (r.avgTempPct > 70 ? theme.rawRed : theme.accent)
                VStack(alignment: .leading, spacing: 3) {
                    HStack {
                        Text(r.year).font(.system(size: 11.5, weight: .bold, design: .monospaced)).foregroundStyle(theme.ink).frame(width: 40, alignment: .leading)
                        Text("\(Int(r.avgTempPct))°").font(.system(size: 11, weight: .bold, design: .monospaced)).foregroundStyle(tCol).frame(width: 38, alignment: .trailing)
                        Text("\(Fmt.num(r.smartInv / 10000, digits: 1))/\(Fmt.num(r.smartVal / 10000, digits: 1))").font(.system(size: 11, design: .monospaced)).foregroundStyle(theme.rawGreen).frame(maxWidth: .infinity, alignment: .trailing)
                        Text("\(Fmt.num(r.normInv / 10000, digits: 1))/\(Fmt.num(r.normVal / 10000, digits: 1))").font(.system(size: 11, design: .monospaced)).foregroundStyle(theme.inkSecondary).frame(maxWidth: .infinity, alignment: .trailing)
                        Text(Fmt.signed(alpha, digits: 1, suffix: "%")).font(.system(size: 11, weight: .bold, design: .monospaced)).foregroundStyle(alpha >= 0 ? theme.upRed : theme.downGreen).frame(width: 54, alignment: .trailing)
                    }
                    if r.realizedCash > 100 {
                        Text("截至年末止盈现金池累计：¥\(Fmt.num(r.realizedCash / 10000, digits: 2))万（按 2.2% 货基滚存）")
                            .font(.system(size: 9.5, design: .monospaced))
                            .foregroundStyle(theme.teal)
                    }
                }
                .padding(.vertical, 5)
                Divider().overlay(theme.hairline)
            }
        }.radarCard()
    }

    // MARK: - 19. 24 章机构投研手册沉浸式精读 + 关联实时读数

    @ViewBuilder
    private func playbookBody(_ ch: PlaybookChapter) -> some View {
        let relatedIds = relatedAssetsForPlaybook(ch)
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(ch.cat).font(.system(size: 11.5, weight: .bold)).foregroundStyle(theme.accent)
                    .padding(.horizontal, 9).padding(.vertical, 3.5).background(Capsule().fill(theme.accent.opacity(0.16)))
                Spacer()
                Text(ch.id.uppercased()).font(.system(size: 11, design: .monospaced)).foregroundStyle(theme.inkMuted)
            }
            Text(ch.title).font(.system(size: 19, weight: .bold)).foregroundStyle(theme.ink)
            Text(ch.summary).font(.system(size: 14)).lineSpacing(5).foregroundStyle(theme.inkSecondary)

            VStack(alignment: .leading, spacing: 6) {
                Label("核心交易纪律 / 机构法则", systemImage: "lightbulb.fill").font(.system(size: 12.5, weight: .bold)).foregroundStyle(theme.accent)
                Text(ch.keyRule).font(.system(size: 13.5, weight: .semibold)).lineSpacing(4).foregroundStyle(theme.ink)
            }
            .padding(12).frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 12).fill(theme.accent.opacity(0.11)))
        }.radarCard(highlight: true)

        if !relatedIds.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text("本章关联的当前实时市场信号（点入实战验证）").font(.system(size: 14, weight: .bold)).foregroundStyle(theme.ink)
                ForEach(relatedIds, id: \.self) { aid in
                    if let asset = store.asset(for: aid) {
                        linkedAssetRow(asset)
                    }
                }
            }.radarCard()
        }
    }

    private func relatedAssetsForPlaybook(_ ch: PlaybookChapter) -> [String] {
        let text = ch.title + " " + ch.summary + " " + ch.cat
        var out: [String] = []
        if text.contains("净流动性") || text.contains("TGA") || text.contains("Fed") { out.append("netLiq") }
        if text.contains("TIPS") || text.contains("实际利率") { out.append("realYield") }
        if text.contains("ERP") || text.contains("股债") { out.append("hs300Erp") }
        if text.contains("黄金") || text.contains("央行") { out.append("gold") }
        if text.contains("白银") || text.contains("金银比") { out.append("goldSilverRatio") }
        if text.contains("铜") { out.append("copper") }
        if text.contains("美元") || text.contains("DXY") { out.append("dxy") }
        if text.contains("日元") || text.contains("Carry") { out.append("jpy") }
        if text.contains("VIX") || text.contains("恐慌") { out.append("vix") }
        if text.contains("两融") || text.contains("杠杆") { out.append("margin") }
        if text.contains("美债") || text.contains("倒挂") || text.contains("TLT") { out.append("tlt") }
        if text.contains("比特币") || text.contains("BTC") { out.append("btc") }
        if text.contains("沪深") || text.contains("红利") { out.append("hs300") }
        if out.isEmpty { out = ["gold", "realYield", "hs300Erp"] }
        return Array(out.prefix(4))
    }

    // MARK: - 通用复用组件：关联资产跳转行 & 最近历史数据表

    private func linkedAssetRow(_ asset: AssetDestination) -> some View {
        let s = store.series(for: asset.id)
        let pct = s.dayPct
        let dir = (pct ?? 0) > 0 ? 1 : ((pct ?? 0) < 0 ? -1 : 0)
        return Button {
            dismiss()
            router.dismissOverlaysAndPush(.assetDetail(id: asset.id))
        } label: {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(asset.title).font(.system(size: 13.5, weight: .bold)).foregroundStyle(theme.ink)
                    Text(s.last?.dateStr ?? "").font(.system(size: 10.5, design: .monospaced)).foregroundStyle(theme.inkMuted)
                }
                Spacer()
                Text(Fmt.num(s.last?.value, digits: asset.digits) + asset.unit).font(.system(size: 13.5, weight: .bold, design: .monospaced)).foregroundStyle(theme.ink)
                DeltaPill(text: asset.unit == "%" ? Fmt.signed(s.dayDelta, digits: 2) : (pct.map { Fmt.signed($0, digits: 2, suffix: "%") } ?? "—"), direction: dir)
                Image(systemName: "chevron.right").font(.system(size: 10)).foregroundStyle(theme.inkMuted)
            }
            .padding(.vertical, 6).padding(.horizontal, 10)
            .background(RoundedRectangle(cornerRadius: 11).fill(theme.cardSecondary.opacity(0.75)))
        }.buttonStyle(.plain)
    }

    private func recentSeriesTable(title: String, points: [TimePoint], unit: String, digits: Int, signedVal: Bool, limit: Int) -> some View {
        let rev = Array(points.suffix(limit).reversed())
        return VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.system(size: 14.5, weight: .bold)).foregroundStyle(theme.ink)
            ForEach(Array(rev.enumerated()), id: \.offset) { idx, pt in
                let prevVal: Double? = (idx + 1 < rev.count) ? rev[idx + 1].value : nil
                let diff = prevVal.map { pt.value - $0 }
                HStack {
                    Text(pt.dateStr).font(.system(size: 12, design: .monospaced)).foregroundStyle(theme.inkSecondary)
                    Spacer()
                    Text((signedVal ? Fmt.signed(pt.value, digits: digits) : Fmt.num(pt.value, digits: digits)) + unit)
                        .font(.system(size: 12.5, weight: .bold, design: .monospaced))
                        .foregroundStyle(signedVal ? (pt.value >= 0 ? theme.upRed : theme.downGreen) : theme.ink)
                    if let df = diff {
                        Text(Fmt.signed(df, digits: digits))
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(df > 0 ? theme.upRed : (df < 0 ? theme.downGreen : theme.inkMuted))
                            .frame(width: 68, alignment: .trailing)
                    }
                }
                .padding(.vertical, 3.5)
                if idx < rev.count - 1 { Divider().overlay(theme.hairline) }
            }
        }.radarCard()
    }
}
