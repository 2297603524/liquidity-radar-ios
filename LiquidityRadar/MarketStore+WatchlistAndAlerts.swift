import Foundation
import SwiftUI
import UserNotifications

extension MarketStore {
    // MARK: - Watchlist & Alerts (双持久化：UserDefaults + Documents 永久保险库，更新绝不丢失用户数据)

    func loadUserPreferences() {
        let vault = UserDataVault.shared.loadVault()
        let firstLaunch = !UserDataVault.shared.hasSeededBefore
        let defaults = UserDefaults.standard
        if defaults.object(forKey: "lr.v5.theme") == nil, let theme = vault?.themeRaw {
            defaults.set(theme, forKey: "lr.v5.theme")
        }
        if defaults.object(forKey: "lr.v5.intlColors") == nil, let intl = vault?.intlColors {
            defaults.set(intl, forKey: "lr.v5.intlColors")
        }
        if defaults.object(forKey: "lr.v12.glassOpacity") == nil, let opacity = vault?.glassOpacity {
            defaults.set(opacity, forKey: "lr.v12.glassOpacity")
        }

        if let saved = UserDefaults.standard.stringArray(forKey: watchlistKey), !saved.isEmpty {
            watchlistIds = saved
        } else if let vIds = vault?.watchlistIds, !vIds.isEmpty {
            watchlistIds = vIds
            UserDefaults.standard.set(vIds, forKey: watchlistKey)
        } else {
            watchlistIds = ["gold", "silver", "oil", "dxy", "hs300Erp", "margin", "netLiq"]
        }

        // 优先读 UserDefaults；若覆盖安装后 UserDefaults 缺失则从 Documents 保险库恢复；仅首次全新安装才写入默认示例
        if let rawW = UserDefaults.standard.data(forKey: universalWatchlistKey),
           let decodedW = try? JSONDecoder().decode([UniversalWatchItem].self, from: rawW) {
            universalWatchlist = decodedW
        } else if let vWatch = vault?.universalWatchlist, !vWatch.isEmpty {
            universalWatchlist = vWatch
            if let enc = try? JSONEncoder().encode(vWatch) {
                UserDefaults.standard.set(enc, forKey: universalWatchlistKey)
            }
        } else if firstLaunch {
            var migrated: [UniversalWatchItem] = watchlistIds.compactMap { cid in
                guard let dest = Self.catalog.first(where: { $0.id == cid }) else { return nil }
                return UniversalWatchItem(kind: .catalog, key: dest.id, title: dest.title, subtitle: dest.subtitle, market: "MACRO", currency: dest.unit)
            }
            migrated.append(contentsOf: [
                UniversalWatchItem(kind: .stock, key: "sh600519", title: "贵州茅台", subtitle: "A股 600519 · 白酒", market: "CN", currency: "¥", extraCode: "600519"),
                UniversalWatchItem(kind: .stock, key: "sz300750", title: "宁德时代", subtitle: "A股 300750 · 电池", market: "CN", currency: "¥", extraCode: "300750"),
                UniversalWatchItem(kind: .etf, key: "sh510300", title: "沪深300ETF华泰柏瑞", subtitle: "ETF 510300", market: "ETF", currency: "¥", extraCode: "510300"),
                UniversalWatchItem(kind: .valuation, key: "SH000300", title: "沪深300", subtitle: "宽基蓝筹估值", market: "EVA", currency: "", extraCode: "SH000300"),
                UniversalWatchItem(kind: .valuation, key: "HKHSTECH", title: "恒生科技", subtitle: "港股科技估值", market: "EVA", currency: "", extraCode: "HKHSTECH")
            ])
            universalWatchlist = migrated
            saveUniversalWatchlist()
        }

        // 空自选是有效状态。以统一列表为准，避免重启后默认品种重新点亮。
        watchlistIds = universalWatchlist.filter { $0.kind == .catalog }.map(\.key)
        defaults.set(watchlistIds, forKey: watchlistKey)

        if let raw = UserDefaults.standard.data(forKey: alertsKey),
           let decoded = try? JSONDecoder().decode([PriceAlert].self, from: raw) {
            alerts = decoded
        } else if let vAlerts = vault?.alerts, !vAlerts.isEmpty {
            alerts = vAlerts
            if let enc = try? JSONEncoder().encode(vAlerts) {
                UserDefaults.standard.set(enc, forKey: alertsKey)
            }
        } else if firstLaunch {
            alerts = [
                PriceAlert(assetId: "vix", assetTitle: "VIX 恐慌指数", unit: "", condition: .above, threshold: 25.0, enabled: true, note: "情绪恐慌区间，逆向布局窗口"),
                PriceAlert(assetId: "realYield", assetTitle: "10Y 实际利率", unit: "%", condition: .below, threshold: 2.0, enabled: true, note: "美元真实融资成本回落"),
                PriceAlert(assetId: "hs300Erp", assetTitle: "沪深300 股债ERP", unit: "%", condition: .above, threshold: 6.2, enabled: true, note: "A 股进入极高配置性价比区间"),
                PriceAlert(assetId: "gold", assetTitle: "COMEX 黄金", unit: "$", condition: .above, threshold: 3800.0, enabled: true, note: "金价新高突破"),
                PriceAlert(assetId: "dxy", assetTitle: "美元指数 DXY", unit: "", condition: .below, threshold: 100.0, enabled: true, note: "美元走弱释放全球流动性"),
                PriceAlert(assetId: "margin", assetTitle: "A 股两融余额", unit: "亿", condition: .above, threshold: 23000.0, enabled: true, note: "杠杆资金突破加速")
            ]
            saveAlerts()
        }

        if let rawH = UserDefaults.standard.data(forKey: alertHistoryKey),
           let hist = try? JSONDecoder().decode([AlertTriggerRecord].self, from: rawH) {
            alertHistory = hist
        }
        if let rawP = UserDefaults.standard.data(forKey: alertPrefsKey),
           let prefs = try? JSONDecoder().decode(AlertPushPreferences.self, from: rawP) {
            alertPrefs = prefs
        }

        UserDataVault.shared.updateVault(
            universalWatchlist: universalWatchlist,
            watchlistIds: watchlistIds,
            alerts: alerts
        )
    }

    func applyBackupPayload(_ payload: UserDataBackupPayload) {
        if !payload.universalWatchlist.isEmpty {
            universalWatchlist = payload.universalWatchlist
            saveUniversalWatchlist()
        }
        if payload.universalWatchlist.isEmpty && !payload.watchlistIds.isEmpty {
            let legacy = payload.watchlistIds.compactMap { key in Self.catalog.first { $0.id == key } }
            if !legacy.isEmpty {
                universalWatchlist = legacy.map { UniversalWatchItem(kind: .catalog, key: $0.id, title: $0.title, subtitle: $0.subtitle, market: "MACRO", currency: $0.unit) }
                saveUniversalWatchlist()
            }
        }
        if !payload.alerts.isEmpty {
            alerts = payload.alerts
            saveAlerts()
        }
        if !payload.searchHistory.isEmpty {
            UserDataVault.shared.saveSearchHistory(payload.searchHistory)
        }
        if let t = payload.themeRaw {
            UserDefaults.standard.set(t, forKey: "lr.v5.theme")
        }
        if let ic = payload.intlColors {
            UserDefaults.standard.set(ic, forKey: "lr.v5.intlColors")
        }
        if let go = payload.glassOpacity {
            UserDefaults.standard.set(go, forKey: "lr.v12.glassOpacity")
        }
        UserDataVault.shared.updateVault()
    }

    func saveUniversalWatchlist() {
        if let encoded = try? JSONEncoder().encode(universalWatchlist) {
            UserDefaults.standard.set(encoded, forKey: universalWatchlistKey)
        }
        let syncedCatalog = universalWatchlist.filter { $0.kind == .catalog }.map(\.key)
        watchlistIds = syncedCatalog
        UserDefaults.standard.set(watchlistIds, forKey: watchlistKey)
        UserDataVault.shared.updateVault(universalWatchlist: universalWatchlist, watchlistIds: watchlistIds)
    }

    func restoreDefaultWatchlist() {
        let defaults: [UniversalWatchItem] = [
            "gold", "hs300Erp", "realYield", "dxy", "margin", "netLiq", "nasdaq"
        ].compactMap { cid in
            guard let d = Self.catalog.first(where: { $0.id == cid }) else { return nil }
            return UniversalWatchItem(kind: .catalog, key: d.id, title: d.title, subtitle: d.subtitle, market: "MACRO", currency: d.unit)
        } + [
            UniversalWatchItem(kind: .stock, key: "sh600519", title: "贵州茅台", subtitle: "A股 600519 · 白酒", market: "CN", currency: "¥", extraCode: "600519"),
            UniversalWatchItem(kind: .stock, key: "sz300750", title: "宁德时代", subtitle: "A股 300750 · 电池", market: "CN", currency: "¥", extraCode: "300750"),
            UniversalWatchItem(kind: .etf, key: "sh510300", title: "沪深300ETF华泰柏瑞", subtitle: "ETF 510300", market: "ETF", currency: "¥", extraCode: "510300"),
            UniversalWatchItem(kind: .valuation, key: "SH000300", title: "沪深300", subtitle: "宽基蓝筹估值", market: "EVA", currency: "", extraCode: "SH000300"),
            UniversalWatchItem(kind: .valuation, key: "HKHSTECH", title: "恒生科技", subtitle: "港股科技估值", market: "EVA", currency: "", extraCode: "HKHSTECH")
        ]
        universalWatchlist = defaults
        saveUniversalWatchlist()
        showToast("已恢复 12 项全市场旗舰自选")
    }

    func isWatched(_ id: String) -> Bool {
        isUniversalWatched(kind: .catalog, key: id) || watchlistIds.contains(id)
    }

    func isUniversalWatched(kind: WatchAssetKind, key: String) -> Bool {
        watchedKeys.contains((kind.rawValue + ":" + key).lowercased())
    }

    func toggleUniversalWatch(_ item: UniversalWatchItem) {
        if let idx = universalWatchlist.firstIndex(where: { $0.kind == item.kind && $0.key.caseInsensitiveCompare(item.key) == .orderedSame }) {
            universalWatchlist.remove(at: idx)
            saveUniversalWatchlist()
            showToast("已移出自选：\(item.title)")
        } else {
            universalWatchlist.insert(item, at: 0)
            saveUniversalWatchlist()
            showToast("已加入自选：\(item.title)")
        }
    }

    func removeUniversalWatch(id: String) {
        universalWatchlist.removeAll { $0.id == id }
        saveUniversalWatchlist()
    }

    func pinUniversalWatchToTop(id: String) {
        guard let idx = universalWatchlist.firstIndex(where: { $0.id == id }), idx > 0 else { return }
        let item = universalWatchlist.remove(at: idx)
        universalWatchlist.insert(item, at: 0)
        saveUniversalWatchlist()
        showToast("已置顶：\(item.title)")
    }

    func moveUniversalWatch(from source: IndexSet, to destination: Int) {
        universalWatchlist.move(fromOffsets: source, toOffset: destination)
        saveUniversalWatchlist()
    }

    func toggleWatchlist(_ id: String) {
        if let dest = Self.catalog.first(where: { $0.id == id }) {
            toggleUniversalWatch(UniversalWatchItem(kind: .catalog, key: dest.id, title: dest.title, subtitle: dest.subtitle, market: "MACRO", currency: dest.unit))
        } else if let idx = watchlistIds.firstIndex(of: id) {
            watchlistIds.remove(at: idx)
            UserDefaults.standard.set(watchlistIds, forKey: watchlistKey)
        } else {
            watchlistIds.insert(id, at: 0)
            UserDefaults.standard.set(watchlistIds, forKey: watchlistKey)
        }
    }

    func saveAlerts() {
        if let encoded = try? JSONEncoder().encode(alerts) {
            UserDefaults.standard.set(encoded, forKey: alertsKey)
        }
        UserDataVault.shared.updateVault(alerts: alerts)
        let activeIDs = Set(alerts.map(\.id))
        if !lastHookHit.isEmpty { lastHookHit = lastHookHit.filter { activeIDs.contains($0.key) } }
        lastLocalHit = lastLocalHit.filter { activeIDs.contains($0.key) }
        if !hasEnabledAlerts { AlertBackgroundScheduler.scheduleNextRefresh(hasEnabledAlerts: false) }
        recomputeTriggeredAlertCount()
        Task {
            await self.hydrateAlertDBCache()
            await self.refreshAlertQuotes()
        }
    }

    func saveAlertHistory() {
        if let encoded = try? JSONEncoder().encode(Array(alertHistory.prefix(120))) {
            UserDefaults.standard.set(encoded, forKey: alertHistoryKey)
        }
    }

    func clearAlertHistory() {
        alertHistory.removeAll()
        saveAlertHistory()
        showToast("已清空预警触发记录")
    }

    func updateAlertPrefs(_ next: AlertPushPreferences) {
        alertPrefs = next
        if let enc = try? JSONEncoder().encode(next) {
            UserDefaults.standard.set(enc, forKey: alertPrefsKey)
        }
        if notificationsAuthorized {
            Task {
                await AlertScheduleManager.syncDailyCalendarNotifications(prefs: alertPrefs)
                await checkNotificationChannels()
            }
        }
    }

    func checkNotificationChannels() async {
        let center = UNUserNotificationCenter.current()
        let settings = await center.notificationSettings()
        let status = settings.authorizationStatus
        let nextAuth = status == .authorized || status == .provisional || status == .ephemeral
        if alertAuthStatus != status { alertAuthStatus = status }
        if notificationsAuthorized != nextAuth { notificationsAuthorized = nextAuth }
        let enabled = [alertPrefs.morningBriefEnabled, alertPrefs.dcaWindowEnabled, alertPrefs.closeRecapEnabled].filter { $0 }.count * 5
        let queued = await center.pendingNotificationRequests().filter { $0.identifier.hasPrefix("gc_daily_") }.count
        let sound = settings.soundSetting == .enabled ? "开" : "关"
        let banner = settings.alertSetting == .enabled && settings.alertStyle != .none ? "开" : "关"
        let bg = UIApplication.shared.backgroundRefreshStatus == .available ? "可用" : "受限"
        let quiet = AlertScheduleManager.isInQuietHours(alertPrefs) ? " · 勿扰中" : ""
        let lock = settings.lockScreenSetting == .enabled ? "开" : "关"
        let list = settings.notificationCenterSetting == .enabled ? "开" : "关"
        let errors = ["gc.schedule.error", "gc.refresh.error"].compactMap { UserDefaults.standard.string(forKey: $0) }
        notificationDiagnosis = "横幅 \(banner) · 锁屏 \(lock) · 通知中心 \(list)\n声音 \(sound) · 后台刷新\(bg)\(quiet) · 定时任务 \(queued)/\(enabled)" + errors.map { " · " + $0 }.joined()
    }

    func testWebhookPush() async -> (ok: Bool, detail: String) {
        let res = await AlertWebhookDispatcher.send(
            urlString: alertPrefs.webhookURL,
            title: "观潮预警通道实测",
            body: "这是由观潮客户端发出的 Webhook 测试。"
        )
        showToast(res.detail)
        return res
    }

    func generatePortfolioAlerts(positions: [PortfolioPosition], takeProfitPct: Double = 20.0, stopLossPct: Double = 10.0) {
        var added = 0
        for pos in positions where pos.shares > 0 && pos.costPrice > 0 {
            let curUnit = pos.market == "US" || pos.market == "CRYPTO" ? "$" : (pos.market == "HK" ? "HK$" : "¥")
            let tpPrice = ((pos.costPrice * (1.0 + takeProfitPct / 100.0)) * 100).rounded() / 100
            let slPrice = ((pos.costPrice * (1.0 - stopLossPct / 100.0)) * 100).rounded() / 100
            let hasTP = alerts.contains { $0.symbol.caseInsensitiveCompare(pos.symbol) == .orderedSame && $0.condition == .above && abs($0.threshold - tpPrice) < 0.05 }
            let hasSL = alerts.contains { $0.symbol.caseInsensitiveCompare(pos.symbol) == .orderedSame && $0.condition == .below && abs($0.threshold - slPrice) < 0.05 }
            if !hasTP {
                alerts.insert(PriceAlert(assetId: pos.symbol, assetTitle: "\(pos.name) 止盈", unit: curUnit, condition: .above, threshold: tpPrice, note: "持仓盈利达 +\(Int(takeProfitPct))%", market: pos.market, symbol: pos.symbol, createdAt: UserDataVault.isoNow()), at: 0)
                added += 1
            }
            if !hasSL {
                alerts.insert(PriceAlert(assetId: pos.symbol, assetTitle: "\(pos.name) 止损", unit: curUnit, condition: .below, threshold: slPrice, note: "持仓回撤达 -\(Int(stopLossPct))%", market: pos.market, symbol: pos.symbol, createdAt: UserDataVault.isoNow()), at: 0)
                added += 1
            }
        }
        if added > 0 {
            saveAlerts()
            if alertAuthStatus == .notDetermined { requestNotificationPermission() }
            showToast("已为持仓自动生成 \(added) 条止盈/止损预警")
        } else {
            showToast("持仓止盈止损预警已全部存在")
        }
    }

    func generateDCAPlanAlerts(plans: [DCAPlanItem]) {
        var added = 0
        for p in plans where p.enabled {
            let existsLow = alerts.contains { $0.assetId.caseInsensitiveCompare(p.code) == .orderedSame && $0.condition == .valTempBelow }
            let existsHigh = alerts.contains { $0.assetId.caseInsensitiveCompare(p.code) == .orderedSame && $0.condition == .valTempAbove }
            if !existsLow {
                alerts.insert(PriceAlert(assetId: p.code, assetTitle: "\(p.name) 冰点加倍投", unit: "°", condition: .valTempBelow, threshold: 25.0, note: "进入深度低估区执行倍投", market: "EVA", symbol: p.code, createdAt: UserDataVault.isoNow()), at: 0)
                added += 1
            }
            if !existsHigh {
                alerts.insert(PriceAlert(assetId: p.code, assetTitle: "\(p.name) 过热止盈", unit: "°", condition: .valTempAbove, threshold: 78.0, note: "估值偏高暂停定投分批止盈", market: "EVA", symbol: p.code, createdAt: UserDataVault.isoNow()), at: 0)
                added += 1
            }
        }
        if added > 0 {
            saveAlerts()
            if alertAuthStatus == .notDetermined { requestNotificationPermission() }
            showToast("已为定投计划生成 \(added) 条温度预警")
        } else {
            showToast(plans.isEmpty ? "请先在指数详情或估值矩阵添加定投计划" : "定投计划温度预警已全部存在")
        }
    }

    func dismissActiveAlertBanner() {
        alertBannerTask?.cancel()
        activeAlertBanner = nil
    }

    func showAlertBanner(_ record: AlertTriggerRecord) {
        alertBannerTask?.cancel()
        activeAlertBanner = record
        alertBannerTask = Task {
            try? await Task.sleep(nanoseconds: 5_500_000_000)
            guard !Task.isCancelled else { return }
            if self.activeAlertBanner?.id == record.id {
                self.activeAlertBanner = nil
            }
        }
    }

    func addAlert(_ alert: PriceAlert) {
        alerts.insert(alert, at: 0)
        saveAlerts()
        if alert.enabled && alertAuthStatus == .notDetermined {
            requestNotificationPermission()
        }
        showToast("已添加预警：\(alert.assetTitle)")
    }

    func updateAlert(_ updated: PriceAlert) {
        if let idx = alerts.firstIndex(where: { $0.id == updated.id }) {
            let old = alerts[idx]
            alerts[idx] = updated
            if old.assetId != updated.assetId || old.symbol != updated.symbol || old.market != updated.market || old.condition != updated.condition || old.threshold != updated.threshold {
                alerts[idx].lastTriggeredAt = 0
                lastLocalHit[old.id] = nil
                lastHookHit[old.id] = nil
            }
            saveAlerts()
            if updated.enabled && alertAuthStatus == .notDetermined { requestNotificationPermission() }
            showToast("已更新预警：\(updated.assetTitle)")
        } else {
            addAlert(updated)
        }
    }

    func resetAlertTriggerState(id: String) {
        guard let idx = alerts.firstIndex(where: { $0.id == id }) else { return }
        alerts[idx].lastTriggeredAt = 0
        lastHookHit[id] = nil
        lastLocalHit[id] = nil
        saveAlerts()
        showToast("已重置该预警，下次满足条件将再次推送")
    }

    func deleteAlert(id: String) {
        alerts.removeAll { $0.id == id }
        saveAlerts()
        showToast("已删除该预警规则")
    }

    func clearAllAlerts() {
        alerts.removeAll()
        saveAlerts()
        showToast("已清空全部预警规则")
    }

    func restoreDefaultAlerts() {
        alerts = [
            PriceAlert(assetId: "vix", assetTitle: "VIX 恐慌指数", unit: "", condition: .above, threshold: 25.0, enabled: true, note: "情绪恐慌区间，逆向布局窗口"),
            PriceAlert(assetId: "realYield", assetTitle: "10Y 实际利率", unit: "%", condition: .below, threshold: 2.0, enabled: true, note: "美元真实融资成本回落"),
            PriceAlert(assetId: "hs300Erp", assetTitle: "沪深300 股债ERP", unit: "%", condition: .above, threshold: 6.2, enabled: true, note: "A 股进入极高配置性价比区间"),
            PriceAlert(assetId: "SH000300", assetTitle: "沪深300 估值温度", unit: "°", condition: .valTempBelow, threshold: 25.0, enabled: true, note: "核心宽基进入深度低估击球区，加倍定投", market: "EVA", symbol: "SH000300"),
            PriceAlert(assetId: "gold", assetTitle: "COMEX 黄金", unit: "$", condition: .above, threshold: 3800.0, enabled: true, note: "金价新高突破"),
            PriceAlert(assetId: "dxy", assetTitle: "美元指数 DXY", unit: "", condition: .below, threshold: 100.0, enabled: true, note: "美元走弱释放全球流动性"),
            PriceAlert(assetId: "margin", assetTitle: "A 股两融余额", unit: "亿", condition: .above, threshold: 23000.0, enabled: true, note: "杠杆资金突破加速")
        ]
        saveAlerts()
        if alertAuthStatus == .notDetermined {
            requestNotificationPermission()
        }
        showToast("已恢复 7 条推荐宏观与估值预警")
    }

    func toggleAlert(id: String) {
        if let idx = alerts.firstIndex(where: { $0.id == id }) {
            alerts[idx].enabled.toggle()
            if alerts[idx].enabled && alertAuthStatus == .notDetermined { requestNotificationPermission() }
            saveAlerts()
        }
    }

    /// 后台预热非宏观预警标的的离线价格快照、量化评分、RSI(14) 与全A市场宽度，杜绝主线程同步查 SQLite
    func hydrateAlertDBCache() async {
        cacheGeneration += 1
        let generation = cacheGeneration
        let targets = alerts.filter { Self.catalogById[$0.assetId] == nil && $0.market != "EVA" && !$0.condition.isRegimeCondition }
        let fetched = await Task.detached(priority: .utility) { () -> (prices: [String: (price: Double, pct: Double)], quants: [String: Double], rsis: [String: Double], breadthMA20: Double?, stamp: String, dates: [String: String], quantDates: [String: String]) in
            var pMap: [String: (price: Double, pct: Double)] = [:]
            var qMap: [String: Double] = [:]
            var rMap: [String: Double] = [:]
            var dates: [String: String] = [:]
            var quantDates: [String: String] = [:]
            let latestBreadth = UniverseDB.shared.fetchMarketRegimeHistory(limit: 1).first
            let quantCodes = targets.compactMap { alert -> String? in
                guard alert.condition.isQuantCondition else { return nil }
                let sym = alert.symbol.isEmpty ? alert.assetId : alert.symbol
                let cleanCode = String(sym.suffix(6))
                return (cleanCode.count == 6 && cleanCode.allSatisfy(\.isNumber)) ? cleanCode : nil
            }
            let batchQuantScores = UniverseDB.shared.fetchBatchQuantAlertScores(codes: quantCodes)
            let nonQuantCnSyms = targets.compactMap { alert -> String? in
                let sym = alert.symbol.isEmpty ? alert.assetId : alert.symbol
                return (!alert.condition.isQuantCondition && (alert.market == "CN" || sym.hasPrefix("sh") || sym.hasPrefix("sz") || sym.hasPrefix("bj"))) ? sym : nil
            }
            let batchStockSnaps = UniverseDB.shared.fetchBatchCNStockPriceSnapshots(symbolsOrCodes: nonQuantCnSyms)
            let batchFundMap = UniverseDB.shared.fetchBatchCNFunds(codes: nonQuantCnSyms.map { String($0.suffix(6)) })

            for alert in targets {
                let sym = alert.symbol.isEmpty ? alert.assetId : alert.symbol
                if alert.condition.isQuantCondition {
                    let cleanCode = String(sym.suffix(6))
                    if let hit = batchQuantScores[cleanCode], hit.symbol.caseInsensitiveCompare(sym) == .orderedSame || cleanCode == sym {
                        qMap[sym] = hit.score
                        quantDates[sym] = latestBreadth?.dt
                        continue
                    }
                }
                if alert.condition.isRsiCondition {
                    let bars = UniverseDB.shared.fetchKlineBars(symbol: sym, limit: 60)
                    if let rsiVal = bars.rsiSeries(period: 14).last?.value {
                        rMap[sym] = rsiVal
                        dates[sym] = bars.last?.dateStr
                    }
                }
                if !alert.condition.isQuantCondition && (alert.market == "CN" || sym.hasPrefix("sh") || sym.hasPrefix("sz") || sym.hasPrefix("bj")) {
                    if let snap = batchStockSnaps[sym] {
                        pMap[sym] = snap; continue
                    }
                    let code6 = String(sym.suffix(6))
                    if let fn = batchFundMap[code6], fn.symbol.caseInsensitiveCompare(sym) == .orderedSame || fn.code == sym {
                        pMap[sym] = (fn.price, fn.pct); continue
                    }
                }
                if let u = UniverseDB.shared.queryUniverseAssets(market: "ALL", query: sym).first(where: { $0.symbol.caseInsensitiveCompare(sym) == .orderedSame }) {
                    pMap[sym] = (u.price, u.pct1d)
                    if qMap[sym] == nil && u.barsCount > 0 {
                        qMap[sym] = Double(u.trendScore)
                        quantDates[sym] = u.endDate
                    }
                    
                }
            }
            return (pMap, qMap, rMap, latestBreadth?.pctAboveMa20, latestBreadth?.dt ?? "", dates, quantDates)
        }.value
        guard generation == cacheGeneration else { return }
        breadthStamp = fetched.stamp
        rsiDates = fetched.dates
        quantDates = fetched.quantDates
        alertDBPriceCache = fetched.prices
        alertQuantCache = fetched.quants
        alertRsiCache = fetched.rsis
        latestMarketBreadthMA20 = fetched.breadthMA20
        recomputeTriggeredAlertCount()
    }

    func recomputeTriggeredAlertCount() {
        let cnt = triggeredAlerts.count
        if triggeredAlertCount != cnt {
            triggeredAlertCount = cnt
            AlertBackgroundScheduler.updateAppBadge(cnt)
        }
    }

    /// 统一解析任意预警标的（61宏观 / 5504 A股 / 2041 ETF / 527 全球 / 57估值温度 / 量化评分 / RSI / 全A宽度）的现值与时效（纯内存 O(1)）
    func alertCurrentSnapshot(for alert: PriceAlert) -> (value: Double?, dayPct: Double?, valTemp: Double?, quantScore: Double?, rsi14: Double?, marketBreadth: Double?, isFresh: Bool, sourceLabel: String, quoteTime: String) {
        let sym = alert.symbol.isEmpty ? alert.assetId : alert.symbol
        let now = Date()

        // 0. 全 A 市场宽度预警
        if alert.condition.isRegimeCondition {
            if let b = latestMarketBreadthMA20 {
                return (b, nil, nil, nil, nil, b, QuoteClock.usable(breadthStamp, days: 9), "全A宽度", breadthStamp)
            }
            return (nil, nil, nil, nil, nil, nil, false, "待加载", "—")
        }

        // 1. 指数估值温度预警
        if alert.condition.isValuationCondition || alert.market == "EVA" {
            let code = sym.isEmpty ? alert.assetId : sym
            if let eva = data?.eva,
               let item = eva.items.first(where: { $0.code.caseInsensitiveCompare(code) == .orderedSame }) {
                let rep = ValuationDCAEngine.analyze(item: item, snapshot: data)
                let observed = item.peAsOf.flatMap { $0.isEmpty ? nil : $0 } ?? eva.date
                return (rep.temperature, item.pePct, rep.temperature, alertQuantCache[sym], nil, latestMarketBreadthMA20, QuoteClock.usable(observed, days: 7) && (item.pe > 0 || item.pb > 0), "估值温度", observed)
            }
            return (nil, nil, nil, nil, nil, latestMarketBreadthMA20, false, "估值缺失", "—")
        }

        // 2. 量化评分预警（读取后台预热的 Alpha/综合分）
        let qScore = alertQuantCache[sym]
        let rsiVal = alertRsiCache[sym]
        if alert.condition.isQuantCondition {
            if let q = qScore {
                return (q, nil, nil, q, rsiVal, latestMarketBreadthMA20, QuoteClock.usable(quantDates[sym] ?? "", days: 9), "离线评分", quantDates[sym] ?? "—")
            }
            return (nil, nil, nil, nil, rsiVal, latestMarketBreadthMA20, false, "待加载", "—")
        }
        if alert.condition.isRsiCondition {
            if let r = rsiVal {
                return (r, nil, nil, qScore, r, latestMarketBreadthMA20, QuoteClock.usable(rsiDates[sym] ?? "", days: 9), "日线 RSI", rsiDates[sym] ?? "—")
            }
            return (nil, nil, nil, qScore, nil, latestMarketBreadthMA20, false, "待加载", "—")
        }

        if let live = currentQuote(for: sym), alert.market != "FUT", alert.market != "CRYPTO" {
            let age = now.timeIntervalSince(live.updatedAt)
            let delayed = alert.market == "US" || alert.market == "HK" || sym.hasPrefix("hk") || sym.hasPrefix("us") || sym == "nasdaq"
            let isFresh = age >= -120 && age <= (delayed ? 1200 : 300)
            return (live.price, live.pct, nil, qScore, rsiVal, latestMarketBreadthMA20, isFresh, isFresh ? (age > 300 ? "延迟行情" : "实时") : "缓存过期", FastDateFmt.ymdHmsShanghai(live.updatedAt))
        }
        let s = series(for: alert.assetId)
        if let last = s.last {
            let daysOld = now.timeIntervalSince(last.date) / 86400.0
            let isFresh = (-0.1...4.0).contains(daysOld) && Self.catalogById[alert.assetId] != nil && FullHistoryKlineLoader.tencentSymbol(forCatalogId: sym) == nil
            return (last.value, s.dayPct, nil, qScore, rsiVal, latestMarketBreadthMA20, isFresh, isFresh ? "序列最新" : "历史快照", last.dateStr)
        }
        if let cached = alertDBPriceCache[sym] {
            return (cached.price, cached.pct, nil, qScore, rsiVal, latestMarketBreadthMA20, false, "离线参考", "待连网")
        }
        return (nil, nil, nil, qScore, rsiVal, latestMarketBreadthMA20, false, "缺失", "—")
    }

    func startAlertWatchdog() {
        guard alertWatchdogTask == nil else { return }
        alertWatchdogTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 60_000_000_000)
                guard !Task.isCancelled, let self = self else { break }
                if self.hasEnabledAlerts {
                    await self.refreshAlertQuotes()
                }
            }
        }
    }

    func stopAlertWatchdog() {
        alertWatchdogTask?.cancel()
        alertWatchdogTask = nil
    }

    func refreshAlertQuotesIfNeeded() async {
        guard hasEnabledAlerts else { return }
        if let last = lastAlertQuoteRefreshAt, Date().timeIntervalSince(last) < 45 {
            await deliverTriggeredAlertNotifications()
            return
        }
        await refreshAlertQuotes()
    }

    func runBackgroundAlertCheck() async {
        guard hasEnabledAlerts else { return }
        AlertBackgroundScheduler.scheduleNextRefresh(hasEnabledAlerts: hasEnabledAlerts)
        await hydrateAlertDBCache()
        await refreshAlertQuotes()
    }

    func refreshAlertQuotes() async {
        lastAlertQuoteRefreshAt = Date()
        let targets: [(String, String)] = alerts.compactMap { a in
            guard a.enabled, a.market != "EVA", !a.condition.isValuationCondition, !a.condition.isQuantCondition, !a.condition.isRsiCondition, !a.condition.isRegimeCondition else { return nil }
            let sym = a.symbol.isEmpty ? a.assetId : a.symbol
            if Self.catalogById[a.assetId] != nil && FullHistoryKlineLoader.tencentSymbol(forCatalogId: sym) == nil { return nil }
            return (sym, a.market)
        }
        if !targets.isEmpty {
            await refreshLiveBatchQuotes(symbols: targets, force: true, evaluateAlerts: false)
        }
        guard !Task.isCancelled else { return }
        lastAlertCheckAt = Date()
        await deliverTriggeredAlertNotifications()
    }

    func sendTestAlertNotification() {
        Task {
            let center = UNUserNotificationCenter.current()
            let settings = await center.notificationSettings()
            let status = settings.authorizationStatus
            self.alertAuthStatus = status
            if status == .notDetermined {
                let granted = (try? await center.requestAuthorization(options: [.alert, .badge, .sound])) ?? false
                self.notificationsAuthorized = granted
                self.alertAuthStatus = granted ? .authorized : .denied
                guard granted else {
                    self.showToast("未授权系统通知，请在「设置→观潮→通知」中开启")
                    return
                }
            } else if status == .denied {
                self.notificationsAuthorized = false
                self.showToast("系统通知已禁用，请点击下方「前往系统设置」开启")
                return
            } else {
                self.notificationsAuthorized = true
            }

            let content = UNMutableNotificationContent()
            content.title = "观潮 · 手机通知测试"
            content.body = "看到此消息说明系统已展示本次本地通知。点按查看沪深300。"
            let silent = AlertScheduleManager.isInQuietHours(alertPrefs, now: Date(timeIntervalSinceNow: 5))
            content.sound = silent ? nil : .default
            content.categoryIdentifier = AlertNotificationDelegate.alertCategoryId
            content.userInfo = ["assetId": "hs300", "symbol": "hs300", "market": "MACRO"]
            if #available(iOS 15.0, *) {
                content.interruptionLevel = silent ? .passive : .active
            }
            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 5.0, repeats: false)
            latestTestID = "gc_test_" + UUID().uuidString
            let req = UNNotificationRequest(identifier: latestTestID, content: content, trigger: trigger)
            do {
                try await center.add(req)
                guard self.latestTestID == req.identifier else { return }
                let statusText = silent ? "勿扰时段内测试将静默送达，5 秒后请查看通知中心" : "测试已提交，5 秒后请查看通知中心或锁屏"
                self.alertDeliveryStatus = statusText
                self.showToast(statusText)
                try? await Task.sleep(nanoseconds: 7_000_000_000)
                let delivered = await center.deliveredNotifications()
                guard self.latestTestID == req.identifier, self.alertDeliveryStatus == statusText else { return }
                self.alertDeliveryStatus = delivered.contains { $0.request.identifier == req.identifier }
                    ? (silent ? "通知中心已收到静默测试消息。" : "通知中心已收到测试消息。若未弹出，请检查横幅和专注模式。")
                    : "通知中心未查到测试消息。若未点开或清除，请检查锁屏和专注模式设置。"
            } catch {
                self.alertDeliveryStatus = "测试通知提交失败 · " + error.localizedDescription
                self.showToast(self.alertDeliveryStatus)
            }
        }
    }

    var triggeredAlerts: [PriceAlert] {
        alerts.filter { alert in
            let snap = alertCurrentSnapshot(for: alert)
            return snap.isFresh && alert.isTriggered(currentValue: snap.value, dayPct: snap.dayPct, valTemp: snap.valTemp, quantScore: snap.quantScore, rsi14: snap.rsi14, marketBreadth: snap.marketBreadth)
        }
    }

    func refreshNotificationAuthorizationStatus() {
        Task {
            let settings = await UNUserNotificationCenter.current().notificationSettings()
            let auth = settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional || settings.authorizationStatus == .ephemeral
            await AlertScheduleManager.syncDailyCalendarNotifications(prefs: auth ? alertPrefs : AlertPushPreferences())
            await checkNotificationChannels()
        }
    }

    func requestNotificationPermission() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .badge, .sound]) { granted, _ in
            Task { @MainActor in
                self.notificationsAuthorized = granted
                self.refreshNotificationAuthorizationStatus()
                self.showToast(granted ? "已开启系统预警通知" : "未获得通知权限，可在系统设置中开启")
                if granted {
                    await self.deliverTriggeredAlertNotifications()
                }
            }
        }
    }

    /// 真正可靠的预警投递引擎：支持前台横幅 + 声音 + 点击直达 + 触发冷却 + 触发历史 + App 内横幅兜底
    func deliverTriggeredAlertNotifications() async {
        recomputeTriggeredAlertCount()
        guard !deliveringAlerts else { repeatScan = true; return }
        deliveringAlerts = true
        defer {
            deliveringAlerts = false
            if repeatScan {
                repeatScan = false
                Task { await self.deliverTriggeredAlertNotifications() }
            }
        }
        guard triggeredAlertCount > 0 else { return }

        let center = UNUserNotificationCenter.current()
        let settings = await center.notificationSettings()
        let authorized = settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional || settings.authorizationStatus == .ephemeral
        let centerVisible = settings.notificationCenterSetting == .enabled
        let visible = centerVisible || settings.lockScreenSetting == .enabled ||
            (settings.alertSetting == .enabled && settings.alertStyle != .none)
        self.alertAuthStatus = settings.authorizationStatus
        self.notificationsAuthorized = authorized

        let nowEpoch = Date().timeIntervalSince1970
        let hits = triggeredAlerts
        var changed = false
        var newHistory: [AlertTriggerRecord] = []
        var hooks: [(id: String, title: String, body: String)] = []
        let hookURL = alertPrefs.webhookURL.trimmingCharacters(in: .whitespacesAndNewlines)

        for alert in hits {
            guard !Task.isCancelled, alerts.contains(alert), alert.canNotifyNow(now: nowEpoch) else { continue }
            let inQuiet = AlertScheduleManager.isInQuietHours(alertPrefs)
            let canPush = authorized && (inQuiet ? centerVisible : visible)
            if !canPush && nowEpoch - (lastLocalHit[alert.id] ?? 0) < 300 { continue }
            let snap = alertCurrentSnapshot(for: alert)
            guard snap.isFresh, alert.isTriggered(currentValue: snap.value, dayPct: snap.dayPct, valTemp: snap.valTemp, quantScore: snap.quantScore, rsi14: snap.rsi14, marketBreadth: snap.marketBreadth) else { continue }
            let priceDigits = alert.market == "ETF" ? 3 : 2

            let condUnit = alert.condition.displayUnit(defaultUnit: alert.unit)
            let displayedThreshold = alert.condition == .pctDown ? -abs(alert.threshold) : alert.threshold
            let condText = "\(alert.condition.symbol) \(Fmt.num(displayedThreshold, digits: alert.condition.isQuantCondition ? 0 : priceDigits))\(condUnit)"
            let actualText: String = {
                if alert.condition.isPctCondition {
                    return "日涨跌 \(Fmt.signed(snap.dayPct, digits: 2, suffix: "%"))"
                } else if alert.condition.isValuationCondition {
                    return "估值温度 \(Fmt.num(snap.valTemp, digits: 1))°"
                } else if alert.condition.isQuantCondition {
                    return "量化评分 \(Fmt.num(snap.quantScore, digits: 0))分"
                } else if alert.condition.isRsiCondition {
                    return "RSI(14) \(Fmt.num(snap.rsi14, digits: 1))"
                } else if alert.condition.isRegimeCondition {
                    return "全A站上MA20 \(Fmt.num(snap.marketBreadth, digits: 1))%"
                }
                return "现值 \(Fmt.num(snap.value, digits: priceDigits))\(alert.unit)"
            }()

            let message = "\(actualText) 已触及 \(condText) · \(snap.sourceLabel) \(snap.quoteTime)" + (alert.note.isEmpty ? "" : " · \(alert.note)")
            var submitted = false
            if canPush {
                let content = UNMutableNotificationContent()
                content.title = "观潮预警：\(alert.assetTitle)"
                content.body = message
                content.sound = inQuiet ? nil : .default
                content.badge = NSNumber(value: max(1, hits.count))
                content.categoryIdentifier = AlertNotificationDelegate.alertCategoryId
                content.userInfo = [
                    "alertId": alert.id,
                    "assetId": alert.assetId,
                    "symbol": alert.symbol,
                    "market": alert.market
                ]
                if #available(iOS 15.0, *) {
                    content.interruptionLevel = inQuiet ? .passive : .active
                }
                let req = UNNotificationRequest(
                    identifier: "gc_alert_\(alert.id)_\(Int(nowEpoch))",
                    content: content,
                    trigger: nil
                )
                do {
                    try await center.add(req)
                    submitted = true
                    alertDeliveryStatus = inQuiet ? "已提交静默通知，请查看通知中心" : "已提交系统，展示受专注模式及通知设置影响"
                } catch {
                    alertDeliveryStatus = "通知提交失败，将重试 · " + error.localizedDescription
                }
            } else {
                alertDeliveryStatus = authorized
                    ? "请在系统设置开启通知中心或横幅。勿扰时段仅使用通知中心。"
                    : "通知未授权，规则仍保留，开启后重新核验"
            }
            let hookDelay = alert.cooldownMinutes == 0 ? Double.infinity : Double(alert.cooldownMinutes) * 60
            let sendHook = lastHookHit[alert.id].map { nowEpoch - $0 >= hookDelay } ?? true
            if !submitted && nowEpoch - (lastLocalHit[alert.id] ?? 0) < 300 {
                continue
            }

            if sendHook && !hookURL.isEmpty && !inQuiet {
                hooks.append((alert.id, "观潮预警：\(alert.assetTitle)", message))
            }
            guard let idx = alerts.firstIndex(of: alert) else { continue }
            if submitted {
                alerts[idx].lastTriggeredAt = nowEpoch
                if alerts[idx].triggerCount < Int.max { alerts[idx].triggerCount += 1 }
                changed = true
            }
            lastLocalHit[alert.id] = nowEpoch

            let rec = AlertTriggerRecord(
                alertId: alert.id,
                assetId: alert.assetId,
                symbol: alert.symbol.isEmpty ? alert.assetId : alert.symbol,
                assetTitle: alert.assetTitle,
                market: alert.market,
                conditionText: condText,
                actualText: actualText,
                note: alert.note,
                timestamp: nowEpoch,
                deliveredSystemNotification: submitted
            )
            newHistory.append(rec)
        }

        if changed {
            if let encoded = try? JSONEncoder().encode(alerts) {
                UserDefaults.standard.set(encoded, forKey: alertsKey)
            }
            UserDataVault.shared.updateVault(alerts: alerts)
        }
        if !newHistory.isEmpty {
            alertHistory.insert(contentsOf: newHistory, at: 0)
            if alertHistory.count > 120 { alertHistory = Array(alertHistory.prefix(120)) }
            saveAlertHistory()
            if let latest = newHistory.first, !AlertScheduleManager.isInQuietHours(alertPrefs) {
                showAlertBanner(latest)
            }
        }
        recomputeTriggeredAlertCount()

        // 所有本地通知和冷却状态先落盘，慢速第三方接口不应拖延下一条手机通知。
        for hook in hooks {
            guard !Task.isCancelled, !AlertScheduleManager.isInQuietHours(alertPrefs),
                  hookURL == alertPrefs.webhookURL.trimmingCharacters(in: .whitespacesAndNewlines) else { break }
            guard lastLocalHit[hook.id] == nowEpoch, alerts.contains(where: { $0.id == hook.id && $0.enabled }) else { continue }
            let result = await AlertWebhookDispatcher.send(urlString: hookURL, title: hook.title, body: hook.body)
            if result.ok && lastLocalHit[hook.id] == nowEpoch { lastHookHit[hook.id] = nowEpoch }
            else if !result.ok { alertDeliveryStatus = "Webhook · " + result.detail }
        }
    }

}
