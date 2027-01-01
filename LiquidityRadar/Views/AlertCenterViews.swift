import SwiftUI
import UIKit

// MARK: - 2. 全面重做的智能阈值预警中心（支持全市场 A股/ETF/全球/宏观 + 距触发进度条 + 4 种触发条件 + 测试推送）

private enum AlertSheetMode: Identifiable {
    case create
    case edit(PriceAlert)

    var id: String {
        switch self {
        case .create: return "create"
        case .edit(let a): return "edit-\(a.id)"
        }
    }
}

struct AlertCenterSheet: View {
    @EnvironmentObject private var store: MarketStore
    @EnvironmentObject private var alertStatus: MarketAlertStatusStore
    @EnvironmentObject private var router: AppRouter
    @Environment(\.radarTheme) private var theme
    @Environment(\.dismiss) private var dismiss

    @State private var activeSheet: AlertSheetMode? = nil
    @State private var showClearConfirm: Bool = false
    @State private var filterTab: Int = 0 // 0=全部, 1=已触发, 2=监控中, 3=触发记录
    @State private var isRefreshing: Bool = false
    @State private var showPushSettings: Bool = false
    @State private var webhookDraft: String = ""
    @State private var testingWebhook: Bool = false
    @State private var webhookFeedback: String = ""

    private var filteredAlerts: [PriceAlert] {
        guard filterTab == 1 || filterTab == 2 else { return store.alerts }
        return store.alerts.filter { alert in
            let snap = store.alertCurrentSnapshot(for: alert)
            let hit = snap.isFresh && alert.isTriggered(
                currentValue: snap.value,
                dayPct: snap.dayPct,
                valTemp: snap.valTemp,
                quantScore: snap.quantScore,
                rsi14: snap.rsi14,
                marketBreadth: snap.marketBreadth
            )
            switch filterTab {
            case 1: return hit
            case 2: return alert.enabled && !hit
            default: return true
            }
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView(.vertical, showsIndicators: true) {
                VStack(alignment: .leading, spacing: 13) {
                    // 顶部监控仪表盘（含真实通知权限诊断与前往系统设置入口）
                    alertDashboardCard

                    // 定时任务及触发转发
                    pushScheduleAndWebhookCard

                    // 一键快捷预警模板（含全A冰点 + 持仓止盈止损 + 定投计划温度）
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 7) {
                            quickPresetChip("全A冰点 <20%") {
                                store.addAlert(PriceAlert(assetId: "all_a_breadth", assetTitle: "全A站上MA20宽度", unit: "%", condition: .regimeBreadthBelow, threshold: 20.0, note: "全A冰点区逆向加仓信号", market: "REGIME", symbol: "all_a_breadth", createdAt: UserDataVault.isoNow()))
                            }
                            quickPresetChip("一键持仓止盈止损") {
                                store.generatePortfolioAlerts(positions: PortfolioLedgerStore.shared.positions)
                            }
                            quickPresetChip("一键定投温度预警") {
                                store.generateDCAPlanAlerts(plans: DCAPlanStore.shared.plans)
                            }
                            quickPresetChip("沪深300 <25°") {
                                store.addAlert(PriceAlert(assetId: "SH000300", assetTitle: "沪深300 估值温度", unit: "°", condition: .valTempBelow, threshold: 25.0, note: "低估倍投击球区", market: "EVA", symbol: "SH000300", createdAt: UserDataVault.isoNow()))
                            }
                            quickPresetChip("VIX > 25 恐慌") {
                                store.addAlert(PriceAlert(assetId: "vix", assetTitle: "VIX 恐慌指数", unit: "", condition: .above, threshold: 25.0, note: "全球情绪恐慌抄底窗", market: "MACRO", symbol: "vix", createdAt: UserDataVault.isoNow()))
                            }
                            quickPresetChip("黄金 ≥ 4000") {
                                store.addAlert(PriceAlert(assetId: "gold", assetTitle: "COMEX 黄金", unit: "$", condition: .above, threshold: 4000.0, note: "金价关口突破", market: "MACRO", symbol: "gold", createdAt: UserDataVault.isoNow()))
                            }
                            quickPresetChip("茅台跌 ≥ 5%") {
                                store.addAlert(PriceAlert(assetId: "sh600519", assetTitle: "贵州茅台", unit: "¥", condition: .pctDown, threshold: 5.0, note: "核心资产急跌提醒", market: "CN", symbol: "sh600519", createdAt: UserDataVault.isoNow()))
                            }
                        }
                    }

                    // 4 态分段筛选（含真实触发历史记录！）
                    let hitsCnt = store.triggeredAlertCount
                    let activeCnt = store.alerts.filter(\.enabled).count
                    FluidSegmentedBar(
                        options: [
                            (0, "全部 \(store.alerts.count)"),
                            (1, "已触发 \(hitsCnt)"),
                            (2, "监控中 \(max(0, activeCnt - hitsCnt))"),
                            (3, "记录 \(store.alertHistory.count)")
                        ],
                        selection: $filterTab
                    )

                    if filterTab == 3 {
                        alertHistorySection
                    } else if filteredAlerts.isEmpty {
                        RadarEmptyStateView(
                            icon: filterTab == 1 ? "checkmark.shield" : "bell.slash",
                            title: filterTab == 1 ? "当前暂无触发的预警" : "尚未设置预警规则",
                            message: "支持沪深北、港美股行情，以及有数据的估值、评分、RSI 与市场宽度。数据过期时暂停提醒。",
                            primaryTitle: "新建智能预警",
                            primaryAction: { activeSheet = .create },
                            secondaryTitle: store.alerts.isEmpty ? "恢复推荐宏观预警" : nil,
                            secondaryAction: store.alerts.isEmpty ? { store.restoreDefaultAlerts() } : nil
                        )
                    } else {
                        LazyVStack(spacing: 10) {
                            ForEach(filteredAlerts) { alert in
                                alertCard(alert)
                            }
                        }
                    }
                }
                .padding(16)
            }
            .refreshable {
                await store.refreshAlertQuotes()
            }
            .background(AmbientCanvasBackground())
            .navigationTitle("智能预警中心")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button {
                        RadarHaptics.light()
                        activeSheet = .create
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "plus.circle.fill")
                            Text("新建")
                        }
                        .font(.system(size: 14, weight: .bold))
                    }
                }
                ToolbarItemGroup(placement: .navigationBarTrailing) {
                    if !store.alerts.isEmpty {
                        Button("清空") { showClearConfirm = true }
                            .font(.system(size: 13.5, weight: .medium))
                            .foregroundStyle(theme.rawRed)
                    }
                    Button("完成") { dismiss() }.fontWeight(.bold)
                }
            }
            .confirmationDialog("确认清空全部 \(store.alerts.count) 条预警规则？", isPresented: $showClearConfirm, titleVisibility: .visible) {
                Button("清空全部预警", role: .destructive) {
                    withAnimation { store.clearAllAlerts() }
                }
                Button("取消", role: .cancel) {}
            }
            .sheet(item: $activeSheet) { mode in
                switch mode {
                case .create:
                    CreateAlertSheet(initialAssetId: "gold")
                        .environmentObject(store)
                        .environment(\.radarTheme, theme)
                        .preferredColorScheme(theme.colorScheme)
                        .liquidGlassSheetBackdrop()
                case .edit(let alert):
                    CreateAlertSheet(initialAssetId: alert.assetId, editingAlert: alert)
                        .environmentObject(store)
                        .environment(\.radarTheme, theme)
                        .preferredColorScheme(theme.colorScheme)
                        .liquidGlassSheetBackdrop()
                }
            }
            .task {
                webhookDraft = store.alertPrefs.webhookURL
                await store.checkNotificationChannels()
                await store.hydrateAlertDBCache()
                await store.refreshAlertQuotes()
            }
        }
    }

    private var alertDashboardCard: some View {
        let hits = store.triggeredAlertCount
        let activeCnt = store.alerts.filter(\.enabled).count
        let isDenied = (store.alertAuthStatus == .denied)
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("预警与手机通知").font(.system(size: 15, weight: .bold)).foregroundStyle(theme.ink)
                    Text("监控 \(activeCnt) 条 · 已触发 \(hits) 条 · 上次核验 \(alertStatus.lastAlertCheckAt.map { FastDateFmt.hms($0) } ?? "待检测")")
                        .font(.system(size: 10.5, design: .monospaced)).foregroundStyle(theme.inkMuted)
                }
                Spacer()
                Button {
                    RadarHaptics.light()
                    Task {
                        isRefreshing = true
                        await store.refreshAlertQuotes()
                        isRefreshing = false
                        store.showToast("检测完成，过期或缺失数据不会触发")
                    }
                } label: {
                    if isRefreshing {
                        ProgressView().controlSize(.small)
                    } else {
                        Label("检测", systemImage: "arrow.clockwise")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(theme.onAccent)
                            .padding(.horizontal, 10).padding(.vertical, 6)
                            .background(Capsule().fill(theme.accent))
                    }
                }
                .buttonStyle(.plain)
            }

            HStack(spacing: 8) {
                Button {
                    if isDenied {
                        if let url = URL(string: UIApplication.openSettingsURLString) {
                            UIApplication.shared.open(url)
                        }
                    } else if store.notificationsAuthorized {
                        store.sendTestAlertNotification()
                    } else {
                        store.requestNotificationPermission()
                    }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: store.notificationsAuthorized ? "bell.badge.fill" : (isDenied ? "gearshape.fill" : "bell.slash"))
                            .foregroundStyle(store.notificationsAuthorized ? theme.rawGreen : (isDenied ? theme.rawRed : theme.orange))
                        Text(store.notificationsAuthorized ? "发送 5 秒测试通知 · 可锁屏验证" : (isDenied ? "系统已禁用通知 · 点此前往设置开启" : "点击开启系统手机推送通知"))
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(theme.inkSecondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .liquidGlassInset(cornerRadius: 10)
                }
                .buttonStyle(.plain)
            }

            HStack {
                Text(alertStatus.notificationDiagnosis).font(.caption.monospacedDigit())
                Spacer()
                Button("系统设置") {
                    if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                }.font(.caption.bold())
            }.foregroundStyle(theme.accent)
            if !alertStatus.alertDeliveryStatus.isEmpty {
                Text(alertStatus.alertDeliveryStatus).font(.caption).foregroundStyle(theme.inkSecondary)
            }
            Text("前台约每分钟核验行情，评分和 RSI 使用日线快照。后台由 iOS 决定唤醒时间，退出后不持续盯盘。定时通知独立运行，Webhook 仅在客户端执行时转发。")
                .font(.system(size: 10))
                .foregroundStyle(theme.inkMuted)
                .lineSpacing(2)
        }
        .radarCard(padding: 13, highlight: hits > 0)
    }

    private var pushScheduleAndWebhookCard: some View {
        let p = store.alertPrefs
        let activeSchedules = [p.morningBriefEnabled, p.dcaWindowEnabled, p.closeRecapEnabled].filter { $0 }.count
        let hasWebhook = !p.webhookURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        return VStack(alignment: .leading, spacing: 10) {
            Button {
                RadarHaptics.selection()
                withAnimation(RadarMotion.snappy) { showPushSettings.toggle() }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "antenna.radiowaves.left.and.right")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(theme.blue)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("定时提醒 · 勿扰 · 触发时转发")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(theme.ink)
                        Text("日历定时 \(activeSchedules)/3 · 夜间勿扰\(p.quietHoursEnabled ? "开" : "关") · Webhook \(hasWebhook ? "已配置" : "未配置")")
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundStyle(theme.inkMuted)
                    }
                    Spacer()
                    Image(systemName: showPushSettings ? "chevron.up" : "chevron.down")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(theme.accent)
                }
            }
            .buttonStyle(.plain)

            if showPushSettings {
                Divider().overlay(theme.hairline)

                VStack(spacing: 8) {
                    Toggle("周一至周五 09:20 开盘提醒（含节假日）", isOn: Binding(
                        get: { store.alertPrefs.morningBriefEnabled },
                        set: { val in
                            var n = store.alertPrefs; n.morningBriefEnabled = val
                            store.updateAlertPrefs(n)
                            if val && store.alertAuthStatus == .notDetermined { store.requestNotificationPermission() }
                        }
                    )).font(.system(size: 12.5, weight: .medium)).tint(theme.accent)

                    Toggle("周一至周五 14:40 尾盘定投（含节假日）", isOn: Binding(
                        get: { store.alertPrefs.dcaWindowEnabled },
                        set: { val in
                            var n = store.alertPrefs; n.dcaWindowEnabled = val
                            store.updateAlertPrefs(n)
                            if val && store.alertAuthStatus == .notDetermined { store.requestNotificationPermission() }
                        }
                    )).font(.system(size: 12.5, weight: .medium)).tint(theme.accent)

                    Toggle("周一至周五 15:10 收盘复盘（含节假日）", isOn: Binding(
                        get: { store.alertPrefs.closeRecapEnabled },
                        set: { val in
                            var n = store.alertPrefs; n.closeRecapEnabled = val
                            store.updateAlertPrefs(n)
                            if val && store.alertAuthStatus == .notDetermined { store.requestNotificationPermission() }
                        }
                    )).font(.system(size: 12.5, weight: .medium)).tint(theme.accent)

                    Toggle("夜间勿扰静音（22:00–08:00 仅记录不响铃）", isOn: Binding(
                        get: { store.alertPrefs.quietHoursEnabled },
                        set: { val in
                            var n = store.alertPrefs; n.quietHoursEnabled = val
                            store.updateAlertPrefs(n)
                        }
                    )).font(.system(size: 12.5, weight: .medium)).tint(theme.blue)
                }

                Divider().overlay(theme.hairline)

                VStack(alignment: .leading, spacing: 7) {
                    let exported = store.exportMonitorRules()
                    if exported.isEmpty {
                        Text("添加并启用沪深北价格或涨跌幅预警后，可导出盯盘规则。")
                            .font(.subheadline).foregroundStyle(theme.inkSecondary)
                    } else {
                        ShareLink(item: exported) {
                            Label("导出独立盯盘规则", systemImage: "square.and.arrow.up")
                        }.font(.subheadline)
                    }
                    Text("仅含已启用的沪深北价格和涨跌幅条件。需在常开电脑配置观潮监控程序与 Bark，修改规则后重新导出。不包含持仓、备注或密钥。")
                        .font(.caption).foregroundStyle(theme.inkSecondary)
                    Text("App 内触发后转发到 Bark、飞书、钉钉或企微")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(theme.inkSecondary)
                    SecureField("https://api.day.app/你的Key/ 或 飞书/钉钉机器人URL", text: $webhookDraft)
                        .font(.system(size: 12, design: .monospaced))
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                        .padding(9)
                        .liquidGlassInset(cornerRadius: 9)

                    HStack(spacing: 8) {
                        Button {
                            RadarHaptics.light()
                            var n = store.alertPrefs
                            n.webhookURL = webhookDraft.trimmingCharacters(in: .whitespacesAndNewlines)
                            store.updateAlertPrefs(n)
                            webhookFeedback = n.webhookURL.isEmpty ? "已清空 Webhook 配置" : "已保存 Webhook 地址"
                        } label: {
                            Text("保存地址")
                                .font(.system(size: 11.5, weight: .bold))
                                .foregroundStyle(theme.ink)
                                .frame(maxWidth: .infinity).padding(.vertical, 7.5)
                                .background(RoundedRectangle(cornerRadius: 9).fill(theme.cardSecondary))
                        }.buttonStyle(.plain)

                        Button {
                            RadarHaptics.medium()
                            var n = store.alertPrefs
                            n.webhookURL = webhookDraft.trimmingCharacters(in: .whitespacesAndNewlines)
                            store.updateAlertPrefs(n)
                            Task {
                                testingWebhook = true
                                let res = await store.testWebhookPush()
                                webhookFeedback = res.detail
                                testingWebhook = false
                            }
                        } label: {
                            HStack(spacing: 4) {
                                if testingWebhook { ProgressView().controlSize(.mini) }
                                Text(testingWebhook ? "发送中…" : "测试 Webhook 推送")
                                    .font(.system(size: 11.5, weight: .bold))
                            }
                            .foregroundStyle(theme.onAccent)
                            .frame(maxWidth: .infinity).padding(.vertical, 7.5)
                            .background(RoundedRectangle(cornerRadius: 9).fill(theme.blue))
                        }
                        .buttonStyle(.plain)
                        .disabled(testingWebhook || webhookDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }

                    if !webhookFeedback.isEmpty {
                        Text(webhookFeedback)
                            .font(.system(size: 10.5, design: .monospaced))
                            .foregroundStyle(webhookFeedback.contains("受理") || webhookFeedback.contains("保存") ? theme.rawGreen : theme.orange)
                    }
                }
            }
        }
        .radarCard(padding: 13)
    }

    private func quickPresetChip(_ title: String, action: @escaping () -> Void) -> some View {
        Button {
            RadarHaptics.light()
            action()
        } label: {
            Label(title, systemImage: "plus")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(theme.accent)
                .padding(.horizontal, 10).padding(.vertical, 6)
                .background(Capsule().fill(theme.accent.opacity(0.12)))
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private var alertHistorySection: some View {
        if store.alertHistory.isEmpty {
            RadarEmptyStateView(
                icon: "clock.badge.checkmark",
                title: "暂无预警触发记录",
                message: "当价格、日涨跌、估值温度或量化评分触及规则阈值时，保留最近 120 条记录，系统受理不代表用户已看到。"
            )
        } else {
            HStack {
                Text("共 \(store.alertHistory.count) 条历史触发记录")
                    .font(.system(size: 11, design: .monospaced)).foregroundStyle(theme.inkMuted)
                Spacer()
                Button("清空记录") { store.clearAlertHistory() }
                    .font(.system(size: 11.5, weight: .semibold)).foregroundStyle(theme.rawRed)
            }
            LazyVStack(spacing: 8) {
                ForEach(store.alertHistory) { rec in
                    Button {
                        dismiss()
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                            if rec.market == "REGIME" || rec.symbol == "all_a_breadth" {
                                router.push(.aShareDeepHub(initialTab: 0))
                            } else if rec.market == "EVA" {
                                router.push(.valuationDetail(code: rec.assetId))
                            } else {
                                router.openSmartAsset(id: rec.symbol.isEmpty ? rec.assetId : rec.symbol)
                            }
                        }
                    } label: {
                        HStack(spacing: 10) {
                            Circle().fill(rec.deliveredSystemNotification ? theme.rawGreen : theme.orange).frame(width: 7.5, height: 7.5)
                            VStack(alignment: .leading, spacing: 2.5) {
                                HStack(spacing: 6) {
                                    Text(rec.assetTitle).font(.system(size: 13.5, weight: .bold)).foregroundStyle(theme.ink)
                                    Text(rec.deliveredSystemNotification ? "系统已受理" : "未提交系统")
                                        .font(.system(size: 9, weight: .bold))
                                        .foregroundStyle(rec.deliveredSystemNotification ? theme.rawGreen : theme.orange)
                                        .padding(.horizontal, 5).padding(.vertical, 1.5)
                                        .background(Capsule().fill((rec.deliveredSystemNotification ? theme.rawGreen : theme.orange).opacity(0.14)))
                                }
                                Text("\(rec.actualText) · 规则 \(rec.conditionText)").font(.system(size: 11, design: .monospaced)).foregroundStyle(theme.inkSecondary)
                                Text(FastDateFmt.ymdHm(Date(timeIntervalSince1970: rec.timestamp)) + (rec.note.isEmpty ? "" : " · \(rec.note)"))
                                    .font(.system(size: 10, design: .monospaced)).foregroundStyle(theme.inkMuted)
                            }
                            Spacer()
                            Image(systemName: "chevron.right").font(.system(size: 10)).foregroundStyle(theme.inkMuted)
                        }
                        .radarCard(padding: 12)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func alertCard(_ alert: PriceAlert) -> some View {
        let snap = store.alertCurrentSnapshot(for: alert)
        let cur = snap.value
        let dayPct = snap.dayPct
        let rawHit = alert.isTriggered(
            currentValue: cur,
            dayPct: dayPct,
            valTemp: snap.valTemp,
            quantScore: snap.quantScore,
            rsi14: snap.rsi14,
            marketBreadth: snap.marketBreadth
        )
        let hit = snap.isFresh && rawHit
        let statusCol: Color = hit ? theme.rawRed : (snap.isFresh ? (alert.enabled ? theme.rawGreen : theme.inkMuted) : theme.orange)
        let condUnit = alert.condition.displayUnit(defaultUnit: alert.unit)
        let shownThreshold = alert.condition == .pctDown ? -abs(alert.threshold) : alert.threshold
        let thresholdDigits = alert.condition.isQuantCondition ? 0 : (alert.market == "ETF" ? 3 : 2)

        let (gapText, progressRatio): (String, Double) = {
            if !snap.isFresh {
                return (rawHit ? "离线参考触线(待连网核验)" : "行情非实时 · 不推送", 0.12)
            }
            if alert.condition.isPctCondition {
                guard let dp = dayPct else { return ("待实时行情", 0.1) }
                let target = alert.condition == .pctUp ? abs(alert.threshold) : -abs(alert.threshold)
                if hit { return ("已触发！日涨跌 \(Fmt.signed(dp, digits: 2, suffix: "%"))", 1.0) }
                let ratio = target != 0 ? min(0.96, max(0.06, dp / target)) : 0.1
                let diff = target - dp
                return ("距触发还差 \(Fmt.signed(diff, digits: 2, suffix: "%"))", ratio)
            } else if alert.condition.isValuationCondition {
                guard let t = snap.valTemp else { return ("待估值数据", 0.1) }
                if hit { return ("已触发！当前温度 \(Fmt.num(t, digits: 1))°", 1.0) }
                let diff = alert.threshold - t
                let ratio = min(0.95, max(0.08, 1.0 - min(abs(diff), 50.0) / 50.0))
                return ("距目标还差 \(Fmt.signed(diff, digits: 1, suffix: "°"))", ratio)
            } else if alert.condition.isQuantCondition {
                guard let q = snap.quantScore else { return ("待量化评分", 0.1) }
                if hit { return ("已触发！量化 \(Fmt.num(q, digits: 0))分", 1.0) }
                return ("当前 \(Fmt.num(q, digits: 0))分 · 目标 \(Fmt.num(alert.threshold, digits: 0))分", min(0.95, max(0.08, q / max(1.0, alert.threshold))))
            } else if alert.condition.isRsiCondition {
                guard let r = snap.rsi14 else { return ("待计算RSI", 0.1) }
                if hit { return ("已触发！RSI(14) = \(Fmt.num(r, digits: 1))", 1.0) }
                let dist = abs(r - alert.threshold)
                return ("距阈值还差 \(Fmt.num(dist, digits: 1))", min(0.95, max(0.08, 1.0 - min(dist, 40.0) / 40.0)))
            } else if alert.condition.isRegimeCondition {
                guard let b = snap.marketBreadth else { return ("待宽度数据", 0.1) }
                if hit { return ("已触发！全A宽度 \(Fmt.num(b, digits: 1))%", 1.0) }
                let dist = max(0, b - alert.threshold)
                return ("距冰点还差 \(Fmt.num(dist, digits: 1))%", min(0.95, max(0.08, 1.0 - min(dist, 50.0) / 50.0)))
            } else {
                guard let c = cur, abs(c) > 1e-6 else { return ("等待最新价", 0.1) }
                let diffPct = (alert.threshold / c - 1.0) * 100.0
                if hit { return ("已触发！当前 \(Fmt.num(c, digits: 2))\(alert.unit)", 1.0) }
                let dist = abs(diffPct)
                let ratio = min(0.95, max(0.08, 1.0 - min(dist, 25.0) / 25.0))
                return ("距目标还差 \(Fmt.signed(diffPct, digits: 2, suffix: "%"))", ratio)
            }
        }()

        let marketTag: String = {
            if alert.condition.isRegimeCondition || alert.market == "REGIME" { return "宽度" }
            if alert.market == "MACRO" { return "宏观" }
            if alert.market == "EVA" { return "估值" }
            return alert.market
        }()

        let metricReadout: String = {
            if alert.condition.isValuationCondition { return "温度 \(Fmt.num(snap.valTemp, digits: 1))°" }
            if alert.condition.isQuantCondition { return "评分 \(Fmt.num(snap.quantScore, digits: 0))分" }
            if alert.condition.isRsiCondition { return "RSI(14) \(Fmt.num(snap.rsi14, digits: 1))" }
            if alert.condition.isRegimeCondition { return "全A宽度 \(Fmt.num(snap.marketBreadth, digits: 1))%" }
            return "现值 \(Fmt.num(cur, digits: alert.market == "ETF" ? 3 : 2))\(alert.unit)"
        }()

        return VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 8) {
                Circle().fill(statusCol).frame(width: 8, height: 8)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(alert.assetTitle)
                            .font(.system(size: 15, weight: .bold))
                            .foregroundStyle(theme.ink)
                            .lineLimit(1)
                        Text(marketTag)
                            .font(.system(size: 9.5, weight: .bold))
                            .foregroundStyle(theme.blue)
                            .padding(.horizontal, 5.5).padding(.vertical, 1.5)
                            .background(Capsule().fill(theme.blue.opacity(0.13)))
                        Text("\(snap.sourceLabel) \(snap.quoteTime)")
                            .font(.system(size: 9, weight: .semibold, design: .monospaced))
                            .foregroundStyle(snap.isFresh ? theme.rawGreen : theme.orange)
                            .padding(.horizontal, 5.5).padding(.vertical, 1.5)
                            .background(Capsule().fill((snap.isFresh ? theme.rawGreen : theme.orange).opacity(0.12)))
                        if hit {
                            Text("已触发")
                                .font(.system(size: 9.5, weight: .heavy))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 6).padding(.vertical, 1.5)
                                .background(Capsule().fill(theme.rawRed))
                        }
                    }
                    Text("条件：\(alert.condition.symbol) \(Fmt.num(shownThreshold, digits: thresholdDigits))\(condUnit)" + (alert.note.isEmpty ? "" : " · \(alert.note)"))
                        .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                        .foregroundStyle(hit ? theme.rawRed : theme.accent)
                        .lineLimit(1)
                }
                Spacer()
                Toggle("", isOn: Binding(get: { alert.enabled }, set: { _ in RadarHaptics.light(); store.toggleAlert(id: alert.id) }))
                    .labelsHidden()
                    .scaleEffect(0.84)
            }

            HStack {
                Text(metricReadout)
                    .font(.system(size: 11.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(theme.inkSecondary)
                if let dp = dayPct, !alert.condition.isValuationCondition && !alert.condition.isQuantCondition && !alert.condition.isRsiCondition && !alert.condition.isRegimeCondition {
                    Text(Fmt.signed(dp, digits: 2, suffix: "%"))
                        .font(.system(size: 11, weight: .semibold, design: .monospaced))
                        .foregroundStyle(dp >= 0 ? theme.upRed : theme.downGreen)
                }
                Spacer()
                Text(gapText)
                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                    .foregroundStyle(hit ? theme.rawRed : theme.inkMuted)
            }

            ProgressBarSlim(ratio: progressRatio, color: hit ? theme.rawRed : theme.accent).frame(height: 5)

            HStack(spacing: 8) {
                Button {
                    let targetId = alert.symbol.isEmpty ? alert.assetId : alert.symbol
                    dismiss()
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                        if alert.condition.isRegimeCondition || alert.market == "REGIME" {
                            router.push(.aShareDeepHub(initialTab: 0))
                        } else if alert.market == "EVA" {
                            router.push(.valuationDetail(code: alert.assetId))
                        } else {
                            router.openSmartAsset(id: targetId)
                        }
                    }
                } label: {
                    Label("看详情", systemImage: "chart.xyaxis.line")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(theme.blue)
                        .padding(.horizontal, 10).padding(.vertical, 5.5)
                        .background(Capsule().fill(theme.blue.opacity(0.12)))
                }.buttonStyle(.plain)

                Button {
                    RadarHaptics.light()
                    activeSheet = .edit(alert)
                } label: {
                    Label("编辑", systemImage: "pencil")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(theme.accent)
                        .padding(.horizontal, 10).padding(.vertical, 5.5)
                        .background(Capsule().fill(theme.accent.opacity(0.12)))
                }.buttonStyle(.plain)

                if alert.lastTriggeredAt > 0 {
                    Button {
                        RadarHaptics.light()
                        store.resetAlertTriggerState(id: alert.id)
                    } label: {
                        Label("重触", systemImage: "arrow.counterclockwise")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(theme.teal)
                            .padding(.horizontal, 9).padding(.vertical, 5.5)
                            .background(Capsule().fill(theme.teal.opacity(0.12)))
                    }.buttonStyle(.plain)
                }

                Spacer()

                Button {
                    RadarHaptics.medium()
                    withAnimation { store.deleteAlert(id: alert.id) }
                } label: {
                    Image(systemName: "trash")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(theme.rawRed)
                        .frame(width: 28, height: 28)
                        .background(Circle().fill(theme.rawRed.opacity(0.12)))
                }.buttonStyle(.plain)
            }
        }
        .radarCard(padding: 13, highlight: hit)
    }
}

