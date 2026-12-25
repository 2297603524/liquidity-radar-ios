import SwiftUI
import UIKit

// MARK: - 1. 富途/Spotlight 风格全局秒搜 Sheet

struct GlobalSearchSheet: View {
    @EnvironmentObject private var store: MarketStore
    @Environment(\.radarTheme) private var theme
    @Environment(\.dismiss) private var dismiss

    @State private var query: String = ""
    private let hotTags = ["黄金", "两融", "VIX", "BTC", "实际利率", "恒生科技", "红利", "沪深300"]

    private var q: String { query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }

    private var matchedAssets: [AssetDestination] {
        guard !q.isEmpty else { return Array(MarketStore.catalog.prefix(6)) }
        return MarketStore.catalog.filter {
            $0.title.lowercased().contains(q) || $0.subtitle.lowercased().contains(q) || $0.id.lowercased().contains(q)
        }
    }

    private var matchedEtfs: [EtfFund] {
        let all = store.data?.etf.funds ?? []
        guard !q.isEmpty else { return [] }
        return all.filter { $0.name.lowercased().contains(q) || $0.code.lowercased().contains(q) || $0.cat.lowercased().contains(q) }
    }

    private var matchedEva: [EvaItem] {
        let all = store.data?.eva.items ?? []
        guard !q.isEmpty else { return [] }
        return all.filter { $0.name.lowercased().contains(q) || $0.code.lowercased().contains(q) }
    }

    var body: some View {
        NavigationStack {
            List {
                if q.isEmpty {
                    Section("热门快搜") {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(hotTags, id: \.self) { tag in
                                    Button {
                                        query = tag
                                    } label: {
                                        Text(tag)
                                            .font(.system(size: 12.5, weight: .semibold))
                                            .foregroundStyle(theme.accent)
                                            .padding(.horizontal, 12)
                                            .padding(.vertical, 6)
                                            .background(Capsule().fill(theme.accent.opacity(0.14)))
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            .padding(.vertical, 4)
                        }
                    }
                }

                if !matchedAssets.isEmpty {
                    Section(q.isEmpty ? "核心宏观与市场标的" : "宏观与行情 (\(matchedAssets.count))") {
                        ForEach(matchedAssets) { asset in
                            let series = store.series(for: asset.id)
                            NavigationLink {
                                AssetDetailView(dest: asset)
                            } label: {
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(asset.title)
                                            .font(.system(size: 14.5, weight: .bold))
                                            .foregroundStyle(theme.ink)
                                        Text(asset.subtitle)
                                            .font(.system(size: 11.5))
                                            .foregroundStyle(theme.inkMuted)
                                            .lineLimit(1)
                                    }
                                    Spacer()
                                    Text(Fmt.num(series.last?.value, digits: asset.digits) + asset.unit)
                                        .font(.system(size: 13.5, weight: .semibold, design: .monospaced))
                                        .foregroundStyle(theme.ink)
                                }
                            }
                        }
                    }
                }

                if !matchedEtfs.isEmpty {
                    Section("宽基 ETF (\(matchedEtfs.count))") {
                        ForEach(matchedEtfs) { fund in
                            NavigationLink {
                                EtfDetailView(fund: fund)
                            } label: {
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(fund.name).font(.system(size: 14.5, weight: .semibold))
                                        Text("\(fund.code) · \(fund.cat)").font(.system(size: 11.5, design: .monospaced)).foregroundStyle(theme.inkMuted)
                                    }
                                    Spacer()
                                    Text("\(Fmt.num(fund.series.last?.value, digits: 2)) 亿份")
                                        .font(.system(size: 13, design: .monospaced))
                                }
                            }
                        }
                    }
                }

                if !matchedEva.isEmpty {
                    Section("指数估值 (\(matchedEva.count))") {
                        ForEach(matchedEva) { item in
                            NavigationLink {
                                ValuationDetailView(item: item)
                            } label: {
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(item.name).font(.system(size: 14.5, weight: .semibold))
                                        Text("\(item.code) · PE \(Fmt.num(item.pe, digits: 1)) · 股息 \(Fmt.num(item.div, digits: 2))%")
                                            .font(.system(size: 11.5, design: .monospaced))
                                            .foregroundStyle(theme.inkMuted)
                                    }
                                    Spacer()
                                    Text("\(Fmt.num(item.pePct, digits: 1))% 分位")
                                        .font(.system(size: 12.5, weight: .bold, design: .monospaced))
                                        .foregroundStyle(theme.zoneColor(item.zone))
                                }
                            }
                        }
                    }
                }

                if !q.isEmpty && matchedAssets.isEmpty && matchedEtfs.isEmpty && matchedEva.isEmpty {
                    Text("未找到与「\(query)」匹配的标的，请尝试搜索指数代码、黄金、VIX、红利等。")
                        .font(.footnote)
                        .foregroundStyle(theme.inkMuted)
                }
            }
            .scrollContentBackground(.hidden)
            .background(theme.bg)
            .navigationTitle("全库秒搜")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "搜索全部资产 / ETF / 62 只指数")
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("关闭") { dismiss() }.fontWeight(.semibold)
                }
            }
        }
    }
}

// MARK: - 2. 智能价格与宏观阈值预警中心（富途/彭博标配）

struct AlertCenterSheet: View {
    @EnvironmentObject private var store: MarketStore
    @Environment(\.radarTheme) private var theme
    @Environment(\.dismiss) private var dismiss

    @State private var showCreate: Bool = false

    var body: some View {
        NavigationStack {
            List {
                // 已触发预警高亮区
                let hits = store.triggeredAlerts
                if !hits.isEmpty {
                    Section("已触发预警 (\(hits.count))") {
                        ForEach(hits) { alert in
                            let cur = store.series(for: alert.assetId).last?.value
                            HStack(spacing: 12) {
                                Image(systemName: "bell.badge.fill")
                                    .font(.system(size: 18))
                                    .foregroundStyle(theme.rawRed)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text("\(alert.assetTitle) \(alert.condition.symbol) \(Fmt.num(alert.threshold, digits: 2))\(alert.unit)")
                                        .font(.system(size: 14.5, weight: .bold))
                                        .foregroundStyle(theme.ink)
                                    Text("当前最新：\(Fmt.num(cur, digits: 2))\(alert.unit)" + (alert.note.isEmpty ? "" : " · \(alert.note)"))
                                        .font(.system(size: 12))
                                        .foregroundStyle(theme.rawRed)
                                }
                            }
                            .padding(.vertical, 3)
                        }
                    }
                }

                Section {
                    HStack {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("本地系统提醒通知")
                                .font(.system(size: 14, weight: .semibold))
                            Text(store.notificationsAuthorized ? "已授权，刷新触发阈值时自动提醒" : "开启后可在刷新触发预警时弹出通知")
                                .font(.system(size: 11.5))
                                .foregroundStyle(theme.inkMuted)
                        }
                        Spacer()
                        Button(store.notificationsAuthorized ? "已开启" : "开启通知") {
                            store.requestNotificationPermission()
                        }
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(store.notificationsAuthorized ? theme.rawGreen : theme.accent)
                    }
                }

                Section("全部预警规则 (\(store.alerts.count))") {
                    ForEach(store.alerts) { alert in
                        let cur = store.series(for: alert.assetId).last?.value
                        let hit = alert.isTriggered(currentValue: cur)
                        HStack(spacing: 10) {
                            Circle()
                                .fill(hit ? theme.rawRed : (alert.enabled ? theme.rawGreen : theme.inkMuted.opacity(0.4)))
                                .frame(width: 8, height: 8)
                            VStack(alignment: .leading, spacing: 3) {
                                HStack(spacing: 6) {
                                    Text(alert.assetTitle)
                                        .font(.system(size: 14.5, weight: .bold))
                                        .foregroundStyle(theme.ink)
                                    Text("\(alert.condition.symbol) \(Fmt.num(alert.threshold, digits: 2))\(alert.unit)")
                                        .font(.system(size: 12.5, weight: .semibold, design: .monospaced))
                                        .foregroundStyle(hit ? theme.rawRed : theme.accent)
                                }
                                Text("现值 \(Fmt.num(cur, digits: 2))\(alert.unit)" + (alert.note.isEmpty ? "" : " · \(alert.note)"))
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(theme.inkMuted)
                                    .lineLimit(1)
                            }
                            Spacer()
                            Toggle("", isOn: Binding(
                                get: { alert.enabled },
                                set: { _ in
                                    let g = UIImpactFeedbackGenerator(style: .light)
                                    g.impactOccurred()
                                    store.toggleAlert(id: alert.id)
                                }
                            ))
                            .labelsHidden()
                        }
                        .swipeActions(edge: .trailing) {
                            Button(role: .destructive) {
                                store.deleteAlert(id: alert.id)
                            } label: {
                                Label("删除", systemImage: "trash")
                            }
                        }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(theme.bg)
            .navigationTitle("预警中心")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button {
                        showCreate = true
                    } label: {
                        Label("新建", systemImage: "plus.circle.fill")
                            .font(.system(size: 14, weight: .semibold))
                    }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("完成") { dismiss() }.fontWeight(.semibold)
                }
            }
            .sheet(isPresented: $showCreate) {
                CreateAlertSheet(initialAssetId: "gold")
                    .environmentObject(store)
                    .environment(\.radarTheme, theme)
                    .preferredColorScheme(theme.colorScheme)
            }
        }
    }
}

struct CreateAlertSheet: View {
    @EnvironmentObject private var store: MarketStore
    @Environment(\.radarTheme) private var theme
    @Environment(\.dismiss) private var dismiss

    let initialAssetId: String
    @State private var selectedId: String = "gold"
    @State private var condition: AlertCondition = .above
    @State private var thresholdStr: String = ""
    @State private var note: String = ""

    private var selectedAsset: AssetDestination {
        store.asset(for: selectedId) ?? MarketStore.catalog[0]
    }

    private var currentValue: Double? {
        store.series(for: selectedId).last?.value
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("选择监控标的") {
                    Picker("资产 / 指标", selection: $selectedId) {
                        ForEach(MarketStore.catalog) { item in
                            Text(item.title).tag(item.id)
                        }
                    }
                    HStack {
                        Text("当前最新值")
                            .foregroundStyle(theme.inkSecondary)
                        Spacer()
                        Text(Fmt.num(currentValue, digits: selectedAsset.digits) + selectedAsset.unit)
                            .font(.system(size: 14, weight: .bold, design: .monospaced))
                            .foregroundStyle(theme.accent)
                    }
                }

                Section("触发条件") {
                    Picker("方向", selection: $condition) {
                        ForEach(AlertCondition.allCases) { c in
                            Text(c.label).tag(c)
                        }
                    }
                    .pickerStyle(.segmented)

                    HStack {
                        Text("目标阈值 (\(selectedAsset.unit.isEmpty ? "数值" : selectedAsset.unit))")
                        TextField("输入数字", text: $thresholdStr)
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                            .font(.system(size: 15, weight: .bold, design: .monospaced))
                    }

                    TextField("备注（如：突破压力位 / 加仓信号）", text: $note)
                }
            }
            .scrollContentBackground(.hidden)
            .background(theme.bg)
            .navigationTitle("新建智能预警")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("保存") {
                        if let val = Double(thresholdStr.trimmingCharacters(in: .whitespacesAndNewlines)) {
                            let alert = PriceAlert(
                                assetId: selectedAsset.id,
                                assetTitle: selectedAsset.title,
                                unit: selectedAsset.unit,
                                condition: condition,
                                threshold: val,
                                enabled: true,
                                note: note.trimmingCharacters(in: .whitespacesAndNewlines)
                            )
                            store.addAlert(alert)
                            let g = UIImpactFeedbackGenerator(style: .medium)
                            g.impactOccurred()
                            dismiss()
                        }
                    }
                    .fontWeight(.bold)
                    .disabled(Double(thresholdStr.trimmingCharacters(in: .whitespacesAndNewlines)) == nil)
                }
            }
            .onAppear {
                selectedId = initialAssetId
                if let cur = store.series(for: initialAssetId).last?.value {
                    thresholdStr = String(format: "%.\(selectedAsset.digits)f", cur)
                }
            }
            .onChange(of: selectedId) { newId in
                if let cur = store.series(for: newId).last?.value {
                    let digits = store.asset(for: newId)?.digits ?? 2
                    thresholdStr = String(format: "%.\(digits)f", cur)
                }
            }
        }
    }
}

// MARK: - 3. 彭博级「跨资产叠加对比与相关性实验室」

struct CompareLabSheet: View {
    @EnvironmentObject private var store: MarketStore
    @Environment(\.radarTheme) private var theme
    @Environment(\.dismiss) private var dismiss

    @State private var lhsId: String = "gold"
    @State private var rhsId: String = "realYield"
    @State private var range: TimeRange = .y3

    init(initialLhs: String = "gold", initialRhs: String = "realYield") {
        _lhsId = State(initialValue: initialLhs)
        _rhsId = State(initialValue: initialRhs)
    }

    private let presets: [(title: String, a: String, b: String, note: String)] = [
        ("黄金 vs 实际利率", "gold", "realYield", "验证美债真实利率与金价的经典负相关性，观察去美元化是否引发脱钩。"),
        ("铜 vs 黄金", "copper", "gold", "工业景气（铜）与避险情绪（金）的剪刀差，直接定位复苏或滞胀周期。"),
        ("BTC vs 纳指100", "btc", "nasdaq", "美元全球流动性最敏感的两大先锋资产，观察风险偏好领先滞后关系。"),
        ("沪深300 vs 两融", "hs300", "margin", "检验 A 股核心大盘与杠杆资金的同频共振或背离程度。"),
        ("VIX vs 纳指100", "vix", "nasdaq", "观察波动率飙升与科技股回调的镜像关系，识别恐慌极值买点。")
    ]

    private var lhsAsset: AssetDestination { store.asset(for: lhsId) ?? MarketStore.catalog[0] }
    private var rhsAsset: AssetDestination { store.asset(for: rhsId) ?? MarketStore.catalog[2] }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    // 机构经典组合一键切换
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(presets, id: \.title) { p in
                                let active = (lhsId == p.a && rhsId == p.b)
                                Button {
                                    lhsId = p.a
                                    rhsId = p.b
                                } label: {
                                    Text(p.title)
                                        .font(.system(size: 12, weight: .semibold))
                                        .foregroundStyle(active ? .white : theme.inkSecondary)
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 7)
                                        .background(Capsule().fill(active ? theme.accent : theme.cardSecondary))
                                }
                            }
                        }
                    }

                    // 自由双标的 Picker
                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("主标的 A")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(theme.accent)
                            Picker("标的A", selection: $lhsId) {
                                ForEach(MarketStore.catalog) { item in
                                    Text(item.title).tag(item.id)
                                }
                            }
                            .pickerStyle(.menu)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .padding(10)
                        .background(RoundedRectangle(cornerRadius: 12).fill(theme.card))

                        VStack(alignment: .leading, spacing: 4) {
                            Text("叠加标的 B")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(theme.blue)
                            Picker("标的B", selection: $rhsId) {
                                ForEach(MarketStore.catalog) { item in
                                    Text(item.title).tag(item.id)
                                }
                            }
                            .pickerStyle(.menu)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .padding(10)
                        .background(RoundedRectangle(cornerRadius: 12).fill(theme.card))
                    }

                    // 归一化叠加图 + 皮尔逊 r
                    ComparisonOverlayChart(
                        lhsTitle: lhsAsset.title,
                        lhsPoints: store.series(for: lhsId),
                        lhsColor: theme.accent,
                        rhsTitle: rhsAsset.title,
                        rhsPoints: store.series(for: rhsId),
                        rhsColor: theme.blue,
                        range: $range,
                        height: 255
                    )
                    .radarCard()

                    // 组合投研笔记
                    let presetNote = presets.first { $0.a == lhsId && $0.b == rhsId }?.note
                        ?? "两序列已按所选窗口起点统一归一化为 100（含负值利率序列自动做区间标准化），并实时计算区间皮尔逊相关系数 r，便于跨资产周期验证。"

                    VStack(alignment: .leading, spacing: 6) {
                        Label("彭博量化投研注解", systemImage: "waveform.and.magnifyingglass")
                            .font(.system(size: 13.5, weight: .bold))
                            .foregroundStyle(theme.accent)
                        Text(presetNote)
                            .font(.system(size: 13.5))
                            .lineSpacing(4)
                            .foregroundStyle(theme.inkSecondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .radarCard()
                }
                .padding(16)
            }
            .background(theme.bg.ignoresSafeArea())
            .navigationTitle("跨资产叠加对比")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("完成") { dismiss() }.fontWeight(.semibold)
                }
            }
        }
    }
}

// MARK: - 4. 今日机构宏观晨报 Sheet（含原生 ShareLink 分享）

struct DailyBriefSheet: View {
    @EnvironmentObject private var store: MarketStore
    @Environment(\.radarTheme) private var theme
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Group {
                if let brief = store.buildDailyBrief() {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 14) {
                            // 报头 Banner
                            VStack(alignment: .leading, spacing: 8) {
                                HStack {
                                    Text("INSTITUTIONAL BRIEFING")
                                        .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                                        .foregroundStyle(theme.accent)
                                    Spacer()
                                    Text(brief.generatedDate)
                                        .font(.system(size: 11, design: .monospaced))
                                        .foregroundStyle(theme.inkMuted)
                                }
                                Text(brief.regimeTag)
                                    .font(.system(size: 13, weight: .bold))
                                    .foregroundStyle(theme.accent)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 4)
                                    .background(Capsule().fill(theme.accent.opacity(0.15)))
                                Text(brief.headline)
                                    .font(.system(size: 19, weight: .bold))
                                    .foregroundStyle(theme.ink)
                                Text(brief.executiveSummary)
                                    .font(.system(size: 13.5))
                                    .lineSpacing(4)
                                    .foregroundStyle(theme.inkSecondary)
                            }
                            .radarCard()

                            // 逐条要点
                            VStack(alignment: .leading, spacing: 12) {
                                Text("核心资金面与跨资产要点")
                                    .font(.system(size: 15, weight: .bold))
                                    .foregroundStyle(theme.ink)

                                ForEach(Array(brief.bullets.enumerated()), id: \.offset) { idx, line in
                                    HStack(alignment: .top, spacing: 10) {
                                        Text("0\(idx + 1)")
                                            .font(.system(size: 11.5, weight: .bold, design: .monospaced))
                                            .foregroundStyle(theme.accent)
                                            .padding(.top, 2)
                                        Text(line)
                                            .font(.system(size: 13.5))
                                            .lineSpacing(4)
                                            .foregroundStyle(theme.inkSecondary)
                                    }
                                    if idx < brief.bullets.count - 1 {
                                        Divider().overlay(theme.hairline)
                                    }
                                }
                            }
                            .radarCard()

                            // 底部原生系统分享按钮
                            ShareLink(item: brief.shareText) {
                                HStack {
                                    Image(systemName: "square.and.arrow.up")
                                    Text("分享今日机构晨报（微信 / 飞书 / 备忘录）")
                                        .font(.system(size: 14.5, weight: .bold))
                                }
                                .foregroundStyle(.white)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 13)
                                .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(theme.accent))
                            }
                        }
                        .padding(16)
                    }
                    .background(theme.bg.ignoresSafeArea())
                    .toolbar {
                        ToolbarItem(placement: .navigationBarLeading) {
                            ShareLink(item: brief.shareText) {
                                Image(systemName: "square.and.arrow.up")
                            }
                        }
                        ToolbarItem(placement: .navigationBarTrailing) {
                            Button("完成") { dismiss() }.fontWeight(.semibold)
                        }
                    }
                } else {
                    ProgressView()
                }
            }
            .navigationTitle("今日机构晨报")
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}

// MARK: - 5. 旗舰设置与 10 通道数据健康中心

struct ProSettingsSheet: View {
    @EnvironmentObject private var store: MarketStore
    @Environment(\.radarTheme) private var theme
    @Environment(\.dismiss) private var dismiss

    @Binding var themeRaw: String
    @Binding var intlColors: Bool

    var body: some View {
        NavigationStack {
            List {
                // 主题选择
                Section("视觉主题（三大机构皮肤）") {
                    ForEach(AppTheme.allCases) { item in
                        let selected = (themeRaw == item.rawValue)
                        let preview = RadarThemeTokens(mode: item, intlColors: intlColors)
                        Button {
                            let g = UIImpactFeedbackGenerator(style: .light)
                            g.impactOccurred()
                            themeRaw = item.rawValue
                        } label: {
                            HStack(spacing: 12) {
                                ZStack {
                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .fill(preview.bg)
                                        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(preview.hairline, lineWidth: 1))
                                        .frame(width: 38, height: 28)
                                    Circle().fill(preview.accent).frame(width: 11, height: 11)
                                }
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(item.title)
                                        .font(.system(size: 14.5, weight: .bold))
                                        .foregroundStyle(theme.ink)
                                    Text(item.subtitle)
                                        .font(.system(size: 11.5))
                                        .foregroundStyle(theme.inkMuted)
                                }
                                Spacer()
                                if selected {
                                    Image(systemName: "checkmark.circle.fill")
                                        .foregroundStyle(theme.accent)
                                }
                            }
                        }
                    }
                }

                // 红涨绿跌 vs 绿涨红跌
                Section("行情色彩习惯（富途/彭博标配）") {
                    Toggle(isOn: $intlColors) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(intlColors ? "国际模式：绿涨红跌" : "国内模式：红涨绿跌")
                                .font(.system(size: 14.5, weight: .semibold))
                            HStack(spacing: 8) {
                                DeltaPill(text: "+2.35%", direction: 1)
                                DeltaPill(text: "-1.42%", direction: -1)
                            }
                        }
                    }
                }

                // 10 通道实时数据健康监控
                Section {
                    HStack {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("10 通道纯原生直连引擎")
                                .font(.system(size: 14.5, weight: .bold))
                            Text("同步状态：\(store.lastSyncText)")
                                .font(.system(size: 12, design: .monospaced))
                                .foregroundStyle(theme.inkMuted)
                        }
                        Spacer()
                        Button {
                            let g = UIImpactFeedbackGenerator(style: .medium)
                            g.impactOccurred()
                            Task { await store.refreshAll() }
                        } label: {
                            if store.isSyncing {
                                ProgressView()
                            } else {
                                Text("全量刷新")
                                    .font(.system(size: 12.5, weight: .bold))
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 11)
                                    .padding(.vertical, 6)
                                    .background(Capsule().fill(theme.accent))
                            }
                        }
                        .disabled(store.isSyncing)
                    }

                    ForEach(store.channels) { ch in
                        HStack(spacing: 10) {
                            Image(systemName: ch.ok ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                                .foregroundStyle(ch.ok ? theme.rawGreen : theme.accent)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(ch.name)
                                    .font(.system(size: 13.5, weight: .semibold))
                                Text(ch.note)
                                    .font(.system(size: 11))
                                    .foregroundStyle(theme.inkMuted)
                                    .lineLimit(1)
                            }
                            Spacer()
                            VStack(alignment: .trailing, spacing: 2) {
                                Text(ch.updated).font(.system(size: 11.5, design: .monospaced))
                                Text("\(ch.latencyMs) ms").font(.system(size: 10.5, design: .monospaced)).foregroundStyle(theme.inkMuted)
                            }
                        }
                    }
                } header: {
                    Text("实时直连通道 (\(store.channels.filter(\.ok).count)/\(max(store.channels.count, 10)))")
                }

                Section("维护与版本") {
                    Button(role: .destructive) {
                        store.resetCacheToBundled()
                    } label: {
                        Label("清空本地实时缓存并恢复内置基线", systemImage: "arrow.counterclockwise")
                    }
                    HStack {
                        Text("版本")
                        Spacer()
                        Text("v4.0.0 · Pure SwiftUI")
                            .font(.system(size: 13, design: .monospaced))
                            .foregroundStyle(theme.inkMuted)
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(theme.bg)
            .navigationTitle("终端设置与数据状态")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("完成") { dismiss() }.fontWeight(.semibold)
                }
            }
        }
    }
}
