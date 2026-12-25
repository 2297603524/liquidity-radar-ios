import Foundation
import SwiftUI
import UserNotifications

@MainActor
final class MarketStore: ObservableObject {
    @Published var data: V5Snapshot?
    @Published var isSyncing: Bool = false
    @Published var lastSyncText: String = "本地极速快照"
    @Published var toastMessage: String? = nil
    @Published var channels: [ChannelStatus] = []
    @Published var watchlistIds: [String] = []
    @Published var alerts: [PriceAlert] = []
    @Published var notificationsAuthorized: Bool = false

    private let watchlistKey = "lr.v5.watchlist.ids"
    private let alertsKey = "lr.v5.price.alerts"
    private let lastSyncEpochKey = "lr.v5.lastSyncEpoch"
    private let syncPolicyKey = "lr.v5.syncPolicy"
    private var toastTask: Task<Void, Never>? = nil

    /// 4 秒极速超时：绝不因慢源拖慢 App 刷新体验
    private let fastSession: URLSession = {
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 4.0
        cfg.timeoutIntervalForResource = 6.5
        cfg.httpAdditionalHeaders = [
            "User-Agent": "Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15"
        ]
        return URLSession(configuration: cfg)
    }()

    /// 全量 45 项宏观 / K线宽基 / 全球大宗外汇 / 利差 / ERP 注册表
    static let catalog: [AssetDestination] = [
        AssetDestination(id: "gold", title: "COMEX 黄金", subtitle: "国际黄金主力期货 (美元/盎司 · 含K线)", unit: "$", digits: 1, accentHex: "gold", summary: "兼具避险、抗滞胀与去美元化央行购金三重逻辑；央行连增期间回调往往具备强劲底仓承接。", refLine: nil, refLabel: nil),
        AssetDestination(id: "silver", title: "COMEX 白银", subtitle: "贵金属与光伏工业双属性 (美元/盎司 · 含K线)", unit: "$", digits: 2, accentHex: "silver", summary: "弹性高于黄金，在贵金属主升浪后半段及工业复苏周期往往出现补涨行情。", refLine: nil, refLabel: nil),
        AssetDestination(id: "oil", title: "WTI 原油", subtitle: "全球通胀与地缘能源基准 (美元/桶 · 含K线)", unit: "$", digits: 2, accentHex: "orange", summary: "油价直接牵动美债通胀预期（Breakeven）与美联储降息空间。", refLine: nil, refLabel: nil),
        AssetDestination(id: "brent", title: "布伦特原油", subtitle: "全球海运原油贸易基准 (美元/桶 · 含K线)", unit: "$", digits: 2, accentHex: "orange", summary: "相比 WTI 更敏感地反映中东地缘风险与欧亚原油现货供需。", refLine: nil, refLabel: nil),
        AssetDestination(id: "natgas", title: "天然气 NG", subtitle: "北美/全球能源期货 (美元/MMBtu · 含K线)", unit: "$", digits: 3, accentHex: "teal", summary: "兼具季节性供暖波动与 AI 数据中心燃气发电增量需求。", refLine: nil, refLabel: nil),
        AssetDestination(id: "copper", title: "COMEX 铜价", subtitle: "铜博士 · 全球制造业与 AI 电网 (美元/吨 · 含K线)", unit: "$/t", digits: 0, accentHex: "orange", summary: "对全球补库周期、新能源电网与算力基建需求极度敏感。", refLine: nil, refLabel: nil),
        AssetDestination(id: "sh000001", title: "上证指数", subtitle: "上海证券交易所综合指数 (含OHLCV日K线)", unit: "", digits: 1, accentHex: "upRed", summary: "A 股最具代表性的综合大盘晴雨表，银行/能源/央国企权重较高。", refLine: nil, refLabel: nil),
        AssetDestination(id: "hs300", title: "沪深 300 指数", subtitle: "A 股核心大盘蓝筹基准 (含OHLCV日K线)", unit: "", digits: 1, accentHex: "upRed", summary: "反映国内核心资产盈利周期与公募/宽基 ETF 配置流向。", refLine: nil, refLabel: nil),
        AssetDestination(id: "sz399006", title: "创业板指", subtitle: "新能源与医药成长龙头 (含OHLCV日K线)", unit: "", digits: 1, accentHex: "purple", summary: "A 股高景气成长与景气度风向标，对流动性与风险偏好弹性极强。", refLine: nil, refLabel: nil),
        AssetDestination(id: "sh000688", title: "科创 50", subtitle: "硬科技半导体与 AI 国产替代 (含OHLCV日K线)", unit: "", digits: 1, accentHex: "blue", summary: "聚焦国内硬科技与半导体周期，高弹性自主可控核心宽基。", refLine: nil, refLabel: nil),
        AssetDestination(id: "sh000905", title: "中证 500", subtitle: "A 股中盘成长核心代表 (含OHLCV日K线)", unit: "", digits: 1, accentHex: "teal", summary: "覆盖细分制造与中盘科技制造龙头，均衡配置中坚力量。", refLine: nil, refLabel: nil),
        AssetDestination(id: "sh000852", title: "中证 1000", subtitle: "小盘成长与专精特新风向 (含OHLCV日K线)", unit: "", digits: 1, accentHex: "orange", summary: "对两融活跃度与国内流动性边际改善最为敏感的小盘弹性宽基。", refLine: nil, refLabel: nil),
        AssetDestination(id: "sh000922", title: "中证红利", subtitle: "高股息现金流防御核心 (含OHLCV日K线)", unit: "", digits: 1, accentHex: "downGreen", summary: "低利率时代险资与稳健配置盘的压舱石，股债性价比优势突出。", refLine: nil, refLabel: nil),
        AssetDestination(id: "hkHSI", title: "恒生指数", subtitle: "香港市场旗舰综合指数 (含OHLCV日K线)", unit: "", digits: 1, accentHex: "accent", summary: "兼具离岸美元流动性与国内基本面双重定价逻辑。", refLine: nil, refLabel: nil),
        AssetDestination(id: "hkHSTECH", title: "恒生科技", subtitle: "中国互联网与 AI 平台龙头 (含OHLCV日K线)", unit: "", digits: 1, accentHex: "purple", summary: "全球最敏锐的中国科技风险资产，对中美利差与南向资金极度敏感。", refLine: nil, refLabel: nil),
        AssetDestination(id: "nasdaq", title: "纳斯达克 100", subtitle: "全球 AI 与科技成长总龙头 (含OHLCV日K线)", unit: "", digits: 1, accentHex: "blue", summary: "锚定 AI 资本开支周期与美元长端真实利率。", refLine: nil, refLabel: nil),
        AssetDestination(id: "usINX", title: "标普 500", subtitle: "美国大盘核心基准指数 (含OHLCV日K线)", unit: "", digits: 1, accentHex: "blue", summary: "全球权益配置核心基准，反映美股整体盈利与回购强度。", refLine: nil, refLabel: nil),
        AssetDestination(id: "usDJI", title: "道琼斯工业", subtitle: "美国30家蓝筹工业与金融巨头 (含OHLCV日K线)", unit: "", digits: 1, accentHex: "teal", summary: "价值蓝筹与传统工业周期代表，波动率低于纳指。", refLine: nil, refLabel: nil),
        AssetDestination(id: "goldSilverRatio", title: "金银比", subtitle: "黄金价格 / 白银价格比值", unit: "", digits: 1, accentHex: "purple", summary: "高于 80 偏避险情绪，回落往往对应白银与顺周期资产补涨。", refLine: 80.0, refLabel: "80 避险警戒"),
        AssetDestination(id: "copperGoldRatio", title: "铜金比", subtitle: "工业景气 (铜) ÷ 避险情绪 (金)", unit: "", digits: 2, accentHex: "teal", summary: "华尔街经典「增长 vs 避险」领先指标，与长端美债收益率高度同向。", refLine: nil, refLabel: nil),
        AssetDestination(id: "hs300Erp", title: "沪深300 股债ERP", subtitle: "盈利收益率 (100/PE) − 中债10Y (%)", unit: "%", digits: 2, accentHex: "downGreen", summary: "衡量股票相对无风险国债的超额风险补偿；历史处于均值+1σ上方时，A 股中长期赔率极具吸引力。", refLine: 6.0, refLabel: "6.0% 高性价比"),
        AssetDestination(id: "usCnSpread", title: "中美 10Y 利差", subtitle: "中国10Y国债 − 美国10Y国债 (%)", unit: "%", digits: 2, accentHex: "teal", summary: "反映中美货币周期错位与资本跨境流向压力；倒挂收窄通常利好人民币汇率与外资回流。", refLine: 0.0, refLabel: "0% 倒挂线"),
        AssetDestination(id: "dxy", title: "美元指数 DXY", subtitle: "美元对六大主要货币强弱基准 (含K线)", unit: "", digits: 2, accentHex: "blue", summary: "强美元抽干全球离岸美元流动性，美元回落则释放新兴市场与大宗商品空间。", refLine: 100.0, refLabel: "100 强弱分界"),
        AssetDestination(id: "usdcnh", title: "离岸人民币 CNH", subtitle: "美元兑离岸人民币汇率 (含K线)", unit: "", digits: 4, accentHex: "upRed", summary: "汇率企稳升值直接打开国内宽货币与外资回流 A 股/港股的空间。", refLine: nil, refLabel: nil),
        AssetDestination(id: "eurusd", title: "欧元/美元 EUR", subtitle: "全球最大外汇货币对 (含K线)", unit: "", digits: 4, accentHex: "blue", summary: "占美元指数 57.6% 权重，直接映射美欧利差与美元强弱拐点。", refLine: nil, refLabel: nil),
        AssetDestination(id: "gbpusd", title: "英镑/美元 GBP", subtitle: "欧洲金融中心汇率基准 (含K线)", unit: "", digits: 4, accentHex: "purple", summary: "对全球风险偏好与英美货币政策分化高度敏感。", refLine: nil, refLabel: nil),
        AssetDestination(id: "audusd", title: "澳元/美元 AUD", subtitle: "大宗商品货币风向标 (含K线)", unit: "", digits: 4, accentHex: "teal", summary: "高度绑定中国基建需求与铁矿/铜等顺周期商品景气度。", refLine: nil, refLabel: nil),
        AssetDestination(id: "jpy", title: "美元/日元 JPY", subtitle: "全球套息交易核心融资货币", unit: "", digits: 2, accentHex: "purple", summary: "日元急升容易引发全球 Carry Trade 去杠杆冲击。", refLine: nil, refLabel: nil),
        AssetDestination(id: "hyg", title: "高收益信用债 HYG", subtitle: "美国企业垃圾债 ETF · 信用利差代理", unit: "$", digits: 2, accentHex: "downGreen", summary: "HYG 走稳代表企业融资通畅无系统性违约风险，是流动性引擎核心信用因子。", refLine: nil, refLabel: nil),
        AssetDestination(id: "tlt", title: "20Y 长端美债 TLT", subtitle: "美国 20 年期以上国债 ETF", unit: "$", digits: 2, accentHex: "blue", summary: "监控长端美债久期价格与期限溢价波动。", refLine: nil, refLabel: nil),
        AssetDestination(id: "netLiq", title: "美元净流动性", subtitle: "Fed SOMA − TGA − ON RRP (万亿美元)", unit: "T$", digits: 2, accentHex: "gold", summary: "华尔街最核心的真·美元净水龙头公式：美联储扩表与财政部 TGA 释放直接推升净流动性。", refLine: nil, refLabel: nil),
        AssetDestination(id: "margin", title: "A 股两融余额", subtitle: "沪深北交易所融资余额 (亿元)", unit: "亿", digits: 0, accentHex: "upRed", summary: "A 股最敏锐的高风险偏好杠杆指标，温和抬升配合净买入代表增量资金入场。", refLine: nil, refLabel: nil),
        AssetDestination(id: "realYield", title: "10Y 实际利率", subtitle: "美国 10 年期 TIPS 实际收益率 (%)", unit: "%", digits: 2, accentHex: "upRed", summary: "剔除通胀后的全球无风险真实资金成本，压制不生息黄金与高估值科技股。", refLine: 0.0, refLabel: "0% 零利率线"),
        AssetDestination(id: "us10", title: "美国 10Y 名义利率", subtitle: "全球资产定价锚 · 美债 10 年期收益率 (%)", unit: "%", digits: 2, accentHex: "blue", summary: "全球股权风险溢价 ERP 与久期资产估值的核心折现基准。", refLine: 4.5, refLabel: "4.5% 压力位"),
        AssetDestination(id: "usSpread", title: "美债 10Y-2Y 利差", subtitle: "美国国债收益率曲线斜率 (%)", unit: "%", digits: 2, accentHex: "teal", summary: "倒挂反映紧缩与衰退预警，重新陡峭化标志货币转向与信贷修复。", refLine: 0.0, refLabel: "0% 倒挂线"),
        AssetDestination(id: "breakeven", title: "10Y 通胀预期", subtitle: "美债 10Y 名义 − TIPS 实际收益率 (%)", unit: "%", digits: 2, accentHex: "orange", summary: "市场真金白银交易出来的未来 10 年年均通胀预期。", refLine: 2.0, refLabel: "2.0% 美联储目标"),
        AssetDestination(id: "vix", title: "VIX 恐慌指数", subtitle: "CBOE 标普 500 隐含波动率", unit: "", digits: 2, accentHex: "purple", summary: "15 以下偏乐观，20-30 波动放大，突破 35 往往对应情绪踩踏黄金坑。", refLine: 20.0, refLabel: "警戒线 20"),
        AssetDestination(id: "btc", title: "比特币 BTC", subtitle: "7×24 全球美元流动性前沿晴雨表 (USD)", unit: "$", digits: 0, accentHex: "teal", summary: "对全球过剩流动性变化最为敏锐，常领先科技股 4-8 周发出拐点信号。", refLine: nil, refLabel: nil),
        AssetDestination(id: "copperLme", title: "LME 铜库存", subtitle: "伦敦金属交易所显性库存 (吨)", unit: "吨", digits: 0, accentHex: "blue", summary: "海外显性库存去化预示供需紧张，易诱发逼仓弹性。", refLine: nil, refLabel: nil),
        AssetDestination(id: "copperShfe", title: "上期所铜库存", subtitle: "SHFE 国内显性铜库存 (吨)", unit: "吨", digits: 0, accentHex: "teal", summary: "跟踪国内制造业旺季去库与季节性补库节奏。", refLine: nil, refLabel: nil),
        AssetDestination(id: "goldReserve", title: "央行黄金储备", subtitle: "中国央行黄金储备市值 (亿美元)", unit: "亿美元", digits: 1, accentHex: "gold", summary: "央行持续增持黄金储备是长期战略底仓支撑。", refLine: nil, refLabel: nil),
        AssetDestination(id: "gli", title: "GLI 全球流动性 v2", subtitle: "v2-Institutional 13 因子四维模型 (0-100)", unit: "分", digits: 1, accentHex: "purple", summary: "融合美元净流动性(Fed-TGA-RRP)、TIPS实际利率、美债利差、VIX、HYG信用债与美元/风险偏好。", refLine: 50.0, refLabel: "中性线 50"),
        AssetDestination(id: "cli", title: "CLI 中国流动性 v2", subtitle: "v2-Institutional 8 因子四维模型 (0-100)", unit: "分", digits: 1, accentHex: "accent", summary: "融合 M1/M2 与剪刀差活化度、中债 10Y 与期限利差、离岸人民币、两融动量与宽基 ETF 申购。", refLine: 50.0, refLabel: "中性线 50"),
        AssetDestination(id: "bondCn10", title: "中国 10Y 国债", subtitle: "中国 10 年期国债到期收益率 (%)", unit: "%", digits: 2, accentHex: "blue", summary: "国内无风险利率核心基准，决定高股息资产性价比。", refLine: nil, refLabel: nil),
        AssetDestination(id: "debt", title: "美国联邦总国债", subtitle: "美国联邦政府债务总规模 (万亿美元)", unit: "T$", digits: 2, accentHex: "orange", summary: "债务持续扩张与利息支出飙升是长期财政主导与黄金重估的底层逻辑。", refLine: nil, refLabel: nil)
    ]

    init() {
        loadInitial()
        loadUserPreferences()
    }

    private var cacheURL: URL? {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent("LiquidityRadarV6", isDirectory: true)
            .appendingPathComponent("live_v60.json")
    }

    private func loadInitial() {
        let bundleURL = Bundle.main.url(forResource: "baseline", withExtension: "json")
        let bundled = bundleURL.flatMap { try? Data(contentsOf: $0) }
            .flatMap { try? JSONDecoder().decode(V5Snapshot.self, from: $0) }
        let cached = cacheURL.flatMap { try? Data(contentsOf: $0) }
            .flatMap { try? JSONDecoder().decode(V5Snapshot.self, from: $0) }

        // 版本号一致且缓存更新才优先用缓存；升级版本时自动采用全新 v5.5 内置基线
        if let c = cached, let b = bundled {
            data = (c.version == b.version && c.generatedAt >= b.generatedAt) ? c : b
        } else {
            data = cached ?? bundled
        }

        if UserDefaults.standard.double(forKey: lastSyncEpochKey) == 0 {
            UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: lastSyncEpochKey)
        }
        if let g = data?.generatedAt {
            lastSyncText = "快照 " + String(g.suffix(11))
        }
    }

    func resetCacheToBundled() {
        if let url = cacheURL { try? FileManager.default.removeItem(at: url) }
        UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: lastSyncEpochKey)
        loadInitial()
        showToast("已恢复 v5.5.0 内置完整基线快照")
    }

    private func persistCache() {
        guard let payload = data, let url = cacheURL else { return }
        let dir = url.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        if let encoded = try? JSONEncoder().encode(payload) {
            try? encoded.write(to: url, options: .atomic)
        }
    }

    func showToast(_ message: String) {
        toastTask?.cancel()
        withAnimation(.spring(response: 0.34, dampingFraction: 0.8)) {
            toastMessage = message
        }
        toastTask = Task {
            try? await Task.sleep(nanoseconds: 2_300_000_000)
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.25)) {
                self.toastMessage = nil
            }
        }
    }

    // MARK: - Watchlist & Alerts

    private func loadUserPreferences() {
        if let saved = UserDefaults.standard.stringArray(forKey: watchlistKey), !saved.isEmpty {
            watchlistIds = saved
        } else {
            watchlistIds = ["gold", "silver", "oil", "dxy", "hs300Erp", "margin", "netLiq"]
        }
        if let raw = UserDefaults.standard.data(forKey: alertsKey),
           let decoded = try? JSONDecoder().decode([PriceAlert].self, from: raw) {
            alerts = decoded
        } else {
            alerts = [
                PriceAlert(assetId: "vix", assetTitle: "VIX 恐慌指数", unit: "", condition: .above, threshold: 25.0, enabled: true, note: "情绪恐慌区间，逆向布局窗口"),
                PriceAlert(assetId: "realYield", assetTitle: "10Y 实际利率", unit: "%", condition: .below, threshold: 2.0, enabled: true, note: "美元真实融资成本回落"),
                PriceAlert(assetId: "hs300Erp", assetTitle: "沪深300 股债ERP", unit: "%", condition: .above, threshold: 6.2, enabled: true, note: "A 股进入极高配置性价比区间"),
                PriceAlert(assetId: "gold", assetTitle: "COMEX 黄金", unit: "$", condition: .above, threshold: 3800.0, enabled: true, note: "金价新高突破"),
                PriceAlert(assetId: "dxy", assetTitle: "美元指数 DXY", unit: "", condition: .below, threshold: 100.0, enabled: true, note: "美元走弱释放全球流动性"),
                PriceAlert(assetId: "margin", assetTitle: "A 股两融余额", unit: "亿", condition: .above, threshold: 23000.0, enabled: true, note: "杠杆资金突破加速")
            ]
        }
    }

    func isWatched(_ id: String) -> Bool { watchlistIds.contains(id) }

    func toggleWatchlist(_ id: String) {
        if let idx = watchlistIds.firstIndex(of: id) {
            watchlistIds.remove(at: idx)
        } else {
            watchlistIds.insert(id, at: 0)
        }
        UserDefaults.standard.set(watchlistIds, forKey: watchlistKey)
    }

    func saveAlerts() {
        if let encoded = try? JSONEncoder().encode(alerts) {
            UserDefaults.standard.set(encoded, forKey: alertsKey)
        }
    }

    func addAlert(_ alert: PriceAlert) { alerts.insert(alert, at: 0); saveAlerts() }
    func deleteAlert(id: String) { alerts.removeAll { $0.id == id }; saveAlerts() }
    func toggleAlert(id: String) {
        if let idx = alerts.firstIndex(where: { $0.id == id }) {
            alerts[idx].enabled.toggle(); saveAlerts()
        }
    }

    var triggeredAlerts: [PriceAlert] {
        alerts.filter { $0.isTriggered(currentValue: series(for: $0.assetId).last?.value) }
    }

    func requestNotificationPermission() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .badge, .sound]) { granted, _ in
            Task { @MainActor in self.notificationsAuthorized = granted }
        }
    }

    // MARK: - 0ms 冷启动秒开 + 智能静默同步

    func maybeSilentRefreshOnLaunch() async {
        let policyRaw = UserDefaults.standard.string(forKey: syncPolicyKey) ?? SyncPolicy.smart15m.rawValue
        let policy = SyncPolicy(rawValue: policyRaw) ?? .smart15m
        guard let interval = policy.intervalSeconds else { return }
        let lastEpoch = UserDefaults.standard.double(forKey: lastSyncEpochKey)
        if Date().timeIntervalSince1970 - lastEpoch < interval {
            return
        }
        await refreshAll(silent: true)
    }

    /// 13 路国内极速闪电刷新（新浪期货/外汇 + 腾讯指数 + 东财数据中心/盘口/主力 + 蛋卷估值，全程 < 1 秒）
    func refreshAll(silent: Bool = false) async {
        guard !isSyncing else { return }
        let tStart = Date()
        if !silent { isSyncing = true }
        defer { isSyncing = false }

        var statuses: [ChannelStatus] = []
        await withTaskGroup(of: (ChannelStatus, ((inout V5Snapshot) -> Void)?).self) { group in
            group.addTask { await self.fetchMargin() }
            group.addTask { await self.fetchSouthbound() }
            group.addTask { await self.fetchEva() }
            group.addTask { await self.fetchSinaFuture(sort: "04_gold", name: "COMEX 黄金", symbol: "GC", key: "gold") }
            group.addTask { await self.fetchSinaFuture(sort: "05_silver", name: "COMEX 白银", symbol: "SI", key: "silver") }
            group.addTask { await self.fetchSinaFuture(sort: "06_oil", name: "WTI 原油", symbol: "CL", key: "oil") }
            group.addTask { await self.fetchSinaFuture(sort: "07_copper", name: "COMEX 铜价", symbol: "HG", key: "copper") }
            group.addTask { await self.fetchSinaFx(sort: "08_dxy", name: "美元指数 DXY", symbol: "DINIW", key: "dxy") }
            group.addTask { await self.fetchSinaFx(sort: "09_cnh", name: "离岸人民币 CNH", symbol: "fx_susdcnh", key: "usdcnh") }
            group.addTask { await self.fetchTencentHs300() }
            group.addTask { await self.fetchGlobalQuotes() }
            group.addTask { await self.fetchAShareBreadth() }
            group.addTask { await self.fetchSectorFlow() }

            for await (st, mutator) in group {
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
        let elapsed = Date().timeIntervalSince(tStart)
        if okCount > 0 {
            let df = DateFormatter(); df.dateFormat = "HH:mm"
            let nowShort = df.string(from: Date())
            if var copy = data {
                let f2 = DateFormatter(); f2.dateFormat = "yyyy-MM-dd HH:mm"
                copy.generatedAt = f2.string(from: Date())

                // 端侧实时重算衍生指标（金银比、铜金比、沪深300 ERP）
                copy.markets.goldSilverRatio.series = Self.ratioSeries(copy.markets.gold.series, copy.markets.silver.series)
                copy.markets.copperGoldRatio.series = Self.ratioSeries(copy.markets.copper.series, copy.markets.gold.series)

                if let hs300Eva = copy.eva.items.first(where: { $0.code == "SH000300" }), hs300Eva.pe > 0,
                   let cn10 = copy.cnMacro.bondCn10.series.last?.value {
                    let erpVal = (((100.0 / hs300Eva.pe) - cn10) * 100).rounded() / 100
                    let today = copy.eva.date.isEmpty ? String(copy.generatedAt.prefix(10)) : copy.eva.date
                    var erpPack = copy.cnMacro.hs300Erp ?? SeriesPack(updated: today, series: [])
                    erpPack.series = merge(erpPack.series, [TimePoint(dateStr: today, value: erpVal)], maxKeep: 1500)
                    erpPack.updated = today
                    copy.cnMacro.hs300Erp = erpPack
                }

                // 若东财盘口遇休市/限流，用已刷新的新浪/腾讯最新价回填 15 盘口对应行
                let livePatch: [(code: String, series: [TimePoint])] = [
                    ("GC00Y", copy.markets.gold.series),
                    ("SI00Y", copy.markets.silver.series),
                    ("CL00Y", copy.markets.oil.series),
                    ("HG00Y", copy.markets.copper.series),
                    ("UDI", copy.markets.dxy.series),
                    ("USDCNH", copy.markets.usdcnh.series),
                    ("000300", copy.markets.hs300.series)
                ]
                for p in livePatch {
                    if let idx = copy.markets.quotes.firstIndex(where: { $0.code == p.code }),
                       let cur = p.series.last?.value, cur > 0 {
                        copy.markets.quotes[idx].price = cur
                        if let pct = p.series.dayPct {
                            copy.markets.quotes[idx].pct = (pct * 100).rounded() / 100
                        }
                    }
                }
                data = copy
            }
            lastSyncText = "已同步 \(nowShort)"
            UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: lastSyncEpochKey)
            persistCache()
            if !silent {
                showToast("已闪电同步 \(okCount)/\(statuses.count) 通道 · \(String(format: "%.1f", elapsed))s")
            }
        } else if !silent {
            showToast("网络波动，当前展示本地高清快照")
        }
    }

    private nonisolated static func ratioSeries(_ num: [TimePoint], _ den: [TimePoint]) -> [TimePoint] {
        var map: [String: Double] = [:]
        for p in den where abs(p.value) > 1e-9 { map[p.dateStr] = p.value }
        return num.compactMap { p in
            guard let d = map[p.dateStr] else { return nil }
            return TimePoint(dateStr: p.dateStr, value: ((p.value / d) * 100).rounded() / 100)
        }
    }

    private nonisolated func merge(_ old: [TimePoint], _ fresh: [TimePoint], maxKeep: Int = 1500) -> [TimePoint] {
        var map: [String: Double] = [:]
        map.reserveCapacity(old.count + fresh.count)
        for p in old { map[p.dateStr] = p.value }
        for p in fresh { map[p.dateStr] = p.value }
        let sorted = map.keys.sorted().map { TimePoint(dateStr: $0, value: map[$0]!) }
        return sorted.count > maxKeep ? Array(sorted.suffix(maxKeep)) : sorted
    }

    // ---- 13 路极速国内直连 ----

    private nonisolated static func numVal(_ raw: Any?) -> Double? {
        if let d = raw as? Double { return d.isFinite ? d : nil }
        if let i = raw as? Int { return Double(i) }
        if let n = raw as? NSNumber { let d = n.doubleValue; return d.isFinite ? d : nil }
        if let s = raw as? String, let d = Double(s.trimmingCharacters(in: .whitespacesAndNewlines)) { return d.isFinite ? d : nil }
        return nil
    }

    private nonisolated func fetchMargin() async -> (ChannelStatus, ((inout V5Snapshot) -> Void)?) {
        let t0 = Date()
        let urlStr = "https://datacenter-web.eastmoney.com/api/data/v1/get?reportName=RPTA_RZRQ_LSHJ&columns=DIM_DATE,RZYE,RZJME,RZYEZB&pageSize=60&sortColumns=DIM_DATE&sortTypes=-1"
        do {
            guard let url = URL(string: urlStr) else { throw URLError(.badURL) }
            let (bytes, _) = try await fastSession.data(from: url)
            guard let root = try JSONSerialization.jsonObject(with: bytes) as? [String: Any],
                  let rows = (root["result"] as? [String: Any])?["data"] as? [[String: Any]], !rows.isEmpty else {
                throw URLError(.cannotParseResponse)
            }
            var fin: [TimePoint] = [], net: [TimePoint] = [], rat: [TimePoint] = []
            for r in rows {
                guard let ds = (r["DIM_DATE"] as? String)?.prefix(10) else { continue }
                let d = String(ds)
                if let v = Self.numVal(r["RZYE"]) { fin.append(TimePoint(dateStr: d, value: ((v / 1e8) * 100).rounded() / 100)) }
                if let v = Self.numVal(r["RZJME"]) { net.append(TimePoint(dateStr: d, value: ((v / 1e8) * 100).rounded() / 100)) }
                if let v = Self.numVal(r["RZYEZB"]) { rat.append(TimePoint(dateStr: d, value: (v * 100).rounded() / 100)) }
            }
            let latest = fin.map(\.dateStr).max() ?? ""
            let ms = Int(Date().timeIntervalSince(t0) * 1000)
            return (ChannelStatus(id: "01_margin", name: "A 股两融余额", ok: true, updated: latest, latencyMs: ms, note: "东财数据中心直连"), { [self] s in
                s.capital.margin.financing = self.merge(s.capital.margin.financing, fin, maxKeep: 1500)
                s.capital.margin.net = self.merge(s.capital.margin.net, net, maxKeep: 1500)
                s.capital.margin.ratio = self.merge(s.capital.margin.ratio, rat, maxKeep: 1500)
                if !latest.isEmpty { s.capital.margin.updated = latest }
            })
        } catch {
            return (ChannelStatus(id: "01_margin", name: "A 股两融余额", ok: false, updated: "缓存", latencyMs: Int(Date().timeIntervalSince(t0) * 1000), note: error.localizedDescription), nil)
        }
    }

    private nonisolated func fetchSouthbound() async -> (ChannelStatus, ((inout V5Snapshot) -> Void)?) {
        let t0 = Date()
        let base = "https://datacenter-web.eastmoney.com/api/data/v1/get?reportName=RPT_MUTUAL_DEAL_HISTORY&columns=TRADE_DATE,NET_DEAL_AMT&pageSize=60&sortColumns=TRADE_DATE&sortTypes=-1&filter="
        do {
            guard let u1 = URL(string: base + "(MUTUAL_TYPE=%22002%22)"),
                  let u2 = URL(string: base + "(MUTUAL_TYPE=%22004%22)") else { throw URLError(.badURL) }
            async let b1 = fastSession.data(from: u1)
            async let b2 = fastSession.data(from: u2)
            let (d1, _) = try await b1
            let (d2, _) = try await b2
            var agg: [String: Double] = [:]
            for bytes in [d1, d2] {
                if let root = try JSONSerialization.jsonObject(with: bytes) as? [String: Any],
                   let rows = (root["result"] as? [String: Any])?["data"] as? [[String: Any]] {
                    for r in rows {
                        if let ds = (r["TRADE_DATE"] as? String)?.prefix(10), let v = r["NET_DEAL_AMT"] as? Double {
                            agg[String(ds), default: 0.0] += v / 100.0
                        }
                    }
                }
            }
            let pts = agg.keys.sorted().map { TimePoint(dateStr: $0, value: (agg[$0]! * 100).rounded() / 100) }
            guard let lastPt = pts.last else { throw URLError(.cannotParseResponse) }
            let sum20 = (pts.suffix(20).map(\.value).reduce(0, +) * 100).rounded() / 100
            let ms = Int(Date().timeIntervalSince(t0) * 1000)
            return (ChannelStatus(id: "02_sb", name: "港股通南向资金", ok: true, updated: lastPt.dateStr, latencyMs: ms, note: "沪深港股通直连"), { s in
                s.capital.southbound = SouthboundPack(date: lastPt.dateStr, netYi: lastPt.value, sum20Yi: sum20, series: pts)
            })
        } catch {
            return (ChannelStatus(id: "02_sb", name: "港股通南向资金", ok: false, updated: "缓存", latencyMs: Int(Date().timeIntervalSince(t0) * 1000), note: error.localizedDescription), nil)
        }
    }

    private nonisolated func fetchEva() async -> (ChannelStatus, ((inout V5Snapshot) -> Void)?) {
        let t0 = Date()
        do {
            guard let url = URL(string: "https://danjuanfunds.com/djapi/index_eva/dj") else { throw URLError(.badURL) }
            let (bytes, _) = try await fastSession.data(from: url)
            guard let root = try JSONSerialization.jsonObject(with: bytes) as? [String: Any],
                  let rawItems = (root["data"] as? [String: Any])?["items"] as? [[String: Any]], !rawItems.isEmpty else {
                throw URLError(.cannotParseResponse)
            }
            var items: [EvaItem] = []
            var maxDate = ""
            let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"
            for it in rawItems {
                guard let code = it["index_code"] as? String, let name = it["name"] as? String else { continue }
                let pe = (it["pe"] as? Double) ?? 0
                let pb = (it["pb"] as? Double) ?? 0
                let pePct = ((it["pe_percentile"] as? Double) ?? 0) * 100
                let pbPct = ((it["pb_percentile"] as? Double) ?? 0) * 100
                let roe = ((it["roe"] as? Double) ?? 0) * 100
                let div = ((it["yeild"] as? Double) ?? 0) * 100
                let zone = (it["eva_type"] as? String) ?? (pePct < 30 ? "low" : (pePct > 70 ? "high" : "mid"))
                if let dt = it["ts"] as? Double {
                    let d = f.string(from: Date(timeIntervalSince1970: dt / 1000.0))
                    if d > maxDate { maxDate = d }
                }
                items.append(EvaItem(code: code, name: name, pe: pe, pePct: pePct, pb: pb, pbPct: pbPct, roe: roe, div: div, zone: zone))
            }
            let ms = Int(Date().timeIntervalSince(t0) * 1000)
            return (ChannelStatus(id: "03_eva", name: "63 指数实时估值", ok: true, updated: maxDate.isEmpty ? "今日" : maxDate, latencyMs: ms, note: "蛋卷基金直连"), { s in
                if !items.isEmpty { s.eva.items = items }
                if !maxDate.isEmpty { s.eva.date = maxDate }
            })
        } catch {
            return (ChannelStatus(id: "03_eva", name: "63 指数实时估值", ok: false, updated: "缓存", latencyMs: Int(Date().timeIntervalSince(t0) * 1000), note: error.localizedDescription), nil)
        }
    }

    private nonisolated func fetchSinaFuture(sort: String, name: String, symbol: String, key: String) async -> (ChannelStatus, ((inout V5Snapshot) -> Void)?) {
        let t0 = Date()
        let urlStr = "https://stock2.finance.sina.com.cn/futures/api/jsonp.php/var%20x=/GlobalFuturesService.getGlobalFuturesDailyKLine?symbol=\(symbol)"
        do {
            guard let url = URL(string: urlStr) else { throw URLError(.badURL) }
            var req = URLRequest(url: url); req.setValue("https://finance.sina.com.cn/", forHTTPHeaderField: "Referer")
            let (bytes, _) = try await fastSession.data(for: req)
            guard let txt = String(data: bytes, encoding: .utf8),
                  let start = txt.firstIndex(of: "["), let end = txt.lastIndex(of: "]"),
                  let jsonData = String(txt[start...end]).data(using: .utf8),
                  let arr = try JSONSerialization.jsonObject(with: jsonData) as? [[String: Any]] else {
                throw URLError(.cannotParseResponse)
            }
            var pts: [TimePoint] = []
            for row in arr.suffix(180) {
                guard let ds = row["date"] as? String,
                      let cStr = row["close"] as? String, var v = Double(cStr) else { continue }
                if key == "copper" {
                    if v < 20 { v = (v * 2204.62).rounded() }
                    else if v < 1500 { v = (v * 22.0462).rounded() }
                }
                pts.append(TimePoint(dateStr: String(ds.prefix(10)), value: (v * 100).rounded() / 100))
            }
            guard let last = pts.last else { throw URLError(.cannotParseResponse) }
            let ms = Int(Date().timeIntervalSince(t0) * 1000)
            return (ChannelStatus(id: sort, name: name, ok: true, updated: last.dateStr, latencyMs: ms, note: "新浪全球期货"), { [self] s in
                switch key {
                case "gold":   s.markets.gold.series = self.merge(s.markets.gold.series, pts, maxKeep: 1500); s.markets.gold.updated = last.dateStr
                case "silver": s.markets.silver.series = self.merge(s.markets.silver.series, pts, maxKeep: 1000); s.markets.silver.updated = last.dateStr
                case "oil":    s.markets.oil.series = self.merge(s.markets.oil.series, pts, maxKeep: 1000); s.markets.oil.updated = last.dateStr
                case "copper": s.markets.copper.series = self.merge(s.markets.copper.series, pts, maxKeep: 1500); s.markets.copper.updated = last.dateStr
                default: break
                }
            })
        } catch {
            return (ChannelStatus(id: sort, name: name, ok: false, updated: "缓存", latencyMs: Int(Date().timeIntervalSince(t0) * 1000), note: error.localizedDescription), nil)
        }
    }

    private nonisolated func fetchSinaFx(sort: String, name: String, symbol: String, key: String) async -> (ChannelStatus, ((inout V5Snapshot) -> Void)?) {
        let t0 = Date()
        let urlStr = "https://vip.stock.finance.sina.com.cn/forex/api/jsonp.php/var%20x=/NewForexService.getDayKLine?symbol=\(symbol)"
        do {
            guard let url = URL(string: urlStr) else { throw URLError(.badURL) }
            var req = URLRequest(url: url); req.setValue("https://finance.sina.com.cn/", forHTTPHeaderField: "Referer")
            let (bytes, _) = try await fastSession.data(for: req)
            guard let txt = String(data: bytes, encoding: .utf8),
                  let q1 = txt.firstIndex(of: "\""), let q2 = txt.lastIndex(of: "\""), q1 < q2 else {
                throw URLError(.cannotParseResponse)
            }
            let body = txt[txt.index(after: q1)..<q2]
            var pts: [TimePoint] = []
            for seg in body.split(separator: "|").suffix(180) {
                let cols = seg.split(separator: ",")
                if cols.count >= 5, let v = Double(cols[4]) {
                    pts.append(TimePoint(dateStr: String(cols[0].prefix(10)), value: v))
                }
            }
            guard let last = pts.last else { throw URLError(.cannotParseResponse) }
            let ms = Int(Date().timeIntervalSince(t0) * 1000)
            return (ChannelStatus(id: sort, name: name, ok: true, updated: last.dateStr, latencyMs: ms, note: "新浪外汇直连"), { [self] s in
                if key == "dxy" {
                    s.markets.dxy.series = self.merge(s.markets.dxy.series, pts, maxKeep: 1000)
                    s.markets.dxy.updated = last.dateStr
                } else {
                    s.markets.usdcnh.series = self.merge(s.markets.usdcnh.series, pts, maxKeep: 1200)
                    s.markets.usdcnh.updated = last.dateStr
                }
            })
        } catch {
            return (ChannelStatus(id: sort, name: name, ok: false, updated: "缓存", latencyMs: Int(Date().timeIntervalSince(t0) * 1000), note: error.localizedDescription), nil)
        }
    }

    private nonisolated func fetchTencentHs300() async -> (ChannelStatus, ((inout V5Snapshot) -> Void)?) {
        let t0 = Date()
        let urlStr = "https://web.ifzq.gtimg.cn/appstock/app/fqkline/get?param=sh000300,day,,,180,qfq"
        do {
            guard let url = URL(string: urlStr) else { throw URLError(.badURL) }
            let (bytes, _) = try await fastSession.data(from: url)
            guard let root = try JSONSerialization.jsonObject(with: bytes) as? [String: Any],
                  let node = (root["data"] as? [String: Any])?["sh000300"] as? [String: Any],
                  let rows = (node["day"] as? [[Any]]) ?? (node["qfqday"] as? [[Any]]) else {
                throw URLError(.cannotParseResponse)
            }
            var pts: [TimePoint] = []
            for r in rows {
                if r.count >= 3, let ds = r[0] as? String, let cs = r[2] as? String, let v = Double(cs) {
                    pts.append(TimePoint(dateStr: String(ds.prefix(10)), value: v))
                }
            }
            guard let last = pts.last else { throw URLError(.cannotParseResponse) }
            let ms = Int(Date().timeIntervalSince(t0) * 1000)
            return (ChannelStatus(id: "10_hs300", name: "沪深 300 指数", ok: true, updated: last.dateStr, latencyMs: ms, note: "腾讯财经直连"), { [self] s in
                s.markets.hs300.series = self.merge(s.markets.hs300.series, pts, maxKeep: 1200)
                s.markets.hs300.updated = last.dateStr
            })
        } catch {
            return (ChannelStatus(id: "10_hs300", name: "沪深 300 指数", ok: false, updated: "缓存", latencyMs: Int(Date().timeIntervalSince(t0) * 1000), note: error.localizedDescription), nil)
        }
    }

    private nonisolated func fetchGlobalQuotes() async -> (ChannelStatus, ((inout V5Snapshot) -> Void)?) {
        let t0 = Date()
        do {
            guard let uTx = URL(string: "https://qt.gtimg.cn/q=sh000300,hkHSI,usDJI,usINX,usNDX"),
                  let uSn = URL(string: "https://hq.sinajs.cn/list=hf_GC,hf_SI,hf_CL,hf_HG,fx_susdcnh,DINIW") else {
                throw URLError(.badURL)
            }
            var rTx = URLRequest(url: uTx); rTx.setValue("https://gu.qq.com/", forHTTPHeaderField: "Referer")
            var rSn = URLRequest(url: uSn); rSn.setValue("https://finance.sina.com.cn/", forHTTPHeaderField: "Referer")
            let reqTx = rTx, reqSn = rSn
            async let bTx = fastSession.data(for: reqTx)
            async let bSn = fastSession.data(for: reqSn)
            let (dTx, _) = try await bTx
            let (dSn, _) = try await bSn

            var updates: [String: (Double, Double)] = [:]

            // Parse Tencent ASCII-safe numeric columns
            let txStr = String(data: dTx, encoding: .isoLatin1) ?? ""
            let txKeys: [(key: String, code: String)] = [
                ("v_sh000300=", "000300"), ("v_hkHSI=", "HSI"),
                ("v_usDJI=", "DJIA"), ("v_usINX=", "SPX"), ("v_usNDX=", "NDX")
            ]
            for line in txStr.split(separator: "\n") {
                let s = String(line)
                for item in txKeys where s.contains(item.key) {
                    let cols = s.split(separator: "~", omittingEmptySubsequences: false)
                    if cols.count > 32, let px = Double(cols[3]), let pct = Double(cols[32]), px > 0 {
                        updates[item.code] = ((px * 100).rounded() / 100, (pct * 100).rounded() / 100)
                    }
                }
            }

            // Parse Sina futures & FX ASCII-safe numeric columns
            let snStr = String(data: dSn, encoding: .isoLatin1) ?? ""
            for line in snStr.split(separator: "\n") {
                let s = String(line)
                guard let eqRange = s.range(of: "=\"") else { continue }
                let lhs = String(s[..<eqRange.lowerBound])
                let rhsRaw = String(s[eqRange.upperBound...])
                let body = rhsRaw.split(separator: "\"", maxSplits: 1).first.map(String.init) ?? ""
                let cols = body.split(separator: ",", omittingEmptySubsequences: false).map(String.init)
                if lhs.hasSuffix("hf_GC") || lhs.hasSuffix("hf_SI") || lhs.hasSuffix("hf_CL") || lhs.hasSuffix("hf_HG") {
                    if cols.count >= 8, let px = Double(cols[0]), let prev = Double(cols[7]), px > 0, prev > 0 {
                        let pct = (((px / prev) - 1.0) * 10000).rounded() / 100
                        if lhs.hasSuffix("hf_GC") { updates["GC00Y"] = ((px * 100).rounded() / 100, pct) }
                        else if lhs.hasSuffix("hf_SI") { updates["SI00Y"] = ((px * 100).rounded() / 100, pct) }
                        else if lhs.hasSuffix("hf_CL") { updates["CL00Y"] = ((px * 100).rounded() / 100, pct) }
                        else if lhs.hasSuffix("hf_HG") {
                            let scaled = px < 1500 ? ((px * 22.0462) * 10).rounded() / 10 : px
                            updates["HG00Y"] = (scaled, pct)
                        }
                    }
                } else if lhs.hasSuffix("fx_susdcnh"), cols.count >= 4, let px = Double(cols[1]), let prev = Double(cols[3]), px > 0, prev > 0 {
                    let pct = (((px / prev) - 1.0) * 10000).rounded() / 100
                    updates["USDCNH"] = ((px * 10000).rounded() / 10000, pct)
                } else if lhs.hasSuffix("DINIW"), cols.count >= 4, let px = Double(cols[1]), let prev = Double(cols[3]), px > 0, prev > 0 {
                    let pct = (((px / prev) - 1.0) * 10000).rounded() / 100
                    updates["UDI"] = ((px * 100).rounded() / 100, pct)
                }
            }

            guard !updates.isEmpty else { throw URLError(.cannotParseResponse) }
            let ms = Int(Date().timeIntervalSince(t0) * 1000)
            let df = DateFormatter(); df.dateFormat = "HH:mm"
            let nowStr = df.string(from: Date())
            return (ChannelStatus(id: "11_quotes", name: "全球 15 跨资产盘口", ok: true, updated: nowStr, latencyMs: ms, note: "腾讯+新浪零限流直连"), { s in
                for i in s.markets.quotes.indices {
                    let code = s.markets.quotes[i].code
                    if let (px, pct) = updates[code] {
                        s.markets.quotes[i].price = px
                        s.markets.quotes[i].pct = pct
                    } else if code == "HG00Y", s.markets.quotes[i].price < 1500 {
                        s.markets.quotes[i].price = ((s.markets.quotes[i].price * 22.0462) * 10).rounded() / 10
                    }
                }
            })
        } catch {
            return (ChannelStatus(id: "11_quotes", name: "全球 15 跨资产盘口", ok: false, updated: "缓存", latencyMs: Int(Date().timeIntervalSince(t0) * 1000), note: "使用本地快照回填"), nil)
        }
    }

    private nonisolated func fetchAShareBreadth() async -> (ChannelStatus, ((inout V5Snapshot) -> Void)?) {
        let t0 = Date()
        let urlStr = "https://qt.gtimg.cn/q=sh000001,sz399001,sz399006,sh000688"
        do {
            guard let url = URL(string: urlStr) else { throw URLError(.badURL) }
            var req = URLRequest(url: url); req.setValue("https://gu.qq.com/", forHTTPHeaderField: "Referer")
            let (bytes, _) = try await fastSession.data(for: req)
            let txt = String(data: bytes, encoding: .isoLatin1) ?? ""
            let meta: [(key: String, code: String, name: String)] = [
                ("v_sh000001=", "000001", "上证指数"),
                ("v_sz399001=", "399001", "深证成指"),
                ("v_sz399006=", "399006", "创业板指"),
                ("v_sh000688=", "000688", "科创50")
            ]
            var turnover = 0.0
            var idxRows: [BreadthIndexRow] = []
            for line in txt.split(separator: "\n") {
                let s = String(line)
                for m in meta where s.contains(m.key) {
                    let cols = s.split(separator: "~", omittingEmptySubsequences: false)
                    if cols.count > 37, let px = Double(cols[3]), let pct = Double(cols[32]) {
                        idxRows.append(BreadthIndexRow(code: m.code, name: m.name, price: px, pct: pct))
                        if (m.code == "000001" || m.code == "399001"), let amtWan = Double(cols[37]) {
                            turnover += amtWan / 10000.0
                        }
                    }
                }
            }
            guard turnover > 100 || !idxRows.isEmpty else { throw URLError(.cannotParseResponse) }
            let df = DateFormatter(); df.dateFormat = "HH:mm"
            let nowStr = df.string(from: Date())
            let ms = Int(Date().timeIntervalSince(t0) * 1000)
            return (ChannelStatus(id: "12_breadth", name: "A 股成交与指数盘口", ok: true, updated: nowStr, latencyMs: ms, note: "腾讯财经实时成交"), { s in
                if turnover > 100 { s.capital.breadth.turnoverYi = (turnover * 10).rounded() / 10 }
                if !idxRows.isEmpty { s.capital.breadth.indices = idxRows }
                s.capital.breadth.updated = nowStr
            })
        } catch {
            return (ChannelStatus(id: "12_breadth", name: "A 股成交与指数盘口", ok: false, updated: "缓存", latencyMs: Int(Date().timeIntervalSince(t0) * 1000), note: "盘后使用快照"), nil)
        }
    }

    private nonisolated func fetchSectorFlow() async -> (ChannelStatus, ((inout V5Snapshot) -> Void)?) {
        let t0 = Date()
        let uInStr = "https://vip.stock.finance.sina.com.cn/quotes_service/api/json_v2.php/MoneyFlow.ssl_bkzj_bk?page=1&num=10&sort=netamount&asc=0&fenlei=0"
        let uOutStr = "https://vip.stock.finance.sina.com.cn/quotes_service/api/json_v2.php/MoneyFlow.ssl_bkzj_bk?page=1&num=10&sort=netamount&asc=1&fenlei=0"
        do {
            guard let uIn = URL(string: uInStr), let uOut = URL(string: uOutStr) else { throw URLError(.badURL) }
            var rIn = URLRequest(url: uIn); rIn.setValue("https://finance.sina.com.cn/", forHTTPHeaderField: "Referer")
            var rOut = URLRequest(url: uOut); rOut.setValue("https://finance.sina.com.cn/", forHTTPHeaderField: "Referer")
            let reqIn = rIn, reqOut = rOut
            async let bIn = fastSession.data(for: reqIn)
            async let bOut = fastSession.data(for: reqOut)
            let (dIn, _) = try await bIn
            let (dOut, _) = try await bOut

            func parseRows(_ data: Data) -> [SectorFlowRow] {
                guard let arr = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { return [] }
                return arr.compactMap { r in
                    guard let name = r["name"] as? String,
                          let net = Self.numVal(r["netamount"]) else { return nil }
                    let code = (r["category"] as? String) ?? name
                    let pct = ((Self.numVal(r["avg_changeratio"]) ?? 0) * 10000).rounded() / 100
                    let netPct = ((Self.numVal(r["ratioamount"]) ?? 0) * 10000).rounded() / 100
                    return SectorFlowRow(code: code, name: name, pct: pct, netYi: ((net / 1e8) * 100).rounded() / 100, netPct: netPct)
                }
            }
            let inflows = parseRows(dIn), outflows = parseRows(dOut)
            guard !inflows.isEmpty || !outflows.isEmpty else { throw URLError(.cannotParseResponse) }
            let df = DateFormatter(); df.dateFormat = "HH:mm"
            let nowStr = df.string(from: Date())
            let ms = Int(Date().timeIntervalSince(t0) * 1000)
            return (ChannelStatus(id: "13_sector", name: "行业主力资金流向", ok: true, updated: nowStr, latencyMs: ms, note: "新浪实时资金流"), { s in
                if !inflows.isEmpty { s.capital.sectorFlow.inflow = inflows }
                if !outflows.isEmpty { s.capital.sectorFlow.outflow = outflows }
                s.capital.sectorFlow.updated = nowStr
            })
        } catch {
            return (ChannelStatus(id: "13_sector", name: "行业主力资金流向", ok: false, updated: "缓存", latencyMs: Int(Date().timeIntervalSince(t0) * 1000), note: "盘后使用快照"), nil)
        }
    }

    // MARK: - Series & Brief Helpers

    func asset(for id: String) -> AssetDestination? { Self.catalog.first { $0.id == id } }

    func assetId(forQuoteCode code: String) -> String? {
        switch code {
        case "GC00Y":  return "gold"
        case "SI00Y":  return "silver"
        case "CL00Y":  return "oil"
        case "HG00Y":  return "copper"
        case "UDI":    return "dxy"
        case "USDCNH": return "usdcnh"
        case "NDX":    return "nasdaq"
        case "SPX":    return "usINX"
        case "DJIA":   return "usDJI"
        case "HSI":    return "hkHSI"
        case "000300": return "hs300"
        default:       return nil
        }
    }

    func ohlcv(for id: String) -> [OHLCVBar] {
        data?.ohlcv?[id] ?? []
    }

    func signal(for id: String) -> QuantSignalRow? {
        data?.quant?.signals.first { $0.id == id }
    }

    func series(for id: String) -> [TimePoint] {
        guard let d = data else { return [] }
        if let extra = d.markets.extraSeries?[id]?.series, !extra.isEmpty {
            return extra
        }
        switch id {
        case "gold":            return d.markets.gold.series
        case "silver":          return d.markets.silver.series
        case "oil":             return d.markets.oil.series
        case "copper":          return d.markets.copper.series
        case "goldSilverRatio": return d.markets.goldSilverRatio.series
        case "copperGoldRatio": return d.markets.copperGoldRatio.series
        case "hs300Erp":        return d.cnMacro.hs300Erp?.series ?? []
        case "usCnSpread":      return d.cnMacro.usCnSpread?.series ?? []
        case "dxy":             return d.markets.dxy.series
        case "usdcnh":          return d.markets.usdcnh.series
        case "jpy":             return d.markets.jpy.series
        case "hyg":             return d.markets.hyg.series
        case "tlt":             return d.markets.tlt.series
        case "vix":             return d.markets.vix.series
        case "nasdaq":          return d.markets.nasdaq.series
        case "btc":             return d.markets.btc.series
        case "hs300":           return d.markets.hs300.series
        case "copperLme":       return d.markets.copperLme.series
        case "copperShfe":      return d.markets.copperShfe.series
        case "goldReserve":     return d.markets.goldReserve.goldUsd
        case "margin":          return d.capital.margin.financing
        case "marginNet":       return d.capital.margin.net
        case "marginRatio":     return d.capital.margin.ratio
        case "netLiq":          return d.netLiquidity.net
        case "realYield":       return d.usMacro.realYield.series
        case "us10":            return d.usMacro.us10.series
        case "us2":             return d.usMacro.us2.series
        case "usSpread":        return d.usMacro.usSpread.series
        case "breakeven":       return d.usMacro.breakeven.series
        case "debt":            return d.usMacro.debt.series
        case "interest":        return d.usMacro.interest.series
        case "bondCn10":        return d.cnMacro.bondCn10.series
        case "bondSpread":      return d.cnMacro.bondSpread.series
        case "m1":              return d.cnMacro.m1yoy
        case "m2":              return d.cnMacro.m2yoy
        case "rrr":             return d.cnMacro.rrr
        case "fed":             return d.fed.series
        case "gli":             return d.liquidityV2.gli.series
        case "cli":             return d.liquidityV2.cli.series
        default:                return []
        }
    }

    func buildDailyBrief() -> DailyBriefModel? {
        guard let d = data else { return nil }
        let g = d.liquidityV2.gli, c = d.liquidityV2.cli, fg = d.fearGreed, nl = d.netLiquidity
        let erp = d.cnMacro.hs300Erp?.series.last?.value
        let usCn = d.cnMacro.usCnSpread?.series.last?.value
        let tag = (g.score < 35 && c.score >= 50) ? "外紧内宽 · 结构分化"
            : ((g.score >= 55 && c.score >= 55) ? "全球共振宽松" : "宏观震荡均衡")
        let headline = "GLI v2 报 \(Fmt.num(g.score, digits: 1))（\(g.regime)），CLI v2 报 \(Fmt.num(c.score, digits: 1))（\(c.regime)）"
        let lows = d.eva.items.filter { $0.pe > 0 }.sorted { $0.pePct < $1.pePct }.prefix(3)
            .map { "\($0.name)(PE分位 \(Fmt.num($0.pePct, digits: 1))%, 息 \(Fmt.num($0.div, digits: 2))%)" }.joined(separator: "、")
        let bullets: [String] = [
            "v2 流动性双指数：GLI \(Fmt.num(g.score, digits: 1))（13因子覆盖 \(Fmt.num(g.coverage, digits: 0))%），CLI \(Fmt.num(c.score, digits: 1))（8因子覆盖 \(Fmt.num(c.coverage, digits: 0))%），市场恐贪 \(Fmt.num(fg.score, digits: 1))（\(fg.label)）。",
            "华尔街美元净流动性：$\(Fmt.num(nl.latest, digits: 2))T（Fed $\(Fmt.num(nl.latestFed, digits: 2))T − TGA $\(Fmt.num(nl.latestTga, digits: 2))T − RRP $\(Fmt.num(nl.latestRrp, digits: 3))T），10Y TIPS \(Fmt.num(d.usMacro.realYield.series.last?.value, digits: 2))%。",
            "股债性价比与中美利差：沪深300 ERP 报 \(Fmt.num(erp, digits: 2))%（权益相对国债超额收益），中美 10Y 利差 \(Fmt.num(usCn, digits: 2))%。",
            "国内资金与筹码：两融余额 \(Fmt.num(d.capital.margin.financing.last?.value, digits: 0)) 亿，港股通南向近 20 日 \(Fmt.signed(d.capital.southbound.sum20Yi, digits: 1, suffix: "亿"))，5,588 股筹码集中率 \(Fmt.num(d.capital.chips.ratio, digits: 1))%。",
            "大宗与外汇：黄金 $\(Fmt.num(d.markets.gold.series.last?.value, digits: 1))，白银 $\(Fmt.num(d.markets.silver.series.last?.value, digits: 2))（金银比 \(Fmt.num(d.markets.goldSilverRatio.series.last?.value, digits: 1))），WTI 原油 $\(Fmt.num(d.markets.oil.series.last?.value, digits: 2))，DXY \(Fmt.num(d.markets.dxy.series.last?.value, digits: 2))，CNH \(Fmt.num(d.markets.usdcnh.series.last?.value, digits: 4))。",
            "估值洼地前三席：\(lows)。"
        ]
        let share = "【流动性雷达 v5.5 · 机构晨报】\(d.generatedAt)\n\(tag) — \(headline)\n\n" + bullets.enumerated().map { "\($0.offset + 1). \($0.element)" }.joined(separator: "\n")
        return DailyBriefModel(generatedDate: d.generatedAt, regimeTag: tag, headline: headline, executiveSummary: "基于 v2-Institutional 四维模型与 30 项跨资产通道合成。", bullets: bullets, shareText: share)
    }
}
