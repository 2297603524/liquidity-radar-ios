import SwiftUI
import UIKit

// MARK: - 1. L3 全屏 Push：百年金融危机深度剖析页（衔接 L4 关联实时资产 & 关联危机互跳）

struct CrisisDetailView: View {
    @EnvironmentObject private var store: MarketStore
    @EnvironmentObject private var router: AppRouter
    @Environment(\.radarTheme) private var theme

    let crisisId: String

    @State private var allCrises: [CrisisCaseItem] = []
    @State private var isLoadingCrises: Bool = true
    private var crisis: CrisisCaseItem? { allCrises.first { $0.id == crisisId } }

    private func linkedAssetIds(for c: CrisisCaseItem) -> [String] {
        var ids: [String] = ["gold"]
        let blob = c.title + c.region + c.triggerCause + c.stocksImpact + c.fxImpact
        if blob.contains("美") || blob.contains("纳指") || blob.contains("AI") { ids.append("nasdaq") }
        if blob.contains("中") || blob.contains("A股") || blob.contains("924") { ids.append("hs300") }
        if blob.contains("港") || blob.contains("恒") { ids.append("hkHSTECH") }
        if blob.contains("利率") || blob.contains("通胀") || blob.contains("联储") { ids.append("realYield") }
        if blob.contains("油") { ids.append("oil") }
        if blob.contains("日元") { ids.append("jpy") }
        if blob.contains("VIX") || blob.contains("熔断") { ids.append("vix") }
        if blob.contains("BTC") || blob.contains("QE") { ids.append("btc") }
        return Array(NSOrderedSet(array: ids).compactMap { $0 as? String }.prefix(5))
    }

    var body: some View {
        ScrollView(.vertical, showsIndicators: true) {
            VStack(alignment: .leading, spacing: 14) {
                if let c = crisis {
                    let idx = allCrises.firstIndex(where: { $0.id == c.id }) ?? 0
                    let linked = linkedAssetIds(for: c)

                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text(c.period).font(.system(size: 13, weight: .bold, design: .monospaced)).foregroundStyle(theme.accent)
                                .padding(.horizontal, 9).padding(.vertical, 3.5).background(Capsule().fill(theme.accent.opacity(0.16)))
                            Text(c.region).font(.system(size: 12, weight: .semibold)).foregroundStyle(theme.inkMuted)
                            Spacer()
                            Text("档案 \(c.id)").font(.system(size: 11, design: .monospaced)).foregroundStyle(theme.inkMuted)
                        }
                        Text(c.title).font(.system(size: 21, weight: .bold)).foregroundStyle(theme.ink)
                        Text("历史极值：\(c.peakStats)").font(.system(size: 13, weight: .bold, design: .monospaced)).foregroundStyle(theme.rawRed)
                    }.radarCard(highlight: true)

                    VStack(alignment: .leading, spacing: 7) {
                        Label("危机导火索与流动性传导链", systemImage: "flame.fill").font(.system(size: 14, weight: .bold)).foregroundStyle(theme.orange)
                        Text(c.triggerCause).font(.system(size: 14.5)).lineSpacing(4.5).foregroundStyle(theme.inkSecondary)
                    }.frame(maxWidth: .infinity, alignment: .leading).radarCard()

                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 9), GridItem(.flexible(), spacing: 9)], spacing: 9) {
                        StatTile(title: "权益股市表现", value: c.stocksImpact, suffix: "")
                        StatTile(title: "黄金贵金属表现", value: c.goldImpact, suffix: "")
                        StatTile(title: "利率国债表现", value: c.bondImpact, suffix: "")
                        StatTile(title: "汇率/商品表现", value: c.fxImpact, suffix: "")
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        Label("穿越周期的机构风控铁律", systemImage: "lightbulb.fill").font(.system(size: 14, weight: .bold)).foregroundStyle(theme.accent)
                        Text(c.lesson).font(.system(size: 14.5, weight: .semibold)).lineSpacing(4.5).foregroundStyle(theme.ink)
                    }.frame(maxWidth: .infinity, alignment: .leading).radarCard(highlight: true)

                    // L3 → L4：当前市场对应资产实时温度直达
                    VStack(alignment: .leading, spacing: 9) {
                        SectionHeaderRow(title: "关联核心资产当下实时行情", trailing: "点入 L4 看全历史 K 线")
                        ForEach(linked, id: \.self) { aid in
                            if let dest = store.asset(for: aid) {
                                let s = store.series(for: aid)
                                Button {
                                    router.push(.assetDetail(id: aid))
                                } label: {
                                    HStack {
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(dest.title).font(.system(size: 14, weight: .bold)).foregroundStyle(theme.ink)
                                            Text("当前 \(Fmt.num(s.last?.value, digits: dest.digits))\(dest.unit) · 历史分位 \(s.latestPercentile().map { Fmt.num($0, digits: 0) + "%" } ?? "—")")
                                                .font(.system(size: 11, design: .monospaced)).foregroundStyle(theme.inkMuted)
                                        }
                                        Spacer()
                                        if let pct = s.dayPct {
                                            DeltaPill(text: Fmt.signed(pct, digits: 2, suffix: "%"), direction: pct > 0 ? 1 : (pct < 0 ? -1 : 0))
                                        }
                                        Image(systemName: "chevron.right").font(.system(size: 10)).foregroundStyle(theme.inkMuted)
                                    }.radarCard(padding: 12)
                                }.buttonStyle(ScalePressStyle())
                            }
                        }
                    }

                    // 一键用组合压力测试检验防御力
                    Button {
                        router.push(.portfolioLab)
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: "shield.lefthalf.filled").font(.system(size: 17, weight: .bold)).foregroundStyle(theme.rawGreen)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("用全天候组合压测检验此类危机抗跌力").font(.system(size: 13.5, weight: .bold)).foregroundStyle(theme.ink)
                                Text("进入组合回测实验室，实测股债金配置的最大回撤与夏普").font(.system(size: 11)).foregroundStyle(theme.inkMuted)
                            }
                            Spacer()
                            Image(systemName: "chevron.right").font(.system(size: 11)).foregroundStyle(theme.inkMuted)
                        }.radarCard(padding: 13)
                    }.buttonStyle(ScalePressStyle())

                    // 上一篇 / 下一篇危机互跳
                    HStack(spacing: 10) {
                        if idx > 0 {
                            let prev = allCrises[idx - 1]
                            Button { router.push(.crisisDetail(id: prev.id)) } label: {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("← 上一历史大案").font(.system(size: 10.5)).foregroundStyle(theme.inkMuted)
                                    Text(prev.title).font(.system(size: 12.5, weight: .bold)).foregroundStyle(theme.ink).lineLimit(1)
                                }.frame(maxWidth: .infinity, alignment: .leading).radarCard(padding: 11)
                            }.buttonStyle(ScalePressStyle())
                        }
                        if idx + 1 < allCrises.count {
                            let next = allCrises[idx + 1]
                            Button { router.push(.crisisDetail(id: next.id)) } label: {
                                VStack(alignment: .trailing, spacing: 2) {
                                    Text("下一历史大案 →").font(.system(size: 10.5)).foregroundStyle(theme.inkMuted)
                                    Text(next.title).font(.system(size: 12.5, weight: .bold)).foregroundStyle(theme.ink).lineLimit(1)
                                }.frame(maxWidth: .infinity, alignment: .trailing).radarCard(padding: 11)
                            }.buttonStyle(ScalePressStyle())
                        }
                    }
                } else if isLoadingCrises {
                    RadarLoadingSkeletonView(rows: 4, message: "加载历史危机档案…")
                } else {
                    RadarEmptyStateView(icon: "building.columns", title: "未找到该历史危机档案", message: "档案编号 \(crisisId) 不存在，请返回危机博物馆浏览全部 30 场百年复盘。", primaryTitle: "返回危机博物馆") {
                        router.push(.crisisMuseum(initialRegion: "全部"))
                    }
                }
            }.padding(.horizontal, 16).padding(.top, 10).padding(.bottom, 36)
        }
        .background(AmbientCanvasBackground())
        .navigationTitle(crisis?.title ?? "历史危机复盘")
        .navigationBarTitleDisplayMode(.inline)
        .marketTask(id: crisisId) {
            if allCrises.isEmpty {
                let fetched = await Task.detached(priority: .userInitiated) {
                    UniverseDB.shared.fetchCrises()
                }.value
                guard !Task.isCancelled else { return }
                allCrises = fetched
            }
            isLoadingCrises = false
        }
    }
}

// MARK: - 2. L3 全屏 Push：60 章机构投研手册精读页（含核心规则 + 实盘验证工具 + 上下章连续阅读）

struct PlaybookDetailView: View {
    @EnvironmentObject private var store: MarketStore
    @EnvironmentObject private var router: AppRouter
    @Environment(\.radarTheme) private var theme

    let chapterId: String

    @State private var dbChapters: [PlaybookChapter] = []
    @State private var isLoadingChapters: Bool = true
    private var allChapters: [PlaybookChapter] {
        dbChapters.isEmpty ? (store.data?.quant?.playbook ?? []) : dbChapters
    }
    private var chapter: PlaybookChapter? { allChapters.first { $0.id == chapterId } }

    private func linkedAssets(for ch: PlaybookChapter) -> [String] {
        let t = ch.title + ch.summary + ch.cat
        var ids: [String] = []
        if t.contains("净流动性") || t.contains("GLI") { ids.append(contentsOf: ["netLiq", "gli"]) }
        if t.contains("实际利率") || t.contains("TIPS") { ids.append("realYield") }
        if t.contains("黄金") || t.contains("金银") { ids.append(contentsOf: ["gold", "goldSilverRatio"]) }
        if t.contains("铜") { ids.append(contentsOf: ["copper", "copperGoldRatio"]) }
        if t.contains("ERP") || t.contains("估值") || t.contains("定投") { ids.append(contentsOf: ["hs300Erp", "hs300"]) }
        if t.contains("两融") || t.contains("杠杆") { ids.append("margin") }
        if t.contains("日元") { ids.append("jpy") }
        if t.contains("人民币") || t.contains("中美") { ids.append(contentsOf: ["usdcnh", "usCnSpread"]) }
        if t.contains("HYG") || t.contains("信用") { ids.append("hyg") }
        if ids.isEmpty { ids = ["gli", "gold", "hs300"] }
        return Array(NSOrderedSet(array: ids).compactMap { $0 as? String }.prefix(4))
    }

    var body: some View {
        ScrollView(.vertical, showsIndicators: true) {
            VStack(alignment: .leading, spacing: 14) {
                if let ch = chapter {
                    let idx = allChapters.firstIndex(where: { $0.id == ch.id }) ?? 0

                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text(ch.cat).font(.system(size: 11.5, weight: .bold)).foregroundStyle(theme.accent)
                                .padding(.horizontal, 9).padding(.vertical, 3.5).background(Capsule().fill(theme.accent.opacity(0.16)))
                            Spacer()
                            Text("第 \(idx + 1) / \(allChapters.count) 章 · \(ch.id.uppercased())")
                                .font(.system(size: 11, design: .monospaced)).foregroundStyle(theme.inkMuted)
                        }
                        Text(ch.title).font(.system(size: 20, weight: .bold)).foregroundStyle(theme.ink)
                        Divider().overlay(theme.hairline)
                        Text(ch.summary).font(.system(size: 15)).lineSpacing(5.5).foregroundStyle(theme.inkSecondary)
                    }.radarCard(highlight: true)

                    VStack(alignment: .leading, spacing: 8) {
                        Label("实战决策铁律（Actionable Rule）", systemImage: "checkmark.seal.fill")
                            .font(.system(size: 14, weight: .bold)).foregroundStyle(theme.accent)
                        Text(ch.keyRule).font(.system(size: 14.5, weight: .semibold)).lineSpacing(4.5).foregroundStyle(theme.ink)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(15)
                    .background(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .fill(theme.accent.opacity(0.11))
                            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(theme.accent.opacity(0.38), lineWidth: 1))
                    )

                    // L3 → L4 实时对照验证
                    VStack(alignment: .leading, spacing: 9) {
                        SectionHeaderRow(title: "用实时盘面印证本章框架", trailing: "点入 L4 交互图")
                        ForEach(linkedAssets(for: ch), id: \.self) { aid in
                            if let dest = store.asset(for: aid) {
                                let s = store.series(for: aid)
                                Button {
                                    router.push(.assetDetail(id: aid))
                                } label: {
                                    HStack {
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(dest.title).font(.system(size: 14, weight: .bold)).foregroundStyle(theme.ink)
                                            Text("现值 \(Fmt.num(s.last?.value, digits: dest.digits))\(dest.unit) · \(s.last?.dateStr ?? "")")
                                                .font(.system(size: 11, design: .monospaced)).foregroundStyle(theme.inkMuted)
                                        }
                                        Spacer()
                                        Image(systemName: "chevron.right").font(.system(size: 10)).foregroundStyle(theme.inkMuted)
                                    }.radarCard(padding: 12)
                                }.buttonStyle(ScalePressStyle())
                            }
                        }
                    }

                    // 对应定量计算/回测直达
                    HStack(spacing: 10) {
                        Button { router.push(.wallStreetCalculators(initialTab: 0)) } label: {
                            HStack(spacing: 6) {
                                Image(systemName: "function").foregroundStyle(theme.purple)
                                Text("打开华尔街计算器").font(.system(size: 12.5, weight: .bold)).foregroundStyle(theme.ink)
                            }.frame(maxWidth: .infinity).padding(.vertical, 11).radarCard(padding: 6)
                        }.buttonStyle(ScalePressStyle())

                        Button { router.push(.strategyBacktest(symbol: "NVDA", name: "英伟达 NVDA")) } label: {
                            HStack(spacing: 6) {
                                Image(systemName: "waveform.path.ecg").foregroundStyle(theme.accent)
                                Text("策略历史回测").font(.system(size: 12.5, weight: .bold)).foregroundStyle(theme.ink)
                            }.frame(maxWidth: .infinity).padding(.vertical, 11).radarCard(padding: 6)
                        }.buttonStyle(ScalePressStyle())
                    }

                    // 上一章 / 下一章
                    HStack(spacing: 10) {
                        if idx > 0 {
                            let prev = allChapters[idx - 1]
                            Button { router.push(.playbookDetail(id: prev.id)) } label: {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("← 上一章").font(.system(size: 10.5)).foregroundStyle(theme.inkMuted)
                                    Text(prev.title).font(.system(size: 12, weight: .bold)).foregroundStyle(theme.ink).lineLimit(1)
                                }.frame(maxWidth: .infinity, alignment: .leading).radarCard(padding: 11)
                            }.buttonStyle(ScalePressStyle())
                        }
                        if idx + 1 < allChapters.count {
                            let next = allChapters[idx + 1]
                            Button { router.push(.playbookDetail(id: next.id)) } label: {
                                VStack(alignment: .trailing, spacing: 2) {
                                    Text("下一章 →").font(.system(size: 10.5)).foregroundStyle(theme.inkMuted)
                                    Text(next.title).font(.system(size: 12, weight: .bold)).foregroundStyle(theme.ink).lineLimit(1)
                                }.frame(maxWidth: .infinity, alignment: .trailing).radarCard(padding: 11)
                            }.buttonStyle(ScalePressStyle())
                        }
                    }
                } else if isLoadingChapters {
                    RadarLoadingSkeletonView(rows: 4, message: "加载机构投研章节…")
                } else {
                    RadarEmptyStateView(icon: "book.closed", title: "未找到该章节", message: "章节编号 \(chapterId) 不存在，请返回 60 章投研书库浏览。", primaryTitle: "打开投研书库") {
                        router.push(.playbook(initialCat: "全部"))
                    }
                }
            }.padding(.horizontal, 16).padding(.top, 10).padding(.bottom, 36)
        }
        .background(AmbientCanvasBackground())
        .navigationTitle("机构投研精读")
        .navigationBarTitleDisplayMode(.inline)
        .marketTask(id: chapterId) {
            if dbChapters.isEmpty {
                let fetched = await Task.detached(priority: .userInitiated) {
                    UniverseDB.shared.fetchResearchChapters()
                }.value
                guard !Task.isCancelled else { return }
                dbChapters = fetched
            }
            isLoadingChapters = false
        }
    }
}

// MARK: - 3. 全屏模态弹窗 (.fullScreenCover)：沉浸式全屏 K 线 / 趋势专业看盘模式

struct FullscreenChartModal: View {
    @EnvironmentObject private var store: MarketStore
    @EnvironmentObject private var router: AppRouter
    @Environment(\.radarTheme) private var theme
    @Environment(\.dismiss) private var dismiss

    let assetId: String
    @State private var mode: Int = 0

    var body: some View {
        let dest = store.asset(for: assetId)
        let bars = store.ohlcv(for: assetId)
        let series = store.series(for: assetId)

        NavigationStack {
            ScrollView(.vertical, showsIndicators: true) {
                VStack(alignment: .leading, spacing: 14) {
                    if let d = dest {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(d.title).font(.system(size: 20, weight: .bold)).foregroundStyle(theme.ink)
                                Text(d.subtitle).font(.system(size: 11.5)).foregroundStyle(theme.inkMuted)
                            }
                            Spacer()
                            VStack(alignment: .trailing, spacing: 2) {
                                Text(Fmt.num(series.last?.value, digits: d.digits) + d.unit)
                                    .font(.system(size: 22, weight: .bold, design: .monospaced)).foregroundStyle(theme.ink)
                                if let pct = series.dayPct {
                                    DeltaPill(text: Fmt.signed(pct, digits: 2, suffix: "%"), direction: pct > 0 ? 1 : (pct < 0 ? -1 : 0))
                                }
                            }
                        }.radarCard(padding: 13)

                        if !bars.isEmpty {
                            FluidSegmentedBar(options: [(0, "沉浸蜡烛 K 线 + 副图"), (1, "全历史分位折线")], selection: $mode)
                        }

                        if !bars.isEmpty && mode == 0 {
                            CandlestickChartView(bars: bars, unit: d.unit, digits: d.digits, title: d.title)
                                .radarCard()
                        } else {
                            InteractiveSeriesChart(
                                points: series, accentColor: theme.semanticColor(d.accentHex),
                                unit: d.unit, digits: d.digits, defaultRange: .y3,
                                height: 340, showIndicators: true, showPeriodStats: true, chartTitle: d.title
                            ).radarCard()
                        }
                    } else {
                        RadarEmptyStateView(icon: "chart.xyaxis.line", title: "暂无图表数据", message: "标的 \(assetId) 暂无可展示图表。", primaryTitle: "关闭全屏") { dismiss() }
                    }
                }.padding(16)
            }
            .background(AmbientCanvasBackground())
            .navigationTitle("沉浸看盘模式")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("退出全屏") { dismiss() }
                        .font(.system(size: 13.5, weight: .bold)).foregroundStyle(theme.accent)
                }
            }
        }
    }
}
