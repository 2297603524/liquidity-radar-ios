import SwiftUI
import UIKit

struct ComparePairSelection: Identifiable {
    let id = UUID()
    let lhs: String
    let rhs: String
}

struct MarketsView: View {
    @EnvironmentObject private var store: MarketStore
    @EnvironmentObject private var router: AppRouter
    @Environment(\.radarTheme) private var theme
    @Binding var activeSheet: ActiveProSheet?

    @State private var segment: Int = 0 // 0=分类股指, 1=大宗金属, 2=外汇加密, 3=相关性
    @State private var indexClassFilter: Int = 0 // 0=全部, 1=宽基指数, 2=行业主题, 3=港股海外

    private let cnBroadIds = ["sh000001", "hs300", "sh000510", "sh000016", "sz399001", "sz399006", "sh000688", "sh000698", "bj899050", "sh000905", "sh000852", "sz399303", "sh000922"]
    private let cnSectorIds = ["sh000993", "sz399417", "sz399967", "sz399997", "sh000932", "sz399989", "sh000991", "sz399975", "sz399986", "sh000819"]
    private let overseasIdxIds = ["hkHSI", "hkHSTECH", "nasdaq", "usINX", "usDJI"]

    var body: some View {
        Group {
            if let d = store.data {
                ScrollView(.vertical, showsIndicators: true) {
                    LazyVStack(alignment: .leading, spacing: 14) {
                        FluidSegmentedBar(
                            options: [(0, "分类股指"), (1, "大宗金属"), (2, "外汇加密"), (3, "相关性")],
                            selection: $segment
                        )

                        if segment == 0 {
                            proLabBanners
                            FluidSegmentedBar(
                                options: [(0, "全部 28"), (1, "宽基 13"), (2, "行业 10"), (3, "港美 5")],
                                selection: $indexClassFilter
                            )
                            if indexClassFilter == 0 || indexClassFilter == 1 {
                                watchlistGroup(title: "A 股宽基指数 · 含北证50/中证A500/科创100 (13)", ids: cnBroadIds)
                            }
                            if indexClassFilter == 0 || indexClassFilter == 2 {
                                watchlistGroup(title: "A 股核心行业主题指数 · 全量日K (10)", ids: cnSectorIds)
                            }
                            if indexClassFilter == 0 || indexClassFilter == 3 {
                                watchlistGroup(title: "港股与美股旗舰宽基 · 全量日K (5)", ids: overseasIdxIds)
                            }
                        } else if segment == 1 {
                            goldReserveBanner(d.markets.goldReserve)
                            watchlistGroup(title: "贵金属与全球能源大宗", ids: ["gold", "silver", "goldSilverRatio", "oil", "brent", "natgas"])
                            watchlistGroup(title: "工业金属与显性库存", ids: ["copper", "copperGoldRatio", "copperLme", "copperShfe"])
                        } else if segment == 2 {
                            watchlistGroup(title: "全球六大外汇与美元信用债", ids: ["dxy", "usdcnh", "eurusd", "gbpusd", "audusd", "jpy", "hyg", "tlt"])
                            watchlistGroup(title: "波动率 · 加密 · 宏观利差", ids: ["vix", "btc", "hs300Erp", "usCnSpread", "usSpread", "breakeven"])
                        } else {
                            correlationMatrixCard(d.correlation)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                    .padding(.bottom, 118)
                }
                .refreshable { await store.refreshAll(silent: false) }
            } else {
                RadarLoadingSkeletonView(rows: 5, message: "加载全球 45 项跨资产与 K 线…").padding(16)
            }
        }
        .background(AmbientCanvasBackground())
        .navigationTitle("K线与跨资产")
        .navigationBarTitleDisplayMode(.large)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                RadarToolbarControls(activeSheet: $activeSheet)
            }
        }
    }

    @ViewBuilder
    private var myWatchlistSection: some View {
        let watched = store.watchlistIds.compactMap { store.asset(for: $0) }
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                Text("★ 我的自选观察 (\(watched.count))")
                    .font(.system(size: 16.5, weight: .bold))
                    .foregroundStyle(theme.ink)
                Spacer()
                Button {
                    router.presentSheet(.watchlistManager)
                } label: {
                    Label("管理自选", systemImage: "slider.horizontal.3")
                        .font(.system(size: 11.5, weight: .bold))
                        .foregroundStyle(theme.accent)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(Capsule().fill(theme.accent.opacity(0.14)))
                }
            }.padding(.horizontal, 2)

            if watched.isEmpty {
                RadarEmptyStateView(
                    icon: "star.slash",
                    title: "自选列表为空",
                    message: "添加你重点跟踪的黄金、实际利率、沪深300 ERP 或纳指 100，实现首页一键秒看。",
                    primaryTitle: "挑选自选标的",
                    primaryAction: { router.presentSheet(.watchlistManager) },
                    secondaryTitle: "恢复默认推荐",
                    secondaryAction: { store.restoreDefaultWatchlist() }
                )
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(watched.enumerated()), id: \.element.id) { idx, asset in
                        watchlistRow(asset: asset, showStar: true)
                        if idx < watched.count - 1 { Divider().overlay(theme.hairline).padding(.leading, 14) }
                    }
                }.radarCard(padding: 4)
            }
        }
    }

    private var proLabBanners: some View {
        VStack(spacing: 10) {
            HStack(spacing: 10) {
                Button { router.push(.stockScreener(initialMode: 0, initialPreset: "成交活跃")) } label: {
                    HStack(spacing: 9) {
                        Image(systemName: "line.3.horizontal.decrease.circle.fill").font(.system(size: 16, weight: .bold)).foregroundStyle(theme.upRed)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("5,504 选股").font(.system(size: 13.5, weight: .bold)).foregroundStyle(theme.ink)
                            Text("A股+2041基金").font(.system(size: 10.5)).foregroundStyle(theme.inkMuted)
                        }
                        Spacer(minLength: 0)
                    }.radarCard(padding: 12)
                }.buttonStyle(ScalePressStyle())

                Button { router.push(.globalFlagships(initialMarket: "ALL")) } label: {
                    HStack(spacing: 9) {
                        Image(systemName: "globe.asia.australia.fill").font(.system(size: 16, weight: .bold)).foregroundStyle(theme.blue)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("全球旗舰池").font(.system(size: 13.5, weight: .bold)).foregroundStyle(theme.ink)
                            Text("527只·含港股80").font(.system(size: 10.5)).foregroundStyle(theme.inkMuted)
                        }
                        Spacer(minLength: 0)
                    }.radarCard(padding: 12)
                }.buttonStyle(ScalePressStyle())
            }

            HStack(spacing: 10) {
                Button { router.push(.strategyBacktest(symbol: "NVDA", name: "英伟达 NVDA")) } label: {
                    HStack(spacing: 9) {
                        Image(systemName: "waveform.path.ecg").font(.system(size: 16, weight: .bold)).foregroundStyle(theme.accent)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("策略回测").font(.system(size: 13.5, weight: .bold)).foregroundStyle(theme.ink)
                            Text("均线/RSI/海龟").font(.system(size: 10.5)).foregroundStyle(theme.inkMuted)
                        }
                        Spacer(minLength: 0)
                    }.radarCard(padding: 12)
                }.buttonStyle(ScalePressStyle())

                Button { router.push(.portfolioLab) } label: {
                    HStack(spacing: 9) {
                        Image(systemName: "chart.pie.fill").font(.system(size: 16, weight: .bold)).foregroundStyle(theme.rawGreen)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("组合回测").font(.system(size: 13.5, weight: .bold)).foregroundStyle(theme.ink)
                            Text("全天候 & 压测").font(.system(size: 10.5)).foregroundStyle(theme.inkMuted)
                        }
                        Spacer(minLength: 0)
                    }.radarCard(padding: 12)
                }.buttonStyle(ScalePressStyle())
            }

            Button {
                router.presentModal(.compareLab(lhs: "gold", rhs: "realYield"))
            } label: {
                HStack(spacing: 12) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 12, style: .continuous).fill(theme.blue.opacity(0.16)).frame(width: 42, height: 42)
                        Image(systemName: "arrow.left.arrow.right").font(.system(size: 17, weight: .bold)).foregroundStyle(theme.blue)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text("彭博跨资产叠加对比实验室").font(.system(size: 14, weight: .bold)).foregroundStyle(theme.ink)
                            Text("Base 100").font(.system(size: 9.5, weight: .bold, design: .monospaced)).foregroundStyle(theme.blue)
                                .padding(.horizontal, 6).padding(.vertical, 2).background(Capsule().fill(theme.blue.opacity(0.14)))
                        }
                        Text("45 项资产任意双标的同图检验 + 实时皮尔逊相关系数 r").font(.system(size: 11)).foregroundStyle(theme.inkMuted).lineLimit(1)
                    }
                    Spacer()
                    Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold)).foregroundStyle(theme.inkMuted)
                }.radarCard(padding: 12)
            }.buttonStyle(ScalePressStyle())
        }
    }

    @ViewBuilder
    private func goldReserveBanner(_ gr: GoldReservePack) -> some View {
        let diff = gr.ounces - gr.ouncesPrev
        Button {
            router.push(.assetDetail(id: "goldReserve", defaultRangeRaw: "5Y", isStep: false))
        } label: {
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous).fill(theme.accent.opacity(0.16)).frame(width: 42, height: 42)
                    Image(systemName: "building.columns.fill").font(.system(size: 18)).foregroundStyle(theme.accent)
                }
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text("中国央行黄金储备").font(.system(size: 14, weight: .bold)).foregroundStyle(theme.ink)
                        Text("连增 \(gr.streak) 月").font(.system(size: 10, weight: .bold)).foregroundStyle(theme.rawRed)
                            .padding(.horizontal, 6).padding(.vertical, 2).background(Capsule().fill(theme.rawRed.opacity(0.14)))
                    }
                    Text("\(Fmt.num(gr.ounces, digits: 0)) 万盎司 · 环比 \(Fmt.signed(diff, digits: 0)) (\(gr.updated))")
                        .font(.system(size: 11.5, design: .monospaced)).foregroundStyle(theme.inkMuted)
                }
                Spacer()
                Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold)).foregroundStyle(theme.inkMuted)
            }.radarCard(padding: 12)
        }.buttonStyle(ScalePressStyle())
    }

    @ViewBuilder
    private func watchlistGroup(title: String, ids: [String]) -> some View {
        let items = ids.compactMap { store.asset(for: $0) }
        VStack(alignment: .leading, spacing: 9) {
            SectionHeaderRow(title: title, trailing: "点入 K线/MACD/RSI")
            VStack(spacing: 0) {
                ForEach(Array(items.enumerated()), id: \.element.id) { idx, asset in
                    watchlistRow(asset: asset, showStar: store.isWatched(asset.id))
                    if idx < items.count - 1 { Divider().overlay(theme.hairline).padding(.leading, 14) }
                }
            }.radarCard(padding: 4)
        }
    }

    private func watchlistRow(asset: AssetDestination, showStar: Bool) -> some View {
        let series = store.series(for: asset.id)
        let hasK = !store.ohlcv(for: asset.id).isEmpty
        let pct = series.dayPct
        let dir = (pct ?? 0) > 0 ? 1 : ((pct ?? 0) < 0 ? -1 : 0)
        let col = theme.semanticColor(asset.accentHex)

        return Button {
            router.push(.assetDetail(id: asset.id))
        } label: {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 4) {
                        Text(asset.title).font(.system(size: 14, weight: .bold)).foregroundStyle(theme.ink).lineLimit(1)
                        if hasK {
                            Text("K线").font(.system(size: 8.5, weight: .bold)).foregroundStyle(theme.accent)
                                .padding(.horizontal, 4.5).padding(.vertical, 1.5).background(Capsule().fill(theme.accent.opacity(0.16)))
                        }
                        if showStar { Image(systemName: "star.fill").font(.system(size: 8.5)).foregroundStyle(theme.accent) }
                    }
                    Text(series.last?.dateStr ?? "—").font(.system(size: 10.5, design: .monospaced)).foregroundStyle(theme.inkMuted)
                }.frame(minWidth: 108, alignment: .leading)
                Spacer(minLength: 4)
                SparklineChart(points: series, color: col).equatable().frame(width: 58, height: 26)
                VStack(alignment: .trailing, spacing: 4) {
                    Text(Fmt.num(series.last?.value, digits: asset.digits) + (asset.unit.isEmpty ? "" : " \(asset.unit)"))
                        .font(.system(size: 13, weight: .bold, design: .monospaced)).monospacedDigit().foregroundStyle(theme.ink).lineLimit(1)
                    DeltaPill(text: asset.unit == "%" ? Fmt.signed(series.dayDelta, digits: 2) : (pct.map { Fmt.signed($0, digits: 2, suffix: "%") } ?? "—"), direction: dir)
                }.frame(minWidth: 84, alignment: .trailing)
            }.padding(.vertical, 11).padding(.horizontal, 14).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu {
            if store.isWatched(asset.id) {
                Button(role: .destructive) {
                    RadarHaptics.medium()
                    store.toggleWatchlist(asset.id)
                } label: {
                    Label("取消自选", systemImage: "star.slash.fill")
                }
            } else {
                Button {
                    RadarHaptics.light()
                    store.toggleWatchlist(asset.id)
                } label: {
                    Label("加入自选", systemImage: "star.fill")
                }
            }
            Button {
                RadarHaptics.light()
                router.presentSheet(.createAlert(assetId: asset.id))
            } label: {
                Label("设价格预警", systemImage: "bell.badge.fill")
            }
            Button {
                router.push(.strategyBacktest(symbol: asset.id, name: asset.title))
            } label: {
                Label("量化策略回测", systemImage: "waveform.path.ecg")
            }
            Button {
                router.push(.assetDetail(id: asset.id))
            } label: {
                Label("查看全历史K线", systemImage: "chart.xyaxis.line")
            }
        }
    }

    @ViewBuilder
    private func correlationMatrixCard(_ cm: CorrelationPack) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeaderRow(title: "8×8 跨资产相关性热力矩阵", trailing: "近 \(cm.lookback) 交易日")
            VStack(alignment: .leading, spacing: 8) {
                Text("红=正相关共振 · 蓝=负相关对冲 · 点非对角块对比双标的，点对角块看单资产 K 线")
                    .font(.system(size: 11.5)).foregroundStyle(theme.inkMuted)

                ScrollView(.horizontal, showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 4) {
                            Text("").frame(width: 54)
                            ForEach(cm.labels, id: \.self) { lbl in
                                Text(lbl).font(.system(size: 10, weight: .bold)).foregroundStyle(theme.inkSecondary).frame(width: 48)
                            }
                        }
                        ForEach(0..<cm.labels.count, id: \.self) { i in
                            HStack(spacing: 4) {
                                Text(cm.labels[i]).font(.system(size: 10.5, weight: .bold)).foregroundStyle(theme.inkSecondary).frame(width: 54, alignment: .leading)
                                ForEach(0..<cm.labels.count, id: \.self) { j in
                                    let val = (i < cm.matrix.count && j < cm.matrix[i].count) ? cm.matrix[i][j] : nil
                                    Button {
                                        guard i < cm.ids.count, j < cm.ids.count else { return }
                                        if i == j {
                                            router.push(.assetDetail(id: cm.ids[i]))
                                        } else {
                                            router.presentModal(.compareLab(lhs: cm.ids[i], rhs: cm.ids[j]))
                                        }
                                    } label: {
                                        Text(val.map { String(format: "%.2f", $0) } ?? "—")
                                            .font(.system(size: 10, weight: .bold, design: .monospaced))
                                            .foregroundStyle(theme.ink)
                                            .frame(width: 48, height: 31)
                                            .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(theme.corrFill(val)))
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }
                }
            }.radarCard(padding: 13)
        }
    }
}
