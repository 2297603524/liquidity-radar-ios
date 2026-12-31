import SwiftUI
import UIKit

// MARK: - L2 全屏 Push：数据鲜度与 26 路直连通道监控中心（永不停更看门狗）

struct DataHealthCenterView: View {
    @EnvironmentObject private var store: MarketStore
    @EnvironmentObject private var router: AppRouter
    @Environment(\.radarTheme) private var theme

    @State private var filterStatus: Int = 0 // 0=全部, 1=仅正常, 2=仅回退/延迟
    @State private var dbStats: UniverseDBStats = UniverseDBStats(stocksCount: 0, fundsCount: 0, universeCount: 0, klineBarsCount: 0, crisesCount: 0, chaptersCount: 0, calendarCount: 0, generatedAt: "")
    @State private var qualityAudit: DBQualityAudit? = nil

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

        ScrollView(.vertical, showsIndicators: true) {
            VStack(alignment: .leading, spacing: 14) {
                // 顶层健康总览卡（区分「通道连通」与「数据质量」）
                VStack(alignment: .leading, spacing: 11) {
                    HStack {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("通道连通与数据质量诊断中心").font(.system(size: 16.5, weight: .bold)).foregroundStyle(theme.ink)
                            Text("通道连通性与真实数据质量分开核算 · 各数据集独立标注日期")
                                .font(.system(size: 11.5)).foregroundStyle(theme.inkMuted)
                        }
                        Spacer()
                        FreshnessPill(text: store.lastSyncText, isLive: okCnt > 0)
                    }

                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 9), GridItem(.flexible(), spacing: 9), GridItem(.flexible(), spacing: 9)], spacing: 9) {
                        StatTile(title: "直连通道正常", value: totalCnt > 0 ? "\(okCnt)/\(totalCnt)" : "待检", suffix: "")
                        StatTile(title: "全市场股票库", value: "\(dbStats.stocksCount)", suffix: "只")
                        StatTile(title: "全球旗舰K线", value: "\(dbStats.universeCount)", suffix: "只")
                    }

                    HStack(spacing: 10) {
                        Button {
                            RadarHaptics.medium()
                            Task { await store.refreshAll(silent: false) }
                        } label: {
                            HStack(spacing: 6) {
                                if store.isSyncing { ProgressView().tint(theme.onAccent).scaleEffect(0.8) }
                                else { Image(systemName: "bolt.fill") }
                                Text(store.isSyncing ? "正在更新…" : "刷新全部数据")
                                    .font(.system(size: 13.5, weight: .bold))
                            }
                            .foregroundStyle(theme.onAccent)
                            .frame(maxWidth: .infinity).padding(.vertical, 11)
                            .background(RoundedRectangle(cornerRadius: 12).fill(theme.accent))
                        }.disabled(store.isSyncing)

                        Button {
                            RadarHaptics.light()
                            Task { await store.refreshLiveUniverseQuotes(force: true) }
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: "arrow.triangle.2.circlepath")
                                Text("更新报价").font(.system(size: 13, weight: .bold))
                            }
                            .foregroundStyle(theme.ink)
                            .padding(.horizontal, 14).padding(.vertical, 11)
                            .background(RoundedRectangle(cornerRadius: 12).fill(theme.cardSecondary))
                        }
                    }
                }.radarCard(highlight: true)

                // 真实数据质量审计卡（区别于连通状态）
                if let qa = qualityAudit, !qa.scanComplete {
                    Text("离线库检查未完成，请刷新后重试。").font(.subheadline).foregroundStyle(theme.orange)
                } else if let qa = qualityAudit {
                    VStack(alignment: .leading, spacing: 9) {
                        SectionHeaderRow(title: "离线数据检查", trailing: qa.remediatedAt.isEmpty ? "实时扫描" : "校准 \(qa.remediatedAt)")
                        qualityRow(
                            "可转债有效转股条款",
                            qa.validCBonds > 0 ? "\(qa.validCBonds)/\(qa.totalCBonds) 有效" : "离线缺转股价(\(qa.totalCBonds)只已隔离)",
                            ok: qa.validCBonds > 0,
                            note: qa.expiredCBonds > 0 ? "含 \(qa.expiredCBonds) 只已到期 · 联网后自动叠加东财实时条款" : "缺失条款标的已暂停虚假双低与溢价率排名"
                        )
                        Divider().overlay(theme.hairline)
                        qualityRow(
                            "机构/北向重仓口径",
                            qa.fabricatedInstRows == 0 ? "\(qa.totalInstRows) 条未命中估算特征" : "发现 \(qa.fabricatedInstRows) 条待核实",
                            ok: qa.fabricatedInstRows == 0,
                            note: "筛查占流通股比例固定为 8.5% 的记录，披露情况仍需查阅原始报告。"
                        )
                        Divider().overlay(theme.hairline)
                        qualityRow(
                            "现金流含金量口径",
                            qa.invalidCashflowRows == 0 ? "0 条负值120%失真" : "异常 \(qa.invalidCashflowRows) 条",
                            ok: qa.invalidCashflowRows == 0,
                            note: "亏损股或零现金流标的不再给予错误高分，3年ROE已按年报重算"
                        )
                        Divider().overlay(theme.hairline)
                        qualityRow(
                            "风险排雷四表覆盖率",
                            "已查 \(qa.riskCoveredStocks) · 未覆盖 \(qa.riskUncoveredStocks)",
                            ok: qa.riskUncoveredStocks == 0,
                            note: "未覆盖的个股需另行核查，缺少风险数据不代表没有风险。"
                        )
                        Divider().overlay(theme.hairline)
                        qualityRow(
                            "历史 K 线 OHLC 异常拦截",
                            qa.anomalousKlineBars == 0 ? "0 条异常" : "隔离 \(qa.anomalousKlineBars) 条异常",
                            ok: qa.anomalousKlineBars == 0,
                            note: "图表过滤高低价越界、负成交量和未来日期，原始记录保留。"
                        )
                        Divider().overlay(theme.hairline)
                        qualityRow(
                            "个股涨跌幅核对",
                            qa.conflictingPrices == 0 ? "未发现差异" : "\(qa.conflictingPrices) 只需核实",
                            ok: qa.conflictingPrices == 0,
                            note: "与现价、昨收相差超过 0.05 个百分点时，离线榜单按库内价格重算。除权、复牌个股请核对交易所行情。"
                        )
                        Divider().overlay(theme.hairline)
                        qualityRow(
                            "离线两融明细最新日期",
                            qa.marginLatestDate.isEmpty ? "缺失" : qa.marginLatestDate,
                            ok: !qa.marginLatestDate.isEmpty,
                            note: "进入 A 股全景页时自动拉取东财最新两融榜单覆盖"
                        )
                    }.radarCard()
                }

                // 核心数据序列独立最新日期透明审计表
                if let d = store.data {
                    let fgSum = d.fearGreed.components.reduce(0.0) { $0 + $1.score * ($1.weight / 100.0) }
                    VStack(alignment: .leading, spacing: 9) {
                        SectionHeaderRow(title: "各金融数据集独立日期审计", trailing: "按指标更新")
                        auditRow("恐贪指数（5因子加权复算）", "总分 \(Fmt.num(d.fearGreed.score, digits: 1)) / 复算 \(Fmt.num(fgSum, digits: 1))", d.fearGreed.label) { router.presentSheet(.drillDown(.fearGreed)) }
                        Divider().overlay(theme.hairline)
                        auditRow("GLI / CLI 流动性引擎", d.liquidityV2.gli.date, "端侧四维正交模型") { router.switchTabAndPush(.liquidity) }
                        Divider().overlay(theme.hairline)
                        auditRow("华尔街美元净流动性", d.netLiquidity.updated, "Fed-TGA-RRP") { router.push(.assetDetail(id: "netLiq")) }
                        Divider().overlay(theme.hairline)
                        auditRow("美债 10Y / TIPS 实际利率", d.usMacro.realYield.updated, "US Treasury") { router.push(.assetDetail(id: "realYield")) }
                        Divider().overlay(theme.hairline)
                        auditRow("VIX 恐慌指数", d.markets.vix.updated, "CBOE / CNBC") { router.push(.assetDetail(id: "vix")) }
                        Divider().overlay(theme.hairline)
                        auditRow("中国国债 2Y/10Y/30Y", d.cnMacro.bondCn10.updated, "东财数据中心") { router.push(.assetDetail(id: "bondCn10")) }
                        Divider().overlay(theme.hairline)
                        auditRow("A股两融与南向资金", d.capital.margin.updated, "东财直连") { router.push(.assetDetail(id: "margin")) }
                        Divider().overlay(theme.hairline)
                        auditRow("ETF 份额与板块资金", d.capital.etf.updated, "交易所披露") { router.switchTabAndPush(.capital) }
                        Divider().overlay(theme.hairline)
                        auditRow("A 股宽度与成交", d.capital.breadth.updated, "腾讯+新浪") { router.push(.sectorList(isConcept: false)) }
                        Divider().overlay(theme.hairline)
                        auditRow("\(d.eva.items.count)只指数估值（含PE历史\(d.eva.peHist.count)只）", d.eva.date, "蛋卷+中证官网") { router.switchTabAndPush(.macro) }
                        Divider().overlay(theme.hairline)
                        auditRow("COMEX金银油铜 & 外汇", d.markets.gold.updated, "新浪期货/外汇") { router.push(.assetDetail(id: "gold")) }
                        Divider().overlay(theme.hairline)
                        auditRow("BTC / 全球跨资产盘口", d.markets.btc.updated, "Bitstamp/腾讯") { router.push(.assetDetail(id: "btc")) }
                        Divider().overlay(theme.hairline)
                        auditRow("SQLite 建库时间", dbStats.generatedAt, "日线至 \(store.archive.day) · 报价存档 \(store.archive.historyDays) 天") { router.push(.globalFlagships(initialMarket: "ALL")) }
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
                    LazyVStack(spacing: 8) {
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
        .navigationTitle("数据质量与通道诊断")
        .navigationBarTitleDisplayMode(.large)
        .marketTask(id: 0) {
            let pack = await Task.detached(priority: .userInitiated) {
                (UniverseDB.shared.fetchStats(), UniverseDB.shared.fetchDataQualityAudit())
            }.value
            guard !Task.isCancelled else { return }
            dbStats = pack.0
            qualityAudit = pack.1
        }
    }

    private func qualityRow(_ title: String, _ status: String, ok: Bool, note: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 8) {
                Circle().fill(ok ? theme.rawGreen : theme.orange).frame(width: 7, height: 7)
                Text(title).font(.system(size: 13, weight: .bold)).foregroundStyle(theme.ink)
                Spacer()
                Text(status)
                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                    .foregroundStyle(ok ? theme.rawGreen : theme.orange)
            }
            Text(note).font(.system(size: 10.5)).foregroundStyle(theme.inkMuted).padding(.leading, 15)
        }
        .padding(.vertical, 2)
    }

    private func auditRow(_ name: String, _ dateStr: String, _ src: String, action: @escaping () -> Void) -> some View {
        Button {
            RadarHaptics.light()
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
