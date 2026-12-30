import SwiftUI
import Charts
import UIKit

struct StrategyBacktestView: View {
    @EnvironmentObject private var store: MarketStore
    @Environment(\.radarTheme) private var theme

    var initialSymbol: String = "NVDA"
    var initialName: String = "英伟达 NVDA"
    var preloadedBars: [OHLCVBar] = []
    var hidesDock: Bool = true

    @State private var selectedSymbol: String = "NVDA"
    @State private var selectedName: String = "英伟达 NVDA"
    @State private var strategy: QuantStrategyType = .adaptive
    @State private var horizon: BacktestHorizon = .all
    @State private var feeBps: Double = 3.0        // 万3 = 3 bps
    @State private var slipBps = 3.0
    @State private var useATRStop: Bool = true     // 2.2×ATR 追踪止损
    @State private var bars: [OHLCVBar] = []
    @State private var isLoadingBars: Bool = false
    @State private var insufficientKey: String?
    @State private var barsRevision: Int = 0
    @State private var result: StrategyBacktestResult? = nil
    @State private var comparisonRows: [StrategyComparisonRow] = []
    @State private var usedPreload = false
    @State private var lastArenaKey = ""
    private var arenaKey: String {
        "\(selectedSymbol)|\(horizon.rawValue)|\(feeBps)|\(slipBps)|\(useATRStop)|\(barsRevision)|\(bars.count)"
    }
    @State private var showArena: Bool = true
    @State private var btChartMode: Int = 0 // 0=净值曲线, 1=价格与买卖点
    @State private var showPicker: Bool = false
    @State private var didInit: Bool = false

    private var computeKey: String {
        "\(selectedSymbol)|\(strategy.rawValue)|\(horizon.rawValue)|\(Int(feeBps))|\(Int(slipBps))|\(useATRStop)|\(bars.count)|\(barsRevision)"
    }

    private func loadFullHistory(for sym: String) async {
        isLoadingBars = true
        let local = await Task.detached(priority: .userInitiated) {
            let mapped = FullHistoryKlineLoader.offlineSymbol(for: sym) ?? sym
            return UniverseDB.shared.fetchKlineBars(symbol: mapped, limit: 25000)
        }.value
        guard !Task.isCancelled else { return }
        guard selectedSymbol == sym else { return }
        if !local.isEmpty {
            bars = local
            barsRevision += 1
        }
        let offline = FullHistoryKlineLoader.offlineAliases
        if offline[sym] != nil || offline.values.contains(sym) {
            isLoadingBars = false
            return
        }
        let fetched = await FullHistoryKlineLoader.shared.loadDaily(symbol: sym, existingBars: local)
        await MainActor.run {
            if !Task.isCancelled && self.selectedSymbol == sym {
                if !fetched.isEmpty || self.bars.isEmpty { self.bars = fetched }
                self.barsRevision += 1
                self.isLoadingBars = false
            }
        }
    }

    var body: some View {
        ScrollView(.vertical, showsIndicators: true) {
            VStack(alignment: .leading, spacing: 14) {
                // 1. 标的与策略配置卡片
                VStack(alignment: .leading, spacing: 11) {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("回测标的（全市场拼音检索 · 历史行情）").font(.system(size: 11.5)).foregroundStyle(theme.inkMuted)
                            HStack(spacing: 6) {
                                Text(selectedName).font(.system(size: 16.5, weight: .bold)).foregroundStyle(theme.ink)
                                Text(selectedSymbol.uppercased())
                                    .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                                    .foregroundStyle(theme.inkMuted)
                                    .padding(.horizontal, 6).padding(.vertical, 2)
                                    .background(Capsule().fill(theme.cardSecondary))
                            }
                        }
                        Spacer()
                        Button {
                            RadarHaptics.light()
                            showPicker = true
                        } label: {
                            Label("拼音换标的", systemImage: "magnifyingglass")
                                .font(.system(size: 12, weight: .bold))
                                .foregroundStyle(theme.onAccent)
                                .padding(.horizontal, 11).padding(.vertical, 7)
                                .background(Capsule().fill(theme.accent))
                        }.buttonStyle(.plain)
                    }

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 7) {
                            ForEach(QuantStrategyType.allCases) { st in
                                let active = strategy == st
                                Button {
                                    RadarHaptics.selection()
                                    strategy = st
                                } label: {
                                    Text(st.rawValue).font(.system(size: 11.5, weight: .bold))
                                        .foregroundStyle(active ? theme.onAccent : theme.inkSecondary)
                                        .padding(.horizontal, 11).padding(.vertical, 6.5)
                                        .background(Capsule().fill(active ? theme.accent : theme.cardSecondary))
                                }.buttonStyle(.plain)
                            }
                        }
                    }

                    Text(strategy.ruleDesc).font(.system(size: 11.5)).foregroundStyle(theme.inkSecondary).lineSpacing(2)

                    HStack(spacing: 6) {
                        Text("回测区间").font(.system(size: 11.5, weight: .semibold)).foregroundStyle(theme.inkSecondary)
                        Spacer()
                        ForEach(BacktestHorizon.allCases) { h in
                            let active = horizon == h
                            Button {
                                RadarHaptics.selection()
                                horizon = h
                            } label: {
                                Text(h.title)
                                    .font(.system(size: 11, weight: active ? .bold : .medium))
                                    .foregroundStyle(active ? theme.onAccent : theme.inkSecondary)
                                    .padding(.horizontal, 8.5).padding(.vertical, 5)
                                    .background(Capsule().fill(active ? theme.blue : theme.cardSecondary))
                            }.buttonStyle(.plain)
                        }
                    }

                    HStack(spacing: 12) {
                        Toggle(isOn: $useATRStop) {
                            Text("2.2×ATR 追踪止损").font(.system(size: 12, weight: .semibold)).foregroundStyle(theme.ink)
                        }
                        .tint(theme.accent)

                    }
                    HStack {
                        Text("单边费率").font(.caption)
                        Picker("费率", selection: $feeBps) {
                            Text("免佣").tag(0.0)
                            Text("万1").tag(1.0)
                            Text("万3").tag(3.0)
                            Text("千1").tag(10.0)
                        }
                        .pickerStyle(.menu)
                        .font(.system(size: 12, weight: .bold))
                        Spacer()
                        Text("单边滑点").font(.caption)
                        Picker("滑点", selection: $slipBps) {
                            ForEach([0, 1, 3, 5, 10, 20], id: \.self) { bps in
                                Text("万\(bps)").tag(Double(bps))
                            }
                        }.pickerStyle(.menu)
                    }
                    Text("收盘计算，下一有效日开盘模拟成交。\(isLoadingBars ? "正补充历史，先展示离线结果。" : "")")
                        .font(.caption).foregroundStyle(theme.inkMuted)
                }.radarCard()

                if isLoadingBars && bars.isEmpty {
                    HStack(spacing: 10) {
                        ProgressView().tint(theme.accent)
                        Text("正在加载 \(selectedName) 历史 K 线…")
                            .font(.system(size: 12.5)).foregroundStyle(theme.inkSecondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .radarCard()
                }

                if !isLoadingBars && bars.isEmpty && didInit {
                    Text("暂未获取到该标的历史行情，请检查网络或切换标的。")
                        .font(.footnote).foregroundStyle(theme.inkSecondary).radarCard()
                }
                if !isLoadingBars && !bars.isEmpty && insufficientKey == computeKey {
                    Text("有效交易日不足，无法完成指标预热和回测。请更换标的或策略。")
                        .font(.footnote).foregroundStyle(theme.inkSecondary).radarCard()
                }
                if let res = result {
                    let alpha = res.totalRet - res.benchRet
                    VStack(alignment: .leading, spacing: 11) {
                        HStack(alignment: .top) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("策略净值 vs 买入持有 (Base 100)").font(.system(size: 15, weight: .bold)).foregroundStyle(theme.ink)
                                Text("\(res.dateRangeText) · \(res.totalBars) 交易日 · 历史模拟")
                                    .font(.system(size: 10.5, design: .monospaced)).foregroundStyle(theme.inkMuted)
                            }
                            Spacer()
                            DeltaPill(text: "超额 \(Fmt.signed(alpha, digits: 1, suffix: "pp"))", direction: alpha >= 0 ? 1 : -1)
                        }

                        FluidSegmentedBar(options: [(0, "策略净值曲线"), (1, "价格与买卖信号打点")], selection: $btChartMode)

                        if btChartMode == 0 {
                            Chart {
                                RuleMark(y: .value("100", 100)).lineStyle(StrokeStyle(lineWidth: 0.7, dash: [3, 3])).foregroundStyle(theme.inkMuted.opacity(0.5))
                                ForEach(res.equityCurve) { pt in
                                    LineMark(x: .value("D", pt.date), y: .value("策略", pt.value), series: .value("S", "STRAT"))
                                        .lineStyle(StrokeStyle(lineWidth: 2.3)).foregroundStyle(theme.accent)
                                }
                                ForEach(res.benchCurve) { pt in
                                    LineMark(x: .value("D", pt.date), y: .value("持有", pt.value), series: .value("S", "BENCH"))
                                        .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [4, 3])).foregroundStyle(theme.blue.opacity(0.85))
                                }
                            }
                            .chartXAxis { AxisMarks(values: .automatic(desiredCount: 4)) { _ in AxisValueLabel().font(.system(size: 9.5, design: .monospaced)).foregroundStyle(theme.inkMuted) } }
                            .chartYAxis { AxisMarks(position: .trailing, values: .automatic(desiredCount: 4)) { _ in AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5)).foregroundStyle(theme.hairline); AxisValueLabel().font(.system(size: 9.5, design: .monospaced)).foregroundStyle(theme.inkMuted) } }
                            .frame(height: 215)

                            HStack(spacing: 14) {
                                HStack(spacing: 5) { Circle().fill(theme.accent).frame(width: 7, height: 7); Text("\(strategy.rawValue) (\(Fmt.signed(res.totalRet, digits: 1, suffix: "%")))").font(.system(size: 11, weight: .semibold)).foregroundStyle(theme.inkSecondary) }
                                HStack(spacing: 5) { Circle().fill(theme.blue).frame(width: 7, height: 7); Text("买入持有 (\(Fmt.signed(res.benchRet, digits: 1, suffix: "%")))").font(.system(size: 11, weight: .semibold)).foregroundStyle(theme.inkSecondary) }
                            }
                        } else {
                            Chart {
                                ForEach(res.priceCurve) { pt in
                                    LineMark(x: .value("D", pt.date), y: .value("收盘", pt.value))
                                        .lineStyle(StrokeStyle(lineWidth: 1.7)).foregroundStyle(theme.inkSecondary)
                                }
                                ForEach(res.signalMarkers) { mk in
                                    PointMark(x: .value("D", mk.date), y: .value("价", mk.price))
                                        .symbolSize(34)
                                        .foregroundStyle(mk.isBuy ? theme.upRed : theme.downGreen)
                                }
                            }
                            .chartXAxis { AxisMarks(values: .automatic(desiredCount: 4)) { _ in AxisValueLabel().font(.system(size: 9.5, design: .monospaced)).foregroundStyle(theme.inkMuted) } }
                            .chartYAxis { AxisMarks(position: .trailing, values: .automatic(desiredCount: 4)) { _ in AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5)).foregroundStyle(theme.hairline); AxisValueLabel().font(.system(size: 9.5, design: .monospaced)).foregroundStyle(theme.inkMuted) } }
                            .frame(height: 215)

                            HStack(spacing: 14) {
                                HStack(spacing: 5) { Circle().fill(theme.upRed).frame(width: 7, height: 7); Text("触发买入 (\(res.signalMarkers.filter(\.isBuy).count)次)").font(.system(size: 11, weight: .semibold)).foregroundStyle(theme.inkSecondary) }
                                HStack(spacing: 5) { Circle().fill(theme.downGreen).frame(width: 7, height: 7); Text("触发卖出 (\(res.signalMarkers.filter { !$0.isBuy }.count)次)").font(.system(size: 11, weight: .semibold)).foregroundStyle(theme.inkSecondary) }
                            }
                        }
                    }.radarCard(highlight: true)

                    // Walk-Forward 样本内 (70%) vs 样本外 (30%) 过拟合检验条
                    if let isR = res.inSampleRet, let oosR = res.outOfSampleRet {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Label("固定策略 · 前后段对照", systemImage: "checkmark.seal.fill")
                                    .font(.system(size: 13.5, weight: .bold)).foregroundStyle(theme.ink)
                                Spacer()
                                let robust = (res.outOfSampleSharpe ?? -9) >= 0.3 && oosR > 0
                                Text(robust ? "后段为正" : "留意后段风险")
                                    .font(.system(size: 10, weight: .bold))
                                    .foregroundStyle(robust ? theme.rawGreen : theme.orange)
                                    .padding(.horizontal, 7).padding(.vertical, 2.5)
                                    .background(Capsule().fill((robust ? theme.rawGreen : theme.orange).opacity(0.14)))
                            }
                            HStack(spacing: 8) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("前 70% 样本内").font(.system(size: 10)).foregroundStyle(theme.inkMuted)
                                    Text("\(Fmt.signed(isR, digits: 1, suffix: "%")) · 夏普 \(Fmt.num(res.inSampleSharpe, digits: 2))")
                                        .font(.system(size: 12, weight: .bold, design: .monospaced)).foregroundStyle(theme.ink)
                                }.frame(maxWidth: .infinity, alignment: .leading).padding(9).liquidGlassInset(cornerRadius: 10)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("后 30% 样本外").font(.system(size: 10)).foregroundStyle(theme.inkMuted)
                                    Text("\(Fmt.signed(oosR, digits: 1, suffix: "%")) · 夏普 \(Fmt.num(res.outOfSampleSharpe, digits: 2))")
                                        .font(.system(size: 12, weight: .bold, design: .monospaced))
                                        .foregroundStyle(oosR >= 0 ? theme.upRed : theme.downGreen)
                                }.frame(maxWidth: .infinity, alignment: .leading).padding(9).liquidGlassInset(cornerRadius: 10)
                            }
                        }.radarCard(padding: 13)
                    }

                    BacktestRobustness(result: res)

                    // 明日信号状态与机构风控指标条
                    HStack(spacing: 8) {
                        let sigCol: Color = res.nextDaySignal == "触发买入" ? theme.upRed : (res.nextDaySignal == "触发卖出" ? theme.downGreen : (res.nextDaySignal == "多头持有" ? theme.accent : theme.inkMuted))
                        VStack(alignment: .leading, spacing: 2) {
                            Text("最新信号").font(.system(size: 9.5)).foregroundStyle(theme.inkMuted)
                            Text(res.nextDaySignal).font(.system(size: 12.5, weight: .heavy)).foregroundStyle(sigCol)
                        }.frame(maxWidth: .infinity, alignment: .leading).padding(9).liquidGlassInset(cornerRadius: 10)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("盈亏比 Payoff").font(.system(size: 9.5)).foregroundStyle(theme.inkMuted)
                            Text(Fmt.num(res.payoffRatio, digits: 2)).font(.system(size: 12.5, weight: .bold, design: .monospaced)).foregroundStyle(theme.ink)
                        }.frame(maxWidth: .infinity, alignment: .leading).padding(9).liquidGlassInset(cornerRadius: 10)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("最长水下").font(.system(size: 9.5)).foregroundStyle(theme.inkMuted)
                            Text("\(res.maxDrawdownDays) 日").font(.system(size: 12.5, weight: .bold, design: .monospaced)).foregroundStyle(theme.orange)
                        }.frame(maxWidth: .infinity, alignment: .leading).padding(9).liquidGlassInset(cornerRadius: 10)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("半凯利仓位").font(.system(size: 9.5)).foregroundStyle(theme.inkMuted)
                            Text(res.kellyPct.map { "\(Int($0.rounded()))%" } ?? "—").font(.system(size: 12.5, weight: .bold, design: .monospaced)).foregroundStyle(theme.blue)
                        }.frame(maxWidth: .infinity, alignment: .leading).padding(9).liquidGlassInset(cornerRadius: 10)
                    }

                    // 全 11 大机构策略一键 PK 排行榜
                    if !comparisonRows.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            Button {
                                withAnimation(RadarMotion.snappy) { showArena.toggle() }
                            } label: {
                                HStack {
                                    Label("11 策略 · 风险与成本对照", systemImage: "trophy.fill")
                                        .font(.system(size: 13.5, weight: .bold)).foregroundStyle(theme.ink)
                                    Spacer()
                                    Image(systemName: showArena ? "chevron.up" : "chevron.down").font(.system(size: 11, weight: .bold)).foregroundStyle(theme.accent)
                                }
                            }.buttonStyle(.plain)

                            if showArena {
                                Text("排序综合夏普、回撤、超额和后段表现，对高滑点损耗及少于 6 笔的样本扣分。后段参与排名，不构成独立验证。")
                                    .font(.caption).foregroundStyle(theme.inkSecondary)
                                ForEach(Array(comparisonRows.enumerated()), id: \.element.id) { idx, row in
                                    let active = row.strategy == strategy
                                    Button {
                                        RadarHaptics.selection()
                                        strategy = row.strategy
                                    } label: {
                                        HStack(spacing: 8) {
                                            Text("\(idx + 1)")
                                                .font(.system(size: 10.5, weight: .heavy, design: .monospaced))
                                                .foregroundStyle(idx < 3 ? theme.onAccent : theme.inkMuted)
                                                .frame(width: 20, height: 20)
                                                .background(Circle().fill(idx == 0 ? theme.accent : (idx < 3 ? theme.blue : theme.cardSecondary)))
                                            VStack(alignment: .leading, spacing: 1.5) {
                                                Text(row.strategy.rawValue)
                                                    .font(.system(size: 12.5, weight: active ? .heavy : .bold))
                                                    .foregroundStyle(active ? theme.accent : theme.ink)
                                                Text("后段 \(Fmt.signed(row.holdout, digits: 1, suffix: "%")) · 高滑点 \(Fmt.signed(row.stressed, digits: 1, suffix: "%"))")
                                                    .font(.caption2.monospacedDigit()).foregroundStyle(theme.inkSecondary)
                                                Text("夏普 \(Fmt.num(row.sharpe, digits: 2)) · 回撤 \(Fmt.num(row.maxDd, digits: 1))% · \(row.closedCount)笔")
                                                    .font(.system(size: 10, design: .monospaced)).foregroundStyle(theme.inkMuted)
                                            }
                                            Spacer()
                                            VStack(alignment: .trailing, spacing: 1.5) {
                                                Text(Fmt.signed(row.totalRet, digits: 1, suffix: "%"))
                                                    .font(.system(size: 12, weight: .bold, design: .monospaced))
                                                    .foregroundStyle(row.totalRet >= 0 ? theme.upRed : theme.downGreen)
                                                Text(row.nextDaySignal)
                                                    .font(.system(size: 9.5, weight: .semibold)).foregroundStyle(theme.inkSecondary)
                                            }
                                        }
                                        .padding(.horizontal, 9).padding(.vertical, 7)
                                        .background(RoundedRectangle(cornerRadius: 10).fill(active ? theme.accent.opacity(0.14) : theme.cardSecondary.opacity(0.55)))
                                    }.buttonStyle(.plain)
                                }
                            }
                        }.radarCard(padding: 13)
                    }

                    // 月度收益热力矩阵（Tearsheet）
                    if !res.monthlyReturns.isEmpty {
                        monthlyHeatmapCard(res.monthlyReturns)
                    }

                    // 水下动态回撤曲线
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("策略动态回撤水下曲线 (Underwater Drawdown)").font(.system(size: 13.5, weight: .bold)).foregroundStyle(theme.ink)
                            Spacer()
                            Text("最大回撤 \(Fmt.num(res.maxDd, digits: 1))%").font(.system(size: 11, weight: .bold, design: .monospaced)).foregroundStyle(theme.downGreen)
                        }
                        Chart {
                            RuleMark(y: .value("0", 0)).foregroundStyle(theme.hairline)
                            ForEach(res.drawdownCurve) { pt in
                                AreaMark(x: .value("D", pt.date), yStart: .value("Top", 0), yEnd: .value("DD", pt.value))
                                    .foregroundStyle(theme.downGreen.opacity(0.24))
                                LineMark(x: .value("D", pt.date), y: .value("DD", pt.value))
                                    .lineStyle(StrokeStyle(lineWidth: 1.4)).foregroundStyle(theme.downGreen)
                            }
                        }
                        .chartXAxis { AxisMarks(values: .automatic(desiredCount: 4)) { _ in AxisValueLabel().font(.system(size: 9, design: .monospaced)).foregroundStyle(theme.inkMuted) } }
                        .chartYAxis { AxisMarks(position: .trailing, values: .automatic(desiredCount: 3)) { _ in AxisValueLabel().font(.system(size: 9, design: .monospaced)).foregroundStyle(theme.inkMuted) } }
                        .frame(height: 110)
                    }.radarCard(padding: 13)

                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 9), GridItem(.flexible(), spacing: 9), GridItem(.flexible(), spacing: 9)], spacing: 9) {
                        StatTile(title: "策略总收益", value: Fmt.signed(res.totalRet, digits: 1), suffix: "%")
                        StatTile(title: "年化 CAGR", value: Fmt.signed(res.cagr, digits: 1, suffix: "%"), suffix: "")
                        StatTile(title: "最大回撤", value: Fmt.num(res.maxDd, digits: 1), suffix: "%")
                        StatTile(title: "夏普 Sharpe", value: Fmt.num(res.sharpe, digits: 2), suffix: "")
                        StatTile(title: "索提诺 Sortino", value: Fmt.num(res.sortino, digits: 2), suffix: "")
                        StatTile(title: "卡玛 Calmar", value: Fmt.num(res.calmar, digits: 2), suffix: "")
                        StatTile(title: "平仓胜率", value: res.closedCount > 0 ? Fmt.num(res.winRate, digits: 0) + "%" : "—", suffix: "")
                        StatTile(title: "盈利因子", value: Fmt.num(res.profitFactor, digits: 2), suffix: "")
                        StatTile(title: "完整平仓", value: "\(res.closedCount)", suffix: "笔")
                    }

                    // 按开仓周期合并分批卖出
                    VStack(alignment: .leading, spacing: 8) {
                        Text("模拟交易明细（最近 \(min(res.trades.count, 40)) 笔）").font(.system(size: 15, weight: .bold)).foregroundStyle(theme.ink)
                        ForEach(Array(res.trades.prefix(40))) { tr in
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    HStack(spacing: 6) {
                                        Text("\(tr.buyDate) → \(tr.sellDate)").font(.system(size: 12, weight: .bold, design: .monospaced)).foregroundStyle(theme.ink)
                                        Text(tr.exitReason)
                                            .font(.system(size: 9.5, weight: .semibold))
                                            .foregroundStyle(tr.exitReason.contains("ATR") ? theme.orange : theme.inkMuted)
                                            .padding(.horizontal, 5).padding(.vertical, 1.5)
                                            .background(Capsule().fill(theme.cardSecondary))
                                    }
                                    Text("买 \(Fmt.num(tr.buyPrice, digits: 2)) · \(tr.sellDate == "持仓中" ? "现" : "卖均") \(Fmt.num(tr.sellPrice, digits: 2)) · 持有 \(tr.holdingDays)日")
                                        .font(.system(size: 10.5, design: .monospaced)).foregroundStyle(theme.inkMuted)
                                }
                                Spacer()
                                DeltaPill(text: Fmt.signed(tr.returnPct, digits: 1, suffix: "%"), direction: tr.returnPct >= 0 ? 1 : -1)
                            }.padding(.vertical, 4)
                            Divider().overlay(theme.hairline)
                        }
                    }.radarCard()
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 10)
            .padding(.bottom, hidesDock ? 36 : 98)
        }
        .background(AmbientCanvasBackground())
        .navigationTitle("量化策略回测工坊")
        .navigationBarTitleDisplayMode(.large)
        .hidesFloatingDock(hidesDock)
        .marketTask(id: selectedSymbol) {
            if !didInit {
                didInit = true
                selectedName = initialName
                if selectedSymbol != initialSymbol {
                    selectedSymbol = initialSymbol
                    return
                }
            }
            if !usedPreload && selectedSymbol == initialSymbol && !preloadedBars.isEmpty {
                usedPreload = true
                bars = preloadedBars
                isLoadingBars = false
                return
            }
            await loadFullHistory(for: selectedSymbol)
        }
        .marketTask(id: computeKey) {
            insufficientKey = nil
            let requestedKey = computeKey
            let comparisonKey = arenaKey
            let savedArena = comparisonKey == lastArenaKey ? comparisonRows : []
            let curBars = bars
            let curStrat = strategy
            let curHor = horizon
            let curFee = feeBps / 10000.0
            let curSlip = slipBps / 10000
            let curStop = useATRStop
            guard !curBars.isEmpty else { result = nil; return }
            result = nil
            try? await Task.sleep(nanoseconds: 90_000_000)
            guard !Task.isCancelled else { return }
            let computed = await Task.detached(priority: .userInitiated) { () -> (StrategyBacktestResult?, [StrategyComparisonRow]) in
                let single = BacktestEngine.runBacktest(
                    bars: curBars,
                    strategy: curStrat,
                    horizon: curHor,
                    feeRate: curFee,
                    useATRStop: curStop,
                    slippage: curSlip
                )
                if !savedArena.isEmpty { return (single, savedArena) }
                let arena = BacktestEngine.compareAllStrategies(
                    bars: curBars,
                    horizon: curHor,
                    feeRate: curFee,
                    useATRStop: curStop,
                    slippage: curSlip
                )
                return (single, arena)
            }.value
            await MainActor.run {
                guard !Task.isCancelled, computeKey == requestedKey else { return }
                if computed.0 == nil { insufficientKey = requestedKey }
                self.result = computed.0
                self.comparisonRows = computed.1
                self.lastArenaKey = comparisonKey
            }
        }
        .sheet(isPresented: $showPicker) {
            BacktestAssetPickerSheet(onSelect: { sym, name in
                if selectedSymbol != sym {
                    bars = []
                    result = nil
                    selectedSymbol = sym
                }
                selectedName = name
                showPicker = false
            })
            .environmentObject(store)
            .environment(\.radarTheme, theme)
            .preferredColorScheme(theme.colorScheme)
            .presentationDetents([.large])
            .presentationDragIndicator(.visible)
            .liquidGlassSheetBackdrop()
        }
    }

    @ViewBuilder
    private func monthlyHeatmapCard(_ cells: [BacktestMonthlyReturn]) -> some View {
        let byYear = Dictionary(grouping: cells, by: \.year)
        let years = byYear.keys.sorted(by: >).prefix(6)
        let monthLabels = ["1", "2", "3", "4", "5", "6", "7", "8", "9", "10", "11", "12"]
        let posMonths = cells.filter { $0.retPct > 0 }.count
        let winPct = cells.isEmpty ? 0.0 : Double(posMonths) / Double(cells.count) * 100.0

        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("月度收益热力矩阵 (Tearsheet)", systemImage: "calendar")
                    .font(.system(size: 13.5, weight: .bold)).foregroundStyle(theme.ink)
                Spacer()
                Text("月胜率 \(Fmt.num(winPct, digits: 0))% (\(posMonths)/\(cells.count))")
                    .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(winPct >= 50 ? theme.upRed : theme.downGreen)
            }

            HStack(spacing: 2) {
                Text("年份")
                    .font(.system(size: 9, weight: .bold, design: .monospaced))
                    .foregroundStyle(theme.inkMuted)
                    .frame(width: 34, alignment: .leading)
                ForEach(monthLabels, id: \.self) { m in
                    Text(m)
                        .font(.system(size: 8.5, weight: .semibold, design: .monospaced))
                        .foregroundStyle(theme.inkMuted)
                        .frame(maxWidth: .infinity)
                }
                Text("年化")
                    .font(.system(size: 8.5, weight: .bold))
                    .foregroundStyle(theme.inkMuted)
                    .frame(width: 36, alignment: .trailing)
            }

            ForEach(Array(years), id: \.self) { yr in
                let rowItems = byYear[yr] ?? []
                let map = Dictionary(rowItems.map { ($0.month, $0.retPct) }, uniquingKeysWith: { _, new in new })
                let annualMult = rowItems.reduce(1.0) { $0 * (1.0 + $1.retPct / 100.0) }
                let annualRet = (annualMult - 1.0) * 100.0

                HStack(spacing: 2) {
                    Text(String(yr))
                        .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                        .foregroundStyle(theme.inkSecondary)
                        .frame(width: 34, alignment: .leading)
                    ForEach(1...12, id: \.self) { m in
                        if let r = map[m] {
                            let mag = min(1.0, abs(r) / 12.0)
                            let baseCol: Color = r > 0.05 ? theme.upRed : (r < -0.05 ? theme.downGreen : theme.inkMuted)
                            let bgCol: Color = abs(r) <= 0.05 ? theme.cardSecondary.opacity(0.6) : baseCol.opacity(theme.isDark ? (0.14 + mag * 0.42) : (0.10 + mag * 0.30))
                            Text(r == 0 ? "0" : String(format: "%+.0f", r))
                                .font(.system(size: 8, weight: .bold, design: .monospaced))
                                .foregroundStyle(abs(r) <= 0.05 ? theme.inkMuted : theme.ink)
                                .lineLimit(1)
                                .minimumScaleFactor(0.65)
                                .frame(maxWidth: .infinity)
                                .frame(height: 20)
                                .background(RoundedRectangle(cornerRadius: 4, style: .continuous).fill(bgCol))
                        } else {
                            RoundedRectangle(cornerRadius: 4, style: .continuous)
                                .fill(theme.cardSecondary.opacity(0.28))
                                .frame(maxWidth: .infinity)
                                .frame(height: 20)
                        }
                    }
                    Text(Fmt.signed(annualRet, digits: 0, suffix: "%"))
                        .font(.system(size: 9, weight: .heavy, design: .monospaced))
                        .foregroundStyle(annualRet >= 0 ? theme.upRed : theme.downGreen)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .frame(width: 36, alignment: .trailing)
                }
            }
        }
        .radarCard(padding: 13)
    }
}

private struct BacktestRobustness: View {
    @Environment(\.radarTheme) private var theme
    let result: StrategyBacktestResult

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("策略稳定性").font(.headline)
            if result.closedCount < 30 {
                Label("仅 \(result.closedCount) 笔完整平仓，胜率与盈利因子容易受个别交易影响。", systemImage: "exclamationmark.triangle")
                    .font(.caption).foregroundStyle(theme.orange)
            }
            row("加压后总收益 · 单边滑点万\(Fmt.num(result.stressBps, digits: 0))",
                Fmt.signed(result.stressReturn, digits: 2, suffix: "%"))
            row("最近 \(result.recentDays) 日超额", Fmt.signed(result.recentExcess, digits: 1, suffix: " 个百分点"))
            row("每 63 日跑赢持有", result.blocks > 0 ? "\(result.winningBlocks) / \(result.blocks) 段" : "—")
            row("收盘持仓占比", Fmt.num(result.exposurePct, digits: 1) + "%")
            DisclosureGroup("模拟假设与样本范围") {
                VStack(alignment: .leading, spacing: 6) {
                    Text("起始净值 100。买入持有从首个模拟日开盘计费，双方均按末日收盘估值。分批卖出合并统计，未平仓不计胜率。盈利因子为总盈利除以总亏损绝对值。")
                    Text("后 30% 区间沿用原持仓，少于 20 日不展示。63 日分段不重叠，忽略末尾不足一段的日线。压力滑点取原值两倍和原值加万五中的较大值。")
                    Text("年化按实际日历时间计算，未满一年不展示。夏普与索提诺按 252 日、无风险利率 2% 估算。未模拟涨跌停排队、整手、税费差异与分红再投资。指数仅作模拟，历史复权口径可能有差异。")
                    Text("去重或剔除 \(result.ignored) 根，量为零且无波动时跳过 \(result.skippedFills) 次信号。追踪线只上移，收盘触发后按下一有效日开盘处理。")
                }.font(.caption).foregroundStyle(theme.inkSecondary)
            }.font(.subheadline)
        }.foregroundStyle(theme.ink).radarCard(padding: 14)
    }

    private func row(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label).foregroundStyle(theme.inkSecondary)
            Spacer()
            Text(value).bold().monospacedDigit()
        }.font(.subheadline)
    }
}

private struct BacktestAssetPickerSheet: View {
    @EnvironmentObject private var store: MarketStore
    @Environment(\.radarTheme) private var theme
    @Environment(\.dismiss) private var dismiss
    let onSelect: (_ symbol: String, _ name: String) -> Void

    @State private var query: String = ""
    @FocusState private var focused: Bool

    @State private var hits: [OmniSearchEntry] = []
    @State private var lookingUp = false
    @State private var defaults: [UniverseAssetItem] = []

    @ViewBuilder
    private var defaultAssetList: some View {
        Text("全市场高流动热门标的（支持上方拼音搜全部 8000+ 标的）")
            .font(.system(size: 11.5, weight: .bold)).foregroundStyle(theme.inkMuted)
            .frame(maxWidth: .infinity, alignment: .leading)
        ForEach(defaults) { it in
            Button {
                onSelect(it.symbol, it.name)
            } label: {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(it.name).font(.system(size: 14, weight: .bold)).foregroundStyle(theme.ink)
                        Text("\(it.symbol) · \(it.market)").font(.system(size: 11, design: .monospaced)).foregroundStyle(theme.inkMuted)
                    }
                    Spacer()
                    Image(systemName: "chevron.right").font(.system(size: 11)).foregroundStyle(theme.inkMuted)
                }
                .padding(11)
                .background(RoundedRectangle(cornerRadius: 12).fill(theme.cardSecondary.opacity(0.65)))
            }.buttonStyle(.plain)
        }
    }

    @ViewBuilder
    private var searchResultList: some View {
        if lookingUp {
            ProgressView().padding()
        } else if hits.isEmpty {
            Text("未找到匹配标的，试试拼音首字母如 zjky / hs300 / nvda")
                .font(.system(size: 13)).foregroundStyle(theme.inkMuted).padding(.top, 30)
        } else {
            ForEach(hits) { h in
                Button {
                    onSelect(h.symbol, h.name)
                } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 6) {
                                Text(h.name).font(.system(size: 14, weight: .bold)).foregroundStyle(theme.ink)
                                Text(h.kind.badgeText).font(.system(size: 9.5, weight: .bold)).foregroundStyle(theme.accent)
                                    .padding(.horizontal, 5).padding(.vertical, 1.5)
                                    .background(Capsule().fill(theme.accent.opacity(0.14)))
                            }
                            Text("\(h.code) · \(h.subtitle)").font(.system(size: 11, design: .monospaced)).foregroundStyle(theme.inkMuted).lineLimit(1)
                        }
                        Spacer()
                        Image(systemName: "chevron.right").font(.system(size: 11)).foregroundStyle(theme.inkMuted)
                    }
                    .padding(11)
                    .background(RoundedRectangle(cornerRadius: 12).fill(theme.cardSecondary.opacity(0.65)))
                }.buttonStyle(.plain)
            }
        }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass").foregroundStyle(theme.accent)
                    TextField("搜A股/港美股/ETF/指数或拼音 (如 zjky, gzmt, cyb, nvda)", text: $query)
                        .focused($focused)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    if !query.isEmpty {
                        Button { query = "" } label: {
                            Image(systemName: "xmark.circle.fill").foregroundStyle(theme.inkMuted)
                        }
                    }
                }
                .padding(.horizontal, 12).padding(.vertical, 10)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(theme.cardSecondary))
                .padding(.horizontal, 16).padding(.vertical, 10)

                ScrollView(.vertical, showsIndicators: true) {
                    LazyVStack(spacing: 8) {
                        if query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            defaultAssetList
                        } else {
                            searchResultList
                        }
                    }
                    .padding(.horizontal, 16).padding(.bottom, 24)
                }
            }
            .background(AmbientCanvasBackground())
            .navigationTitle("选择回测标的")
            .marketTask(id: query) {
                let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
                lookingUp = !q.isEmpty
                hits = []
                let found = await PinyinSearchEngine.shared.lookup(q, historical: true)
                guard !Task.isCancelled else { return }
                hits = found
                lookingUp = false
            }
            .marketTask(id: 0) {
                defaults = await Task.detached(priority: .utility) {
                    Array(UniverseDB.shared.queryUniverseAssets(market: "ALL", sortBy: "trend").prefix(40))
                }.value
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("关闭") { dismiss() } }
            }
            .onAppear {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { focused = true }
            }
        }
    }
}
