import SwiftUI
import UIKit

struct ComparePairSelection: Identifiable {
    let id = UUID()
    let lhs: String
    let rhs: String
}

struct MarketsView: View {
    @EnvironmentObject private var store: MarketStore
    @Environment(\.radarTheme) private var theme
    @Binding var activeSheet: ActiveProSheet?

    @State private var showWatchlistManager: Bool = false
    @State private var comparePair: ComparePairSelection? = nil

    var body: some View {
        NavigationStack {
            Group {
                if let d = store.data {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 16) {
                            myWatchlistSection
                            proLabBanners
                            goldReserveBanner(d.markets.goldReserve)

                            watchlistGroup(title: "A 股七大核心宽基（全量日K线）", ids: ["sh000001", "hs300", "sz399006", "sh000688", "sh000905", "sh000852", "sh000922"])
                            watchlistGroup(title: "港股与美股五大旗舰（全量日K线）", ids: ["hkHSI", "hkHSTECH", "nasdaq", "usINX", "usDJI"])
                            watchlistGroup(title: "贵金属与全球能源大宗（全量日K线）", ids: ["gold", "silver", "goldSilverRatio", "oil", "brent", "natgas"])
                            watchlistGroup(title: "工业金属与显性库存", ids: ["copper", "copperGoldRatio", "copperLme", "copperShfe"])
                            watchlistGroup(title: "全球六大外汇与美元信用债", ids: ["dxy", "usdcnh", "eurusd", "gbpusd", "audusd", "jpy", "hyg", "tlt"])
                            watchlistGroup(title: "波动率 · 加密 · 宏观利差", ids: ["vix", "btc", "hs300Erp", "usCnSpread", "usSpread", "breakeven"])

                            correlationMatrixCard(d.correlation)
                        }
                        .padding(.horizontal, 16)
                        .padding(.top, 8)
                        .padding(.bottom, 98)
                    }
                    .refreshable { await store.refreshAll(silent: false) }
                } else {
                    ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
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
            .sheet(isPresented: $showWatchlistManager) {
                WatchlistManagerSheet()
                    .environmentObject(store)
                    .environment(\.radarTheme, theme)
                    .preferredColorScheme(theme.colorScheme)
                    .presentationDragIndicator(.visible)
            }
            .sheet(item: $comparePair) { pair in
                CompareLabSheet(initialLhs: pair.lhs, initialRhs: pair.rhs)
                    .environmentObject(store)
                    .environment(\.radarTheme, theme)
                    .preferredColorScheme(theme.colorScheme)
                    .presentationDragIndicator(.visible)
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
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    showWatchlistManager = true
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
                Button { showWatchlistManager = true } label: {
                    HStack {
                        Image(systemName: "star.circle").foregroundStyle(theme.accent)
                        Text("点击添加你关注的 45 项宏观与 K 线资产").font(.system(size: 13.5)).foregroundStyle(theme.inkSecondary)
                        Spacer()
                    }.radarCard(padding: 14)
                }.buttonStyle(.plain)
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
                NavigationLink { StockScreenerView() } label: {
                    HStack(spacing: 9) {
                        Image(systemName: "line.3.horizontal.decrease.circle.fill").font(.system(size: 16, weight: .bold)).foregroundStyle(theme.upRed)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("5,500股选股").font(.system(size: 13.5, weight: .bold)).foregroundStyle(theme.ink)
                            Text("A股+2100基金").font(.system(size: 10.5)).foregroundStyle(theme.inkMuted)
                        }
                        Spacer(minLength: 0)
                    }.radarCard(padding: 12)
                }.buttonStyle(ScalePressStyle())

                NavigationLink { GlobalFlagshipsView() } label: {
                    HStack(spacing: 9) {
                        Image(systemName: "globe.asia.australia.fill").font(.system(size: 16, weight: .bold)).foregroundStyle(theme.blue)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("全球旗舰池").font(.system(size: 13.5, weight: .bold)).foregroundStyle(theme.ink)
                            Text("400+十年K线").font(.system(size: 10.5)).foregroundStyle(theme.inkMuted)
                        }
                        Spacer(minLength: 0)
                    }.radarCard(padding: 12)
                }.buttonStyle(ScalePressStyle())
            }

            HStack(spacing: 10) {
                NavigationLink { StrategyBacktestView() } label: {
                    HStack(spacing: 9) {
                        Image(systemName: "waveform.path.ecg").font(.system(size: 16, weight: .bold)).foregroundStyle(theme.accent)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("策略回测").font(.system(size: 13.5, weight: .bold)).foregroundStyle(theme.ink)
                            Text("均线/RSI/海龟").font(.system(size: 10.5)).foregroundStyle(theme.inkMuted)
                        }
                        Spacer(minLength: 0)
                    }.radarCard(padding: 12)
                }.buttonStyle(ScalePressStyle())

                NavigationLink { PortfolioLabView() } label: {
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
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                activeSheet = .compare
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
        if let grAsset = store.asset(for: "goldReserve") {
            NavigationLink { AssetDetailView(dest: grAsset, defaultRange: .y5) } label: {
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

        return NavigationLink { AssetDetailView(dest: asset) } label: {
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
                SparklineChart(points: series, color: col).frame(width: 58, height: 26)
                VStack(alignment: .trailing, spacing: 4) {
                    Text(Fmt.num(series.last?.value, digits: asset.digits) + (asset.unit.isEmpty ? "" : " \(asset.unit)"))
                        .font(.system(size: 13, weight: .bold, design: .monospaced)).monospacedDigit().foregroundStyle(theme.ink).lineLimit(1)
                    DeltaPill(text: asset.unit == "%" ? Fmt.signed(series.dayDelta, digits: 2) : (pct.map { Fmt.signed($0, digits: 2, suffix: "%") } ?? "—"), direction: dir)
                }.frame(minWidth: 84, alignment: .trailing)
            }.padding(.vertical, 11).padding(.horizontal, 14)
        }.buttonStyle(.plain)
    }

    @ViewBuilder
    private func correlationMatrixCard(_ cm: CorrelationPack) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeaderRow(title: "8×8 跨资产相关性热力矩阵", trailing: "近 \(cm.lookback) 交易日")
            VStack(alignment: .leading, spacing: 8) {
                Text("红=正相关共振 · 蓝=负相关天然对冲 · 点击任意色块秒开双标的叠加对比")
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
                                        guard i != j, i < cm.ids.count, j < cm.ids.count else { return }
                                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                        comparePair = ComparePairSelection(lhs: cm.ids[i], rhs: cm.ids[j])
                                    } label: {
                                        Text(val.map { String(format: "%.2f", $0) } ?? "—")
                                            .font(.system(size: 10, weight: .bold, design: .monospaced))
                                            .foregroundStyle(theme.ink)
                                            .frame(width: 48, height: 31)
                                            .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(theme.corrFill(val)))
                                    }
                                    .buttonStyle(.plain)
                                    .disabled(i == j)
                                }
                            }
                        }
                    }
                }
            }.radarCard(padding: 13)
        }
    }
}
