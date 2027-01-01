import Foundation
import SwiftUI
import UserNotifications

@MainActor
final class MarketOverlayStore: ObservableObject {
    @Published var toastMessage: String? = nil
    @Published var activeAlertBanner: AlertTriggerRecord? = nil
}

@MainActor
final class MarketNewsStore: ObservableObject {
    @Published var newsItems: [NewsWireItem] = []
    @Published var isLoadingNews: Bool = false
    @Published var newsError: String? = nil
}

@MainActor
final class MarketAlertStatusStore: ObservableObject {
    @Published var lastAlertCheckAt: Date? = nil
    @Published var notificationDiagnosis: String = "正在读取系统通知设置"
    @Published var alertDeliveryStatus: String = ""
}

@MainActor
final class MarketStore: ObservableObject {
    @Published var data: V5Snapshot?
    @Published var isSyncing: Bool = false
    @Published var lastSyncText: String = "本地极速快照"
    @Published var channels: [ChannelStatus] = []
    @Published var watchlistIds: [String] = []
    var watchedKeys = Set<String>()
    private(set) var watchCounts: [String: Int] = [:]
    private(set) var watchMetadataRevision = 0
    @Published var universalWatchlist: [UniversalWatchItem] = [] {
        didSet {
            // Moving an item changes row order only. Do not requery quotes or the offline database.
            guard oldValue.count != universalWatchlist.count || Set(oldValue) != Set(universalWatchlist) else { return }
            watchedKeys = Set(universalWatchlist.map { $0.id.lowercased() })
            watchCounts = universalWatchlist.reduce(into: [String: Int]()) { $0[$1.kind.shortLabel, default: 0] += 1 }
            watchMetadataRevision &+= 1
        }
    }
    @Published var alerts: [PriceAlert] = []
    @Published var notificationsAuthorized: Bool = false
    @Published var alertAuthStatus: UNAuthorizationStatus = .notDetermined
    @Published var alertHistory: [AlertTriggerRecord] = []
    @Published var alertPrefs: AlertPushPreferences = AlertPushPreferences()

    // 细粒度高频子状态容器：Toast / 顶部预警横幅 / 7×24 快讯 / 每分钟预警诊断与主行情解耦，杜绝全 App 6 Tab 无效重绘
    let overlayStore = MarketOverlayStore()
    let newsStore = MarketNewsStore()
    let alertStatusStore = MarketAlertStatusStore()

    var toastMessage: String? {
        get { overlayStore.toastMessage }
        set { overlayStore.toastMessage = newValue }
    }
    var activeAlertBanner: AlertTriggerRecord? {
        get { overlayStore.activeAlertBanner }
        set { overlayStore.activeAlertBanner = newValue }
    }
    var newsItems: [NewsWireItem] {
        get { newsStore.newsItems }
        set { newsStore.newsItems = newValue }
    }
    var isLoadingNews: Bool {
        get { newsStore.isLoadingNews }
        set { newsStore.isLoadingNews = newValue }
    }
    var newsError: String? {
        get { newsStore.newsError }
        set { newsStore.newsError = newValue }
    }
    var lastAlertCheckAt: Date? {
        get { alertStatusStore.lastAlertCheckAt }
        set { alertStatusStore.lastAlertCheckAt = newValue }
    }
    var notificationDiagnosis: String {
        get { alertStatusStore.notificationDiagnosis }
        set {
            if alertStatusStore.notificationDiagnosis != newValue {
                alertStatusStore.notificationDiagnosis = newValue
            }
        }
    }
    var alertDeliveryStatus: String {
        get { alertStatusStore.alertDeliveryStatus }
        set {
            if alertStatusStore.alertDeliveryStatus != newValue {
                alertStatusStore.alertDeliveryStatus = newValue
            }
        }
    }

    @Published var liveQuoteMap: [String: LiveQuotePatch] = [:]
    @Published var triggeredAlertCount: Int = 0
    var alertDBPriceCache: [String: (price: Double, pct: Double)] = [:]
    var alertQuantCache: [String: Double] = [:]
    var alertRsiCache: [String: Double] = [:]
    var latestMarketBreadthMA20: Double? = nil
    var alertWatchdogTask: Task<Void, Never>? = nil
    var alertBannerTask: Task<Void, Never>? = nil
    var lastAlertQuoteRefreshAt: Date? = nil
    var deliveringAlerts = false
    var latestTestID = ""
    var repeatScan = false
    var lastLocalHit: [String: Double] = [:]
    var lastHookHit = UserDefaults.standard.dictionary(forKey: "gc.hook.hits") as? [String: Double] ?? [:] {
        didSet { UserDefaults.standard.set(lastHookHit, forKey: "gc.hook.hits") }
    }
    var quantDates: [String: String] = [:]
    var breadthStamp = ""
    var rsiDates: [String: String] = [:]
    var cacheGeneration = 0
    let alertHistoryKey = "lr.v12.alertHistory"
    let alertPrefsKey = "lr.v13.alertPrefs"

    var hasEnabledAlerts: Bool {
        alerts.contains(where: \.enabled)
    }

    nonisolated static let catalogById: [String: AssetDestination] = Dictionary(
        catalog.map { ($0.id, $0) },
        uniquingKeysWith: { first, _ in first }
    )

    let watchlistKey = "lr.v5.watchlist.ids"
    let universalWatchlistKey = "lr.v11.universal.watchlist"
    let alertsKey = "lr.v5.price.alerts"
    private let lastSyncEpochKey = "lr.v8.lastSyncEpoch"
    private let lastMergedBuildKey = "lr.v14.checkedMarketBuild"
    private let syncPolicyKey = "lr.v5.syncPolicy"
    private let deliveredAlertsKey = "lr.v11.deliveredAlerts"
    private var initialLoadTask: Task<Void, Never>? = nil
    private var toastTask: Task<Void, Never>? = nil
    var lastNewsFetchAt: Date? = nil

    /// 5 秒极速超时：绝不因慢源拖慢 App 刷新体验
    let fastSession: URLSession = {
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 5.0
        cfg.timeoutIntervalForResource = 8.0
        cfg.httpAdditionalHeaders = [
            "User-Agent": "Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15"
        ]
        return URLSession(configuration: cfg)
    }()

    /// 云端快照专用会话（~3MB baseline.json 在蜂窝网络下留足下载时间）
    let cloudSnapshotSession: URLSession = {
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 12.0
        cfg.timeoutIntervalForResource = 25.0
        cfg.httpAdditionalHeaders = [
            "User-Agent": "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/132.0.0.0 Safari/537.36"
        ]
        return URLSession(configuration: cfg)
    }()

    /// 全量 61 项宏观 / A股宽基(含北证50/中证A500/科创100/国证2000) / A股10大行业主题 / 全球大宗外汇 / 利差 / ERP 注册表
    nonisolated static let catalog: [AssetDestination] = [
        AssetDestination(id: "gold", title: "COMEX 黄金", subtitle: "国际黄金主力期货 (美元/盎司 · 含K线)", unit: "$", digits: 1, accentHex: "gold", summary: "兼具避险、抗滞胀与去美元化央行购金三重逻辑；央行连增期间回调往往具备强劲底仓承接。", refLine: nil, refLabel: nil),
        AssetDestination(id: "silver", title: "COMEX 白银", subtitle: "贵金属与光伏工业双属性 (美元/盎司 · 含K线)", unit: "$", digits: 2, accentHex: "silver", summary: "弹性高于黄金，在贵金属主升浪后半段及工业复苏周期往往出现补涨行情。", refLine: nil, refLabel: nil),
        AssetDestination(id: "oil", title: "WTI 原油", subtitle: "全球通胀与地缘能源基准 (美元/桶 · 含K线)", unit: "$", digits: 2, accentHex: "orange", summary: "油价直接牵动美债通胀预期（Breakeven）与美联储降息空间。", refLine: nil, refLabel: nil),
        AssetDestination(id: "brent", title: "布伦特原油", subtitle: "全球海运原油贸易基准 (美元/桶 · 含K线)", unit: "$", digits: 2, accentHex: "orange", summary: "相比 WTI 更敏感地反映中东地缘风险与欧亚原油现货供需。", refLine: nil, refLabel: nil),
        AssetDestination(id: "natgas", title: "天然气 NG", subtitle: "北美/全球能源期货 (美元/MMBtu · 含K线)", unit: "$", digits: 3, accentHex: "teal", summary: "兼具季节性供暖波动与 AI 数据中心燃气发电增量需求。", refLine: nil, refLabel: nil),
        AssetDestination(id: "copper", title: "COMEX 铜价", subtitle: "铜博士 · 全球制造业与 AI 电网 (美元/吨 · 含K线)", unit: "$/t", digits: 0, accentHex: "orange", summary: "对全球补库周期、新能源电网与算力基建需求极度敏感。", refLine: nil, refLabel: nil),
        // A股宽基指数（13只 · 全量日K）
        AssetDestination(id: "sh000001", title: "上证指数", subtitle: "A股宽基 · 沪市综合大盘晴雨表 (含OHLCV日K线)", unit: "", digits: 1, accentHex: "upRed", summary: "A 股最具代表性的综合大盘晴雨表，银行/能源/央国企权重较高。", refLine: nil, refLabel: nil),
        AssetDestination(id: "hs300", title: "沪深 300 指数", subtitle: "A股宽基 · 核心大盘蓝筹基准 (含OHLCV日K线)", unit: "", digits: 1, accentHex: "upRed", summary: "反映国内核心资产盈利周期与公募/宽基 ETF 配置流向。", refLine: nil, refLabel: nil),
        AssetDestination(id: "sh000510", title: "中证 A500", subtitle: "A股宽基 · 新一代全行业核心龙头标杆 (含OHLCV日K线)", unit: "", digits: 1, accentHex: "upRed", summary: "按行业均衡覆盖各细分领域龙头，新质生产力权重高于沪深 300。", refLine: nil, refLabel: nil),
        AssetDestination(id: "sh000016", title: "上证 50", subtitle: "A股宽基 · 沪市超大盘蓝筹核心 (含OHLCV日K线)", unit: "", digits: 1, accentHex: "accent", summary: "超大盘金融、消费与央国企龙头代表，低估高息属性突出。", refLine: nil, refLabel: nil),
        AssetDestination(id: "sz399001", title: "深证成指", subtitle: "A股宽基 · 深市核心500制造与科技 (含OHLCV日K线)", unit: "", digits: 1, accentHex: "teal", summary: "制造业、消费电子与新能源占比高，对国内景气复苏敏感。", refLine: nil, refLabel: nil),
        AssetDestination(id: "sz399006", title: "创业板指", subtitle: "A股宽基 · 新能源与医药成长龙头 (含OHLCV日K线)", unit: "", digits: 1, accentHex: "purple", summary: "A 股高景气成长与景气度风向标，对流动性与风险偏好弹性极强。", refLine: nil, refLabel: nil),
        AssetDestination(id: "sh000688", title: "科创 50", subtitle: "A股宽基 · 硬科技半导体与AI自主可控 (含OHLCV日K线)", unit: "", digits: 1, accentHex: "blue", summary: "聚焦国内硬科技与半导体周期，高弹性自主可控核心宽基。", refLine: nil, refLabel: nil),
        AssetDestination(id: "sh000698", title: "科创 100", subtitle: "A股宽基 · 科创板中小盘高弹性成长 (含OHLCV日K线)", unit: "", digits: 1, accentHex: "blue", summary: "覆盖科创板中等市值硬科技与创新药先锋，贝塔弹性高于科创 50。", refLine: nil, refLabel: nil),
        AssetDestination(id: "bj899050", title: "北证 50", subtitle: "A股宽基 · 北交所专精特新核心指数 (含OHLCV日K线)", unit: "", digits: 1, accentHex: "orange", summary: "北交所 50 只流动性最佳的专精特新龙头，30%涨跌幅机制下对市场成交额与小微盘流动性极度敏感。", refLine: nil, refLabel: nil),
        AssetDestination(id: "sh000905", title: "中证 500", subtitle: "A股宽基 · 中盘成长与高端制造代表 (含OHLCV日K线)", unit: "", digits: 1, accentHex: "teal", summary: "覆盖细分制造与中盘科技制造龙头，均衡配置中坚力量。", refLine: nil, refLabel: nil),
        AssetDestination(id: "sh000852", title: "中证 1000", subtitle: "A股宽基 · 小盘成长与专精特新风向 (含OHLCV日K线)", unit: "", digits: 1, accentHex: "orange", summary: "对两融活跃度与国内流动性边际改善最为敏感的小盘弹性宽基。", refLine: nil, refLabel: nil),
        AssetDestination(id: "sz399303", title: "国证 2000", subtitle: "A股宽基 · 小微盘风险偏好温度计 (含OHLCV日K线)", unit: "", digits: 1, accentHex: "orange", summary: "A 股小微盘情绪与游资/量化流动性最敏锐的先行指标。", refLine: nil, refLabel: nil),
        AssetDestination(id: "sh000922", title: "中证红利", subtitle: "策略红利 · 高股息现金流防御核心 (含OHLCV日K线)", unit: "", digits: 1, accentHex: "downGreen", summary: "低利率时代险资与稳健配置盘的压舱石，受中债 10Y 收益率下行驱动最为直接。", refLine: nil, refLabel: nil),
        // A股行业主题指数（10只 · 全量日K）
        AssetDestination(id: "sh000993", title: "全指信息", subtitle: "行业指数 · 半导体/软件/AI信息技术 (含OHLCV日K线)", unit: "", digits: 1, accentHex: "blue", summary: "覆盖全市场软硬件硬科技与半导体周期，受美债实际利率与 AI 资本开支共振影响。", refLine: nil, refLabel: nil),
        AssetDestination(id: "sz399417", title: "新能源车", subtitle: "行业指数 · 动力电池与智能电动车链 (含OHLCV日K线)", unit: "", digits: 1, accentHex: "teal", summary: "涵盖锂电材料、动力电池与整车龙头，受产能周期与全球电动车渗透率驱动。", refLine: nil, refLabel: nil),
        AssetDestination(id: "sz399967", title: "中证军工", subtitle: "行业指数 · 国防航空航天与装备制造 (含OHLCV日K线)", unit: "", digits: 1, accentHex: "purple", summary: "高弹性主题成长赛道，受国防预算、地缘事件与市场风险偏好主导。", refLine: nil, refLabel: nil),
        AssetDestination(id: "sz399997", title: "中证白酒", subtitle: "行业指数 · 高ROE内需消费标杆 (含OHLCV日K线)", unit: "", digits: 1, accentHex: "upRed", summary: "极高 ROE 与强现金流商业模式，受国内社零消费、CPI 通胀预期与外资流向影响最大。", refLine: nil, refLabel: nil),
        AssetDestination(id: "sh000932", title: "主要消费", subtitle: "行业指数 · 必选消费食品饮料农牧 (含OHLCV日K线)", unit: "", digits: 1, accentHex: "upRed", summary: "内需刚性消费龙头组合，盈利周期与居民消费复苏高度同步。", refLine: nil, refLabel: nil),
        AssetDestination(id: "sz399989", title: "中证医疗", subtitle: "行业指数 · 医疗器械与CXO创新服务 (含OHLCV日K线)", unit: "", digits: 1, accentHex: "teal", summary: "受全球生物医药投融资利率（美债 TIPS）与国内集采政策周期双重影响。", refLine: nil, refLabel: nil),
        AssetDestination(id: "sh000991", title: "全指医药", subtitle: "行业指数 · 医药卫生与创新药全覆盖 (含OHLCV日K线)", unit: "", digits: 1, accentHex: "teal", summary: "老龄化刚需与创新药出海双逻辑，对无风险利率与医保政策高度敏感。", refLine: nil, refLabel: nil),
        AssetDestination(id: "sz399975", title: "证券公司", subtitle: "行业指数 · 牛市旗手/高贝塔金融 (含OHLCV日K线)", unit: "", digits: 1, accentHex: "upRed", summary: "最纯正的股市流动性放大器，受两市日成交额与两融余额变化影响最大！", refLine: nil, refLabel: nil),
        AssetDestination(id: "sz399986", title: "中证银行", subtitle: "行业指数 · 低PB高股息大盘防御底座 (含OHLCV日K线)", unit: "", digits: 1, accentHex: "downGreen", summary: "受中债 10Y 收益率、净息差与高股息类债重估驱动，熊市抗跌属性极强。", refLine: nil, refLabel: nil),
        AssetDestination(id: "sh000819", title: "有色金属", subtitle: "行业指数 · 铜金铝稀土顺周期资源 (含OHLCV日K线)", unit: "", digits: 1, accentHex: "orange", summary: "强顺周期资源板块，受美元指数 DXY、全球制造业补库与铜金价格直接定价。", refLine: nil, refLabel: nil),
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
        loadUserPreferences()
        initialLoadTask = Task { [weak self] in
            await self?.loadInitialAsync()
        }
        Task { await self.reloadArchive() }
        refreshNotificationAuthorizationStatus()
    }

    private var cacheURL: URL? {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent("LiquidityRadarV8", isDirectory: true)
            .appendingPathComponent("live_v80.json")
    }

    private func loadInitialAsync(forceBundled: Bool = false) async {
        let bundleURL = Bundle.main.url(forResource: "baseline", withExtension: "json")
        let cachedURL = forceBundled ? nil : cacheURL
        let currentBuild = (Bundle.main.infoDictionary?["CFBundleVersion"] as? String) ?? ""
        let lastMergedBuild = UserDefaults.standard.string(forKey: lastMergedBuildKey) ?? ""
        let skipBundledIfCachedValid = !forceBundled && !currentBuild.isEmpty && lastMergedBuild == currentBuild

        let loaded: (snapshot: V5Snapshot?, didMergeBundle: Bool) = await Task.detached(priority: .userInitiated) {
            let cached = cachedURL.flatMap { try? Data(contentsOf: $0) }
                .flatMap { try? JSONDecoder().decode(V5Snapshot.self, from: $0) }

            if var c = cached, skipBundledIfCachedValid {
                MarketPriceGuard.repair(&c, against: nil)
                Self.sanitizeAndMergeEva(&c.eva, fallback: nil)
                _ = ValuationDCAEngine.analyzeAll(eva: c.eva, snapshot: c)
                return (c, false)
            }

            let bundled = bundleURL.flatMap { try? Data(contentsOf: $0) }
                .flatMap { try? JSONDecoder().decode(V5Snapshot.self, from: $0) }

            var resolved: V5Snapshot? = nil
            var merged = false
            if var c = cached, let b = bundled {
                if c.version == b.version && c.generatedAt >= b.generatedAt {
                    Self.sanitizeAndMergeEva(&c.eva, fallback: b.eva)
                    Self.mergeEtfPack(&c.capital.etf, incoming: b.capital.etf)
                    resolved = c
                    merged = true
                } else {
                    var cleanB = b
                    Self.sanitizeAndMergeEva(&cleanB.eva, fallback: nil)
                    resolved = cleanB
                    merged = true
                }
            } else if var single = cached ?? bundled {
                Self.sanitizeAndMergeEva(&single.eva, fallback: nil)
                resolved = single
                merged = (bundled != nil)
            }

            if var snap = resolved {
                MarketPriceGuard.repair(&snap, against: bundled)
                resolved = snap
                _ = ValuationDCAEngine.analyzeAll(eva: snap.eva, snapshot: snap)
            }
            return (resolved, merged)
        }.value

        if let snap = loaded.snapshot {
            data = snap
            if loaded.didMergeBundle && !currentBuild.isEmpty {
                UserDefaults.standard.set(currentBuild, forKey: lastMergedBuildKey)
                persistCache()
            }
            if UserDefaults.standard.double(forKey: lastSyncEpochKey) == 0 {
                UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: lastSyncEpochKey)
            }
            lastSyncText = "快照 " + String(snap.generatedAt.suffix(11))
            recomputeTriggeredAlertCount()
        }
    }

    func resetCacheToBundled() {
        if let url = cacheURL { try? FileManager.default.removeItem(at: url) }
        UserDefaults.standard.removeObject(forKey: lastMergedBuildKey)
        UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: lastSyncEpochKey)
        initialLoadTask = Task { [weak self] in
            await self?.loadInitialAsync(forceBundled: true)
            self?.showToast("已恢复内置完整基线快照")
        }
    }

    private func persistCache() {
        guard let payload = data, let url = cacheURL else { return }
        // GC-028: Offload multi-MB JSON encoding and atomic disk write off @MainActor
        Task.detached(priority: .utility) {
            let dir = url.deletingLastPathComponent()
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            if let encoded = try? JSONEncoder().encode(payload) {
                try? encoded.write(to: url, options: .atomic)
            }
        }
    }

    func showToast(_ message: String) {
        toastTask?.cancel()
        toastMessage = message
        toastTask = Task {
            try? await Task.sleep(nanoseconds: 2_300_000_000)
            guard !Task.isCancelled else { return }
            self.toastMessage = nil
        }
    }

    // MARK: - 0ms 冷启动秒开 + 智能静默同步

    func maybeSilentRefreshOnLaunch() async {
        // 首屏先异步秒拉 7×24 快讯，不阻塞主 UI
        Task { await self.refreshNewsWire(force: false) }
        let policyRaw = UserDefaults.standard.string(forKey: syncPolicyKey) ?? SyncPolicy.smart15m.rawValue
        let policy = SyncPolicy(rawValue: policyRaw) ?? .smart15m
        guard let interval = policy.intervalSeconds else { return }
        let lastEpoch = UserDefaults.standard.double(forKey: lastSyncEpochKey)
        if Date().timeIntervalSince1970 - lastEpoch < interval {
            return
        }
        await refreshAll(silent: true)
    }

    /// 27 路全维度并发刷新：全量聚合与衍生指标演算均在后台线程完成，最后仅在主线程一次性发布 data，杜绝刷新期主线程掉帧
    private(set) var boards: [Int: AShareBoard] = [:]
    private var runningRefresh: Task<Void, Never>?
    private var runningSilent = false
    weak var databaseUpdater: AppUpdateManager?
    let revisions = MarketRevisions()
    var dataRevision: Int { revisions.value }
    @Published private(set) var archive = MarketArchive()
    @Published private(set) var coverageMessage = ""
    private var archiveGeneration = 0

    func reloadArchive() async {
        archiveGeneration += 1
        let generation = archiveGeneration
        let loaded = await AShareArchive.shared.load()
        let savedBoards = await AShareArchive.shared.boardSnapshot()
        guard generation == archiveGeneration else { return }
        boards.merge(savedBoards) { old, saved in old.fetchedAt >= saved.fetchedAt ? old : saved }
        if !loaded.windows.isEmpty {
            var restored = liveQuoteMap
            var changed = false
            for (key, value) in loaded.quotes where (restored[key]?.updatedAt ?? .distantPast) < value.updatedAt {
                restored[key] = value
                changed = true
            }
            if changed { liveQuoteMap = restored }
            archive = loaded
        } else {
            coverageMessage = "扩展库暂不可用，保留原有数据"
        }
        await hydrateAlertDBCache()
        revisions.value &+= 1
    }

    func refreshAll(silent: Bool = false) async {
        if let task = runningRefresh {
            let needsFull = runningSilent && !silent
            await task.value
            if needsFull { await refreshAll(silent: false) }
            return
        }
        runningSilent = silent
        let operation = Task { @MainActor in
            await self.performRefresh(silent: silent)
            self.runningRefresh = nil
        }
        runningRefresh = operation
        await operation.value
    }

    private func refreshUniverse(manual: Bool) async {
        guard manual else { await refreshLiveUniverseQuotes(); return }
        let targets = await Task.detached(priority: .utility) {
            let db = UniverseDB.shared
            let stocks = db.queryCNStocks(query: "", preset: .hotAmount, sort: .amountDesc, limit: Int(Int32.max))
            let funds = db.queryCNFunds(query: "", limit: Int(Int32.max))
            let global = db.queryUniverseAssets(market: "ALL")
            let shares = Set(stocks.map(\.symbol))
            let fundIDs = funds.map(\.symbol)
            var requests = stocks.map { ($0.symbol, "CN") }
            requests += fundIDs.map { ($0, "ETF") }
            requests += global.map { ($0.symbol, $0.market) }
            return (shares, fundIDs, requests)
        }.value
        let shares = targets.0
        // Send visible holdings, enabled alerts and watchlist first, even on a slow connection.
        var requests = PortfolioLedgerStore.shared.positions.map { ($0.symbol, $0.market) }
        requests += universalWatchlist.map { ($0.key, $0.market) }
        requests += alerts.filter(\.enabled).map { ($0.symbol.isEmpty ? $0.assetId : $0.symbol, $0.market) }
        requests += targets.2
        let results = await requestBatchQuotes(symbols: requests, force: true, evaluateAlerts: false)
        let windows = archive.windows
        let accepted = await Task.detached(priority: .utility) {
            results.filter { key, value in
                shares.contains(key) && value.shanghaiDay >= (windows[key]?.day ?? "")
            }
        }.value
        let loaded = await AShareArchive.shared.load(saving: accepted)
        if !loaded.windows.isEmpty { archive = loaded }
        let count = accepted.count
        coverageMessage = "本次 A 股回包 \(count)/\(shares.count) · 基金 \(targets.1.filter { results[$0] != nil }.count)/\(targets.1.count)"
        if count < shares.count { coverageMessage += " · 缺失项保留缓存" }
        if loaded.failed { coverageMessage += " · 本地存储失败" }
    }

    private func performRefresh(silent: Bool) async {
        await initialLoadTask?.value
        if !silent { isSyncing = true; coverageMessage = "正在检查离线库并请求全市场行情…" }
        defer {
            if isSyncing { isSyncing = false }
            revisions.value &+= 1
        }
        async let boardTask = refreshBoardsIfNeeded(!silent)
        async let newsTask: Void = refreshNewsWire(force: true)
        async let databaseTask: Void = refreshDatabaseIfRequested(!silent)
        async let quoteTask: Void = refreshUniverse(manual: !silent)
        let (statuses, finalSnapshot) = await runChannelRefreshPipeline(base: data, forceCloudSync: !silent)
        _ = await (newsTask, quoteTask, databaseTask)
        if let incoming = await boardTask {
            boards = await AShareArchive.shared.boardSnapshot(incoming)
            coverageMessage += " · 榜单 \(incoming.values.filter(\.received).count)/15"
        }
        channels = statuses
        let okCount = statuses.filter(\.ok).count
        if okCount > 0, let updated = finalSnapshot {
            data = updated
            lastSyncText = "检查 \(FastDateFmt.hm()) · 通道 \(okCount)/\(statuses.count)"
            UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: lastSyncEpochKey)
            persistCache()
        } else {
            lastSyncText = "通道未更新 · 保留缓存"
        }
        recomputeTriggeredAlertCount()
        await deliverTriggeredAlertNotifications()
        if !silent { showToast("通道 \(okCount)/\(statuses.count) · \(coverageMessage)") }
    }

    func requestBoard(_ index: Int) async -> AShareBoard {
        let fresh = await AShareBoard.fetch(index)
        let saved = await AShareArchive.shared.boardSnapshot([index: fresh])
        let resolved = saved[index] ?? fresh
        if resolved.received { boards[index] = resolved }
        return resolved
    }

    private func refreshBoardsIfNeeded(_ enabled: Bool) async -> [Int: AShareBoard]? {
        if enabled { return await AShareBoard.refresh() }
        return nil
    }

    private func refreshDatabaseIfRequested(_ enabled: Bool) async {
        if enabled { await databaseUpdater?.checkOfflineDBManifestAndSilentUpdate() }
    }

    private nonisolated func runChannelRefreshPipeline(base: V5Snapshot?, forceCloudSync: Bool = false) async -> ([ChannelStatus], V5Snapshot?) {
        var statuses: [ChannelStatus] = []
        var workingCopy = base

        await withTaskGroup(of: (ChannelStatus, ((inout V5Snapshot) -> Void)?).self) { group in
            group.addTask { await self.fetchMargin() }
            group.addTask { await self.fetchSouthbound() }
            group.addTask { await self.fetchEva() }
            group.addTask { await self.fetchSinaFuture(sort: "04_gold", name: "COMEX 黄金", symbol: "GC", key: "gold") }
            group.addTask { await self.fetchSinaFuture(sort: "05_silver", name: "COMEX 白银", symbol: "SI", key: "silver") }
            group.addTask { await self.fetchSinaFuture(sort: "06_oil", name: "WTI 原油", symbol: "CL", key: "oil") }
            group.addTask { await self.fetchSinaFuture(sort: "07_copper", name: "COMEX 铜价", symbol: "HG", key: "copper") }
            group.addTask { await self.fetchSinaFuture(sort: "07b_brent", name: "布伦特原油", symbol: "OIL", key: "brent") }
            group.addTask { await self.fetchSinaFuture(sort: "07c_natgas", name: "天然气 NG", symbol: "NG", key: "natgas") }
            group.addTask { await self.fetchSinaFx(sort: "08_dxy", name: "美元指数 DXY", symbol: "DINIW", key: "dxy") }
            group.addTask { await self.fetchSinaFx(sort: "09_cnh", name: "离岸人民币 CNH", symbol: "fx_susdcnh", key: "usdcnh") }
            group.addTask { await self.fetchSinaFx(sort: "10_jpy", name: "美元/日元 JPY", symbol: "fx_susdjpy", key: "jpy") }
            group.addTask { await self.fetchSinaFx(sort: "10b_eur", name: "欧元/美元 EUR", symbol: "fx_seurusd", key: "eurusd") }
            group.addTask { await self.fetchSinaFx(sort: "10c_gbp", name: "英镑/美元 GBP", symbol: "fx_sgbpusd", key: "gbpusd") }
            group.addTask { await self.fetchSinaFx(sort: "10d_aud", name: "澳元/美元 AUD", symbol: "fx_saudusd", key: "audusd") }
            group.addTask { await self.fetchTencentHs300AndIndices(previous: base?.ohlcv ?? [:]) }
            group.addTask { await self.fetchGlobalQuotes() }
            group.addTask { await self.fetchAShareBreadth() }
            group.addTask { await self.fetchTitanSectorAndStockFlow() }
            group.addTask { await self.fetchChinaBondsAndUSRates() }
            group.addTask { await self.fetchChinaMacroSuite() }
            group.addTask { await self.fetchLiveBTC() }
            group.addTask { await self.fetchLiveVIX() }
            group.addTask { await self.fetchUSTreasuryTIPS() }
            group.addTask { await self.fetchUSNationalDebt() }
            group.addTask { await self.fetchChinaRealEconomySuite() }
            group.addTask { await self.fetchCloudBaselineSync(force: forceCloudSync) }

            for await (st, mutator) in group {
                statuses.append(st)
                if let mutator = mutator, var copy = workingCopy {
                    mutator(&copy)
                    workingCopy = copy
                }
            }
        }

        statuses.sort { $0.id < $1.id }
        let okCount = statuses.filter(\.ok).count
        guard okCount > 0, var copy = workingCopy else {
            return (statuses, workingCopy)
        }

        MarketPriceGuard.repair(&copy, against: base)
        // generatedAt 仅表示快照的源时间。拉取时间单独存储。

        // 端侧实时重算衍生指标（金银比、铜金比、中美利差、沪深300 ERP）
        copy.markets.goldSilverRatio.series = Self.ratioSeries(copy.markets.gold.series, copy.markets.silver.series)
        copy.markets.copperGoldRatio.series = Self.ratioSeries(copy.markets.copper.series, copy.markets.gold.series)
        copy.markets.goldSilverRatio.updated = copy.markets.goldSilverRatio.series.last?.dateStr ?? ""
        copy.markets.copperGoldRatio.updated = copy.markets.copperGoldRatio.series.last?.dateStr ?? ""
        let spread = Self.spreadSeries(copy.cnMacro.bondCn10.series, copy.usMacro.us10.series)
        copy.cnMacro.usCnSpread = SeriesPack(updated: spread.last?.dateStr ?? "", series: spread)

        if let hs300 = copy.eva.items.first(where: { $0.code == "SH000300" }), hs300.pe > 0,
           let observation = hs300.peAsOf,
           let cn10 = copy.cnMacro.bondCn10.series.last(where: { $0.dateStr == observation })?.value {
            let erpVal = (((100.0 / hs300.pe) - cn10) * 100).rounded() / 100
            var erpPack = copy.cnMacro.hs300Erp ?? SeriesPack(updated: observation, series: [])
            erpPack.series = merge(erpPack.series, [TimePoint(dateStr: observation, value: erpVal)], maxKeep: 1500)
            erpPack.updated = erpPack.series.last?.dateStr ?? ""
            copy.cnMacro.hs300Erp = erpPack
        }

        // 统一 5 因子恐贪指数计算（与 web/liquidity_v2.py 完全一致）
        func pieceInterp(_ x: Double, _ pts: [(Double, Double)]) -> Double {
            guard let first = pts.first, let last = pts.last else { return 50.0 }
            if x <= first.0 { return first.1 }
            if x >= last.0 { return last.1 }
            for i in 0..<(pts.count - 1) {
                let (x0, y0) = pts[i], (x1, y1) = pts[i + 1]
                if x >= x0 && x <= x1 {
                    let t = (x - x0) / max(1e-9, x1 - x0)
                    return y0 + (y1 - y0) * t
                }
            }
            return last.1
        }
        func clamp0100(_ v: Double) -> Double { min(100.0, max(0.0, v)) }

        var fgRaw: [(name: String, weight: Double, score: Double)] = []
        if let vixVal = copy.markets.vix.series.last?.value {
            let sVix = pieceInterp(vixVal, [(11, 90), (15, 72), (19, 52), (25, 30), (35, 10)])
            fgRaw.append(("VIX 情绪", 0.30, sVix))
        }
        fgRaw.append(("全球流动性", 0.25, clamp0100(copy.liquidityV2.gli.score)))
        fgRaw.append(("国内流动性", 0.20, clamp0100(copy.liquidityV2.cli.score)))
        let mgNet20 = copy.capital.margin.net.suffix(20).map(\.value).reduce(0, +)
        if !copy.capital.margin.net.isEmpty {
            let sMg = pieceInterp(mgNet20, [(-400, 12), (-100, 35), (0, 50), (150, 72), (400, 90)])
            fgRaw.append(("两融动能", 0.15, sMg))
        }
        if copy.capital.breadth.up > 0 {
            fgRaw.append(("涨跌宽度", 0.10, clamp0100(copy.capital.breadth.upRatio)))
        }
        let wSum = fgRaw.map(\.weight).reduce(0, +)
        if wSum > 0 {
            let fgNew = ((fgRaw.reduce(0.0) { $0 + $1.weight * $1.score } / wSum) * 10.0).rounded() / 10.0
            copy.fearGreed.score = fgNew
            copy.fearGreed.label = fgNew >= 75 ? "极度贪婪" : (fgNew >= 58 ? "偏向贪婪" : (fgNew >= 42 ? "中性均衡" : (fgNew >= 25 ? "偏向恐慌" : "极度恐慌")))
            copy.fearGreed.components = fgRaw.map { c in
                FGComponent(
                    name: c.name,
                    weight: ((c.weight / wSum * 100.0) * 10.0).rounded() / 10.0,
                    score: (c.score * 10.0).rounded() / 10.0
                )
            }
        }

        // 回填全球 15 盘口最新价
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
        // 在后台预热估值引擎缓存，切换到宏观/估值页时 0ms 直出
        _ = ValuationDCAEngine.analyzeAll(eva: copy.eva, snapshot: copy)
        return (statuses, copy)
    }

    private nonisolated static func ratioSeries(_ num: [TimePoint], _ den: [TimePoint]) -> [TimePoint] {
        var map: [String: Double] = [:]
        for p in den where abs(p.value) > 1e-9 { map[p.dateStr] = p.value }
        return num.compactMap { p in
            guard let d = map[p.dateStr] else { return nil }
            return TimePoint(dateStr: p.dateStr, value: ((p.value / d) * 100).rounded() / 100)
        }
    }

    private nonisolated static func spreadSeries(_ a: [TimePoint], _ b: [TimePoint]) -> [TimePoint] {
        var map: [String: Double] = [:]
        for p in b { map[p.dateStr] = p.value }
        return a.compactMap { p in
            guard let v = map[p.dateStr] else { return nil }
            return TimePoint(dateStr: p.dateStr, value: ((p.value - v) * 100).rounded() / 100)
        }
    }

    nonisolated func merge(_ old: [TimePoint], _ fresh: [TimePoint], maxKeep: Int = 1500) -> [TimePoint] {
        var map: [String: Double] = [:]
        map.reserveCapacity(old.count + fresh.count)
        for p in old { map[p.dateStr] = p.value }
        for p in fresh { map[p.dateStr] = p.value }
        let sorted = map.keys.sorted().compactMap { k in map[k].map { TimePoint(dateStr: k, value: $0) } }
        return sorted.count > maxKeep ? Array(sorted.suffix(maxKeep)) : sorted
    }

    nonisolated static func numVal(_ raw: Any?) -> Double? {
        if let d = raw as? Double { return d.isFinite ? d : nil }
        if let i = raw as? Int { return Double(i) }
        if let n = raw as? NSNumber { let d = n.doubleValue; return d.isFinite ? d : nil }
        if let s = raw as? String, let d = Double(s.trimmingCharacters(in: .whitespacesAndNewlines)) { return d.isFinite ? d : nil }
        return nil
    }

    // ---- 20 路零限流全维度直连引擎 ----

    // MARK: - Series & Brief Helpers

    /// 按 code 无损合并内置/云端 ETF 份额历史，避免覆盖安装后旧缓存遮蔽新增国家队 ETF 或漏掉每日更新。
    nonisolated static func mergeEtfPack(_ target: inout EtfPack, incoming: EtfPack) {
        guard !incoming.funds.isEmpty else { return }
        var indexByCode: [String: Int] = [:]
        for (idx, fund) in target.funds.enumerated() {
            indexByCode[fund.code] = idx
        }
        for inc in incoming.funds {
            if let existingIdx = indexByCode[inc.code] {
                var byDate: [String: Double] = [:]
                for pt in target.funds[existingIdx].series where pt.value > 0 {
                    byDate[pt.dateStr] = pt.value
                }
                for pt in inc.series where pt.value > 0 {
                    byDate[pt.dateStr] = pt.value
                }
                let sortedKeys = byDate.keys.sorted()
                let tailKeys = sortedKeys.count > 1000 ? Array(sortedKeys.suffix(1000)) : sortedKeys
                var mergedSeries: [TimePoint] = []
                mergedSeries.reserveCapacity(tailKeys.count)
                for k in tailKeys {
                    if let v = byDate[k] {
                        mergedSeries.append(TimePoint(dateStr: k, value: v))
                    }
                }
                target.funds[existingIdx].name = inc.name
                target.funds[existingIdx].cat = inc.cat
                target.funds[existingIdx].series = mergedSeries
            } else {
                indexByCode[inc.code] = target.funds.count
                target.funds.append(inc)
            }
        }
        if incoming.updated > target.updated {
            target.updated = incoming.updated
        }
        if target.sectorFlows.isEmpty && !incoming.sectorFlows.isEmpty {
            target.sectorFlows = incoming.sectorFlows
        }
    }

    func asset(for id: String) -> AssetDestination? { Self.catalogById[id] }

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

    func ohlcv(for id: String) -> [OHLCVBar] { data?.ohlcv?[id] ?? [] }
    func signal(for id: String) -> QuantSignalRow? { data?.quant?.signals.first { $0.id == id } }

    func series(for id: String) -> [TimePoint] {
        guard let d = data else { return [] }
        if let extra = d.markets.extraSeries?[id]?.series, !extra.isEmpty { return extra }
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
            "股债性价比与中美利差：沪深300 ERP 报 \(Fmt.num(erp, digits: 2))%，中美 10Y 利差 \(Fmt.num(usCn, digits: 2))%，SHIBOR 隔夜 \(Fmt.num(d.cnEconomy?.shiborOn?.last?.value, digits: 3))%。",
            "国内资金与筹码：两融余额 \(Fmt.num(d.capital.margin.financing.last?.value, digits: 0)) 亿，A股涨 \(d.capital.breadth.up) / 跌 \(d.capital.breadth.down) 家，南向近 20 日 \(Fmt.signed(d.capital.southbound.sum20Yi, digits: 1, suffix: "亿"))。",
            "大宗与外汇：黄金 $\(Fmt.num(d.markets.gold.series.last?.value, digits: 1))，白银 $\(Fmt.num(d.markets.silver.series.last?.value, digits: 2))（金银比 \(Fmt.num(d.markets.goldSilverRatio.series.last?.value, digits: 1))），WTI $\(Fmt.num(d.markets.oil.series.last?.value, digits: 2))，DXY \(Fmt.num(d.markets.dxy.series.last?.value, digits: 2))，CNH \(Fmt.num(d.markets.usdcnh.series.last?.value, digits: 4))。",
            "估值洼地前三席：\(lows)。"
        ]
        let appVer = (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "11.0"
        let share = "【观潮 v\(appVer) · 机构晨报】\(d.generatedAt)\n\(tag) — \(headline)\n\n" + bullets.enumerated().map { "\($0.offset + 1). \($0.element)" }.joined(separator: "\n")
        return DailyBriefModel(generatedDate: d.generatedAt, regimeTag: tag, headline: headline, executiveSummary: "基于 v2-Institutional 四维模型与 20+ 路实时金融通道合成。", bullets: bullets, shareText: share)
    }
}

extension MarketStore {
    func exportMonitorRules() -> String {
        var rules: [[String: Any]] = []
        for a in alerts where a.enabled && [.above, .below, .pctUp, .pctDown].contains(a.condition) {
            let sym = a.symbol.isEmpty ? a.assetId : a.symbol
            let code = FullHistoryKlineLoader.tencentSymbol(forCatalogId: sym)?.sym ?? sym
            guard code.range(of: "^(sh|sz|bj)[0-9]{6}$", options: .regularExpression) != nil else { continue }
            rules.append(["id": a.id, "symbol": code, "condition": a.condition.rawValue,
                          "threshold": a.threshold, "cooldownMinutes": a.cooldownMinutes, "lastTriggeredAt": a.lastTriggeredAt])
        }
        guard !rules.isEmpty, let json = try? JSONSerialization.data(withJSONObject: ["rules": rules], options: [.sortedKeys]) else { return "" }
        return String(decoding: json, as: UTF8.self)
    }
}
