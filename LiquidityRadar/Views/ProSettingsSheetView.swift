import SwiftUI
import UIKit

// MARK: - 5. 旗舰设置（6 大主题 + Apple Liquid Glass 透明度实时调节 + 永久数据备份导入导出 + 26 路同步诊断）

private enum SettingsSubSheet: Identifiable {
    case updateCenter
    case importBackup
    var id: String { self == .updateCenter ? "upd" : "imp" }
}

struct ProSettingsSheet: View {
    @EnvironmentObject private var store: MarketStore
    @EnvironmentObject private var router: AppRouter
    @EnvironmentObject private var updater: AppUpdateManager
    @Environment(\.radarTheme) private var theme
    @Environment(\.dismiss) private var dismiss

    @Binding var themeRaw: String
    @Binding var intlColors: Bool
    @Binding var glassOpacity: Double
    @Binding var followSystem: Bool
    @Binding var preferredLightRaw: String
    @Binding var preferredDarkRaw: String
    @Binding var compactDensity: Bool
    @AppStorage("lr.v5.syncPolicy") private var syncPolicyRaw: String = SyncPolicy.smart15m.rawValue
    @State private var subSheet: SettingsSubSheet? = nil
    @State private var importText: String = ""
    @State private var importError: String? = nil

    var body: some View {
        NavigationStack {
            List {
                Section {
                    VStack(spacing: 14) {
                        appearancePreview
                        Slider(value: $glassOpacity, in: 0.22...0.95, step: 0.01)
                            .tint(theme.accent)
                            .accessibilityLabel("内容面板浓度")
                            .accessibilityValue(glassOpacity.formatted(.percent.precision(.fractionLength(0))))
                        HStack(spacing: 8) {
                            glassPresetBtn("轻透", 0.35)
                            glassPresetBtn("标准", 0.68)
                            glassPresetBtn("浓厚", 0.88)
                        }
                    }
                    .padding(.vertical, 4)
                } header: {
                    Text("玻璃与内容面板")
                } footer: {
                    Text("滑杆调整卡片和列表的底色浓度。导航栏和悬浮控件的材质随系统版本及辅助功能设置变化。")
                }
                .listRowBackground(theme.glassListRow)

                // 2. 视觉主题（Apple 2列真机画廊 + 跟随 iOS 系统深浅自动切换 + 专业排版密度）
                Section {
                    Toggle(isOn: $followSystem) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("跟随 iOS 系统深浅色自动切换").font(.system(size: 14, weight: .bold))
                            Text("日间自动浅色皮肤，夜间自动切换暗色/OLED纯黑")
                                .font(.system(size: 11)).foregroundStyle(theme.inkMuted)
                        }
                    }
                    .tint(theme.accent)

                    if followSystem {
                        HStack(spacing: 10) {
                            VStack(alignment: .leading, spacing: 4) {
                                Label("日间浅色", systemImage: "sun.max.fill")
                                    .font(.system(size: 11, weight: .bold)).foregroundStyle(theme.orange)
                                Picker("日间浅色", selection: $preferredLightRaw) {
                                    Text("iOS 原生白").tag(AppTheme.alpine.rawValue)
                                    Text("金融时报").tag(AppTheme.ivory.rawValue)
                                }.pickerStyle(.menu)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(8).liquidGlassInset(cornerRadius: 10)

                            VStack(alignment: .leading, spacing: 4) {
                                Label("夜间暗色", systemImage: "moon.stars.fill")
                                    .font(.system(size: 11, weight: .bold)).foregroundStyle(theme.blue)
                                Picker("夜间暗色", selection: $preferredDarkRaw) {
                                    Text("极夜纯黑").tag(AppTheme.pureBlack.rawValue)
                                    Text("曜石流金").tag(AppTheme.obsidian.rawValue)
                                    Text("深海蓝鲸").tag(AppTheme.midnight.rawValue)
                                    Text("华尔街翡翠").tag(AppTheme.emerald.rawValue)
                                }.pickerStyle(.menu)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(8).liquidGlassInset(cornerRadius: 10)
                        }
                        .padding(.vertical, 4)
                    } else {
                        LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                            ForEach(AppTheme.allCases) { item in
                                miniPhoneThemeCard(item)
                            }
                        }
                        .padding(.vertical, 6)
                    }

                    Toggle(isOn: $compactDensity) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("紧凑专业终端排版").font(.system(size: 14, weight: .semibold))
                            Text("收紧卡片内边距，同屏展示更多行情与量化因子")
                                .font(.system(size: 11)).foregroundStyle(theme.inkMuted)
                        }
                    }
                    .tint(theme.accent)
                } header: {
                    Text("Apple 级主题画廊与外观适配")
                }
                .listRowBackground(theme.glassListRow)

                // 3. 涨跌色习惯
                Section("行情涨跌色彩习惯") {
                    Toggle(isOn: $intlColors) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(intlColors ? "国际模式：绿涨红跌" : "国内模式：红涨绿跌").font(.system(size: 14.5, weight: .semibold))
                            HStack(spacing: 8) {
                                DeltaPill(text: "+2.35%", direction: 1)
                                DeltaPill(text: "-1.42%", direction: -1)
                            }
                        }
                    }
                }
                .listRowBackground(theme.glassListRow)

                FeedbackPreferences()

                // 4. 永久用户数据保护与备份
                Section {
                    HStack {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Documents 永久保险库已启用")
                                .font(.system(size: 14, weight: .bold)).foregroundStyle(theme.ink)
                            Text("已自动守护：自选 \(store.universalWatchlist.count) · 持仓 \(PortfolioLedgerStore.shared.positions.count) · 预警 \(store.alerts.count) · 定投 \(DCAPlanStore.shared.plans.count)")
                                .font(.system(size: 11, design: .monospaced)).foregroundStyle(theme.inkMuted)
                        }
                        Spacer()
                        Image(systemName: "checkmark.shield.fill").foregroundStyle(theme.rawGreen)
                    }

                    Button {
                        let json = UserDataVault.shared.exportJSONString(
                            universalWatchlist: store.universalWatchlist,
                            watchlistIds: store.watchlistIds,
                            alerts: store.alerts,
                            positions: PortfolioLedgerStore.shared.positions,
                            ledgerAccount: PortfolioLedgerStore.shared.account,
                            dcaPlans: DCAPlanStore.shared.plans
                        )
                        UIPasteboard.general.string = json
                        RadarHaptics.medium()
                        store.showToast("已复制备份，包含账户资金、持仓和流水，请妥善保管")
                    } label: {
                        Label("一键复制全部数据备份 JSON", systemImage: "doc.on.doc.fill")
                            .font(.system(size: 13.5, weight: .semibold)).foregroundStyle(theme.accent)
                    }

                    Button {
                        importText = ""
                        importError = nil
                        subSheet = .importBackup
                    } label: {
                        Label("从备份 JSON 恢复全部数据", systemImage: "square.and.arrow.down.fill")
                            .font(.system(size: 13.5, weight: .semibold)).foregroundStyle(theme.blue)
                    }
                } header: {
                    Text("用户数据防丢与跨签名迁移备份")
                } footer: {
                    Text("覆盖安装新版观潮会自动保留全部数据；若在全能签更换了证书或 Bundle ID，可先复制备份再在新包中一键恢复。")
                        .font(.system(size: 11)).foregroundStyle(theme.inkMuted)
                }
                .listRowBackground(theme.glassListRow)

                // 5. 同步策略
                Section("启动速度与数据同步策略") {
                    ForEach(SyncPolicy.allCases) { p in
                        Button {
                            RadarHaptics.selection()
                            syncPolicyRaw = p.rawValue
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(p.title).font(.system(size: 14, weight: .semibold)).foregroundStyle(theme.ink)
                                    Text(p.subtitle).font(.system(size: 11.5)).foregroundStyle(theme.inkMuted)
                                }
                                Spacer()
                                if syncPolicyRaw == p.rawValue { Image(systemName: "checkmark").foregroundStyle(theme.accent).fontWeight(.bold) }
                            }
                        }
                    }
                }
                .listRowBackground(theme.glassListRow)

                // 6. 通道诊断
                Section {
                    HStack {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("双层 26 路永不停更实时同步").font(.system(size: 14.5, weight: .bold))
                            Text("状态：\(store.lastSyncText)").font(.system(size: 12, design: .monospaced)).foregroundStyle(theme.inkMuted)
                        }
                        Spacer()
                        Button {
                            RadarHaptics.medium()
                            Task { await store.refreshAll(silent: false) }
                        } label: {
                            if store.isSyncing { ProgressView() } else {
                                Text("全量刷新").font(.system(size: 12.5, weight: .bold)).foregroundStyle(theme.onAccent)
                                    .padding(.horizontal, 11).padding(.vertical, 6).background(Capsule().fill(theme.accent))
                            }
                        }
                        .buttonStyle(.borderless)
                        .disabled(store.isSyncing)
                    }

                    Button {
                        router.dismissOverlaysAndPush(.dataHealthCenter)
                    } label: {
                        HStack {
                            Label("打开数据鲜度与 26 路通道诊断中心", systemImage: "checkmark.shield.fill")
                                .font(.system(size: 13.5, weight: .bold)).foregroundStyle(theme.accent)
                            Spacer()
                            Image(systemName: "chevron.right").font(.system(size: 11)).foregroundStyle(theme.inkMuted)
                        }
                    }
                } header: {
                    Text("实时直连通道延迟 (\(store.channels.filter(\.ok).count)/\(max(store.channels.count, 20)))")
                }
                .listRowBackground(theme.glassListRow)

                // 7. 应用更新
                Section("应用更新 · 全能签软件源 & 离线库热更新") {
                    Button {
                        subSheet = .updateCenter
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: "arrow.down.app.fill")
                                .font(.system(size: 18))
                                .foregroundStyle(theme.accent)
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 6) {
                                    Text("检查新版 / 全能签软件源 / 离线库热更新")
                                        .font(.system(size: 14, weight: .bold)).foregroundStyle(theme.ink)
                                    if updater.hasNewerAppVersion {
                                        Text("NEW").font(.system(size: 9.5, weight: .bold, design: .monospaced))
                                            .foregroundStyle(.white)
                                            .padding(.horizontal, 6).padding(.vertical, 2)
                                            .background(Capsule().fill(theme.rawRed))
                                    }
                                }
                                Text(updater.lastCheckMessage)
                                    .font(.system(size: 11.5)).foregroundStyle(theme.inkMuted).lineLimit(1)
                            }
                            Spacer()
                            Image(systemName: "chevron.right").font(.system(size: 11)).foregroundStyle(theme.inkMuted)
                        }
                    }

                    Button {
                        UIPasteboard.general.string = AppUpdateManager.cdnSourceURL
                        RadarHaptics.light()
                        store.showToast("已复制全能签软件源链接，去全能签→软件源粘贴")
                    } label: {
                        Label("一键复制全能签专属软件源链接", systemImage: "doc.on.doc.fill")
                            .font(.system(size: 13.5, weight: .semibold)).foregroundStyle(theme.accent)
                    }
                }
                .listRowBackground(theme.glassListRow)

                Section("维护") {
                    Button(role: .destructive) { store.resetCacheToBundled() } label: {
                        Label("恢复内置行情基线快照（不删自选/持仓）", systemImage: "arrow.counterclockwise")
                    }
                    HStack {
                        Text("版本")
                        Spacer()
                        Text("v\(updater.currentVersion) · SwiftUI").font(.system(size: 13, design: .monospaced)).foregroundStyle(theme.inkMuted)
                    }
                }
                .listRowBackground(theme.glassListRow)
            }
            .scrollContentBackground(.hidden)
            .background(AmbientCanvasBackground())
            .navigationTitle("终端设置与外观")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .navigationBarTrailing) { Button("完成") { dismiss() }.fontWeight(.semibold) } }
            .sheet(item: $subSheet) { mode in
                switch mode {
                case .updateCenter:
                    AppUpdateCenterSheet()
                        .environmentObject(store)
                        .environmentObject(updater)
                        .environment(\.radarTheme, theme)
                        .preferredColorScheme(theme.colorScheme)
                        .liquidGlassSheetBackdrop()
                case .importBackup:
                    importBackupSheet
                        .environment(\.radarTheme, theme)
                        .preferredColorScheme(theme.colorScheme)
                        .liquidGlassSheetBackdrop()
                }
            }
        }
    }

    private func miniPhoneThemeCard(_ item: AppTheme) -> some View {
        let selected = (themeRaw == item.rawValue)
        let preview = RadarThemeTokens(mode: item, intlColors: intlColors, glassOpacity: glassOpacity)
        return Button {
            RadarHaptics.selection()
            withAnimation(.easeInOut(duration: 0.22)) { themeRaw = item.rawValue }
        } label: {
            VStack(alignment: .leading, spacing: 7) {
                // Mini iPhone 屏幕预览
                VStack(alignment: .leading, spacing: 5) {
                    HStack {
                        Capsule().fill(preview.ink.opacity(0.28)).frame(width: 24, height: 3)
                        Spacer()
                        Circle().fill(preview.accent).frame(width: 6, height: 6)
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text("沪深300").font(.system(size: 8.5, weight: .bold)).foregroundStyle(preview.ink)
                            Spacer()
                            Text("+1.6%").font(.system(size: 8, weight: .heavy, design: .monospaced)).foregroundStyle(preview.upRed)
                        }
                        HStack(spacing: 3) {
                            RoundedRectangle(cornerRadius: 2).fill(preview.upRed.opacity(0.85)).frame(height: 5)
                            RoundedRectangle(cornerRadius: 2).fill(preview.accent).frame(height: 5)
                            RoundedRectangle(cornerRadius: 2).fill(preview.downGreen.opacity(0.85)).frame(height: 5)
                        }
                    }
                    .padding(6)
                    .background(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(preview.surfaceElevated)
                            .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(preview.hairline, lineWidth: 0.6))
                    )
                }
                .padding(8)
                .background(
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .fill(preview.bg)
                        .overlay(
                            RoundedRectangle(cornerRadius: 11, style: .continuous)
                                .strokeBorder(selected ? theme.accent : preview.hairline, lineWidth: selected ? 2.0 : 0.8)
                        )
                )

                HStack(spacing: 4) {
                    VStack(alignment: .leading, spacing: 1.5) {
                        Text(item.title)
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(theme.ink)
                            .lineLimit(1)
                        Text(item.styleTag)
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(preview.accent)
                    }
                    Spacer(minLength: 2)
                    if selected {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 15))
                            .foregroundStyle(theme.accent)
                    }
                }
                .padding(.horizontal, 2)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var appearancePreview: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text("面板浓度")
                    .font(.subheadline)
                    .foregroundStyle(theme.inkSecondary)
                Text(glassOpacity, format: .percent.precision(.fractionLength(0)))
                    .font(.title2.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(theme.ink)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .radarCard(padding: 14)
            Image(systemName: "waveform.path.ecg")
                .font(.title2.weight(.medium))
                .foregroundStyle(theme.ink)
                .frame(width: 54, height: 54)
                .radarFloatingGlass(in: Circle())
        }
        .padding(12)
        .background(
            LinearGradient(colors: [theme.accent.opacity(0.40), theme.bg, theme.blue.opacity(0.50)],
                           startPoint: .bottomLeading, endPoint: .topTrailing),
            in: RoundedRectangle(cornerRadius: 28, style: .continuous)
        )
        .accessibilityHidden(true)
    }

    private func glassPresetBtn(_ title: String, _ val: Double) -> some View {
        let active = abs(glassOpacity - val) < 0.04
        return Button {
            RadarHaptics.selection()
            glassOpacity = val
        } label: {
            Text(title)
                .font(.subheadline.weight(active ? .semibold : .regular))
                .foregroundStyle(active ? theme.onAccent : theme.inkSecondary)
                .frame(maxWidth: .infinity)
                .frame(minHeight: 44)
                .background(Capsule().fill(active ? theme.accent : theme.cardSecondary))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(active ? .isSelected : [])
    }

    private var importBackupSheet: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 12) {
                Text("请先导出当前数据。新版备份会整体替换持仓、交易、现金和预约分红，包括空账户。旧版仅恢复非空持仓，原现金不变。其他列表仅恢复非空项。")
                    .font(.system(size: 12.5)).foregroundStyle(theme.inkSecondary)

                TextEditor(text: $importText)
                    .font(.system(size: 11.5, design: .monospaced))
                    .frame(minHeight: 180)
                    .padding(8)
                    .liquidGlassInset(cornerRadius: 12)

                if let err = importError {
                    Text(err).font(.system(size: 12, weight: .semibold)).foregroundStyle(theme.rawRed)
                }

                HStack(spacing: 10) {
                    Button("粘贴剪贴板") {
                        importText = UIPasteboard.general.string ?? ""
                    }
                    .font(.system(size: 13.5, weight: .semibold)).foregroundStyle(theme.inkSecondary)
                    .frame(maxWidth: .infinity).padding(.vertical, 12)
                    .background(RoundedRectangle(cornerRadius: 12).fill(theme.cardSecondary))

                    Button("立即恢复数据") {
                        switch UserDataVault.shared.parseImportJSON(importText) {
                        case .success(let payload):
                        if payload.ledgerAccount != nil || !payload.positions.isEmpty {
                            let book = PortfolioLedgerStore.shared
                            guard book.replaceAll(payload.positions, account: payload.ledgerAccount) else {
                                importError = book.failure
                                return
                            }
                        }
                        store.applyBackupPayload(payload)
                            if !payload.dcaPlans.isEmpty || !payload.executions.isEmpty {
                                let plans = DCAPlanStore.shared
                                plans.replaceAllPlans(payload.dcaPlans.isEmpty ? plans.plans : payload.dcaPlans, executions: payload.executions)
                            }
                            if let limit = payload.monthlyDCALimit { DCAPlanStore.shared.setMonthlyLimit(limit) }
                            if let go = payload.glassOpacity { glassOpacity = go }
                            if let th = payload.themeRaw { themeRaw = th }
                            if let ic = payload.intlColors { intlColors = ic }
                            RadarHaptics.medium()
                            store.showToast("数据恢复成功！自选 \(payload.universalWatchlist.count) · 持仓 \(payload.positions.count) · 预警 \(payload.alerts.count) · 定投 \(payload.dcaPlans.count)")
                            subSheet = nil
                        case .failure(let err):
                            importError = err.localizedDescription
                        }
                    }
                    .font(.system(size: 13.5, weight: .bold)).foregroundStyle(theme.onAccent)
                    .frame(maxWidth: .infinity).padding(.vertical, 12)
                    .background(RoundedRectangle(cornerRadius: 12).fill(theme.accent))
                }
                Spacer()
            }
            .padding(16)
            .background(AmbientCanvasBackground())
            .navigationTitle("导入备份恢复")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) { Button("关闭") { subSheet = nil } }
            }
        }
    }
}
