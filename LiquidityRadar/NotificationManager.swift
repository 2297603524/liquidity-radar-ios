import Foundation
import UserNotifications
import BackgroundTasks
import UIKit

extension Notification.Name {
    static let gcOpenAlertAsset = Notification.Name("com.liquidityradar.openAlertAsset")
}

/// 观潮真实手机通知代理 + 前台横幅弹窗 + 点击通知直达标的 + 后台定期检测调度器
final class AlertNotificationDelegate: NSObject, UNUserNotificationCenterDelegate {
    static let shared = AlertNotificationDelegate()
    static let alertCategoryId = "GC_PRICE_ALERT"
    static let openActionId = "OPEN_ASSET"
    private var configured = false

    private override init() {
        super.init()
    }

    func configure() {
        guard !configured else { return }
        configured = true
        let center = UNUserNotificationCenter.current()
        center.delegate = self

        let openAction = UNNotificationAction(
            identifier: Self.openActionId,
            title: "查看行情",
            options: [.foreground]
        )
        let category = UNNotificationCategory(
            identifier: Self.alertCategoryId,
            actions: [openAction],
            intentIdentifiers: [],
            options: []
        )
        center.setNotificationCategories([category])
    }

    /// 关键修复：App 在前台打开时也必须弹横幅、响声音、列通知中心、更新角标
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .list, .sound, .badge])
    }

    /// 点击系统通知或「查看行情」按钮直达对应标的
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        let info = response.notification.request.content.userInfo
        let assetId = (info["assetId"] as? String) ?? ""
        let symbol = (info["symbol"] as? String) ?? ""
        let market = (info["market"] as? String) ?? ""
        let target = symbol.isEmpty ? assetId : symbol
        if !target.isEmpty {
            Task { @MainActor in
                NotificationCenter.default.post(
                    name: .gcOpenAlertAsset,
                    object: nil,
                    userInfo: ["targetId": target, "assetId": assetId, "market": market]
                )
            }
        }
        completionHandler()
    }
}

enum AlertBackgroundScheduler {
    static let taskIdentifier = "com.liquidityradar.app.alertRefresh"
    private static let lock = NSLock()
    private static var registered = false
    private static var handlerBox: (@Sendable () async -> Void)? = nil

    /// 必须在 App.init()（didFinishLaunching 结束前）注册，避免真机抛出 NSInternalInconsistencyException
    static func registerTask() {
        lock.lock()
        guard !registered else {
            lock.unlock()
            return
        }
        registered = true
        lock.unlock()

        BGTaskScheduler.shared.register(forTaskWithIdentifier: taskIdentifier, using: nil) { task in
            guard let refreshTask = task as? BGAppRefreshTask else {
                task.setTaskCompleted(success: false)
                return
            }
            let once = BGCompletionOnce(task: refreshTask)

            lock.lock()
            let handler = handlerBox
            lock.unlock()

            let work = Task {
                if let handler = handler {
                    await handler()
                    once.complete(success: true)
                } else {
                    once.complete(success: false)
                }
            }
            refreshTask.expirationHandler = {
                work.cancel()
                once.complete(success: false)
            }
        }
    }

    private final class BGCompletionOnce: @unchecked Sendable {
        private let lock = NSLock()
        private var didFinish = false
        private let task: BGAppRefreshTask

        init(task: BGAppRefreshTask) {
            self.task = task
        }

        func complete(success: Bool) {
            lock.lock()
            guard !didFinish else {
                lock.unlock()
                return
            }
            didFinish = true
            lock.unlock()
            task.setTaskCompleted(success: success)
        }
    }

    static func setHandler(_ handler: @escaping @Sendable () async -> Void) {
        lock.lock()
        handlerBox = handler
        lock.unlock()
    }

    static func scheduleNextRefresh(hasEnabledAlerts: Bool) {
        guard hasEnabledAlerts else {
            BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: taskIdentifier)
            return
        }
        let req = BGAppRefreshTaskRequest(identifier: taskIdentifier)
        req.earliestBeginDate = Date(timeIntervalSinceNow: 15 * 60)
        do {
            try BGTaskScheduler.shared.submit(req)
        } catch {
            // 模拟器或后台刷新被系统关闭时静默忽略
        }
    }

    @MainActor
    static func updateAppBadge(_ count: Int) {
        if #available(iOS 16.0, *) {
            UNUserNotificationCenter.current().setBadgeCount(max(0, count)) { _ in }
        } else {
            UIApplication.shared.applicationIconBadgeNumber = max(0, count)
        }
    }
}

// MARK: - v13.0 日历提醒、勿扰时段与客户端 Webhook

struct AlertPushPreferences: Codable, Equatable {
    var morningBriefEnabled: Bool = false   // 工作日 09:20 开盘前晨报提醒
    var dcaWindowEnabled: Bool = false      // 工作日 14:40 尾盘定投窗口提醒
    var closeRecapEnabled: Bool = false     // 工作日 15:10 收盘复盘提醒
    var quietHoursEnabled: Bool = true      // 夜间勿扰静音（默认 22:00 - 08:00）
    var quietStartHour: Int = 22
    var quietEndHour: Int = 8
    var webhookURL: String = ""             // 用户自填 Bark / 飞书 / 钉钉 / 企微 / 通用 JSON Webhook
}

enum AlertScheduleManager {
    private static let morningPrefix = "gc_daily_morning_"
    private static let dcaPrefix = "gc_daily_dca_"
    private static let closePrefix = "gc_daily_close_"
    private static let weekdays = [2, 3, 4, 5, 6] // 周一至周五

    static func isInQuietHours(_ prefs: AlertPushPreferences, now: Date = Date()) -> Bool {
        guard prefs.quietHoursEnabled else { return false }
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Asia/Shanghai") ?? .current
        let h = cal.component(.hour, from: now)
        if prefs.quietStartHour == prefs.quietEndHour { return false }
        if prefs.quietStartHour < prefs.quietEndHour {
            return h >= prefs.quietStartHour && h < prefs.quietEndHour
        }
        return h >= prefs.quietStartHour || h < prefs.quietEndHour
    }

    static func syncDailyCalendarNotifications(prefs: AlertPushPreferences) {
        let center = UNUserNotificationCenter.current()
        var removeIds: [String] = []
        for wd in weekdays {
            removeIds.append("\(morningPrefix)\(wd)")
            removeIds.append("\(dcaPrefix)\(wd)")
            removeIds.append("\(closePrefix)\(wd)")
        }
        UserDefaults.standard.removeObject(forKey: "gc.schedule.error")
        center.removePendingNotificationRequests(withIdentifiers: removeIds)

        let shTz = TimeZone(identifier: "Asia/Shanghai") ?? .current
        func schedule(prefix: String, hour: Int, minute: Int, title: String, body: String, route: String) {
            for wd in weekdays {
                var dc = DateComponents()
                dc.timeZone = shTz
                dc.weekday = wd
                dc.hour = hour
                dc.minute = minute
                let content = UNMutableNotificationContent()
                content.title = title
                content.body = body
                content.sound = .default
                content.categoryIdentifier = AlertNotificationDelegate.alertCategoryId
                content.userInfo = ["assetId": route, "symbol": route, "market": "MACRO"]
                let trig = UNCalendarNotificationTrigger(dateMatching: dc, repeats: true)
                let req = UNNotificationRequest(identifier: "\(prefix)\(wd)", content: content, trigger: trig)
                center.add(req) { error in
                    if let error {
                        UserDefaults.standard.set(error.localizedDescription, forKey: "gc.schedule.error")
                    }
                }
            }
        }

        if prefs.morningBriefEnabled {
            schedule(
                prefix: morningPrefix, hour: 9, minute: 20,
                title: "观潮开盘晨报 · 09:20",
                body: "A股即将开盘，点击查看隔夜美股/黄金/实际利率与最新预警状态。",
                route: "hs300"
            )
        }
        if prefs.dcaWindowEnabled {
            let bodyText = "打开观潮核对估值日期、计划预算及本期是否已打卡。"
            schedule(
                prefix: dcaPrefix, hour: 14, minute: 40,
                title: "观潮尾盘定投窗口 · 14:40",
                body: bodyText,
                route: "hs300"
            )
        }
        if prefs.closeRecapEnabled {
            schedule(
                prefix: closePrefix, hour: 15, minute: 10,
                title: "观潮收盘复盘 · 15:10",
                body: "今日 A 股已收盘，点击复核全市场宽度、行业轮动与预警触发记录。",
                route: "sh000001"
            )
        }
    }
}

enum AlertWebhookDispatcher {
    private static let session: URLSession = {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = 5.0
        cfg.timeoutIntervalForResource = 7.0
        return URLSession(configuration: cfg)
    }()

    static func send(urlString: String, title: String, body: String) async -> (ok: Bool, detail: String) {
        let trimmed = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let url = URL(string: trimmed), let host = url.host?.lowercased(), url.scheme == "https" else {
            return (false, "Webhook 地址无效，请输入 https:// 开头的完整地址")
        }

        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type")

        let payload: [String: Any]
        if host.contains("open.feishu.cn") || host.contains("larksuite.com") {
            payload = ["msg_type": "text", "content": ["text": "【\(title)】\n\(body)"]]
        } else if host.contains("oapi.dingtalk.com") {
            payload = ["msgtype": "text", "text": ["content": "【\(title)】\n\(body)"]]
        } else if host.contains("qyapi.weixin.qq.com") {
            payload = ["msgtype": "text", "text": ["content": "【\(title)】\n\(body)"]]
        } else if host.contains("day.app") || trimmed.lowercased().contains("/bark") {
            payload = ["title": title, "body": body, "group": "观潮预警", "sound": "alarm"]
        } else {
            payload = ["title": title, "body": body, "source": "GuanChao"]
        }

        guard let jsonData = try? JSONSerialization.data(withJSONObject: payload) else {
            return (false, "消息体序列化失败")
        }
        req.httpBody = jsonData

        do {
            let (data, resp) = try await session.data(for: req)
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            if (200...299).contains(code) {
                if let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                    let value = (obj["errcode"] ?? obj["code"] ?? obj["StatusCode"]) as? NSNumber
                    if let value, value.intValue != 0 && value.intValue != 200 {
                        return (false, "服务拒收 · 错误码 \(value.intValue)")
                    }
                }
                return (true, "服务已受理 (HTTP \(code))")
            }
            return (false, "服务端返回异常 HTTP \(code)")
        } catch {
            return (false, "网络发送失败：\(error.localizedDescription)")
        }
    }
}

enum QuoteClock {
    // 腾讯 A 股、港股、美股的时间字段分别使用紧凑日期、斜杠和美东当地时间。
    static func parse(_ raw: String, us: Bool = false) -> Date? {
        let digits = raw.filter(\.isNumber)
        guard digits.count == 14 || digits.count == 8 else { return nil }
        let values = Array(digits)
        func part(_ start: Int, _ end: Int) -> Int? {
            Int(String(values[start..<end]))
        }
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: us ? "America/New_York" : "Asia/Shanghai") ?? .current
        var dc = DateComponents()
        dc.year = part(0,4)
        dc.month = part(4,6)
        dc.day = part(6,8)
        if digits.count == 14 {
            dc.hour = part(8,10)
            dc.minute = part(10,12)
            dc.second = part(12,14)
        }
        guard dc.isValidDate(in: cal) else { return nil }
        return cal.date(from: dc)
    }

    static func usable(_ date: String, days: Double) -> Bool {
        guard let stamp = parse(String(date.prefix(10))) else { return false }
        return (-300...days * 86400).contains(-stamp.timeIntervalSinceNow)
    }
}
