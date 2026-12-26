import SwiftUI
import UIKit

// MARK: - L2 全屏 Push：数据鲜度与 26 路直连通道监控中心（永不停更看门狗）

struct DataHealthCenterView: View {
    @EnvironmentObject private var store: MarketStore
    @EnvironmentObject private var router: AppRouter
    @Environment(\.radarTheme) private var theme

    @State private var filterStatus: Int = 0 // 0=全部, 1=仅正常, 2=仅回退/延迟

    private var filteredChannels: [ChannelStatus] {
        switch filterStatus {
        case 1: return store.channels.filter(\.ok)
        case 2: return store.channels.filter { !$0.ok }
        default: return store.channels
        }
    }

    var body: some View {
        let okCnt = store.channels.filter(\.ok).count
        let totalCnt = store.channels.count
        let dbStats = UniverseDB.shared.fetchStats()

        ScrollView(.vertical, showsIndicators: true) {
            LazyVStack(alignment: .leading, spacing: 14) {
                // 顶层健康总览卡
                VStack(alignment: .leading, spacing: 11) {
                    HStack {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("双层永不停更实时同步引擎").font(.system(size: 16.5, weight: .bold)).foregroundStyle(theme.ink)
                            Text("云端聚合镜像 + 26 路手机直连多源兜底 · 断单一通道自动切换")
                                .font(.system(size: 11.5)).foregroundStyle(theme.inkMuted)
                        }
                        Spacer()
                        FreshnessPill(text: store.lastSyncText, isLive: okCnt > 0 || store.channels.isEmpty)
                    }

                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 9), GridItem(.flexible(), spacing: 9), GridItem(.flexible(), spacing: 9)], spacing: 9) {
                        StatTile(title: "直连通道正常", value: totalCnt > 0 ? "\(okCnt)/\(totalCnt)" : "待检", suffix: "")
                        StatTile(title: "全市场股票库", value: "\(dbStats.stocksCount)", suffix: "只")
                        StatTile(title: "全球旗舰K线", value: "\(dbStats.universeCount)", suffix: "只")
                    }

                    HStack(spacing: 10) {
                        Button {
                            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                            Task { await store.refreshAll(silent: false) }
                        } label: {
                            HStack(spacing: 6) {
                                if store.isSyncing { ProgressView().tint(theme.onAccent).scaleEffect(0.8) }
                                else { Image(systemName: "bolt.fill") }
                                Text(store.isSyncing ? "全量并发同步中…" : "一键全量闪电刷新")
                                    .font(.system(size: 13.5, weight: .bold))
                            }
                            .foregroundStyle(theme.onAccent)
                            .frame(maxWidth: .infinity).padding(.vertical, 11)
                            .background(RoundedRectangle(cornerRadius: 12).fill(theme.accent))
                        }.disabled(store.isSyncing)

                        Button {
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                            Task { await store.refreshLiveUniverseQuotes(force: true) }
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: "arrow.triangle.2.circlepath")
                                Text("刷盘口叠加").font(.system(size: 13, weight: .bold))
                            }
                            .foregroundStyle(theme.ink)
                            .padding(.horizontal, 14).padding(.vertical, 11)
                            .background(RoundedRectangle(cornerRadius: 12).fill(theme.cardSecondary))
                        }
                    }
                }.radarCard(highlight: true)

                // 核心数据序列最新日期透明审计表
                if let d = store.data {
                    VStack(alignment: .leading, spacing: 9) {
                        SectionHeaderRow(title: "关键金融数据集最新日期审计", trailing: "全量自动校验")
                        auditRow("GLI / CLI 流动性引擎", d.liquidityV2.gli.date, "端侧自动重算") { router.switchTabAndPush(.liquidity) }
                        Divider().overlay(theme.hairline)
                        auditRow("华尔街美元净流动性", d.netLiquidity.updated, "Fed-TGA-RRP") { router.push(.assetDetail(id: "netLiq")) }
                        Divider().overlay(theme.hairline)
                        auditRow("美债 10Y / TIPS 实际利率", d.usMacro.realYield.updated, "US Treasury") { router.push(.assetDetail(id: "realYield")) }
                        Divider().overlay(theme.hairline)
                        auditRow("中国国债 2Y/10Y/30Y", d.cnMacro.bondCn10.updated, "东财数据中心") { router.push(.assetDetail(id: "bondCn10")) }
                        Divider().overlay(theme.hairline)
                        auditRow("A股两融与南向资金", d.capital.margin.updated, "东财直连") { router.push(.assetDetail(id: "margin")) }
                        Divider().overlay(theme.hairline)
                        auditRow("A股实时宽度与主力流", d.capital.breadth.updated, "腾讯+新浪二分") { router.push(.sectorList(isConcept: false)) }
                        Divider().overlay(theme.hairline)
                        auditRow("63只指数实时估值", d.eva.date, "蛋卷直连") { router.switchTabAndPush(.macro) }
                        Divider().overlay(theme.hairline)
                        auditRow("COMEX金银油铜 & 外汇", d.markets.gold.updated, "新浪期货/外汇") { router.push(.assetDetail(id: "gold")) }
                        Divider().overlay(theme.hairline)
                        auditRow("BTC / 全球跨资产盘口", d.markets.btc.updated, "Bitstamp/腾讯") { router.push(.assetDetail(id: "btc")) }
                        Divider().overlay(theme.hairline)
                        auditRow("SQLite 5,584股 & 426旗舰", dbStats.generatedAt + " + 实时叠加", "\(store.liveQuoteMap.count)只已叠实时价") { router.push(.globalFlagships(initialMarket: "ALL")) }
                    }.radarCard()
                }

                // 逐通道实时探针明细
                FluidSegmentedBar(options: [(0, "全部 (\(totalCnt))"), (1, "正常 (\(okCnt))"), (2, "降级 (\(totalCnt - okCnt))")], selection: $filterStatus)

                if filteredChannels.isEmpty {
                    RadarEmptyStateView(
                        icon: totalCnt == 0 ? "antenna.radiowaves.left.and.right" : "checkmark.seal.fill",
                        title: totalCnt == 0 ? "尚未触发实时探测" : "当前筛选下无异常通道",
                        message: totalCnt == 0 ? "点击下方按钮立即并发探测全部实时金融通道并刷新最新数据。" : "全部直连金融通道均运行正常，数据保持实时更新。",
                        primaryTitle: totalCnt == 0 ? "立即全量探测" : "查看全部通道",
                        primaryAction: {
                            if totalCnt == 0 { Task { await store.refreshAll(silent: false) } }
                            else { filterStatus = 0 }
                        }
                    )
                } else {
                    VStack(spacing: 8) {
                        ForEach(filteredChannels) { ch in
                            HStack(spacing: 10) {
                                Image(systemName: ch.ok ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                                    .font(.system(size: 16))
                                    .foregroundStyle(ch.ok ? theme.rawGreen : theme.orange)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(ch.name).font(.system(size: 13.5, weight: .bold)).foregroundStyle(theme.ink)
                                    Text(ch.note).font(.system(size: 11)).foregroundStyle(theme.inkMuted).lineLimit(1)
                                }
                                Spacer()
                                VStack(alignment: .trailing, spacing: 2) {
                                    Text(ch.updated).font(.system(size: 11.5, weight: .semibold, design: .monospaced)).foregroundStyle(theme.inkSecondary)
                                    Text("\(ch.latencyMs) ms").font(.system(size: 10, design: .monospaced)).foregroundStyle(theme.inkMuted)
                                }
                            }.radarCard(padding: 12)
                        }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 10)
            .padding(.bottom, 36)
        }
        .refreshable { await store.refreshAll(silent: false) }
        .background(AmbientCanvasBackground())
        .navigationTitle("数据鲜度与通道诊断")
        .navigationBarTitleDisplayMode(.large)
    }

    private func auditRow(_ name: String, _ dateStr: String, _ src: String, action: @escaping () -> Void) -> some View {
        Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            action()
        } label: {
            HStack(spacing: 8) {
                Circle().fill(dateStr.isEmpty ? theme.orange : theme.rawGreen).frame(width: 7, height: 7)
                VStack(alignment: .leading, spacing: 2) {
                    Text(name).font(.system(size: 13, weight: .bold)).foregroundStyle(theme.ink)
                    Text(src).font(.system(size: 10.5)).foregroundStyle(theme.inkMuted)
                }
                Spacer()
                Text(dateStr.isEmpty ? "待同步" : dateStr)
                    .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                    .foregroundStyle(theme.accent)
                Image(systemName: "chevron.right").font(.system(size: 9.5)).foregroundStyle(theme.inkMuted.opacity(0.6))
            }.padding(.vertical, 3).contentShape(Rectangle())
        }.buttonStyle(.plain)
    }
}
