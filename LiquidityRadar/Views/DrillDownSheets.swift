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
    @EnvironmentObject var store: MarketStore
    @EnvironmentObject var router: AppRouter
    @Environment(\.radarTheme) var theme
    @Environment(\.dismiss) var dismiss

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

}
