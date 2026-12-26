import SwiftUI
import UIKit

struct OverviewView: View {
    @EnvironmentObject private var store: MarketStore
    @EnvironmentObject private var router: AppRouter
    @EnvironmentObject private var updater: AppUpdateManager
    @Environment(\.radarTheme) private var theme
    @Binding var activeSheet: ActiveProSheet?
    @Binding var selectedTab: Int

    var body: some View {
        Group {
            if let d = store.data {
                ScrollView(.vertical, showsIndicators: true) {
                    LazyVStack(alignment: .leading, spacing: 15) {
                        if updater.shouldShowOverviewBanner, let rel = updater.latestRelease {
                            HStack(spacing: 10) {
                                Image(systemName: "sparkles").font(.system(size: 16, weight: .bold)).foregroundStyle(theme.accent)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("发现新版本 v\(rel.version)")
                                        .font(.system(size: 13.5, weight: .bold)).foregroundStyle(theme.ink)
                                    Text("支持全能签软件源一键覆盖升级，保留全部持仓与预警")
                                        .font(.system(size: 11)).foregroundStyle(theme.inkMuted).lineLimit(1)
                                }
                                Spacer(minLength: 4)
                                Button("去更新") {
                                    router.presentSheet(.updateCenter)
                                }
                                .font(.system(size: 12, weight: .bold))
                                .foregroundStyle(theme.onAccent)
                                .padding(.horizontal, 10).padding(.vertical, 6)
                                .background(Capsule().fill(theme.accent))

                                Button {
                                    withAnimation { updater.bannerDismissedVersion = rel.version }
                                } label: {
                                    Image(systemName: "xmark").font(.system(size: 11, weight: .bold)).foregroundStyle(theme.inkMuted)
                                        .frame(width: 24, height: 24)
                                }
                            }
                            .radarCard(padding: 12, highlight: true)
                        }
                        marketSessionsStrip
                        liveTickerStrip
                        breakingNewsStripCard
                        regimeHeroCard(d)
                        titanWorkstationGrid
                        watchlistQuickStrip
                        coreBentoSection(d)
                        macroRatiosSection(d)
                        breadthAndSouthboundCard(d)
                        globalQuotesCard(d)
                        undervaluedSpotlightCard(d)
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 4)
                    .padding(.bottom, 98)
                }
                .scrollDismissesKeyboard(.interactively)
                .refreshable {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    await store.refreshAll(silent: false)
                }
            } else {
                RadarLoadingSkeletonView(rows: 6, message: "加载 v8.0 APEX 全市场机构终端…")
                    .padding(16)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .background(AmbientCanvasBackground())
        .navigationTitle("观潮")
        .navigationBarTitleDisplayMode(.large)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                RadarToolbarControls(activeSheet: $activeSheet)
            }
        }
    }

    private var marketSessionsStrip: some View {
        let sessions = MarketSessionStatus.currentSessions()
        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 7) {
                Button {
                    router.presentSheet(.drillDown(.marketSessions))
                } label: {
                    HStack(spacing: 7) {
                        ForEach(sessions) { s in
                            HStack(spacing: 4) {
                                if s.isOpen {
                                    LivePulseDot(color: theme.rawGreen, size: 5.5)
                                } else {
                                    Circle().fill(theme.inkMuted.opacity(0.45)).frame(width: 6, height: 6)
                                }
                                Text(s.name).font(.system(size: 11, weight: .bold)).foregroundStyle(theme.ink)
                                Text(s.statusText).font(.system(size: 10.5, weight: .medium)).foregroundStyle(s.isOpen ? theme.rawGreen : theme.inkMuted)
                            }
                            .padding(.horizontal, 9.5).padding(.vertical, 5)
                            .liquidGlassBubble()
                        }
                    }
                }.buttonStyle(.plain)

                Button {
                    router.push(.dataHealthCenter)
                } label: {
                    HStack(spacing: 4) {
                        LivePulseDot(color: theme.rawGreen, size: 5.5)
                        Text(store.lastSyncText)
                            .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                            .foregroundStyle(theme.inkSecondary)
                        Image(systemName: "chevron.right").font(.system(size: 8.5, weight: .bold)).foregroundStyle(theme.accent)
                    }
                    .padding(.horizontal, 9.5).padding(.vertical, 5)
                    .liquidGlassBubble()
                }.buttonStyle(.plain)
            }
        }
    }

    private var liveTickerStrip: some View {
        let ids = ["gold", "silver", "oil", "copper", "dxy", "usdcnh", "hs300Erp", "btc", "nasdaq", "hs300", "vix", "realYield", "margin"]
        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(ids, id: \.self) { id in
                    if let asset = store.asset(for: id) {
                        let s = store.series(for: id)
                        let pct = s.dayPct
                        let dir = (pct ?? 0) > 0 ? 1 : ((pct ?? 0) < 0 ? -1 : 0)
                        let fg = dir > 0 ? theme.upRed : (dir < 0 ? theme.downGreen : theme.inkMuted)
                        Button {
                            router.push(.assetDetail(id: asset.id))
                        } label: {
                            HStack(spacing: 6) {
                                Text(asset.title.replacingOccurrences(of: "COMEX ", with: "").replacingOccurrences(of: "沪深300 ", with: "").replacingOccurrences(of: "指数", with: ""))
                                    .font(.system(size: 11.5, weight: .bold)).foregroundStyle(theme.ink)
                                Text(Fmt.num(s.last?.value, digits: asset.digits == 0 ? 0 : (asset.unit == "%" ? 2 : 1)) + (asset.unit == "%" ? "%" : ""))
                                    .font(.system(size: 11.5, weight: .semibold, design: .monospaced)).monospacedDigit().foregroundStyle(theme.inkSecondary)
                                Text(asset.unit == "%" ? Fmt.signed(s.dayDelta, digits: 2) : (pct.map { Fmt.signed($0, digits: 1, suffix: "%") } ?? "—"))
                                    .font(.system(size: 11, weight: .bold, design: .monospaced)).foregroundStyle(fg)
                            }
                            .padding(.horizontal, 11).padding(.vertical, 6.5)
                            .liquidGlassBubble(cornerRadius: 13)
                        }.buttonStyle(ScalePressStyle())
                    }
                }
            }
        }
    }

    // 7×24 实时财经电报快讯卡（点标题开底部抽屉，点更多 Push L2 全量快讯页）
    private var breakingNewsStripCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                HStack(spacing: 5) {
                    LivePulseDot(color: theme.rawRed, size: 6.5)
                    Text("7×24 实时财经电报").font(.system(size: 13.5, weight: .bold)).foregroundStyle(theme.ink)
                    Text("LIVE").font(.system(size: 9, weight: .bold, design: .monospaced)).foregroundStyle(theme.rawRed)
                        .padding(.horizontal, 5.5).padding(.vertical, 1.5).background(Capsule().fill(theme.rawRed.opacity(0.15)))
                }
                Spacer()
                Button {
                    router.push(.newsWire(initialCat: "全部"))
                } label: {
                    HStack(spacing: 3) {
                        Text("全部电报")
                        Image(systemName: "chevron.right").font(.system(size: 9.5, weight: .bold))
                    }.font(.system(size: 11.5, weight: .bold)).foregroundStyle(theme.accent)
                }
            }

            if store.newsItems.isEmpty {
                Button {
                    router.push(.newsWire(initialCat: "全部"))
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "newspaper.fill").foregroundStyle(theme.accent)
                        Text(store.isLoadingNews ? "正在直连 7×24 全球财经电报流…" : "点击查看实时宏观央行、A股与全球大宗 7×24 电报")
                            .font(.system(size: 12)).foregroundStyle(theme.inkSecondary).lineLimit(1)
                        Spacer()
                        Image(systemName: "chevron.right").font(.system(size: 9.5)).foregroundStyle(theme.inkMuted)
                    }
                }.buttonStyle(.plain)
            } else {
                VStack(spacing: 6) {
                    ForEach(Array(store.newsItems.prefix(2))) { item in
                        Button {
                            router.presentSheet(.newsDetail(item))
                        } label: {
                            HStack(alignment: .top, spacing: 7) {
                                Text(String(item.time.suffix(8).prefix(5)))
                                    .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                                    .foregroundStyle(item.important ? theme.rawRed : theme.accent)
                                    .padding(.top, 1.5)
                                Text(item.title)
                                    .font(.system(size: 12.5, weight: item.important ? .bold : .medium))
                                    .foregroundStyle(theme.ink)
                                    .lineLimit(1)
                                    .multilineTextAlignment(.leading)
                                Spacer(minLength: 4)
                                Image(systemName: "chevron.right").font(.system(size: 9)).foregroundStyle(theme.inkMuted.opacity(0.6)).padding(.top, 3)
                            }
                            .contentShape(Rectangle())
                        }.buttonStyle(.plain)
                    }
                }
            }
        }
        .radarCard(padding: 12)
    }

    @ViewBuilder
    private func regimeHeroCard(_ d: V5Snapshot) -> some View {
        let g = d.liquidityV2.gli, c = d.liquidityV2.cli, fg = d.fearGreed
        let erp = d.cnMacro.hs300Erp?.series.last?.value
        let badge = (g.score < 35 && c.score >= 50) ? "外紧内宽 · 结构分化"
            : ((g.score >= 55 && c.score >= 55) ? "全球共振宽松" : "震荡均衡期")
        let headline = (g.score < 35 && c.score >= 50)
            ? "美元真实利率压制海外，国内宽货币与杠杆具韧性"
            : ((g.score >= 55 && c.score >= 55) ? "海内外资金面双扩张，风险资产全面顺风" : "多空信号交织，紧扣低估分位与景气主线")
        let note = "v2 四维模型纳入美元净流动性（$\(Fmt.num(d.netLiquidity.latest, digits: 2))T）、10Y TIPS（\(Fmt.num(d.usMacro.realYield.series.last?.value, digits: 2))%）与沪深300 ERP（\(Fmt.num(erp, digits: 2))%），当前 GLI \(Fmt.num(g.score, digits: 1))、CLI \(Fmt.num(c.score, digits: 1))。"

        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Button {
                    router.push(.macroClock(initialRegime: ""))
                } label: {
                    HStack(spacing: 6) {
                        Circle().fill(theme.accent).frame(width: 7.5, height: 7.5)
                        Text(badge).font(.system(size: 12, weight: .bold)).foregroundStyle(theme.accent)
                        Image(systemName: "chevron.right").font(.system(size: 9, weight: .bold)).foregroundStyle(theme.accent.opacity(0.7))
                    }
                    .padding(.horizontal, 10).padding(.vertical, 4)
                    .background(Capsule().fill(theme.accent.opacity(0.15)))
                }.buttonStyle(.plain)
                Spacer()
                Button {
                    router.push(.dataHealthCenter)
                } label: {
                    Text("v9.0 TITAN").font(.system(size: 10.5, weight: .bold, design: .monospaced)).foregroundStyle(theme.accent)
                }
            }

            VStack(alignment: .leading, spacing: 5) {
                Text(headline).font(.system(size: 18, weight: .bold)).foregroundStyle(theme.ink)
                Text(note).font(.system(size: 12.8)).lineSpacing(3.5).foregroundStyle(theme.inkSecondary)
            }

            // 3 个弹簧动画环形表盘
            HStack(spacing: 8) {
                Button {
                    router.switchTabAndPush(.liquidity)
                } label: {
                    RadialLiquidityGauge(title: "GLI 全球", value: g.score, tag: g.regime)
                }.buttonStyle(ScalePressStyle())

                Button {
                    router.switchTabAndPush(.liquidity)
                } label: {
                    RadialLiquidityGauge(title: "CLI 中国", value: c.score, tag: c.regime)
                }.buttonStyle(ScalePressStyle())

                Button {
                    router.presentSheet(.drillDown(.fearGreed))
                } label: {
                    RadialLiquidityGauge(title: "市场恐贪", value: fg.score, tag: fg.label, customColor: theme.blue)
                }.buttonStyle(ScalePressStyle())
            }

            HStack(spacing: 8) {
                quickDock("doc.plaintext.fill", "机构晨报", theme.accent) { router.presentModal(.dailyBrief) }
                quickDock("arrow.left.arrow.right", "叠加对比", theme.blue) { router.presentModal(.compareLab(lhs: "gold", rhs: "realYield")) }
                quickDock("bell.badge.fill", "智能预警", theme.rawRed) { router.presentModal(.alertCenter) }
                quickDock("magnifyingglass", "全库秒搜", theme.teal) { router.presentModal(.globalSearch) }
            }
        }
        .radarCard(highlight: true)
    }

    private func quickDock(_ icon: String, _ title: String, _ col: Color, action: @escaping () -> Void) -> some View {
        Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            action()
        } label: {
            VStack(spacing: 5) {
                Image(systemName: icon).font(.system(size: 14, weight: .semibold)).foregroundStyle(col)
                Text(title).font(.system(size: 11, weight: .semibold)).foregroundStyle(theme.inkSecondary).lineLimit(1)
            }
            .frame(maxWidth: .infinity).padding(.vertical, 8.5)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(theme.cardSecondary.opacity(0.85)))
        }.buttonStyle(ScalePressStyle())
    }

    private var titanWorkstationGrid: some View {
        let dbStats = UniverseDB.shared.fetchStats()
        return VStack(alignment: .leading, spacing: 9) {
            SectionHeaderRow(title: "机构量化投研终端 · v9.5 TITAN", trailing: "528万K线 · 341MB真库")

            // v9.1 A股全市场全景指挥中心主入口（涨停梯队 / 两融 / 预告 / 筹码 / 分红 / 解禁 / IPO + 5504只个股F10）
            Button { router.push(.aSharePanorama(initialTab: 0)) } label: {
                HStack(spacing: 12) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 12, style: .continuous).fill(theme.upRed.opacity(0.18)).frame(width: 44, height: 44)
                        Image(systemName: "flame.circle.fill").font(.system(size: 21, weight: .bold)).foregroundStyle(theme.upRed)
                    }
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            Text("A 股全市场全景 & 5,504 个股 F10").font(.system(size: 14.5, weight: .bold)).foregroundStyle(theme.ink)
                            Text("FULL").font(.system(size: 9, weight: .heavy, design: .monospaced)).foregroundStyle(theme.onAccent)
                                .padding(.horizontal, 5.5).padding(.vertical, 1.5).background(Capsule().fill(theme.upRed))
                        }
                        Text("涨停连板 · 两融 · 业绩预告 · 筹码 · 分红 · 解禁 · IPO · 五档分时F10").font(.system(size: 11)).foregroundStyle(theme.inkMuted).lineLimit(1)
                    }
                    Spacer(minLength: 4)
                    Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold)).foregroundStyle(theme.upRed)
                }.radarCard(padding: 13, highlight: true)
            }.buttonStyle(ScalePressStyle())

            // v9.5 A股机构深水区终端（可转债双低 / 机构调研 / 2355券商一致预期 / 回购 / 高管 / 北向 / 质押商誉排雷）
            Button { router.push(.aShareDeepHub(initialTab: 0)) } label: {
                HStack(spacing: 12) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 12, style: .continuous).fill(theme.purple.opacity(0.18)).frame(width: 44, height: 44)
                        Image(systemName: "binoculars.circle.fill").font(.system(size: 21, weight: .bold)).foregroundStyle(theme.purple)
                    }
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            Text("A 股机构深水区 & 排雷转债").font(.system(size: 14.5, weight: .bold)).foregroundStyle(theme.ink)
                            Text("PRO").font(.system(size: 9, weight: .heavy, design: .monospaced)).foregroundStyle(theme.onAccent)
                                .padding(.horizontal, 5.5).padding(.vertical, 1.5).background(Capsule().fill(theme.purple))
                        }
                        Text("304可转债双低 · 机构调研 · 2355一致预期 · 回购 · 高管 · 北向 · 质押商誉").font(.system(size: 11)).foregroundStyle(theme.inkMuted).lineLimit(1)
                    }
                    Spacer(minLength: 4)
                    Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold)).foregroundStyle(theme.purple)
                }.radarCard(padding: 13)
            }.buttonStyle(ScalePressStyle())

            // v9.0 全球全资产金融数据中心主入口（央行债市 / 47期货 / 16加密 / 龙虎大宗）
            Button { router.push(.globalDataHub(initialTab: 0)) } label: {
                HStack(spacing: 12) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 12, style: .continuous).fill(theme.accent.opacity(0.18)).frame(width: 44, height: 44)
                        Image(systemName: "building.columns.circle.fill").font(.system(size: 21, weight: .bold)).foregroundStyle(theme.accent)
                    }
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            Text("全球全资产金融数据中心").font(.system(size: 14.5, weight: .bold)).foregroundStyle(theme.ink)
                            Text("NEW").font(.system(size: 9, weight: .heavy, design: .monospaced)).foregroundStyle(theme.onAccent)
                                .padding(.horizontal, 5.5).padding(.vertical, 1.5).background(Capsule().fill(theme.accent))
                        }
                        Text("12大央行债市 · 47境内外期货 · Top16加密 · A股龙虎榜&大宗交易").font(.system(size: 11)).foregroundStyle(theme.inkMuted).lineLimit(1)
                    }
                    Spacer(minLength: 4)
                    Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold)).foregroundStyle(theme.accent)
                }.radarCard(padding: 13, highlight: true)
            }.buttonStyle(ScalePressStyle())

            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                Button { router.push(.stockScreener(initialMode: 0, initialPreset: "成交活跃")) } label: {
                    workstationTile(icon: "line.3.horizontal.decrease.circle.fill", title: "\(dbStats.stocksCount > 0 ? "\(dbStats.stocksCount)" : "5,504") 选股终端", sub: "A股+\(dbStats.fundsCount > 0 ? "\(dbStats.fundsCount)" : "2041")基金 · 高级筛选", color: theme.upRed)
                }.buttonStyle(ScalePressStyle())

                Button { router.push(.globalFlagships(initialMarket: "ALL")) } label: {
                    workstationTile(icon: "globe.asia.australia.fill", title: "全球 \(dbStats.universeCount > 0 ? "\(dbStats.universeCount)" : "527") 旗舰池", sub: "中美港80+期货47+加密16", color: theme.blue)
                }.buttonStyle(ScalePressStyle())

                Button { router.push(.strategyBacktest(symbol: "NVDA", name: "英伟达 NVDA")) } label: {
                    workstationTile(icon: "waveform.path.ecg", title: "量化策略回测工坊", sub: "双均线/RSI/MACD/海龟逐笔", color: theme.accent)
                }.buttonStyle(ScalePressStyle())

                Button { router.push(.portfolioLedger) } label: {
                    workstationTile(icon: "briefcase.fill", title: "实盘持仓盈亏账本", sub: "中美港多币种净值实时折算", color: theme.rawGreen)
                }.buttonStyle(ScalePressStyle())

                Button { router.push(.portfolioLab) } label: {
                    workstationTile(icon: "chart.pie.fill", title: "全天候组合与压测", sub: "水下回撤 · 5情景压力测试", color: theme.teal)
                }.buttonStyle(ScalePressStyle())

                Button { router.push(.wallStreetCalculators(initialTab: 0)) } label: {
                    workstationTile(icon: "function", title: "华尔街6合1计算器", sub: "DCF/期权Greeks/凯利/久期", color: theme.purple)
                }.buttonStyle(ScalePressStyle())

                Button { router.push(.signalScanner(initialTag: "全部")) } label: {
                    workstationTile(icon: "dot.radiowaves.left.and.right", title: "39资产信号雷达", sub: "RSI超卖 · MACD金叉扫描", color: theme.orange)
                }.buttonStyle(ScalePressStyle())

                Button { router.push(.crisisMuseum(initialRegion: "全部")) } label: {
                    workstationTile(icon: "building.columns.fill", title: "百年30大危机馆", sub: "1929–2026 L3 深度复盘", color: theme.rawRed)
                }.buttonStyle(ScalePressStyle())
            }

            HStack(spacing: 10) {
                Button { router.push(.dcaSimulator(initialCode: "SH000300")) } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "calendar.badge.clock").font(.system(size: 14.5, weight: .bold)).foregroundStyle(theme.rawGreen)
                        VStack(alignment: .leading, spacing: 1) {
                            Text("10年智能定投").font(.system(size: 12.5, weight: .bold)).foregroundStyle(theme.ink)
                            Text("低估倍投回测").font(.system(size: 10)).foregroundStyle(theme.inkMuted)
                        }
                        Spacer(minLength: 0)
                    }.radarCard(padding: 11)
                }.buttonStyle(ScalePressStyle())

                Button { router.push(.macroCalendar(initialRegion: "全部")) } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "calendar.day.timeline.left").font(.system(size: 14.5, weight: .bold)).foregroundStyle(theme.blue)
                        VStack(alignment: .leading, spacing: 1) {
                            Text("全球央行日历").font(.system(size: 12.5, weight: .bold)).foregroundStyle(theme.ink)
                            Text("28大宏观事件").font(.system(size: 10)).foregroundStyle(theme.inkMuted)
                        }
                        Spacer(minLength: 0)
                    }.radarCard(padding: 11)
                }.buttonStyle(ScalePressStyle())
            }

            Button { router.push(.playbook(initialCat: "全部")) } label: {
                HStack(spacing: 11) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 10, style: .continuous).fill(theme.purple.opacity(0.16)).frame(width: 38, height: 38)
                        Image(systemName: "book.closed.fill").font(.system(size: 16, weight: .bold)).foregroundStyle(theme.purple)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text("离线机构投研书库 · 60 章全量实战体系").font(.system(size: 13.5, weight: .bold)).foregroundStyle(theme.ink)
                        Text("流动性 / 股票DCF估值 / 期权Greeks / 海龟量化 / 行为金融 6 大支柱").font(.system(size: 11)).foregroundStyle(theme.inkMuted).lineLimit(1)
                    }
                    Spacer()
                    Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold)).foregroundStyle(theme.inkMuted)
                }.radarCard(padding: 12)
            }.buttonStyle(ScalePressStyle())
        }
    }

    private func workstationTile(icon: String, title: String, sub: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                ZStack {
                    RoundedRectangle(cornerRadius: 9, style: .continuous).fill(color.opacity(0.16)).frame(width: 32, height: 32)
                    Image(systemName: icon).font(.system(size: 14.5, weight: .bold)).foregroundStyle(color)
                }
                Spacer()
                Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold)).foregroundStyle(theme.inkMuted.opacity(0.6))
            }
            Text(title).font(.system(size: 13.5, weight: .bold)).foregroundStyle(theme.ink).lineLimit(1)
            Text(sub).font(.system(size: 10.5)).foregroundStyle(theme.inkMuted).lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .radarCard(padding: 12)
    }

    @ViewBuilder
    private var watchlistQuickStrip: some View {
        let watched = store.watchlistIds.compactMap { store.asset(for: $0) }
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                Text("我的自选 (\(watched.count))").font(.system(size: 16.5, weight: .bold)).foregroundStyle(theme.ink)
                Spacer()
                Button {
                    router.presentSheet(.watchlistManager)
                } label: {
                    Text("管理自选 ›").font(.system(size: 11.5, weight: .bold)).foregroundStyle(theme.accent)
                }
            }.padding(.horizontal, 2)

            if watched.isEmpty {
                Button { router.presentSheet(.watchlistManager) } label: {
                    HStack {
                        Image(systemName: "star.circle.fill").foregroundStyle(theme.accent)
                        Text("暂无自选资产，点击添加 45 项宏观与 K 线标的").font(.system(size: 13)).foregroundStyle(theme.inkSecondary)
                        Spacer()
                        Image(systemName: "chevron.right").font(.system(size: 10)).foregroundStyle(theme.inkMuted)
                    }.radarCard(padding: 13)
                }.buttonStyle(ScalePressStyle())
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ForEach(watched) { asset in
                            let s = store.series(for: asset.id)
                            let pct = s.dayPct
                            let dir = (pct ?? 0) > 0 ? 1 : ((pct ?? 0) < 0 ? -1 : 0)
                            Button {
                                router.push(.assetDetail(id: asset.id))
                            } label: {
                                VStack(alignment: .leading, spacing: 6) {
                                    HStack(spacing: 4) {
                                        Image(systemName: "star.fill").font(.system(size: 9)).foregroundStyle(theme.accent)
                                        Text(asset.title).font(.system(size: 12, weight: .bold)).foregroundStyle(theme.ink).lineLimit(1)
                                    }
                                    Text(Fmt.num(s.last?.value, digits: asset.digits) + asset.unit)
                                        .font(.system(size: 16, weight: .bold, design: .monospaced)).monospacedDigit().foregroundStyle(theme.ink)
                                    SparklineChart(points: s, color: theme.semanticColor(asset.accentHex)).frame(height: 22)
                                    DeltaPill(text: asset.unit == "%" ? Fmt.signed(s.dayDelta, digits: 2) : (pct.map { Fmt.signed($0, digits: 2, suffix: "%") } ?? "—"), direction: dir)
                                }
                                .frame(width: 132, alignment: .leading)
                                .radarCard(padding: 11)
                            }.buttonStyle(ScalePressStyle())
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func coreBentoSection(_ d: V5Snapshot) -> some View {
        let ids = ["margin", "realYield", "netLiq", "gold", "silver", "oil", "vix", "btc"]
        VStack(alignment: .leading, spacing: 10) {
            SectionHeaderRow(title: "八大核心信号", trailing: "点入 L2 全屏 K 线")
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 11), GridItem(.flexible(), spacing: 11)], spacing: 11) {
                ForEach(ids, id: \.self) { id in
                    if let asset = store.asset(for: id) { bentoTile(asset: asset) }
                }
            }
        }
    }

    @ViewBuilder
    private func macroRatiosSection(_ d: V5Snapshot) -> some View {
        let ids = ["hs300Erp", "usCnSpread", "goldSilverRatio", "copperGoldRatio"]
        VStack(alignment: .leading, spacing: 10) {
            SectionHeaderRow(title: "核心比价与股债利差", trailing: "ERP · 利差 · 金银/铜金比")
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 11), GridItem(.flexible(), spacing: 11)], spacing: 11) {
                ForEach(ids, id: \.self) { id in
                    if let asset = store.asset(for: id) { bentoTile(asset: asset) }
                }
            }
        }
    }

    private func bentoTile(asset: AssetDestination) -> some View {
        let s = store.series(for: asset.id)
        let pct = s.dayPct
        let dir = (pct ?? 0) > 0 ? 1 : ((pct ?? 0) < 0 ? -1 : 0)
        let col = theme.semanticColor(asset.accentHex)
        return Button {
            router.push(.assetDetail(id: asset.id))
        } label: {
            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 5) {
                    RoundedRectangle(cornerRadius: 2).fill(col).frame(width: 3, height: 12)
                    Text(asset.title).font(.system(size: 12.2, weight: .bold)).foregroundStyle(theme.inkSecondary).lineLimit(1)
                    Spacer()
                    Text(String((s.last?.dateStr ?? "").suffix(5))).font(.system(size: 10, design: .monospaced)).foregroundStyle(theme.inkMuted)
                }
                HStack(alignment: .firstTextBaseline, spacing: 3) {
                    Text(Fmt.num(s.last?.value, digits: asset.digits))
                        .font(.system(size: 19.5, weight: .bold, design: .monospaced)).monospacedDigit().foregroundStyle(theme.ink).lineLimit(1).minimumScaleFactor(0.72)
                    if !asset.unit.isEmpty { Text(asset.unit).font(.system(size: 10.5)).foregroundStyle(theme.inkMuted) }
                }
                SparklineChart(points: s, color: col).frame(height: 28)
                DeltaPill(text: asset.unit == "%" ? Fmt.signed(s.dayDelta, digits: 2) + " pct" : (pct.map { Fmt.signed($0, digits: 2, suffix: "%") } ?? "—"), direction: dir)
            }
            .radarCard(padding: 13)
        }.buttonStyle(ScalePressStyle())
    }

    @ViewBuilder
    private func breadthAndSouthboundCard(_ d: V5Snapshot) -> some View {
        let br = d.capital.breadth, sb = d.capital.southbound
        VStack(alignment: .leading, spacing: 10) {
            SectionHeaderRow(title: "A 股实时宽度与南向资金", trailing: "点入看60日流水 ›")
            Button {
                router.presentSheet(.drillDown(.breadthAndSouthbound))
            } label: {
                VStack(alignment: .leading, spacing: 11) {
                    HStack(spacing: 0) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("沪深成交额").font(.system(size: 11)).foregroundStyle(theme.inkMuted)
                            Text("\(Fmt.num(br.turnoverYi, digits: 0)) 亿").font(.system(size: 16.5, weight: .bold, design: .monospaced)).foregroundStyle(theme.ink)
                        }.frame(maxWidth: .infinity, alignment: .leading)
                        VStack(alignment: .leading, spacing: 3) {
                            Text("南向单日").font(.system(size: 11)).foregroundStyle(theme.inkMuted)
                            Text(Fmt.signed(sb.netYi, digits: 1, suffix: "亿")).font(.system(size: 16.5, weight: .bold, design: .monospaced)).foregroundStyle(sb.netYi >= 0 ? theme.upRed : theme.downGreen)
                        }.frame(maxWidth: .infinity, alignment: .leading)
                        VStack(alignment: .leading, spacing: 3) {
                            Text("南向20日").font(.system(size: 11)).foregroundStyle(theme.inkMuted)
                            Text(Fmt.signed(sb.sum20Yi, digits: 0, suffix: "亿")).font(.system(size: 16.5, weight: .bold, design: .monospaced)).foregroundStyle(sb.sum20Yi >= 0 ? theme.upRed : theme.downGreen)
                        }.frame(maxWidth: .infinity, alignment: .leading)
                    }

                    HStack {
                        Text("涨 \(br.up) 家 (\(Fmt.num(br.upRatio, digits: 1))%)").font(.system(size: 11.5, weight: .bold, design: .monospaced)).foregroundStyle(theme.upRed)
                        if let lu = br.limitUp, lu > 0 {
                            Text("涨停 \(lu)").font(.system(size: 10, weight: .bold, design: .monospaced)).foregroundStyle(theme.upRed)
                                .padding(.horizontal, 5).padding(.vertical, 1.5).background(Capsule().fill(theme.upRed.opacity(0.14)))
                        }
                        Spacer()
                        if let ld = br.limitDown, ld > 0 {
                            Text("跌停 \(ld)").font(.system(size: 10, weight: .bold, design: .monospaced)).foregroundStyle(theme.downGreen)
                                .padding(.horizontal, 5).padding(.vertical, 1.5).background(Capsule().fill(theme.downGreen.opacity(0.14)))
                        }
                        Text("跌 \(br.down) 家").font(.system(size: 11.5, weight: .bold, design: .monospaced)).foregroundStyle(theme.downGreen)
                    }
                    AnimatedBreadthBar(upRatio: br.upRatio)
                }.radarCard(padding: 14)
            }.buttonStyle(ScalePressStyle())
        }
    }

    @ViewBuilder
    private func globalQuotesCard(_ d: V5Snapshot) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("全球 15 大跨资产盘口").font(.system(size: 16.5, weight: .bold)).foregroundStyle(theme.ink)
                Spacer()
                Button {
                    router.push(.globalQuotesBoard(initialRegion: "全部"))
                } label: {
                    Text("全屏筛选 ›").font(.system(size: 11.5, weight: .bold)).foregroundStyle(theme.accent)
                }
            }.padding(.horizontal, 2)

            VStack(spacing: 0) {
                ForEach(Array(d.markets.quotes.prefix(10).enumerated()), id: \.element.id) { idx, row in
                    Button {
                        if let aid = store.assetId(forQuoteCode: row.code) {
                            router.push(.assetDetail(id: aid))
                        } else {
                            router.presentSheet(.drillDown(.globalQuote(row)))
                        }
                    } label: {
                        quoteRowContent(row, linked: true)
                    }.buttonStyle(.plain)
                    if idx < min(d.markets.quotes.count, 10) - 1 { Divider().overlay(theme.hairline).padding(.leading, 14) }
                }
            }.radarCard(padding: 4)
        }
    }

    private func quoteRowContent(_ row: GlobalIdxRow, linked: Bool) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(row.name).font(.system(size: 14, weight: .semibold)).foregroundStyle(theme.ink)
                Text("\(row.region) · \(row.code)").font(.system(size: 10.5, design: .monospaced)).foregroundStyle(theme.inkMuted)
            }
            Spacer()
            Text(Fmt.num(row.price, digits: row.price < 20 ? 4 : 2))
                .font(.system(size: 14, weight: .semibold, design: .monospaced)).monospacedDigit().foregroundStyle(theme.ink)
            DeltaPill(text: Fmt.signed(row.pct, digits: 2, suffix: "%"), direction: row.pct > 0 ? 1 : (row.pct < 0 ? -1 : 0))
                .frame(minWidth: 72, alignment: .trailing)
            if linked {
                Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold)).foregroundStyle(theme.inkMuted.opacity(0.65))
            }
        }
        .padding(.vertical, 9.5).padding(.horizontal, 14).contentShape(Rectangle())
    }

    @ViewBuilder
    private func undervaluedSpotlightCard(_ d: V5Snapshot) -> some View {
        let lowList = d.eva.items.filter { $0.pe > 0 }.sorted { $0.pePct < $1.pePct }.prefix(6)
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("估值洼地 Top 6").font(.system(size: 16.5, weight: .bold)).foregroundStyle(theme.ink)
                Spacer()
                Button {
                    router.switchTabAndPush(.macro)
                } label: {
                    Text("全部 63 只 ›").font(.system(size: 11.5, weight: .bold)).foregroundStyle(theme.accent)
                }
            }.padding(.horizontal, 2)

            VStack(spacing: 0) {
                ForEach(Array(lowList.enumerated()), id: \.element.id) { idx, item in
                    Button {
                        router.push(.valuationDetail(code: item.code))
                    } label: {
                        HStack(spacing: 10) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.name).font(.system(size: 14.5, weight: .semibold)).foregroundStyle(theme.ink)
                                Text("PE \(Fmt.num(item.pe, digits: 1)) · 息 \(Fmt.num(item.div, digits: 2))% · ROE \(Fmt.num(item.roe, digits: 1))%")
                                    .font(.system(size: 11.2, design: .monospaced)).foregroundStyle(theme.inkMuted)
                            }
                            Spacer()
                            VStack(alignment: .trailing, spacing: 3) {
                                Text("\(Fmt.num(item.pePct, digits: 1))% 分位").font(.system(size: 12.5, weight: .bold, design: .monospaced)).foregroundStyle(theme.zoneColor(item.zone))
                                ProgressBarSlim(ratio: item.pePct / 100.0, color: theme.zoneColor(item.zone)).frame(width: 66, height: 5)
                            }
                            Image(systemName: "chevron.right").font(.system(size: 11, weight: .semibold)).foregroundStyle(theme.inkMuted.opacity(0.6))
                        }.padding(.vertical, 11).padding(.horizontal, 14).contentShape(Rectangle())
                    }.buttonStyle(.plain)
                    if idx < lowList.count - 1 { Divider().overlay(theme.hairline).padding(.leading, 14) }
                }
            }.radarCard(padding: 4)
        }
    }
}

struct SectionHeaderRow: View {
    @Environment(\.radarTheme) private var theme
    let title: String
    var trailing: String = ""

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).font(.system(size: 16.5, weight: .bold)).foregroundStyle(theme.ink)
            Spacer()
            if !trailing.isEmpty { Text(trailing).font(.system(size: 11.5, weight: .medium)).foregroundStyle(theme.inkMuted) }
        }.padding(.horizontal, 2)
    }
}

struct ProgressBarSlim: View {
    @Environment(\.radarTheme) private var theme
    let ratio: Double
    let color: Color
    @State private var animatedRatio: Double = 0

    private var clamped: Double { min(max(ratio, 0), 1) }

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(theme.hairline)
                Capsule()
                    .fill(
                        LinearGradient(
                            colors: [color.opacity(0.76), color],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                    .frame(width: max(4, geo.size.width * animatedRatio))
            }
        }
        .onAppear {
            withAnimation(RadarMotion.hero) { animatedRatio = clamped }
        }
        .onChange(of: ratio) { _ in
            withAnimation(RadarMotion.fluid) { animatedRatio = clamped }
        }
    }
}
