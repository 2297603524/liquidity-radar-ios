import SwiftUI

struct AssetDetailView: View {
    @EnvironmentObject private var store: MarketStore
    @Environment(\.radarTheme) private var theme

    let dest: AssetDestination
    var defaultRange: TimeRange = .y1
    var isStep: Bool = false

    private var series: [TimePoint] {
        store.series(for: dest.id)
    }

    private var accentColor: Color {
        theme.semanticColor(dest.accentHex)
    }

    private var refLines: [ChartRefLine] {
        if let v = dest.refLine, let lbl = dest.refLabel {
            return [ChartRefLine(value: v, label: lbl, color: theme.inkMuted)]
        }
        return []
    }

    private var highVal: Double? { series.map(\.value).max() }
    private var lowVal: Double? { series.map(\.value).min() }
    private var pctRank: Double? { series.latestPercentile() }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                // 主图表卡片
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(dest.subtitle)
                                .font(.system(size: 12.5, weight: .medium))
                                .foregroundStyle(theme.inkMuted)
                        }
                        Spacer()
                        if let pct = series.dayPct {
                            let dir = pct > 0 ? 1 : (pct < 0 ? -1 : 0)
                            let text = dest.unit == "%"
                                ? "较前日 \(Fmt.signed(series.dayDelta, digits: 2))"
                                : "较前日 \(Fmt.signed(pct, digits: 2, suffix: "%"))"
                            DeltaPill(text: text, direction: dir)
                        }
                    }

                    InteractiveSeriesChart(
                        points: series,
                        accentColor: accentColor,
                        unit: dest.unit,
                        digits: dest.digits,
                        defaultRange: defaultRange,
                        referenceLines: refLines,
                        isStep: isStep,
                        height: 250
                    )
                }
                .radarCard()

                // 核心统计四宫格
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                    StatTile(title: "历史最高", value: Fmt.num(highVal, digits: dest.digits), suffix: dest.unit)
                    StatTile(title: "历史最低", value: Fmt.num(lowVal, digits: dest.digits), suffix: dest.unit)
                    StatTile(title: "历史分位", value: pctRank.map { "\(Fmt.num($0, digits: 1))%" } ?? "—", suffix: "")
                    StatTile(title: "最新日期", value: series.last?.dateStr ?? "—", suffix: "")
                }

                // 机构级大白话解读
                if !dest.summary.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 6) {
                            Image(systemName: "text.quote")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(accentColor)
                            Text("信号解读")
                                .font(.system(size: 14, weight: .bold))
                                .foregroundStyle(theme.ink)
                        }
                        Text(dest.summary)
                            .font(.system(size: 14))
                            .lineSpacing(4)
                            .foregroundStyle(theme.inkSecondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .radarCard()
                }

                Text("手指在曲线上左右滑动可逐日追踪具体数值，并伴随触感反馈。")
                    .font(.system(size: 11.5))
                    .foregroundStyle(theme.inkMuted)
                    .padding(.horizontal, 4)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
        .background(theme.bg.ignoresSafeArea())
        .navigationTitle(dest.title)
        .navigationBarTitleDisplayMode(.large)
    }
}

struct StatTile: View {
    @Environment(\.radarTheme) private var theme
    let title: String
    let value: String
    let suffix: String

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(theme.inkMuted)
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(value)
                    .font(.system(size: 17, weight: .bold, design: .monospaced))
                    .monospacedDigit()
                    .foregroundStyle(theme.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                if !suffix.isEmpty {
                    Text(suffix)
                        .font(.system(size: 11))
                        .foregroundStyle(theme.inkMuted)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .radarCard(padding: 13)
    }
}

// MARK: - ETF 份额详情页

struct EtfDetailView: View {
    @Environment(\.radarTheme) private var theme
    let fund: EtfFund

    private var change20d: Double? {
        guard fund.series.count >= 21, let last = fund.series.last?.value else { return nil }
        let prev = fund.series[fund.series.count - 21].value
        return last - prev
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("\(fund.code) · \(fund.cat)")
                            .font(.system(size: 12.5, weight: .semibold, design: .monospaced))
                            .foregroundStyle(theme.inkMuted)
                        Spacer()
                        if let chg = change20d {
                            DeltaPill(
                                text: "近20日 \(Fmt.signed(chg, digits: 2, suffix: "亿份"))",
                                direction: chg > 0 ? 1 : (chg < 0 ? -1 : 0)
                            )
                        }
                    }

                    InteractiveSeriesChart(
                        points: fund.series,
                        accentColor: theme.blue,
                        unit: "亿份",
                        digits: 2,
                        defaultRange: .y1,
                        height: 240
                    )
                }
                .radarCard()

                LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                    StatTile(title: "最新份额", value: Fmt.num(fund.series.last?.value, digits: 2), suffix: "亿份")
                    StatTile(title: "历史分位", value: fund.series.latestPercentile().map { "\(Fmt.num($0, digits: 1))%" } ?? "—", suffix: "")
                    StatTile(title: "期间最高", value: Fmt.num(fund.series.map(\.value).max(), digits: 2), suffix: "亿份")
                    StatTile(title: "最新日期", value: fund.series.last?.dateStr ?? "—", suffix: "")
                }

                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 6) {
                        Image(systemName: "building.columns")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(theme.blue)
                        Text("机构资金观察")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(theme.ink)
                    }
                    Text("宽基 ETF 份额的持续扩张往往对应保险、汇金与配置型长钱的逆势净申购；当份额在市场回调期逆势走高时，通常构成较强的底部承接信号。")
                        .font(.system(size: 14))
                        .lineSpacing(4)
                        .foregroundStyle(theme.inkSecondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .radarCard()
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
        .background(theme.bg.ignoresSafeArea())
        .navigationTitle(fund.name)
        .navigationBarTitleDisplayMode(.large)
    }
}

// MARK: - 估值详情页

struct ValuationDetailView: View {
    @EnvironmentObject private var store: MarketStore
    @Environment(\.radarTheme) private var theme

    let item: EvaItem
    @State private var metricTab: Int = 0 // 0 = PE, 1 = PB

    private var peSeries: [TimePoint] {
        store.data?.eva.peHist[item.code] ?? []
    }

    private var pbSeries: [TimePoint] {
        store.data?.eva.pbHist[item.code] ?? []
    }

    private var activeSeries: [TimePoint] {
        metricTab == 0 ? peSeries : pbSeries
    }

    private var activeRefs: [ChartRefLine] {
        guard activeSeries.count >= 10 else { return [] }
        var lines: [ChartRefLine] = []
        if let q30 = activeSeries.quantile(0.3) {
            lines.append(ChartRefLine(value: q30, label: "30%低估线 \(Fmt.num(q30, digits: 1))", color: theme.downGreen))
        }
        if let q50 = activeSeries.quantile(0.5) {
            lines.append(ChartRefLine(value: q50, label: "中位数 \(Fmt.num(q50, digits: 1))", color: theme.accent))
        }
        if let q70 = activeSeries.quantile(0.7) {
            lines.append(ChartRefLine(value: q70, label: "70%高估线 \(Fmt.num(q70, digits: 1))", color: theme.upRed))
        }
        return lines
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                // 头部估值状态卡
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text(item.code)
                            .font(.system(size: 13, weight: .semibold, design: .monospaced))
                            .foregroundStyle(theme.inkMuted)
                        Spacer()
                        let zc = theme.zoneColor(item.zone)
                        Text(theme.zoneTitle(item.zone) + "区间")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(zc)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(Capsule().fill(zc.opacity(0.15)))
                    }

                    HStack(spacing: 12) {
                        LiquidityGaugeBar(
                            title: "PE 历史分位",
                            value: item.pePct,
                            tag: "\(Fmt.num(item.pe, digits: 2))x"
                        )
                        LiquidityGaugeBar(
                            title: "PB 历史分位",
                            value: item.pbPct,
                            tag: "\(Fmt.num(item.pb, digits: 2))x"
                        )
                    }
                }
                .radarCard()

                // 历史估值曲线（支持 PE / PB 切换）
                if !peSeries.isEmpty || !pbSeries.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            Text("历史估值走势与分位线")
                                .font(.system(size: 15, weight: .bold))
                                .foregroundStyle(theme.ink)
                            Spacer()
                            Picker("估值维度", selection: $metricTab) {
                                Text("PE").tag(0)
                                Text("PB").tag(1)
                            }
                            .pickerStyle(.segmented)
                            .frame(width: 120)
                        }

                        InteractiveSeriesChart(
                            points: activeSeries,
                            accentColor: metricTab == 0 ? theme.accent : theme.blue,
                            unit: "x",
                            digits: 2,
                            defaultRange: .y5,
                            referenceLines: activeRefs,
                            height: 240
                        )
                    }
                    .radarCard()
                } else {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("当前实时快照")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(theme.ink)
                        Text("该指数展示蛋卷实时 PE/PB 分位、ROE 与股息率数据；核心宽基与行业指数（如沪深300、恒生科技、创业板指等 22 只）附带完整多年 PE/PB 历史分位曲线。")
                            .font(.system(size: 13))
                            .foregroundStyle(theme.inkSecondary)
                            .lineSpacing(3)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .radarCard()
                }

                // 核心财务与股息指标
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                    StatTile(title: "市盈率 PE-TTM", value: Fmt.num(item.pe, digits: 2), suffix: "倍")
                    StatTile(title: "市净率 PB", value: Fmt.num(item.pb, digits: 2), suffix: "倍")
                    StatTile(title: "净资产收益率 ROE", value: Fmt.num(item.roe, digits: 2), suffix: "%")
                    StatTile(title: "股息率 Dividend", value: Fmt.num(item.div, digits: 2), suffix: "%")
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
        .background(theme.bg.ignoresSafeArea())
        .navigationTitle(item.name)
        .navigationBarTitleDisplayMode(.large)
    }
}
