import SwiftUI
import UIKit

struct OverviewView: View {
    @EnvironmentObject private var store: MarketStore
    @Environment(\.radarTheme) private var theme
    @Binding var activeSheet: ActiveProSheet?

    var body: some View {
        NavigationStack {
            Group {
                if let d = store.data {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 15) {
                            // 1. 彭博级全球交易时段状态条
                            marketSessionsStrip

                            // 2. 富途/彭博级横向行情脉冲带（Ticker Tape）
                            liveTickerStrip(d)

                            // 3. 旗舰宏观体制 Hero 卡 + 环形 GLI/CLI 仪表盘 + 四大终端快入口
                            regimeHeroCard(d)

                            // 4. 我的自选置顶速览条
                            watchlistQuickStrip

                            // 5. 六大核心信号 Bento 网格
                            bentoSignalsSection(d)

                            // 6. 全球主要股指行情
                            globalMarketsCard(d)

                            // 7. 估值洼地 Top 6
                            undervaluedSpotlightCard(d)
                        }
                        .padding(.horizontal, 16)
                        .padding(.top, 4)
                        .padding(.bottom, 26)
                    }
                    .refreshable {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        await store.refreshAll()
                    }
                } else {
                    ProgressView("正在加载旗舰金融终端…")
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .background(theme.bg.ignoresSafeArea())
            .navigationTitle("流动性雷达")
            .navigationBarTitleDisplayMode(.large)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    RadarToolbarControls(activeSheet: $activeSheet)
                }
            }
        }
    }

    // MARK: - 1. 全球市场交易时段状态条

    private var marketSessionsStrip: some View {
        let sessions = MarketSessionStatus.currentSessions()
        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(sessions) { s in
                    HStack(spacing: 5) {
                        Circle()
                            .fill(s.isOpen ? theme.rawGreen : theme.inkMuted.opacity(0.45))
                            .frame(width: 6.5, height: 6.5)
                        Text(s.name)
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(theme.ink)
                        Text(s.statusText)
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(s.isOpen ? theme.rawGreen : theme.inkMuted)
                    }
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4.5)
                    .background(
                        Capsule()
                            .fill(theme.card)
                            .overlay(Capsule().strokeBorder(theme.hairline, lineWidth: 0.8))
                    )
                }

                Spacer(minLength: 4)

                Text(store.lastSyncText)
                    .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                    .foregroundStyle(theme.inkMuted)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4.5)
                    .background(Capsule().fill(theme.cardSecondary.opacity(0.75)))
            }
        }
    }

    // MARK: - 2. 富途/彭博横向 Ticker 滚动条

    @ViewBuilder
    private func liveTickerStrip(_ d: BaselinePayload) -> some View {
        let tickerIds = ["gold", "btc", "nasdaq", "hs300", "vix", "realYield", "copper", "margin"]
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(tickerIds, id: \.self) { id in
                    if let asset = store.asset(for: id) {
                        let s = store.series(for: id)
                        let pct = s.dayPct
                        let dir = (pct ?? 0) > 0 ? 1 : ((pct ?? 0) < 0 ? -1 : 0)
                        let fg = dir > 0 ? theme.upRed : (dir < 0 ? theme.downGreen : theme.inkMuted)

                        NavigationLink {
                            AssetDetailView(dest: asset)
                        } label: {
                            HStack(spacing: 6) {
                                Text(asset.title.replacingOccurrences(of: "COMEX ", with: "").replacingOccurrences(of: "指数", with: ""))
                                    .font(.system(size: 11.5, weight: .bold))
                                    .foregroundStyle(theme.ink)
                                Text(Fmt.num(s.last?.value, digits: asset.digits == 0 ? 0 : 1))
                                    .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                                    .monospacedDigit()
                                    .foregroundStyle(theme.inkSecondary)
                                Text(asset.unit == "%" ? Fmt.signed(s.dayDelta, digits: 2) : (pct.map { Fmt.signed($0, digits: 1, suffix: "%") } ?? "—"))
                                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                                    .foregroundStyle(fg)
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .fill(theme.card)
                                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(fg.opacity(0.25), lineWidth: 0.9))
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    // MARK: - 3. 宏观体制 Hero 卡片 + 环形仪表盘 + 四大旗舰工具入口

    private func regimeInfo(_ d: BaselinePayload) -> (badge: String, headline: String, note: String, color: Color) {
        let gli = d.gli.last?.value ?? 50
        let cli = d.cli.last?.value ?? 50
        let tips = d.realYield.series.last?.value ?? 2.0
        let vix = d.vix.series.last?.value ?? 18.0

        if gli < 35 && cli >= 50 {
            return (
                "外紧内稳 · 结构分化",
                "美元资金偏紧，国内杠杆与流动性具韧性",
                "美国 10Y 实际利率维持 \(Fmt.num(tips, digits: 2))% 高位压制全球估值，但国内 CLI 位于 \(Fmt.num(cli, digits: 1))，VIX \(Fmt.num(vix, digits: 1)) 情绪平稳，资金偏向低估红利与黄金避险。",
                theme.accent
            )
        } else if gli >= 55 && cli >= 55 {
            return (
                "全球共振宽松",
                "海内外流动性双扩张，风险资产顺风",
                "GLI \(Fmt.num(gli, digits: 1)) 与 CLI \(Fmt.num(cli, digits: 1)) 同步走强，风险偏好提升，成长与顺周期弹性占优。",
                theme.rawRed
            )
        } else if vix >= 25 || (gli < 35 && cli < 40) {
            return (
                "避险防御区间",
                "波动率抬升叠加流动性偏紧，严控回撤",
                "VIX 报 \(Fmt.num(vix, digits: 1))，全球资金成本高企，建议重点配置黄金、现金及高股息低波方向。",
                theme.rawGreen
            )
        } else {
            return (
                "震荡均衡期",
                "多空信号交织，聚焦估值性价比与结构轮动",
                "当前 GLI \(Fmt.num(gli, digits: 1))、CLI \(Fmt.num(cli, digits: 1))、10Y 实际利率 \(Fmt.num(tips, digits: 2))%，宜以低估值分位作为核心锚点。",
                theme.blue
            )
        }
    }

    @ViewBuilder
    private func regimeHeroCard(_ d: BaselinePayload) -> some View {
        let info = regimeInfo(d)
        let gliVal = d.gli.last?.value ?? 50
        let cliVal = d.cli.last?.value ?? 50

        VStack(alignment: .leading, spacing: 14) {
            HStack {
                HStack(spacing: 6) {
                    Circle().fill(info.color).frame(width: 8, height: 8)
                    Text(info.badge)
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(info.color)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(Capsule().fill(info.color.opacity(0.14)))

                Spacer()

                Button {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    activeSheet = .brief
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "doc.text.magnifyingglass")
                        Text("机构晨报")
                    }
                    .font(.system(size: 11.5, weight: .bold))
                    .foregroundStyle(theme.accent)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4.5)
                    .background(Capsule().fill(theme.accent.opacity(0.14)))
                }
            }

            VStack(alignment: .leading, spacing: 5) {
                Text(info.headline)
                    .font(.system(size: 17.5, weight: .bold))
                    .foregroundStyle(theme.ink)
                Text(info.note)
                    .font(.system(size: 13))
                    .lineSpacing(3.5)
                    .foregroundStyle(theme.inkSecondary)
            }

            // Apple Watch × 彭博双环形仪表盘
            HStack(spacing: 11) {
                if let gliAsset = store.asset(for: "gli") {
                    NavigationLink {
                        AssetDetailView(dest: gliAsset, defaultRange: .all)
                    } label: {
                        RadialLiquidityGauge(
                            title: "GLI 全球流动性",
                            value: gliVal,
                            tag: gliVal >= 60 ? "宽松" : (gliVal <= 35 ? "偏紧" : "中性")
                        )
                    }
                    .buttonStyle(.plain)
                }

                if let cliAsset = store.asset(for: "cli") {
                    NavigationLink {
                        AssetDetailView(dest: cliAsset, defaultRange: .all)
                    } label: {
                        RadialLiquidityGauge(
                            title: "CLI 中国流动性",
                            value: cliVal,
                            tag: cliVal >= 60 ? "充裕" : (cliVal <= 35 ? "偏紧" : "稳健")
                        )
                    }
                    .buttonStyle(.plain)
                }
            }

            // 彭博/富途四大专业功能快捷栏
            HStack(spacing: 8) {
                terminalQuickAction(icon: "doc.plaintext.fill", title: "每日晨报", color: theme.accent) { activeSheet = .brief }
                terminalQuickAction(icon: "arrow.left.arrow.right", title: "叠加对比", color: theme.blue) { activeSheet = .compare }
                terminalQuickAction(icon: "bell.badge.fill", title: "阈值预警", color: theme.rawRed) { activeSheet = .alerts }
                terminalQuickAction(icon: "magnifyingglass", title: "全库秒搜", color: theme.teal) { activeSheet = .search }
            }
        }
        .radarCard()
    }

    private func terminalQuickAction(icon: String, title: String, color: Color, action: @escaping () -> Void) -> some View {
        Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            action()
        } label: {
            VStack(spacing: 5) {
                Image(systemName: icon)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(color)
                Text(title)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(theme.inkSecondary)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8.5)
            .background(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(theme.cardSecondary.opacity(0.85))
            )
        }
    }

    // MARK: - 4. 我的自选横向速览

    @ViewBuilder
    private var watchlistQuickStrip: some View {
        let watched = store.watchlistIds.compactMap { store.asset(for: $0) }
        if !watched.isEmpty {
            VStack(alignment: .leading, spacing: 9) {
                SectionHeaderRow(title: "我的自选", trailing: "共 \(watched.count) 项 · 星标同步")
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ForEach(watched) { asset in
                            let s = store.series(for: asset.id)
                            let pct = s.dayPct
                            let dir = (pct ?? 0) > 0 ? 1 : ((pct ?? 0) < 0 ? -1 : 0)
                            let col = theme.semanticColor(asset.accentHex)

                            NavigationLink {
                                AssetDetailView(dest: asset)
                            } label: {
                                VStack(alignment: .leading, spacing: 6) {
                                    HStack(spacing: 4) {
                                        Image(systemName: "star.fill")
                                            .font(.system(size: 9))
                                            .foregroundStyle(theme.accent)
                                        Text(asset.title)
                                            .font(.system(size: 12, weight: .bold))
                                            .foregroundStyle(theme.ink)
                                            .lineLimit(1)
                                    }
                                    Text(Fmt.num(s.last?.value, digits: asset.digits) + asset.unit)
                                        .font(.system(size: 16, weight: .bold, design: .monospaced))
                                        .monospacedDigit()
                                        .foregroundStyle(theme.ink)
                                    SparklineChart(points: s, color: col)
                                        .frame(height: 22)
                                    DeltaPill(
                                        text: asset.unit == "%"
                                            ? Fmt.signed(s.dayDelta, digits: 2)
                                            : (pct.map { Fmt.signed($0, digits: 2, suffix: "%") } ?? "—"),
                                        direction: dir
                                    )
                                }
                                .frame(width: 128, alignment: .leading)
                                .radarCard(padding: 11)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
    }

    // MARK: - 5. 六大核心信号 Bento 网格

    @ViewBuilder
    private func bentoSignalsSection(_ d: BaselinePayload) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeaderRow(title: "核心资金信号", trailing: "点入查看 MA/布林/对比")

            let cols = [GridItem(.flexible(), spacing: 11), GridItem(.flexible(), spacing: 11)]
            LazyVGrid(columns: cols, spacing: 11) {
                if let a = store.asset(for: "margin") {
                    bentoTile(
                        dest: a, series: d.margin.financing,
                        valueStr: Fmt.num(d.margin.financing.last?.value, digits: 0), unit: "亿",
                        deltaText: d.margin.net.last.map { "净买 \(Fmt.signed($0.value, digits: 1))亿" } ?? "—",
                        dir: (d.margin.net.last?.value ?? 0) >= 0 ? 1 : -1, color: theme.rawRed
                    )
                }
                if let a = store.asset(for: "realYield") {
                    bentoTile(
                        dest: a, series: d.realYield.series,
                        valueStr: Fmt.num(d.realYield.series.last?.value, digits: 2), unit: "%",
                        deltaText: d.realYield.series.dayDelta.map { Fmt.signed($0, digits: 2) + " pct" } ?? "—",
                        dir: (d.realYield.series.dayDelta ?? 0) >= 0 ? 1 : -1, color: theme.blue
                    )
                }
                if let a = store.asset(for: "vix") {
                    bentoTile(
                        dest: a, series: d.vix.series,
                        valueStr: Fmt.num(d.vix.series.last?.value, digits: 2), unit: "",
                        deltaText: d.vix.series.dayPct.map { Fmt.signed($0, digits: 1, suffix: "%") } ?? "—",
                        dir: (d.vix.series.dayDelta ?? 0) >= 0 ? 1 : -1, color: theme.purple
                    )
                }
                if let a = store.asset(for: "gold") {
                    bentoTile(
                        dest: a, series: d.goldPrice.series,
                        valueStr: Fmt.num(d.goldPrice.series.last?.value, digits: 0), unit: "$",
                        deltaText: d.goldPrice.series.dayPct.map { Fmt.signed($0, digits: 2, suffix: "%") } ?? "—",
                        dir: (d.goldPrice.series.dayDelta ?? 0) >= 0 ? 1 : -1, color: theme.accent
                    )
                }
                if let a = store.asset(for: "copper") {
                    bentoTile(
                        dest: a, series: d.copperPrice.series,
                        valueStr: Fmt.num(d.copperPrice.series.last?.value, digits: 0), unit: "$/t",
                        deltaText: d.copperPrice.series.dayPct.map { Fmt.signed($0, digits: 2, suffix: "%") } ?? "—",
                        dir: (d.copperPrice.series.dayDelta ?? 0) >= 0 ? 1 : -1, color: theme.orange
                    )
                }
                if let a = store.asset(for: "btc") {
                    bentoTile(
                        dest: a, series: d.btc.series,
                        valueStr: Fmt.num(d.btc.series.last?.value, digits: 0), unit: "$",
                        deltaText: d.btc.series.dayPct.map { Fmt.signed($0, digits: 2, suffix: "%") } ?? "—",
                        dir: (d.btc.series.dayDelta ?? 0) >= 0 ? 1 : -1, color: theme.teal
                    )
                }
            }
        }
    }

    private func bentoTile(
        dest: AssetDestination,
        series: [TimePoint],
        valueStr: String,
        unit: String,
        deltaText: String,
        dir: Int,
        color: Color
    ) -> some View {
        NavigationLink {
            AssetDetailView(dest: dest)
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 5) {
                    RoundedRectangle(cornerRadius: 2).fill(color).frame(width: 3, height: 12)
                    Text(dest.title)
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(theme.inkSecondary)
                        .lineLimit(1)
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(theme.inkMuted.opacity(0.65))
                }

                HStack(alignment: .firstTextBaseline, spacing: 3) {
                    Text(valueStr)
                        .font(.system(size: 20, weight: .bold, design: .monospaced))
                        .monospacedDigit()
                        .foregroundStyle(theme.ink)
                        .lineLimit(1)
                        .minimumScaleFactor(0.72)
                    if !unit.isEmpty {
                        Text(unit)
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(theme.inkMuted)
                    }
                }

                SparklineChart(points: series, color: color)
                    .frame(height: 28)

                DeltaPill(text: deltaText, direction: dir)
            }
            .radarCard(padding: 13)
        }
        .buttonStyle(.plain)
    }

    // MARK: - 6. 全球主要股指行情卡

    @ViewBuilder
    private func globalMarketsCard(_ d: BaselinePayload) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeaderRow(title: "全球股指风向", trailing: "东方财富直连")

            VStack(spacing: 0) {
                ForEach(Array(d.globalIdx.enumerated()), id: \.element.id) { idx, row in
                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(row.name)
                                .font(.system(size: 14.5, weight: .semibold))
                                .foregroundStyle(theme.ink)
                            Text("\(row.region) · \(row.code)")
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(theme.inkMuted)
                        }
                        Spacer()
                        Text(Fmt.num(row.price, digits: 2))
                            .font(.system(size: 14.5, weight: .semibold, design: .monospaced))
                            .monospacedDigit()
                            .foregroundStyle(theme.ink)
                        DeltaPill(
                            text: Fmt.signed(row.pct, digits: 2, suffix: "%"),
                            direction: row.pct > 0 ? 1 : (row.pct < 0 ? -1 : 0)
                        )
                        .frame(minWidth: 74, alignment: .trailing)
                    }
                    .padding(.vertical, 10)
                    .padding(.horizontal, 14)

                    if idx < d.globalIdx.count - 1 {
                        Divider().overlay(theme.hairline).padding(.leading, 14)
                    }
                }
            }
            .radarCard(padding: 4)
        }
    }

    // MARK: - 7. 估值洼地 Top 6

    @ViewBuilder
    private func undervaluedSpotlightCard(_ d: BaselinePayload) -> some View {
        let lowList = d.eva.items
            .filter { $0.pe > 0 }
            .sorted { $0.pePct < $1.pePct }
            .prefix(6)

        VStack(alignment: .leading, spacing: 10) {
            SectionHeaderRow(title: "估值洼地速览", trailing: "PE 历史分位最低 6 席")

            VStack(spacing: 0) {
                ForEach(Array(lowList.enumerated()), id: \.element.id) { idx, item in
                    NavigationLink {
                        ValuationDetailView(item: item)
                    } label: {
                        HStack(spacing: 10) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.name)
                                    .font(.system(size: 14.5, weight: .semibold))
                                    .foregroundStyle(theme.ink)
                                Text("PE \(Fmt.num(item.pe, digits: 1)) · 股息 \(Fmt.num(item.div, digits: 2))% · ROE \(Fmt.num(item.roe, digits: 1))%")
                                    .font(.system(size: 11.5, design: .monospaced))
                                    .foregroundStyle(theme.inkMuted)
                            }
                            Spacer()
                            VStack(alignment: .trailing, spacing: 3) {
                                Text("\(Fmt.num(item.pePct, digits: 1))% 分位")
                                    .font(.system(size: 12.5, weight: .bold, design: .monospaced))
                                    .foregroundStyle(theme.zoneColor(item.zone))
                                ProgressBarSlim(ratio: item.pePct / 100.0, color: theme.zoneColor(item.zone))
                                    .frame(width: 68, height: 5)
                            }
                            Image(systemName: "chevron.right")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(theme.inkMuted.opacity(0.6))
                        }
                        .padding(.vertical, 11)
                        .padding(.horizontal, 14)
                    }
                    .buttonStyle(.plain)

                    if idx < lowList.count - 1 {
                        Divider().overlay(theme.hairline).padding(.leading, 14)
                    }
                }
            }
            .radarCard(padding: 4)
        }
    }
}

struct SectionHeaderRow: View {
    @Environment(\.radarTheme) private var theme
    let title: String
    var trailing: String = ""

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title)
                .font(.system(size: 16.5, weight: .bold))
                .foregroundStyle(theme.ink)
            Spacer()
            if !trailing.isEmpty {
                Text(trailing)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(theme.inkMuted)
            }
        }
        .padding(.horizontal, 2)
    }
}

struct ProgressBarSlim: View {
    @Environment(\.radarTheme) private var theme
    let ratio: Double
    let color: Color

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(theme.hairline)
                Capsule()
                    .fill(color)
                    .frame(width: max(4, geo.size.width * min(max(ratio, 0), 1)))
            }
        }
    }
}
