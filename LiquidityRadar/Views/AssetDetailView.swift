import SwiftUI
import UIKit

struct AssetDetailView: View {
    @EnvironmentObject private var store: MarketStore
    @Environment(\.radarTheme) private var theme

    let dest: AssetDestination
    var defaultRange: TimeRange = .y1
    var isStep: Bool = false

    @State private var showCreateAlert: Bool = false
    @State private var showCompare: Bool = false

    private var series: [TimePoint] {
        store.series(for: dest.id)
    }

    private var accentColor: Color {
        theme.semanticColor(dest.accentHex)
    }

    private var isWatched: Bool {
        store.isWatched(dest.id)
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

    private var defaultComparePeer: String {
        switch dest.id {
        case "gold":      return "realYield"
        case "realYield": return "gold"
        case "btc":       return "nasdaq"
        case "nasdaq":    return "btc"
        case "hs300":     return "margin"
        case "margin":    return "hs300"
        case "copper":    return "gold"
        case "vix":       return "nasdaq"
        default:          return "gold"
        }
    }

    private var shareSummary: String {
        let cur = Fmt.num(series.last?.value, digits: dest.digits)
        let dt = series.last?.dateStr ?? ""
        let pct = series.dayPct.map { Fmt.signed($0, digits: 2, suffix: "%") } ?? ""
        return "【流动性雷达】\(dest.title)：\(cur)\(dest.unit)（\(pct) · \(dt)）\n\(dest.summary)"
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                // 1. 专业看盘主图卡片（支持 MA20 / MA60 / 布林带 / 历史分位 / 全屏 / 动态风险统计）
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text(dest.subtitle)
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(theme.inkMuted)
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
                        height: 255,
                        showIndicators: !isStep,
                        showPeriodStats: true,
                        chartTitle: dest.title
                    )
                }
                .radarCard()

                // 2. 富途/彭博级快捷操作条（加入自选 / 设阈值预警 / 叠加对比）
                HStack(spacing: 10) {
                    quickPillButton(
                        icon: isWatched ? "star.fill" : "star",
                        title: isWatched ? "已在自选" : "加自选",
                        tint: isWatched ? theme.accent : theme.inkSecondary
                    ) {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        store.toggleWatchlist(dest.id)
                    }

                    quickPillButton(
                        icon: "bell.badge.plus",
                        title: "设预警",
                        tint: theme.rawRed
                    ) {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        showCreateAlert = true
                    }

                    quickPillButton(
                        icon: "arrow.left.arrow.right",
                        title: "叠加对比",
                        tint: theme.blue
                    ) {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        showCompare = true
                    }
                }

                // 3. 全历史统计四宫格
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                    StatTile(title: "全历史最高", value: Fmt.num(highVal, digits: dest.digits), suffix: dest.unit)
                    StatTile(title: "全历史最低", value: Fmt.num(lowVal, digits: dest.digits), suffix: dest.unit)
                    StatTile(title: "全历史分位", value: pctRank.map { "\(Fmt.num($0, digits: 1))%" } ?? "—", suffix: "")
                    StatTile(title: "最新日期", value: series.last?.dateStr ?? "—", suffix: "")
                }

                // 4. 机构级大白话信号解读
                if !dest.summary.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 6) {
                            Image(systemName: "text.quote")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(accentColor)
                            Text("机构信号解读")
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

                Text("提示：开启 MA20 / MA60 / 布林带可叠加技术通道；手指左右拖动曲线可逐日追踪并触发触感反馈。")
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
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                HStack(spacing: 12) {
                    Button {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        store.toggleWatchlist(dest.id)
                    } label: {
                        Image(systemName: isWatched ? "star.fill" : "star")
                            .foregroundStyle(isWatched ? theme.accent : theme.inkSecondary)
                    }
                    ShareLink(item: shareSummary) {
                        Image(systemName: "square.and.arrow.up")
                            .foregroundStyle(theme.inkSecondary)
                    }
                }
            }
        }
        .sheet(isPresented: $showCreateAlert) {
            CreateAlertSheet(initialAssetId: dest.id)
                .environmentObject(store)
                .environment(\.radarTheme, theme)
                .preferredColorScheme(theme.colorScheme)
        }
        .sheet(isPresented: $showCompare) {
            CompareLabSheet(initialLhs: dest.id, initialRhs: defaultComparePeer)
                .environmentObject(store)
                .environment(\.radarTheme, theme)
                .preferredColorScheme(theme.colorScheme)
        }
    }

    private func quickPillButton(icon: String, title: String, tint: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(tint)
                Text(title)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(theme.ink)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(theme.card)
                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(theme.hairline, lineWidth: 1))
            )
        }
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

    private var shareText: String {
        "【流动性雷达 · ETF 资金】\(fund.name)（\(fund.code)）最新份额 \(Fmt.num(fund.series.last?.value, digits: 2)) 亿份，近20日变化 \(Fmt.signed(change20d, digits: 2, suffix: "亿份"))。"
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
                        height: 240,
                        showIndicators: true,
                        showPeriodStats: true,
                        chartTitle: fund.name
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
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                ShareLink(item: shareText) {
                    Image(systemName: "square.and.arrow.up")
                }
            }
        }
    }
}

// MARK: - 估值详情页

struct ValuationDetailView: View {
    @EnvironmentObject private var store: MarketStore
    @Environment(\.radarTheme) private var theme

    let item: EvaItem
    @State private var metricTab: Int = 0

    private var peSeries: [TimePoint] { store.data?.eva.peHist[item.code] ?? [] }
    private var pbSeries: [TimePoint] { store.data?.eva.pbHist[item.code] ?? [] }
    private var activeSeries: [TimePoint] { metricTab == 0 ? peSeries : pbSeries }

    private var activeRefs: [ChartRefLine] {
        guard activeSeries.count >= 10 else { return [] }
        var lines: [ChartRefLine] = []
        if let q30 = activeSeries.quantile(0.3) {
            lines.append(ChartRefLine(value: q30, label: "30%低估 \(Fmt.num(q30, digits: 1))", color: theme.rawGreen))
        }
        if let q50 = activeSeries.quantile(0.5) {
            lines.append(ChartRefLine(value: q50, label: "中位 \(Fmt.num(q50, digits: 1))", color: theme.accent))
        }
        if let q70 = activeSeries.quantile(0.7) {
            lines.append(ChartRefLine(value: q70, label: "70%高估 \(Fmt.num(q70, digits: 1))", color: theme.rawRed))
        }
        return lines
    }

    private var shareText: String {
        "【流动性雷达 · 指数估值】\(item.name)（\(item.code)）PE \(Fmt.num(item.pe, digits: 2))（\(Fmt.num(item.pePct, digits: 1))%分位），PB \(Fmt.num(item.pb, digits: 2))，ROE \(Fmt.num(item.roe, digits: 1))%，股息率 \(Fmt.num(item.div, digits: 2))% · \(theme.zoneTitle(item.zone))区间。"
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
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

                if !peSeries.isEmpty || !pbSeries.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            Text("历史估值通道与分位线")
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
                            height: 245,
                            showIndicators: true,
                            showPeriodStats: true,
                            chartTitle: "\(item.name) \(metricTab == 0 ? "PE" : "PB")"
                        )
                    }
                    .radarCard()
                } else {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("实时估值快照")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(theme.ink)
                        Text("当前展示蛋卷实时 PE/PB 分位、ROE 与股息率数据；核心宽基与行业指数（如沪深300、恒生科技、创业板指等 22 只）附带多年历史分位通道曲线。")
                            .font(.system(size: 13))
                            .foregroundStyle(theme.inkSecondary)
                            .lineSpacing(3)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .radarCard()
                }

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
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                ShareLink(item: shareText) {
                    Image(systemName: "square.and.arrow.up")
                }
            }
        }
    }
}
