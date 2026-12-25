import Foundation
import SwiftUI
import UserNotifications

@MainActor
final class MarketStore: ObservableObject {
    @Published var data: BaselinePayload?
    @Published var isSyncing: Bool = false
    @Published var lastSyncText: String = "内置基线"
    @Published var channels: [ChannelStatus] = []

    /// 富途/Apple Stocks 风格：持久化我的自选
    @Published var watchlistIds: [String] = []
    /// 彭博/富途风格：持久化价格与宏观阈值预警
    @Published var alerts: [PriceAlert] = []
    @Published var notificationsAuthorized: Bool = false

    private var lastRefreshDate: Date = .distantPast
    private let watchlistKey = "lr.v4.watchlist.ids"
    private let alertsKey = "lr.v4.price.alerts"

    private let session: URLSession = {
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 12
        cfg.timeoutIntervalForResource = 18
        cfg.httpAdditionalHeaders = [
            "User-Agent": "Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Mobile/15E148"
        ]
        return URLSession(configuration: cfg)
    }()

    /// 全量核心资产注册表（供全局搜索、自选观察、预警中心、彭博叠加对比统一检索）
    static let catalog: [AssetDestination] = [
        AssetDestination(
            id: "gold", title: "COMEX 黄金", subtitle: "国际金价主力期货 (美元/盎司)",
            unit: "$", digits: 1, accentHex: "gold",
            summary: "兼具避险、抗滞胀与去美元化央行购金三重逻辑。央行连续增持期间，金价回踩均线往往承接有力。",
            refLine: nil, refLabel: nil
        ),
        AssetDestination(
            id: "margin", title: "A 股两融余额", subtitle: "沪深北交易所融资余额 (亿元)",
            unit: "亿", digits: 0, accentHex: "upRed",
            summary: "两融余额是 A 股最敏锐的杠杆风向标。余额温和抬升配合正净买入，代表高风险偏好资金正在入场。",
            refLine: nil, refLabel: nil
        ),
        AssetDestination(
            id: "realYield", title: "10Y 实际利率", subtitle: "美国 10 年期 TIPS 收益率 (%)",
            unit: "%", digits: 2, accentHex: "blue",
            summary: "剔除通胀后的全球无风险真实资金成本。数值越高对高估值科技股与不生息黄金的压制越强；进入下行通道则显著利好风险资产。",
            refLine: 0.0, refLabel: "0% 零利率线"
        ),
        AssetDestination(
            id: "vix", title: "VIX 恐慌指数", subtitle: "CBOE 标普 500 隐含波动率",
            unit: "", digits: 2, accentHex: "purple",
            summary: "华尔街恐慌温度计：15 以下偏乐观，20-30 波动放大，突破 35 往往对应流动性踩踏后的黄金坑窗口。",
            refLine: 20.0, refLabel: "警戒线 20"
        ),
        AssetDestination(
            id: "btc", title: "比特币 BTC", subtitle: "7×24 全球美元流动性晴雨表 (USD)",
            unit: "$", digits: 0, accentHex: "teal",
            summary: "比特币全天候交易，常领先纳斯达克与全球流动性拐点 4-8 周做出反应，是观察全球风险偏好的前沿探针。",
            refLine: nil, refLabel: nil
        ),
        AssetDestination(
            id: "nasdaq", title: "纳斯达克 100", subtitle: "全球科技成长资产总龙头",
            unit: "", digits: 1, accentHex: "blue",
            summary: "高度锚定 AI 资本周期与美元长端利率，是全球成长股估值的锚。",
            refLine: nil, refLabel: nil
        ),
        AssetDestination(
            id: "hs300", title: "沪深 300 指数", subtitle: "A 股核心大盘蓝筹基准",
            unit: "", digits: 1, accentHex: "upRed",
            summary: "代表中国最具竞争力的 300 家头部上市公司，与国内信用周期和公募/外资流向紧密挂钩。",
            refLine: nil, refLabel: nil
        ),
        AssetDestination(
            id: "copper", title: "COMEX 铜价", subtitle: "铜博士 · 全球工业景气风向标 (美元/吨)",
            unit: "$/t", digits: 0, accentHex: "orange",
            summary: "铜广泛用于电力电网、AI 算力中心与新能源制造业，与全球制造业 PMI 和再通胀预期高度正相关。",
            refLine: nil, refLabel: nil
        ),
        AssetDestination(
            id: "copperLme", title: "LME 铜库存", subtitle: "伦敦金属交易所显性库存 (吨)",
            unit: "吨", digits: 0, accentHex: "blue",
            summary: "海外显性库存持续去化往往意味着供需格局紧张，容易诱发逼仓行情。",
            refLine: nil, refLabel: nil
        ),
        AssetDestination(
            id: "copperShfe", title: "上期所铜库存", subtitle: "SHFE 国内显性铜库存 (吨)",
            unit: "吨", digits: 0, accentHex: "teal",
            summary: "国内季节性累库与旺季去库速度，直接折射制造业与地产竣工需求。",
            refLine: nil, refLabel: nil
        ),
        AssetDestination(
            id: "goldReserve", title: "央行黄金储备", subtitle: "中国央行黄金储备市值 (亿美元)",
            unit: "亿美元", digits: 1, accentHex: "gold",
            summary: "央行连续增持黄金储备反映外汇储备结构多元化，对黄金价格构成长期战略底仓支撑。",
            refLine: nil, refLabel: nil
        ),
        AssetDestination(
            id: "bondCn10", title: "中国 10Y 国债", subtitle: "中国 10 年期国债到期收益率 (%)",
            unit: "%", digits: 2, accentHex: "blue",
            summary: "国内无风险利率核心基准，直接决定高股息红利资产与成长股的折现率中枢。",
            refLine: nil, refLabel: nil
        ),
        AssetDestination(
            id: "bondSpread", title: "中债 10Y-2Y 利差", subtitle: "中国国债期限利差 (%)",
            unit: "%", digits: 2, accentHex: "teal",
            summary: "曲线陡峭化反映宽货币向宽信用传导的复苏预期，倒挂则意味着短端资金偏紧。",
            refLine: 0.0, refLabel: "0% 倒挂线"
        ),
        AssetDestination(
            id: "gli", title: "GLI 全球流动性", subtitle: "美元实际利率 · 风险偏好综合刻度 (0-100)",
            unit: "分", digits: 1, accentHex: "blue",
            summary: "GLI 综合反映全球美元资金松紧程度。低于 35 代表海外融资成本偏高，高于 60 代表全球风险资产迎来顺风期。",
            refLine: 50.0, refLabel: "中性线 50"
        ),
        AssetDestination(
            id: "cli", title: "CLI 中国流动性", subtitle: "A股两融 · 货币增速 · 债券利率综合刻度 (0-100)",
            unit: "分", digits: 1, accentHex: "accent",
            summary: "CLI 衡量国内金融市场资金充裕度与杠杆活跃度。高于 55 表示内生资金环境稳健偏暖。",
            refLine: 50.0, refLabel: "中性线 50"
        ),
        AssetDestination(
            id: "fed", title: "美联储目标利率", subtitle: "联邦基金目标利率上限 (%)",
            unit: "%", digits: 2, accentHex: "accent",
            summary: "全球美元流动性总闸门，利率拐点通常主导跨年大类资产切换周期。",
            refLine: nil, refLabel: nil
        ),
        AssetDestination(
            id: "m1", title: "中国 M1 同比", subtitle: "狭义货币供应量同比增速 (%)",
            unit: "%", digits: 1, accentHex: "upRed",
            summary: "M1 反映企业活期存款与实体投资交易意愿，是 A 股盈利周期的经典领先指标。",
            refLine: 0.0, refLabel: "0% 收缩线"
        ),
        AssetDestination(
            id: "m2", title: "中国 M2 同比", subtitle: "广义货币供应量同比增速 (%)",
            unit: "%", digits: 1, accentHex: "blue",
            summary: "M2 反映全社会广义流动性总量，与 M1 的剪刀差揭示资金脱虚向实效率。",
            refLine: nil, refLabel: nil
        )
    ]

    init() {
        loadInitial()
        loadUserPreferences()
    }

    private var cacheURL: URL? {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent("LiquidityRadar", isDirectory: true)
            .appendingPathComponent("live_baseline.json")
    }

    private func loadInitial() {
        let bundleURL = Bundle.main.url(forResource: "baseline", withExtension: "json")
        let bundled = bundleURL.flatMap { try? Data(contentsOf: $0) }
            .flatMap { try? JSONDecoder().decode(BaselinePayload.self, from: $0) }
        let cached = cacheURL.flatMap { try? Data(contentsOf: $0) }
            .flatMap { try? JSONDecoder().decode(BaselinePayload.self, from: $0) }

        if let c = cached, let b = bundled {
            data = (c.generatedAt >= b.generatedAt) ? c : b
        } else {
            data = cached ?? bundled
        }
        if let g = data?.generatedAt {
            lastSyncText = "基线 " + String(g.suffix(11))
        }
    }

    func resetCacheToBundled() {
        if let url = cacheURL {
            try? FileManager.default.removeItem(at: url)
        }
        loadInitial()
        lastRefreshDate = .distantPast
    }

    private func persistCache() {
        guard let payload = data, let url = cacheURL else { return }
        let dir = url.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        if let encoded = try? JSONEncoder().encode(payload) {
            try? encoded.write(to: url, options: .atomic)
        }
    }

    // MARK: - Watchlist & Alerts Persistence

    private func loadUserPreferences() {
        if let saved = UserDefaults.standard.stringArray(forKey: watchlistKey), !saved.isEmpty {
            watchlistIds = saved
        } else {
            watchlistIds = ["gold", "margin", "realYield", "vix", "btc", "nasdaq"]
        }

        if let raw = UserDefaults.standard.data(forKey: alertsKey),
           let decoded = try? JSONDecoder().decode([PriceAlert].self, from: raw) {
            alerts = decoded
        } else {
            alerts = [
                PriceAlert(assetId: "vix", assetTitle: "VIX 恐慌指数", unit: "", condition: .above, threshold: 25.0, enabled: true, note: "情绪恐慌区间，关注逆向布局"),
                PriceAlert(assetId: "realYield", assetTitle: "10Y 实际利率", unit: "%", condition: .below, threshold: 2.0, enabled: true, note: "美元真实融资成本回落，成长与黄金顺风"),
                PriceAlert(assetId: "gold", assetTitle: "COMEX 黄金", unit: "$", condition: .above, threshold: 3000.0, enabled: true, note: "金价整数心理关口突破"),
                PriceAlert(assetId: "margin", assetTitle: "A 股两融余额", unit: "亿", condition: .above, threshold: 22000.0, enabled: true, note: "A股杠杆资金突破新高"),
                PriceAlert(assetId: "btc", assetTitle: "比特币 BTC", unit: "$", condition: .below, threshold: 80000.0, enabled: true, note: "全球风险偏好回撤警戒")
            ]
        }
    }

    func isWatched(_ assetId: String) -> Bool {
        watchlistIds.contains(assetId)
    }

    func toggleWatchlist(_ assetId: String) {
        if let idx = watchlistIds.firstIndex(of: assetId) {
            watchlistIds.remove(at: idx)
        } else {
            watchlistIds.insert(assetId, at: 0)
        }
        UserDefaults.standard.set(watchlistIds, forKey: watchlistKey)
    }

    func saveAlerts() {
        if let encoded = try? JSONEncoder().encode(alerts) {
            UserDefaults.standard.set(encoded, forKey: alertsKey)
        }
    }

    func addAlert(_ alert: PriceAlert) {
        alerts.insert(alert, at: 0)
        saveAlerts()
    }

    func deleteAlert(id: String) {
        alerts.removeAll { $0.id == id }
        saveAlerts()
    }

    func toggleAlert(id: String) {
        if let idx = alerts.firstIndex(where: { $0.id == id }) {
            alerts[idx].enabled.toggle()
            saveAlerts()
        }
    }

    var triggeredAlerts: [PriceAlert] {
        alerts.filter { alert in
            let cur = series(for: alert.assetId).last?.value
            return alert.isTriggered(currentValue: cur)
        }
    }

    func requestNotificationPermission() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .badge, .sound]) { granted, _ in
            Task { @MainActor in
                self.notificationsAuthorized = granted
            }
        }
    }

    private func notifyTriggeredAlertsIfAllowed() {
        let hit = triggeredAlerts
        guard notificationsAuthorized, !hit.isEmpty else { return }
        let content = UNMutableNotificationContent()
        content.title = "流动性雷达 · 宏观预警触发 (\(hit.count))"
        content.body = hit.prefix(2).map { "\($0.assetTitle) \($0.condition.symbol) \(Fmt.num($0.threshold, digits: 1))\($0.unit)" }.joined(separator: "；")
        content.sound = .default
        let req = UNNotificationRequest(identifier: "lr.alert.batch", content: content, trigger: nil)
        UNUserNotificationCenter.current().add(req)
    }

    // MARK: - 10 通道并行直连实时刷新

    func refreshAllIfNeeded() async {
        if Date().timeIntervalSince(lastRefreshDate) < 90 { return }
        await refreshAll()
    }

    func refreshAll() async {
        guard !isSyncing else { return }
        isSyncing = true
        defer { isSyncing = false }

        var statuses: [ChannelStatus] = []
        await withTaskGroup(of: (String, ChannelStatus, ((inout BaselinePayload) -> Void)?).self) { group in
            group.addTask { await self.fetchMargin() }
            group.addTask { await self.fetchEva() }
            group.addTask { await self.fetchGlobalIdx() }
            group.addTask { await self.fetchCommodity(id: "gold", sortKey: "04_gold", name: "COMEX 黄金", secid: "101.GC00Y") }
            group.addTask { await self.fetchCommodity(id: "copper", sortKey: "05_copper", name: "COMEX 铜价", secid: "101.HG00Y") }
            group.addTask { await self.fetchVix() }
            group.addTask { await self.fetchBtc() }
            group.addTask { await self.fetchRealYield() }
            group.addTask { await self.fetchCommodity(id: "hs300", sortKey: "09_hs300", name: "沪深 300 指数", secid: "1.000300") }
            group.addTask { await self.fetchCommodity(id: "nasdaq", sortKey: "10_ndx", name: "纳斯达克 100", secid: "100.NDX") }

            for await (_, st, mutator) in group {
                statuses.append(st)
                if let mutator = mutator, var copy = self.data {
                    mutator(&copy)
                    self.data = copy
                }
            }
        }

        statuses.sort { $0.id < $1.id }
        channels = statuses
        let okCount = statuses.filter(\.ok).count
        let df = DateFormatter()
        df.dateFormat = "HH:mm"
        let nowStr = df.string(from: Date())
        if okCount > 0 {
            if var copy = data {
                let f2 = DateFormatter()
                f2.dateFormat = "yyyy-MM-dd HH:mm"
                copy.generatedAt = f2.string(from: Date())
                data = copy
            }
            lastSyncText = "已同步 \(nowStr)"
            lastRefreshDate = Date()
            persistCache()
            notifyTriggeredAlertsIfAllowed()
        } else {
            lastSyncText = "离线基线"
        }
    }

    // MARK: - Live Direct Fetchers (nonisolated)

    private nonisolated func merge(_ old: [TimePoint], _ fresh: [TimePoint], maxKeep: Int = 2500) -> [TimePoint] {
        var map: [String: Double] = [:]
        map.reserveCapacity(old.count + fresh.count)
        for p in old { map[p.dateStr] = p.value }
        for p in fresh { map[p.dateStr] = p.value }
        let sorted = map.keys.sorted().map { TimePoint(dateStr: $0, value: map[$0]!) }
        return sorted.count > maxKeep ? Array(sorted.suffix(maxKeep)) : sorted
    }

    private nonisolated func fetchMargin() async -> (String, ChannelStatus, ((inout BaselinePayload) -> Void)?) {
        let t0 = Date()
        let urlStr = "https://datacenter-web.eastmoney.com/api/data/v1/get?reportName=RPTA_WEB_RZRQ_LSHJ&columns=DIM_DATE,RZYE,RZMRE,RZJME,RZYEZB&pageSize=60&sortColumns=DIM_DATE&sortTypes=-1"
        do {
            guard let url = URL(string: urlStr) else { throw URLError(.badURL) }
            let (bytes, _) = try await session.data(from: url)
            guard let root = try JSONSerialization.jsonObject(with: bytes) as? [String: Any],
                  let res = root["result"] as? [String: Any],
                  let rows = res["data"] as? [[String: Any]], !rows.isEmpty else {
                throw URLError(.cannotParseResponse)
            }
            var fin: [TimePoint] = []
            var net: [TimePoint] = []
            var rat: [TimePoint] = []
            for r in rows {
                guard let ds = (r["DIM_DATE"] as? String)?.prefix(10) else { continue }
                let d = String(ds)
                if let v = r["RZYE"] as? Double { fin.append(TimePoint(dateStr: d, value: ((v / 1e8) * 100).rounded() / 100)) }
                if let v = r["RZJME"] as? Double { net.append(TimePoint(dateStr: d, value: ((v / 1e8) * 100).rounded() / 100)) }
                if let v = r["RZYEZB"] as? Double { rat.append(TimePoint(dateStr: d, value: (v * 100).rounded() / 100)) }
            }
            let latestD = fin.map(\.dateStr).max() ?? ""
            let ms = Int(Date().timeIntervalSince(t0) * 1000)
            let st = ChannelStatus(id: "01_margin", name: "A 股两融余额", ok: true, updated: latestD, latencyMs: ms, note: "东方财富直连")
            return ("margin", st, { [self] p in
                p.margin.financing = self.merge(p.margin.financing, fin, maxKeep: 1500)
                p.margin.net = self.merge(p.margin.net, net, maxKeep: 1500)
                p.margin.ratio = self.merge(p.margin.ratio, rat, maxKeep: 1500)
                if !latestD.isEmpty { p.margin.updated = latestD }
            })
        } catch {
            let ms = Int(Date().timeIntervalSince(t0) * 1000)
            return ("margin", ChannelStatus(id: "01_margin", name: "A 股两融余额", ok: false, updated: "基线", latencyMs: ms, note: error.localizedDescription), nil)
        }
    }

    private nonisolated func fetchEva() async -> (String, ChannelStatus, ((inout BaselinePayload) -> Void)?) {
        let t0 = Date()
        do {
            guard let url = URL(string: "https://danjuanfunds.com/djapi/index_eva/dj") else { throw URLError(.badURL) }
            let (bytes, _) = try await session.data(from: url)
            guard let root = try JSONSerialization.jsonObject(with: bytes) as? [String: Any],
                  let dataObj = root["data"] as? [String: Any],
                  let rawItems = dataObj["items"] as? [[String: Any]], !rawItems.isEmpty else {
                throw URLError(.cannotParseResponse)
            }
            var items: [EvaItem] = []
            var maxDate = ""
            for it in rawItems {
                guard let code = it["index_code"] as? String,
                      let name = it["name"] as? String else { continue }
                let pe = (it["pe"] as? Double) ?? 0
                let pb = (it["pb"] as? Double) ?? 0
                let pePct = ((it["pe_percentile"] as? Double) ?? 0) * 100
                let pbPct = ((it["pb_percentile"] as? Double) ?? 0) * 100
                let roe = ((it["roe"] as? Double) ?? 0) * 100
                let div = ((it["yeild"] as? Double) ?? 0) * 100
                let zone = (it["eva_type"] as? String) ?? (pePct < 30 ? "low" : (pePct > 70 ? "high" : "mid"))
                if let dt = it["ts"] as? Double {
                    let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"
                    let d = f.string(from: Date(timeIntervalSince1970: dt / 1000.0))
                    if d > maxDate { maxDate = d }
                }
                items.append(EvaItem(code: code, name: name, pe: pe, pePct: pePct, pb: pb, pbPct: pbPct, roe: roe, div: div, zone: zone))
            }
            let ms = Int(Date().timeIntervalSince(t0) * 1000)
            let st = ChannelStatus(id: "02_eva", name: "62 指数实时估值", ok: !items.isEmpty, updated: maxDate.isEmpty ? "今日" : maxDate, latencyMs: ms, note: "蛋卷基金直连")
            return ("eva", st, { p in
                if !items.isEmpty { p.eva.items = items }
                if !maxDate.isEmpty { p.eva.date = maxDate }
            })
        } catch {
            let ms = Int(Date().timeIntervalSince(t0) * 1000)
            return ("eva", ChannelStatus(id: "02_eva", name: "62 指数实时估值", ok: false, updated: "基线", latencyMs: ms, note: error.localizedDescription), nil)
        }
    }

    private nonisolated func fetchGlobalIdx() async -> (String, ChannelStatus, ((inout BaselinePayload) -> Void)?) {
        let t0 = Date()
        let urlStr = "https://push2.eastmoney.com/api/qt/ulist.np/get?fltt=2&fields=f2,f3,f12,f14&secids=100.NDX,100.SPX,100.DJIA,100.HSI,100.N225,100.KS11,100.GDAXI,100.FTSE"
        let regions = ["NDX": "美国", "SPX": "美国", "DJIA": "美国", "HSI": "中国香港", "N225": "日本", "KS11": "韩国", "GDAXI": "欧洲", "FTSE": "欧洲"]
        let names = ["NDX": "纳斯达克", "SPX": "标普500", "DJIA": "道琼斯", "HSI": "恒生指数", "N225": "日经225", "KS11": "韩国KOSPI", "GDAXI": "德国DAX", "FTSE": "英国富时100"]
        do {
            guard let url = URL(string: urlStr) else { throw URLError(.badURL) }
            let (bytes, _) = try await session.data(from: url)
            guard let root = try JSONSerialization.jsonObject(with: bytes) as? [String: Any],
                  let d = root["data"] as? [String: Any],
                  let diff = d["diff"] as? [[String: Any]], !diff.isEmpty else {
                throw URLError(.cannotParseResponse)
            }
            var rows: [GlobalIdxRow] = []
            for r in diff {
                guard let code = r["f12"] as? String,
                      let px = r["f2"] as? Double,
                      let pct = r["f3"] as? Double else { continue }
                rows.append(GlobalIdxRow(code: code, name: names[code] ?? (r["f14"] as? String ?? code), region: regions[code] ?? "全球", price: px, pct: pct))
            }
            let ms = Int(Date().timeIntervalSince(t0) * 1000)
            let st = ChannelStatus(id: "03_global", name: "全球主要股指", ok: !rows.isEmpty, updated: "实时", latencyMs: ms, note: "东方财富直连")
            return ("global", st, { p in
                if !rows.isEmpty { p.globalIdx = rows }
            })
        } catch {
            let ms = Int(Date().timeIntervalSince(t0) * 1000)
            return ("global", ChannelStatus(id: "03_global", name: "全球主要股指", ok: false, updated: "基线", latencyMs: ms, note: error.localizedDescription), nil)
        }
    }

    private nonisolated func fetchCommodity(id: String, sortKey: String, name: String, secid: String) async -> (String, ChannelStatus, ((inout BaselinePayload) -> Void)?) {
        let t0 = Date()
        let urlStr = "https://push2his.eastmoney.com/api/qt/stock/kline/get?secid=\(secid)&fields1=f1,f2&fields2=f51,f53&klt=101&fqt=0&end=20500101&lmt=120"
        do {
            guard let url = URL(string: urlStr) else { throw URLError(.badURL) }
            let (bytes, _) = try await session.data(from: url)
            guard let root = try JSONSerialization.jsonObject(with: bytes) as? [String: Any],
                  let d = root["data"] as? [String: Any],
                  let klines = d["klines"] as? [String], !klines.isEmpty else {
                throw URLError(.cannotParseResponse)
            }
            var pts: [TimePoint] = []
            for line in klines {
                let parts = line.split(separator: ",")
                if parts.count >= 2, let val = Double(parts[1]) {
                    let finalVal = (id == "copper" && val < 20) ? (val * 2204.62).rounded() : val
                    pts.append(TimePoint(dateStr: String(parts[0]), value: finalVal))
                }
            }
            let latestD = pts.last?.dateStr ?? ""
            let ms = Int(Date().timeIntervalSince(t0) * 1000)
            let st = ChannelStatus(id: sortKey, name: name, ok: !pts.isEmpty, updated: latestD, latencyMs: ms, note: "东方财富日K直连")
            return (id, st, { [self] p in
                switch id {
                case "gold":
                    p.goldPrice.series = self.merge(p.goldPrice.series, pts, maxKeep: 1500)
                    if !latestD.isEmpty { p.goldPrice.updated = latestD }
                case "copper":
                    p.copperPrice.series = self.merge(p.copperPrice.series, pts, maxKeep: 1500)
                    if !latestD.isEmpty { p.copperPrice.updated = latestD }
                case "hs300":
                    p.hs300.series = self.merge(p.hs300.series, pts, maxKeep: 1500)
                    if !latestD.isEmpty { p.hs300.updated = latestD }
                case "nasdaq":
                    p.nasdaq.series = self.merge(p.nasdaq.series, pts, maxKeep: 1500)
                    if !latestD.isEmpty { p.nasdaq.updated = latestD }
                default:
                    break
                }
            })
        } catch {
            let ms = Int(Date().timeIntervalSince(t0) * 1000)
            return (id, ChannelStatus(id: sortKey, name: name, ok: false, updated: "基线", latencyMs: ms, note: error.localizedDescription), nil)
        }
    }

    private nonisolated func fetchVix() async -> (String, ChannelStatus, ((inout BaselinePayload) -> Void)?) {
        let t0 = Date()
        do {
            guard let url = URL(string: "https://cdn.cboe.com/api/global/us_indices/daily_prices/VIX_History.csv") else { throw URLError(.badURL) }
            let (bytes, _) = try await session.data(from: url)
            guard let txt = String(data: bytes, encoding: .utf8) else { throw URLError(.cannotDecodeContentData) }
            var pts: [TimePoint] = []
            for line in txt.split(separator: "\n").suffix(120) {
                let cols = line.split(separator: ",")
                guard cols.count >= 5, let close = Double(cols[4].trimmingCharacters(in: .whitespacesAndNewlines)) else { continue }
                let dParts = cols[0].split(separator: "/")
                if dParts.count == 3, let m = Int(dParts[0]), let dd = Int(dParts[1]), let y = Int(dParts[2]) {
                    let ds = String(format: "%04d-%02d-%02d", y, m, dd)
                    pts.append(TimePoint(dateStr: ds, value: close))
                }
            }
            let latestD = pts.last?.dateStr ?? ""
            let ms = Int(Date().timeIntervalSince(t0) * 1000)
            let st = ChannelStatus(id: "06_vix", name: "VIX 恐慌指数", ok: !pts.isEmpty, updated: latestD, latencyMs: ms, note: "CBOE 官方")
            return ("vix", st, { [self] p in
                p.vix.series = self.merge(p.vix.series, pts, maxKeep: 1500)
                if !latestD.isEmpty { p.vix.updated = latestD }
            })
        } catch {
            let ms = Int(Date().timeIntervalSince(t0) * 1000)
            return ("vix", ChannelStatus(id: "06_vix", name: "VIX 恐慌指数", ok: false, updated: "基线", latencyMs: ms, note: error.localizedDescription), nil)
        }
    }

    private nonisolated func fetchBtc() async -> (String, ChannelStatus, ((inout BaselinePayload) -> Void)?) {
        let t0 = Date()
        let df = DateFormatter(); df.locale = Locale(identifier: "en_US_POSIX"); df.dateFormat = "yyyy-MM-dd"
        if let url = URL(string: "https://www.bitstamp.net/api/v2/ohlc/btcusd/?step=86400&limit=180"),
           let (bytes, _) = try? await session.data(from: url),
           let root = try? JSONSerialization.jsonObject(with: bytes) as? [String: Any],
           let d = root["data"] as? [String: Any],
           let ohlc = d["ohlc"] as? [[String: Any]], !ohlc.isEmpty {
            var pts: [TimePoint] = []
            for r in ohlc {
                if let tsStr = r["timestamp"] as? String, let ts = Double(tsStr),
                   let cStr = r["close"] as? String, let c = Double(cStr) {
                    pts.append(TimePoint(dateStr: df.string(from: Date(timeIntervalSince1970: ts)), value: c))
                }
            }
            let latestD = pts.last?.dateStr ?? ""
            let ms = Int(Date().timeIntervalSince(t0) * 1000)
            return ("btc", ChannelStatus(id: "07_btc", name: "比特币 BTC", ok: true, updated: latestD, latencyMs: ms, note: "Bitstamp"), { [self] p in
                p.btc.series = self.merge(p.btc.series, pts, maxKeep: 1500)
                if !latestD.isEmpty { p.btc.updated = latestD }
            })
        }
        if let url = URL(string: "https://api.gateio.ws/api/v4/spot/candlesticks?currency_pair=BTC_USDT&interval=1d&limit=180"),
           let (bytes, _) = try? await session.data(from: url),
           let arr = try? JSONSerialization.jsonObject(with: bytes) as? [[String]], !arr.isEmpty {
            var pts: [TimePoint] = []
            for k in arr {
                if k.count >= 3, let ts = Double(k[0]), let c = Double(k[2]) {
                    pts.append(TimePoint(dateStr: df.string(from: Date(timeIntervalSince1970: ts)), value: c))
                }
            }
            let latestD = pts.last?.dateStr ?? ""
            let ms = Int(Date().timeIntervalSince(t0) * 1000)
            return ("btc", ChannelStatus(id: "07_btc", name: "比特币 BTC", ok: true, updated: latestD, latencyMs: ms, note: "Gate.io"), { [self] p in
                p.btc.series = self.merge(p.btc.series, pts, maxKeep: 1500)
                if !latestD.isEmpty { p.btc.updated = latestD }
            })
        }
        let ms = Int(Date().timeIntervalSince(t0) * 1000)
        return ("btc", ChannelStatus(id: "07_btc", name: "比特币 BTC", ok: false, updated: "基线", latencyMs: ms, note: "网络超时"), nil)
    }

    private nonisolated func fetchRealYield() async -> (String, ChannelStatus, ((inout BaselinePayload) -> Void)?) {
        let t0 = Date()
        let year = Calendar.current.component(.year, from: Date())
        let urlStr = "https://home.treasury.gov/resource-center/data-chart-center/interest-rates/daily-treasury-rates.csv/\(year)/all?type=daily_treasury_real_yield_curve&field_tdr_date_value=\(year)&page&_format=csv"
        do {
            guard let url = URL(string: urlStr) else { throw URLError(.badURL) }
            let (bytes, _) = try await session.data(from: url)
            guard let txt = String(data: bytes, encoding: .utf8) else { throw URLError(.cannotDecodeContentData) }
            let lines = txt.split(separator: "\n")
            guard let header = lines.first else { throw URLError(.cannotParseResponse) }
            let cols = header.split(separator: ",").map { $0.trimmingCharacters(in: CharacterSet(charactersIn: "\" \r")) }
            guard let idx10 = cols.firstIndex(where: { $0.contains("10 YR") }) else { throw URLError(.cannotParseResponse) }
            var pts: [TimePoint] = []
            for line in lines.dropFirst() {
                let c = line.split(separator: ",").map { $0.trimmingCharacters(in: CharacterSet(charactersIn: "\" \r")) }
                guard c.count > idx10, let val = Double(c[idx10]) else { continue }
                let dp = c[0].split(separator: "/")
                if dp.count == 3, let m = Int(dp[0]), let dd = Int(dp[1]), let y = Int(dp[2]) {
                    pts.append(TimePoint(dateStr: String(format: "%04d-%02d-%02d", y, m, dd), value: val))
                }
            }
            let latestD = pts.map(\.dateStr).max() ?? ""
            let ms = Int(Date().timeIntervalSince(t0) * 1000)
            let st = ChannelStatus(id: "08_tips", name: "美国 10Y 实际利率", ok: !pts.isEmpty, updated: latestD, latencyMs: ms, note: "美财政部")
            return ("tips", st, { [self] p in
                p.realYield.series = self.merge(p.realYield.series, pts, maxKeep: 2500)
                if !latestD.isEmpty { p.realYield.updated = latestD }
            })
        } catch {
            let ms = Int(Date().timeIntervalSince(t0) * 1000)
            return ("tips", ChannelStatus(id: "08_tips", name: "美国 10Y 实际利率", ok: false, updated: "基线", latencyMs: ms, note: error.localizedDescription), nil)
        }
    }

    // MARK: - Asset & Series Lookup

    func asset(for id: String) -> AssetDestination? {
        Self.catalog.first { $0.id == id }
    }

    func series(for assetId: String) -> [TimePoint] {
        guard let d = data else { return [] }
        switch assetId {
        case "margin":      return d.margin.financing
        case "marginNet":   return d.margin.net
        case "marginRatio": return d.margin.ratio
        case "gold":        return d.goldPrice.series
        case "goldReserve": return d.goldReserve.goldUsd
        case "copper":      return d.copperPrice.series
        case "copperLme":   return d.copperLme.series
        case "copperShfe":  return d.copperShfe.series
        case "vix":         return d.vix.series
        case "nasdaq":      return d.nasdaq.series
        case "btc":         return d.btc.series
        case "hs300":       return d.hs300.series
        case "realYield":   return d.realYield.series
        case "bondCn10":    return d.bondCn10.series
        case "bondSpread":  return d.bondSpread.series
        case "gli":         return d.gli
        case "cli":         return d.cli
        case "fed":         return d.fed.series
        case "m1":          return d.m1yoy
        case "m2":          return d.m2yoy
        case "rrr":         return d.rrr
        default:            return []
        }
    }

    /// 彭博级「今日机构宏观晨报」动态合成
    func buildDailyBrief() -> DailyBriefModel? {
        guard let d = data else { return nil }
        let gli = d.gli.last?.value ?? 50
        let cli = d.cli.last?.value ?? 50
        let tips = d.realYield.series.last?.value ?? 0
        let vix = d.vix.series.last?.value ?? 0
        let gold = d.goldPrice.series.last?.value ?? 0
        let goldPct = d.goldPrice.series.dayPct ?? 0
        let fin = d.margin.financing.last?.value ?? 0
        let sum20 = d.margin.net.suffix(20).map(\.value).reduce(0, +)
        let btc = d.btc.series.last?.value ?? 0
        let btcPct = d.btc.series.dayPct ?? 0

        let regimeTag: String
        let headline: String
        if gli < 35 && cli >= 50 {
            regimeTag = "外紧内稳 · 结构分化"
            headline = "美债实际利率高位压制全球估值，国内杠杆与红利洼地展现韧性"
        } else if gli >= 55 && cli >= 55 {
            regimeTag = "全球共振宽松"
            headline = "海内外资金面同步扩张，风险偏好全面抬升"
        } else if vix >= 25 {
            regimeTag = "高波避险模式"
            headline = "波动率飙升进入防御窗口，黄金与现金资产占优"
        } else {
            regimeTag = "震荡均衡期"
            headline = "多空指标交织，以低估值分位与景气现金流为锚"
        }

        let topLow = d.eva.items
            .filter { $0.pe > 0 && $0.zone == "low" }
            .sorted { $0.pePct < $1.pePct }
            .prefix(3)
            .map { "\($0.name)(PE分位 \(Fmt.num($0.pePct, digits: 1))%, 股息 \(Fmt.num($0.div, digits: 2))%)" }
            .joined(separator: "、")

        var bullets: [String] = [
            "全球/中国流动性：GLI 报 \(Fmt.num(gli, digits: 1))，CLI 报 \(Fmt.num(cli, digits: 1))；美国 10Y TIPS 实际利率 \(Fmt.num(tips, digits: 2))%，联邦基金利率 \(Fmt.num(d.fed.series.last?.value, digits: 2))%（下次议息 \(d.fed.nextMeeting)）。",
            "A 股杠杆资金：两融余额 \(Fmt.num(fin, digits: 0)) 亿元，近 20 日累计净买入 \(Fmt.signed(sum20, digits: 1)) 亿元，占流通市值 \(Fmt.num(d.margin.ratio.last?.value, digits: 2))%。",
            "跨资产风向：COMEX 黄金 \(Fmt.num(gold, digits: 1)) 美元（\(Fmt.signed(goldPct, digits: 2, suffix: "%"))），央行连增 \(d.goldReserve.streak) 个月；VIX 报 \(Fmt.num(vix, digits: 2))；比特币 \(Fmt.num(btc, digits: 0)) 美元（\(Fmt.signed(btcPct, digits: 2, suffix: "%"))）。",
            "估值洼地筛选：62 只追踪指数中 \(d.eva.items.filter { $0.zone == "low" }.count) 只处于低估区，最具安全边际前三席为 \(topLow.isEmpty ? "暂无" : topLow)。"
        ]

        let hits = triggeredAlerts
        if !hits.isEmpty {
            let txt = hits.map { "\($0.assetTitle) \($0.condition.symbol) \(Fmt.num($0.threshold, digits: 1))\($0.unit)" }.joined(separator: "；")
            bullets.append("已触发个人预警（\(hits.count) 项）：\(txt)。")
        }

        let exec = "当前市场处于「\(regimeTag)」。美元真实资金成本位于 \(Fmt.num(tips, digits: 2))%，建议以杠铃策略兼顾黄金/高股息防守与低估宽基弹性。"
        let shareText = """
        【流动性雷达 · 机构晨报】\(d.generatedAt)
        判断：\(regimeTag) — \(headline)

        \(bullets.enumerated().map { "\($0.offset + 1). \($0.element)" }.joined(separator: "\n"))
        """

        return DailyBriefModel(
            generatedDate: d.generatedAt,
            regimeTag: regimeTag,
            headline: headline,
            executiveSummary: exec,
            bullets: bullets,
            shareText: shareText
        )
    }
}
