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
    private var watchedKeys = Set<String>()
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
    @Published private(set) var triggeredAlertCount: Int = 0
    private var alertDBPriceCache: [String: (price: Double, pct: Double)] = [:]
    private var alertQuantCache: [String: Double] = [:]
    private var alertRsiCache: [String: Double] = [:]
    private var latestMarketBreadthMA20: Double? = nil
    private var alertWatchdogTask: Task<Void, Never>? = nil
    private var alertBannerTask: Task<Void, Never>? = nil
    private var lastAlertQuoteRefreshAt: Date? = nil
    private var deliveringAlerts = false
    private var latestTestID = ""
    private var repeatScan = false
    private var lastLocalHit: [String: Double] = [:]
    private var lastHookHit = UserDefaults.standard.dictionary(forKey: "gc.hook.hits") as? [String: Double] ?? [:] {
        didSet { UserDefaults.standard.set(lastHookHit, forKey: "gc.hook.hits") }
    }
    private var quantDates: [String: String] = [:]
    private var breadthStamp = ""
    private var rsiDates: [String: String] = [:]
    private var cacheGeneration = 0
    private let alertHistoryKey = "lr.v12.alertHistory"
    private let alertPrefsKey = "lr.v13.alertPrefs"

    var hasEnabledAlerts: Bool {
        alerts.contains(where: \.enabled)
    }

    nonisolated static let catalogById: [String: AssetDestination] = Dictionary(
        catalog.map { ($0.id, $0) },
        uniquingKeysWith: { first, _ in first }
    )

    private let watchlistKey = "lr.v5.watchlist.ids"
    private let universalWatchlistKey = "lr.v11.universal.watchlist"
    private let alertsKey = "lr.v5.price.alerts"
    private let lastSyncEpochKey = "lr.v8.lastSyncEpoch"
    private let lastMergedBuildKey = "lr.v14.checkedMarketBuild"
    private let syncPolicyKey = "lr.v5.syncPolicy"
    private let deliveredAlertsKey = "lr.v11.deliveredAlerts"
    private var initialLoadTask: Task<Void, Never>? = nil
    private var toastTask: Task<Void, Never>? = nil
    private var lastNewsFetchAt: Date? = nil

    /// 5 秒极速超时：绝不因慢源拖慢 App 刷新体验
    private let fastSession: URLSession = {
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 5.0
        cfg.timeoutIntervalForResource = 8.0
        cfg.httpAdditionalHeaders = [
            "User-Agent": "Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15"
        ]
        return URLSession(configuration: cfg)
    }()

    /// 云端快照专用会话（~3MB baseline.json 在蜂窝网络下留足下载时间）
    private let cloudSnapshotSession: URLSession = {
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

    // MARK: - Watchlist & Alerts (双持久化：UserDefaults + Documents 永久保险库，更新绝不丢失用户数据)

    private func loadUserPreferences() {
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

            for alert in targets {
                let sym = alert.symbol.isEmpty ? alert.assetId : alert.symbol
                if alert.condition.isQuantCondition {
                    let cleanCode = String(sym.suffix(6))
                    if cleanCode.count == 6, cleanCode.allSatisfy(\.isNumber) {
                        if let qd = UniverseDB.shared.fetchQuantDeep(code: cleanCode), qd.symbol.caseInsensitiveCompare(sym) == .orderedSame || cleanCode == sym {
                            qMap[sym] = qd.alphaScore
                        } else if let qf = UniverseDB.shared.fetchQuantFactor(code: cleanCode), qf.symbol.caseInsensitiveCompare(sym) == .orderedSame || cleanCode == sym {
                            qMap[sym] = Double(qf.compositeScore)
                        }
                        if qMap[sym] != nil {
                            quantDates[sym] = latestBreadth?.dt
                            continue
                        }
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
                    if let snap = UniverseDB.shared.fetchCNStockPriceSnapshot(symbolOrCode: sym) {
                        pMap[sym] = snap; continue
                    }
                    if let fn = UniverseDB.shared.queryCNFunds(query: sym, limit: 5).first(where: { $0.symbol.caseInsensitiveCompare(sym) == .orderedSame || $0.code == sym }) {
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

    // MARK: - Live Multi-Market Batch Quote Overlay (CN / ETF / HK / US via Tencent <100ms)

    func currentQuote(for symbol: String) -> LiveQuotePatch? {
        guard let q = liveQuoteMap[symbol] else { return nil }
        if let window = archive.windows[symbol], q.shanghaiDay < window.day { return nil }
        return q
    }

    func liveQuote(for symbol: String) -> LiveQuotePatch? {
        currentQuote(for: symbol)
    }

    func refreshLiveUniverseQuotes(force: Bool = false) async {
        let topFlagships = await Task.detached(priority: .utility) {
            UniverseDB.shared.queryUniverseAssets(market: "ALL", sortBy: "trend").prefix(60).map { ($0.symbol, $0.market) }
        }.value
        await refreshLiveBatchQuotes(symbols: Array(topFlagships), force: force)
    }

    func refreshLiveBatchQuotes(symbols: [(String, String)], force: Bool = false, evaluateAlerts: Bool = true) async {
        _ = await requestBatchQuotes(symbols: symbols, force: force, evaluateAlerts: evaluateAlerts)
    }

    private func requestBatchQuotes(symbols: [(String, String)], force: Bool, evaluateAlerts: Bool) async -> [String: LiveQuotePatch] {
        let merged = await Self.downloadQuotes(symbols: symbols, force: force, previous: liveQuoteMap, session: fastSession)
        guard !merged.isEmpty, !Task.isCancelled else { return [:] }
        // Reconcile against the latest snapshot after the await, including parallel alert requests.
        var next = liveQuoteMap
        var changed = false
        var accepted: [String: LiveQuotePatch] = [:]
        accepted.reserveCapacity(merged.count)
        for (key, quote) in merged {
            if let current = next[key], current.updatedAt > quote.updatedAt { continue }
            if let window = archive.windows[key], quote.shanghaiDay < window.day { continue }
            accepted[key] = quote
            if next[key] != quote {
                next[key] = quote
                changed = true
            }
        }
        if changed { liveQuoteMap = next }
        if evaluateAlerts && alerts.contains(where: { $0.enabled && (accepted[$0.symbol] != nil || accepted[$0.assetId] != nil) }) {
            await deliverTriggeredAlertNotifications()
        } else if changed {
            recomputeTriggeredAlertCount()
        }
        return accepted
    }

    // Move symbol normalization, batching, network parsing and response aggregation off the main actor.
    private nonisolated static func downloadQuotes(symbols: [(String, String)], force: Bool,
        previous: [String: LiveQuotePatch], session: URLSession) async -> [String: LiveQuotePatch] {
        let now = Date()
        var txToOrig: [String: Set<String>] = [:]
        var allKeys: [String] = []
        for (sym, mkt) in symbols {
            if Task.isCancelled { return [:] }
            if !force, let hit = previous[sym], now.timeIntervalSince(hit.updatedAt) < 30 { continue }
            let tx: String?
            if mkt == "US" && Self.catalogById[sym] == nil {
                let ticker = sym.hasPrefix("us") ? String(sym.dropFirst(2)) : sym
                guard !ticker.isEmpty, ticker.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "." || $0 == "-") }) else { continue }
                tx = MarketPriceGuard.quoteKey("us" + ticker.uppercased())
            } else if mkt == "HK" && sym.allSatisfy(\.isNumber) && (1...5).contains(sym.count) {
                tx = "hk" + String(repeating: "0", count: 5 - sym.count) + sym
            } else if let mapped = FullHistoryKlineLoader.tencentSymbol(forCatalogId: sym) {
                tx = MarketPriceGuard.quoteKey(mapped.sym)
            } else if (mkt == "CN" || mkt == "ETF") && sym.count == 6 && sym.allSatisfy(\.isNumber) {
                let pfx = (sym.hasPrefix("6") || sym.hasPrefix("5")) ? "sh" : ((sym.hasPrefix("4") || sym.hasPrefix("8") || sym.hasPrefix("92")) ? "bj" : "sz")
                tx = pfx + sym
            } else {
                tx = nil
            }
            if let t = tx, t.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "." || $0 == "-") }) {
                if txToOrig[t] == nil { allKeys.append(t) }
                txToOrig[t, default: []].insert(sym)
            }
        }
        guard !txToOrig.isEmpty else { return [:] }
        let batchSize = 50
        var batches: [[String]] = []
        var idx = 0
        while idx < allKeys.count {
            let end = min(idx + batchSize, allKeys.count)
            batches.append(Array(allKeys[idx..<end]))
            idx = end
        }

        let mapCopy = txToOrig.reduce(into: [String: Set<String>]()) { result, entry in
            result[entry.key.lowercased(), default: []].formUnion(entry.value)
        }
        let merged: [String: LiveQuotePatch] = await withTaskGroup(of: [String: LiveQuotePatch].self) { group in
            var out: [String: LiveQuotePatch] = [:]
            let deadline = Date().addingTimeInterval(30)
            var pending = 0
            var emptyBatches = 0
            for chunk in batches {
                if Task.isCancelled || Date() >= deadline { break }
                if pending == 6, let partial = await group.next() {
                    pending -= 1
                    if partial.isEmpty { emptyBatches += 1 }
                    out.merge(partial) { _, new in new }
                    if (emptyBatches >= 6 && out.isEmpty) || Date() >= deadline || Task.isCancelled { break }
                }
                pending += 1
                group.addTask {
                    guard let url = URL(string: "https://qt.gtimg.cn/q=" + chunk.joined(separator: ",")) else { return [:] }
                    var req = URLRequest(url: url)
                    req.setValue("https://gu.qq.com/", forHTTPHeaderField: "Referer")
                    do {
                        let (bytes, response) = try await session.data(for: req)
                        guard (response as? HTTPURLResponse)?.statusCode == 200 else { return [:] }
                        let txt = String(decoding: bytes, as: UTF8.self)
                        var local: [String: LiveQuotePatch] = [:]
                        for line in txt.split(whereSeparator: { $0.isNewline || $0 == ";" }) {
                            let s = String(line)
                            guard let eq = s.range(of: "=\"") else { continue }
                            let key = String(s[..<eq.lowerBound]).replacingOccurrences(of: "v_", with: "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                            let body = String(s[eq.upperBound...]).split(separator: "\"", maxSplits: 1).first.map(String.init) ?? ""
                            let cols = body.split(separator: "~", omittingEmptySubsequences: false)
                            if cols.count > 32, let px = Double(cols[3]), px.isFinite, px > 0 {
                                let prevClose = Double(cols[4]) ?? 0
                                let fallbackPct: Double? = prevClose > 0 ? (px / prevClose - 1.0) * 100.0 : nil
                                let responseCode = String(cols[2]).lowercased()
                                let sameSymbol = MarketPriceGuard.matchesQuote(key, response: responseCode)
                    guard sameSymbol, prevClose.isFinite, prevClose >= 0,
                                      let pctRaw = Double(cols[32]) ?? fallbackPct,
                                      (pctRaw * 100).isFinite,
                                      let stamp = QuoteClock.parse(String(cols[30]), us: key.hasPrefix("us")),
                                      stamp.timeIntervalSinceNow <= 120 else { continue }
                                for orig in mapCopy[key] ?? [] {
                            guard MarketPriceGuard.coherent(price: px, previous: prevClose, change: pctRaw, id: orig) else { continue }
                                    local[orig] = LiveQuotePatch(
                                        price: px,
                                        pct: (pctRaw * 100).rounded() / 100,
                                        prevClose: prevClose,
                                        updatedAt: stamp
                                    )
                                }
                            }
                        }
                        return local
                    } catch {
                        return [:]
                    }
                }
            }
            for await partial in group {
                for (k, v) in partial { out[k] = v }
            }
            return out
        }
        return merged
    }

    // MARK: - 7×24 金十数据风格高信噪比财经电报（金十 Flash 主源 + 华尔街见闻全球快讯融合 + 严苛去噪）

    private nonisolated static let noiseFilterKeywords: [String] = [
        "金十图示", "点击查看", "扫码", "直播间", "免责声明", "广告",
        "互动易", "董秘回复", "投资者关系活动", "证券事务代表",
        "收到政府补助", "日常经营合同", "股票交易异常波动",
        "减持计划时间过半", "质押部分股份", "持股5%以上股东减持",
        "补充质押", "解除质押", "闲置募集资金", "理财产品到期赎回"
    ]

    private nonisolated static func isNoisyNews(_ text: String) -> Bool {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.count < 10 { return true }
        return noiseFilterKeywords.contains(where: { t.contains($0) })
    }

    func refreshNewsWire(force: Bool = false) async {
        if !force, let last = lastNewsFetchAt, Date().timeIntervalSince(last) < 25, !newsItems.isEmpty { return }
        isLoadingNews = true
        newsError = nil
        defer { isLoadingNews = false }

        let session = fastSession
        async let jin10Task = Self.fetchJin10Flashes(session: session)
        async let wscnTask = Self.fetchWSCNFlashes(session: session)
        let (jList, wList) = await (jin10Task, wscnTask)

        var combined = jList + wList
        if combined.isEmpty {
            combined = await Self.fetchSinaFallbackFlashes(session: session)
        }

        // 按时间倒序排列并按标题前缀去重
        combined.sort { $0.time > $1.time }
        var seenPrefix = Set<String>()
        var deduped: [NewsWireItem] = []
        for item in combined {
            let norm = String(item.title.replacingOccurrences(of: " ", with: "").prefix(16))
            if seenPrefix.insert(norm).inserted {
                deduped.append(item)
            }
        }

        if !deduped.isEmpty {
            newsItems = Array(deduped.prefix(80))
            lastNewsFetchAt = Date()
        } else {
            newsError = "当前网络未能连接金十/华尔街见闻快讯通道"
        }
    }

    private nonisolated static func fetchJin10Flashes(session: URLSession) async -> [NewsWireItem] {
        guard let url = URL(string: "https://flash-api.jin10.com/get_flash_list?channel=-8200&vip=1") else { return [] }
        var req = URLRequest(url: url)
        req.setValue("bVBF4FyRTn5NJF5n", forHTTPHeaderField: "x-app-id")
        req.setValue("1.0.0", forHTTPHeaderField: "x-version")
        req.setValue("https://www.jin10.com", forHTTPHeaderField: "Origin")
        req.setValue("https://www.jin10.com/", forHTTPHeaderField: "Referer")
        guard let (bytes, _) = try? await session.data(for: req),
              let root = try? JSONSerialization.jsonObject(with: bytes) as? [String: Any],
              let list = root["data"] as? [[String: Any]] else { return [] }

        var out: [NewsWireItem] = []
        for (i, it) in list.enumerated() {
            if let extras = it["extras"] as? [String: Any], (extras["ad"] as? Bool) == true { continue }
            guard let d = it["data"] as? [String: Any] else { continue }
            if (d["lock"] as? Bool) == true { continue }
            let typeVal = (it["type"] as? Int) ?? 0
            let impFlag = ((it["important"] as? Int) ?? 0) >= 1
            let tm = (it["time"] as? String) ?? ""
            let idStr = "j10_\(it["id"] ?? i)"

            if typeVal == 1 {
                // 金十结构化经济数据发布（今值 / 预期 / 前值）
                let country = (d["country"] as? String) ?? ""
                let name = (d["name"] as? String) ?? ""
                guard !name.isEmpty else { continue }
                let act = d["actual"].map { "\($0)" } ?? "—"
                let cons = d["consensus"].map { "\($0)" } ?? "—"
                let prev = d["previous"].map { "\($0)" } ?? "—"
                let unit = (d["unit"] as? String) ?? ""
                let title = "\(country)\(name)"
                let metricTag = "今值 \(act)\(unit) | 预期 \(cons)\(unit) | 前值 \(prev)\(unit)"
                let (cat, linked, _) = classifyNews(title)
                out.append(NewsWireItem(
                    id: idStr, time: tm, title: title, body: "\(title)公布：\(metricTag)",
                    category: cat == "异动政策" ? "宏观央行" : cat,
                    important: impFlag || true,
                    linkedAsset: linked.isEmpty ? "realYield" : linked,
                    source: "金十数据", dataMetricTag: metricTag
                ))
            } else {
                let rawHtml = (d["content"] as? String) ?? ""
                let clean = rawHtml
                    .replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
                    .replacingOccurrences(of: "&nbsp;", with: " ")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                if clean.isEmpty || isNoisyNews(clean) { continue }
                let (title, body) = splitBracketTitle(clean)
                let (cat, linked, kwImp) = classifyNews(clean)
                out.append(NewsWireItem(
                    id: idStr, time: tm, title: title, body: body,
                    category: cat, important: impFlag || kwImp, linkedAsset: linked,
                    source: "金十数据", dataMetricTag: nil
                ))
            }
        }
        return out
    }

    private nonisolated static func fetchWSCNFlashes(session: URLSession) async -> [NewsWireItem] {
        guard let url = URL(string: "https://api-one-wscn.awtmt.com/apiv1/content/lives?channel=global-channel&client=pc&limit=40&first_page=true") else { return [] }
        var req = URLRequest(url: url)
        req.setValue("https://wallstreetcn.com/", forHTTPHeaderField: "Referer")
        guard let (bytes, _) = try? await session.data(for: req),
              let root = try? JSONSerialization.jsonObject(with: bytes) as? [String: Any],
              let items = (root["data"] as? [String: Any])?["items"] as? [[String: Any]] else { return [] }

        var out: [NewsWireItem] = []
        for (i, it) in items.enumerated() {
            let rawText = ((it["content_text"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let rawTitle = ((it["title"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let fullText = rawTitle.isEmpty ? rawText : (rawText.isEmpty ? rawTitle : "【\(rawTitle)】\(rawText)")
            if fullText.isEmpty || isNoisyNews(fullText) { continue }
            let score = (it["score"] as? Int) ?? 1
            let ts = (it["display_time"] as? Double) ?? 0
            let tm = ts > 0 ? FastDateFmt.ymdHmsShanghai(Date(timeIntervalSince1970: ts)) : ""
            let (title, body) = rawTitle.isEmpty ? splitBracketTitle(rawText) : (rawTitle, rawText.isEmpty ? rawTitle : rawText)
            let (cat, linked, kwImp) = classifyNews(fullText)
            out.append(NewsWireItem(
                id: "wscn_\(it["id"] ?? i)", time: tm, title: title, body: body,
                category: cat, important: score >= 2 || kwImp, linkedAsset: linked,
                source: "华尔街见闻", dataMetricTag: nil
            ))
        }
        return out
    }

    private nonisolated static func fetchSinaFallbackFlashes(session: URLSession) async -> [NewsWireItem] {
        guard let url = URL(string: "https://zhibo.sina.com.cn/api/zhibo/feed?page=1&page_size=40&zhibo_id=152&tag_id=0&type=0") else { return [] }
        var req = URLRequest(url: url)
        req.setValue("https://finance.sina.com.cn/", forHTTPHeaderField: "Referer")
        guard let (bytes, _) = try? await session.data(for: req),
              let root = try? JSONSerialization.jsonObject(with: bytes) as? [String: Any],
              let list = (((root["result"] as? [String: Any])?["data"] as? [String: Any])?["feed"] as? [String: Any])?["list"] as? [[String: Any]] else { return [] }

        var out: [NewsWireItem] = []
        for (i, it) in list.enumerated() {
            let rawHtml = (it["rich_text"] as? String) ?? ""
            let clean = rawHtml.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression).trimmingCharacters(in: .whitespacesAndNewlines)
            if clean.isEmpty || isNoisyNews(clean) { continue }
            let (title, body) = splitBracketTitle(clean)
            let (cat, linked, imp) = classifyNews(clean)
            out.append(NewsWireItem(
                id: "sina_\(it["id"] ?? i)", time: (it["create_time"] as? String) ?? "",
                title: title, body: body, category: cat, important: imp, linkedAsset: linked,
                source: "全球快讯", dataMetricTag: nil
            ))
        }
        return out
    }

    private nonisolated static func splitBracketTitle(_ clean: String) -> (String, String) {
        if clean.hasPrefix("【"), let endIdx = clean.firstIndex(of: "】") {
            let t = String(clean[clean.index(after: clean.startIndex)..<endIdx]).trimmingCharacters(in: .whitespaces)
            let b = String(clean[clean.index(after: endIdx)...]).trimmingCharacters(in: .whitespaces)
            if !t.isEmpty { return (t, b.isEmpty ? t : b) }
        }
        let t = String(clean.prefix(40)) + (clean.count > 40 ? "…" : "")
        return (t, clean)
    }

    private nonisolated static func classifyNews(_ text: String) -> (cat: String, linked: String, important: Bool) {
        let cat: String
        if ["美联储", "央行", "降息", "加息", "LPR", "CPI", "PPI", "PMI", "非农", "国债", "GDP", "通胀", "社融", "欧央行", "日央行", "财政部"].contains(where: text.contains) {
            cat = "宏观央行"
        } else if ["黄金", "白银", "原油", "铜", "天然气", "美元", "人民币", "日元", "比特币", "BTC", "ETH", "OPEC", "金价", "油价"].contains(where: text.contains) {
            cat = "大宗外汇"
        } else if ["美股", "纳斯达克", "标普", "道指", "英伟达", "苹果", "特斯拉", "微软", "日经", "华尔街", "科技股"].contains(where: text.contains) {
            cat = "美股全球"
        } else if ["A股", "沪指", "深成指", "创业板", "科创", "北证", "南向", "港股", "恒指", "两融", "ETF", "汇金", "国家队", "证监会"].contains(where: text.contains) {
            cat = "A股港股"
        } else {
            cat = "异动政策"
        }
        var linked = ""
        let rules: [(String, [String])] = [
            ("gold", ["黄金", "金价", "COMEX"]), ("silver", ["白银"]),
            ("oil", ["原油", "WTI", "布伦特", "OPEC"]), ("copper", ["铜价", "伦铜", "沪铜"]),
            ("btc", ["比特币", "BTC", "加密"]), ("usdcnh", ["人民币", "离岸"]),
            ("dxy", ["美元指数", "DXY"]), ("jpy", ["日元", "日本央行"]),
            ("realYield", ["美联储", "美债", "降息", "加息", "通胀", "非农", "FOMC"]),
            ("hs300", ["A股", "沪深300", "沪指", "上证", "降准", "LPR", "汇金"]),
            ("sz399006", ["创业板"]), ("bj899050", ["北证"]),
            ("hkHSTECH", ["港股", "恒生", "南向", "腾讯", "阿里"]),
            ("nasdaq", ["美股", "纳斯达克", "英伟达", "AI算力", "标普"])
        ]
        for (aid, kws) in rules {
            if kws.contains(where: text.contains) { linked = aid; break }
        }
        let imp = ["美联储", "央行", "重磅", "突发", "降息", "加息", "降准", "暴涨", "暴跌", "新高", "通胀", "非农", "关税", "汇金", "国家队", "政治局", "国务院"].contains(where: text.contains)
        return (cat, linked, imp)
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

    private nonisolated func merge(_ old: [TimePoint], _ fresh: [TimePoint], maxKeep: Int = 1500) -> [TimePoint] {
        var map: [String: Double] = [:]
        map.reserveCapacity(old.count + fresh.count)
        for p in old { map[p.dateStr] = p.value }
        for p in fresh { map[p.dateStr] = p.value }
        let sorted = map.keys.sorted().compactMap { k in map[k].map { TimePoint(dateStr: k, value: $0) } }
        return sorted.count > maxKeep ? Array(sorted.suffix(maxKeep)) : sorted
    }

    private nonisolated static func numVal(_ raw: Any?) -> Double? {
        if let d = raw as? Double { return d.isFinite ? d : nil }
        if let i = raw as? Int { return Double(i) }
        if let n = raw as? NSNumber { let d = n.doubleValue; return d.isFinite ? d : nil }
        if let s = raw as? String, let d = Double(s.trimmingCharacters(in: .whitespacesAndNewlines)) { return d.isFinite ? d : nil }
        return nil
    }

    // ---- 20 路零限流全维度直连引擎 ----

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
            return (ChannelStatus(id: "01_margin", name: "A 股两融余额", ok: true, updated: latest, latencyMs: Int(Date().timeIntervalSince(t0) * 1000), note: "东财数据中心直连"), { [self] s in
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
            let (d1, _) = try await b1; let (d2, _) = try await b2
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
            let pts = agg.keys.sorted().compactMap { k in agg[k].map { TimePoint(dateStr: k, value: ($0 * 100).rounded() / 100) } }
            guard let lastPt = pts.last else { throw URLError(.cannotParseResponse) }
            let sum20 = (pts.suffix(20).map(\.value).reduce(0, +) * 100).rounded() / 100
            return (ChannelStatus(id: "02_sb", name: "港股通南向资金", ok: true, updated: lastPt.dateStr, latencyMs: Int(Date().timeIntervalSince(t0) * 1000), note: "沪深港股通直连"), { s in
                s.capital.southbound = SouthboundPack(date: lastPt.dateStr, netYi: lastPt.value, sum20Yi: sum20, series: pts)
            })
        } catch {
            return (ChannelStatus(id: "02_sb", name: "港股通南向资金", ok: false, updated: "缓存", latencyMs: Int(Date().timeIntervalSince(t0) * 1000), note: error.localizedDescription), nil)
        }
    }

    private nonisolated static func sanitizeAndMergeEva(_ target: inout EvaPack, fallback: EvaPack?) {
        let excluded = ValuationDCAEngine.excludedCodes
        target.items.removeAll { excluded.contains($0.code) }
        for code in excluded {
            target.peHist.removeValue(forKey: code)
            target.pbHist.removeValue(forKey: code)
        }
        guard let fb = fallback else { return }
        var existing = Set(target.items.map(\.code))
        for it in fb.items where !excluded.contains(it.code) && !existing.contains(it.code) {
            target.items.append(it)
            existing.insert(it.code)
        }
        for (k, v) in fb.peHist where !excluded.contains(k) {
            if (target.peHist[k]?.count ?? 0) < v.count {
                target.peHist[k] = v
            }
        }
        for (k, v) in fb.pbHist where !excluded.contains(k) {
            if (target.pbHist[k]?.count ?? 0) < v.count {
                target.pbHist[k] = v
            }
        }
    }

    private nonisolated func fetchCSIndexLatestPE(csiCode: String, evaCode: String) async -> (evaCode: String, date: String, pe: Double)? {
        let endStr = FastDateFmt.ymdCompactShanghai(Date())
        let startStr = FastDateFmt.ymdCompactShanghai(Date().addingTimeInterval(-35 * 86400))
        guard let url = URL(string: "https://www.csindex.com.cn/csindex-home/perf/index-perf?indexCode=\(csiCode)&startDate=\(startStr)&endDate=\(endStr)") else {
            return nil
        }
        var req = URLRequest(url: url)
        req.setValue("https://www.csindex.com.cn/", forHTTPHeaderField: "Referer")
        req.setValue("Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/132.0.0.0 Safari/537.36", forHTTPHeaderField: "User-Agent")
        guard let (bytes, _) = try? await fastSession.data(for: req),
              let root = try? JSONSerialization.jsonObject(with: bytes) as? [String: Any],
              let rows = root["data"] as? [[String: Any]] else {
            return nil
        }
        for row in rows.reversed() {
            if let td = row["tradeDate"] as? String, td.count == 8,
               let peg = row["peg"] as? Double, peg > 0 {
                let y = td.prefix(4)
                let m = td.dropFirst(4).prefix(2)
                let d = td.suffix(2)
                return (evaCode, "\(y)-\(m)-\(d)", (peg * 100).rounded() / 100)
            }
        }
        return nil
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
            let excluded = ValuationDCAEngine.excludedCodes
            var items: [EvaItem] = []
            var maxDate = ""
            for it in rawItems {
                guard let code = it["index_code"] as? String, let name = it["name"] as? String else { continue }
                if excluded.contains(code) { continue }
                let pe = (it["pe"] as? Double) ?? 0
                let pb = (it["pb"] as? Double) ?? 0
                let pePct = ((it["pe_percentile"] as? Double) ?? 0) * 100
                let pbPct = ((it["pb_percentile"] as? Double) ?? 0) * 100
                let roe = ((it["roe"] as? Double) ?? 0) * 100
                let div = ((it["yeild"] as? Double) ?? 0) * 100
                let zone = (it["eva_type"] as? String) ?? (pePct < 30 ? "low" : (pePct > 70 ? "high" : "mid"))
                guard let dt = it["ts"] as? Double, dt.isFinite, dt > 0 else { continue }
                let observed = Date(timeIntervalSince1970: dt > 10_000_000_000 ? dt / 1000 : dt)
                guard observed.timeIntervalSinceNow <= 120 else { continue }
                let day = FastDateFmt.ymdShanghai(observed)
                maxDate = max(maxDate, day)
                items.append(EvaItem(code: code, name: name, pe: pe, pePct: pePct, pb: pb, pbPct: pbPct, roe: roe, div: div, peAsOf: day, zone: zone))
            }

            // 并行从中证指数官网刷新 7 只核心宽基/行业指数最新官方 PE（上证/中证A500/中证A50/科创100/北证50/中证2000/有色）
            let csiSpecs: [(String, String)] = [
                ("000001", "SH000001"),
                ("000510", "SH000510"),
                ("930050", "CSI930050"),
                ("000698", "SH000698"),
                ("899050", "BJ899050"),
                ("932000", "CSI932000"),
                ("000819", "SH000819")
            ]
            let csiUpdates: [(evaCode: String, date: String, pe: Double)] = await withTaskGroup(of: (evaCode: String, date: String, pe: Double)?.self) { group in
                for spec in csiSpecs {
                    group.addTask { [self] in
                        await self.fetchCSIndexLatestPE(csiCode: spec.0, evaCode: spec.1)
                    }
                }
                var out: [(evaCode: String, date: String, pe: Double)] = []
                for await res in group {
                    if let r = res { out.append(r) }
                }
                return out
            }
            let asOf = FastDateFmt.ymdShanghai()
            for u in csiUpdates where u.date > maxDate && u.date <= asOf { maxDate = u.date }
            guard !maxDate.isEmpty else { throw URLError(.cannotParseResponse) }

            let noteTxt = csiUpdates.isEmpty ? "蛋卷直连+内置扩展" : "蛋卷+中证官网(\(csiUpdates.count)只)"
            return (ChannelStatus(id: "03_eva", name: "核心指数实时估值", ok: true, updated: maxDate, latencyMs: Int(Date().timeIntervalSince(t0) * 1000), note: noteTxt), { s in
                // 1) 按 code 合并蛋卷更新，绝不覆盖冲掉北证50/中证A500/中证A50/科创100/中证2000/国证2000/上证指数等扩展宽基
                var idxMap: [String: Int] = [:]
                s.eva.items.removeAll { excluded.contains($0.code) }
                for (i, it) in s.eva.items.enumerated() { idxMap[it.code] = i }
                for it in items {
                    if let idx = idxMap[it.code] {
                        let previous = s.eva.items[idx].peAsOf ?? s.eva.peHist[it.code]?.last?.dateStr ?? ""
                        if (it.peAsOf ?? "") >= previous { s.eva.items[idx] = it }
                    } else {
                        idxMap[it.code] = s.eva.items.count
                        s.eva.items.append(it)
                    }
                }
                // 2) 应用中证官网实时 PE 并更新历史分位与曲线尾点
                for u in csiUpdates where u.date <= asOf {
                    if let idx = idxMap[u.evaCode], (s.eva.items[idx].peAsOf ?? "") > u.date { continue }
                    guard (s.eva.peHist[u.evaCode]?.last?.dateStr ?? "") <= u.date else { continue }
                    var hist = s.eva.peHist[u.evaCode] ?? []
                    if let last = hist.last {
                        if last.dateStr < u.date {
                            hist.append(TimePoint(dateStr: u.date, value: u.pe))
                            if hist.count > 520 { hist = Array(hist.suffix(520)) }
                        } else if last.dateStr == u.date {
                            hist[hist.count - 1] = TimePoint(dateStr: u.date, value: u.pe)
                        }
                    } else {
                        hist = [TimePoint(dateStr: u.date, value: u.pe)]
                    }
                    s.eva.peHist[u.evaCode] = hist
                    let vals = hist.map(\.value).filter { $0 > 0 }
                    let pct = vals.isEmpty ? 50.0 : ((Double(vals.filter { $0 <= u.pe }.count) / Double(vals.count)) * 1000.0).rounded() / 10.0
                    let zone = pct < 30 ? "low" : (pct > 70 ? "high" : "mid")
                    if let idx = idxMap[u.evaCode] {
                        s.eva.items[idx].peAsOf = u.date
                        s.eva.items[idx].pe = u.pe
                        s.eva.items[idx].pePct = pct
                        s.eva.items[idx].zone = zone
                    }
                }
                if maxDate > s.eva.date { s.eva.date = maxDate }
            })
        } catch {
            return (ChannelStatus(id: "03_eva", name: "核心指数实时估值", ok: false, updated: "缓存", latencyMs: Int(Date().timeIntervalSince(t0) * 1000), note: error.localizedDescription), nil)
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
            var bars: [OHLCVBar] = []
            for row in arr.suffix(200) {
                guard let ds = row["date"] as? String,
                      let cStr = row["close"] as? String, var v = Double(cStr), v > 0 else { continue }
                var o = Double("\(row["open"] ?? "")") ?? v
                var h = Double("\(row["high"] ?? "")") ?? v
                var l = Double("\(row["low"] ?? "")") ?? v
                let vol = Double("\(row["volume"] ?? "0")") ?? 0
                if key == "copper" {
                    let mult = v < 20 ? 2204.62 : (v < 1500 ? 22.0462 : 1.0)
                    v *= mult; o *= mult; h *= mult; l *= mult
                }
                let dt = String(ds.prefix(10))
                pts.append(TimePoint(dateStr: dt, value: (v * 100).rounded() / 100))
                bars.append(OHLCVBar(dateStr: dt, open: (o * 100).rounded() / 100, high: (h * 100).rounded() / 100, low: (l * 100).rounded() / 100, close: (v * 100).rounded() / 100, volume: vol))
            }
            guard let last = pts.last else { throw URLError(.cannotParseResponse) }
            return (ChannelStatus(id: sort, name: name, ok: true, updated: last.dateStr, latencyMs: Int(Date().timeIntervalSince(t0) * 1000), note: "新浪全球期货+OHLCV"), { [self] s in
                switch key {
                case "gold":   s.markets.gold.series = self.merge(s.markets.gold.series, pts, maxKeep: 1500); s.markets.gold.updated = s.markets.gold.series.last?.dateStr ?? ""
                case "silver": s.markets.silver.series = self.merge(s.markets.silver.series, pts, maxKeep: 1000); s.markets.silver.updated = s.markets.silver.series.last?.dateStr ?? ""
                case "oil":    s.markets.oil.series = self.merge(s.markets.oil.series, pts, maxKeep: 1000); s.markets.oil.updated = s.markets.oil.series.last?.dateStr ?? ""
                case "copper": s.markets.copper.series = self.merge(s.markets.copper.series, pts, maxKeep: 1500); s.markets.copper.updated = s.markets.copper.series.last?.dateStr ?? ""
                default:
                    if s.markets.extraSeries == nil { s.markets.extraSeries = [:] }
                    let oldPts = s.markets.extraSeries?[key]?.series ?? []
                    s.markets.extraSeries?[key] = SeriesPack(updated: last.dateStr, series: self.merge(oldPts, pts, maxKeep: 1000))
                }
                if !bars.isEmpty {
                    var oldBars = s.ohlcv?[key] ?? []
                    var map = Dictionary(oldBars.map { ($0.dateStr, $0) }, uniquingKeysWith: { _, new in new })
                    for b in bars { map[b.dateStr] = b }
                    oldBars = map.keys.sorted().compactMap { map[$0] }
                    if s.ohlcv == nil { s.ohlcv = [:] }
                    s.ohlcv?[key] = Array(oldBars.suffix(550))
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
            return (ChannelStatus(id: sort, name: name, ok: true, updated: last.dateStr, latencyMs: Int(Date().timeIntervalSince(t0) * 1000), note: "新浪外汇直连"), { [self] s in
                if key == "dxy" {
                    s.markets.dxy.series = self.merge(s.markets.dxy.series, pts, maxKeep: 1000); s.markets.dxy.updated = s.markets.dxy.series.last?.dateStr ?? ""
                } else if key == "jpy" {
                    s.markets.jpy.series = self.merge(s.markets.jpy.series, pts, maxKeep: 1000); s.markets.jpy.updated = s.markets.jpy.series.last?.dateStr ?? ""
                } else if key == "usdcnh" {
                    s.markets.usdcnh.series = self.merge(s.markets.usdcnh.series, pts, maxKeep: 1200); s.markets.usdcnh.updated = s.markets.usdcnh.series.last?.dateStr ?? ""
                } else {
                    if s.markets.extraSeries == nil { s.markets.extraSeries = [:] }
                    let oldPts = s.markets.extraSeries?[key]?.series ?? []
                    s.markets.extraSeries?[key] = SeriesPack(updated: last.dateStr, series: self.merge(oldPts, pts, maxKeep: 1000))
                }
            })
        } catch {
            return (ChannelStatus(id: sort, name: name, ok: false, updated: "缓存", latencyMs: Int(Date().timeIntervalSince(t0) * 1000), note: error.localizedDescription), nil)
        }
    }

    private nonisolated func fetchTencentHs300AndIndices(previous: [String: [OHLCVBar]]) async -> (ChannelStatus, ((inout V5Snapshot) -> Void)?) {
        let t0 = Date()
        // GC-015: 覆盖全部 27 支核心宽基与行业主题指数（含北证50/中证A500/科创100/国证2000/10大行业/港美核心指数）
        let pairs: [(id: String, code: String)] = [
            ("hs300", "sh000300"), ("sh000001", "sh000001"), ("sh000510", "sh000510"),
            ("bj899050", "bj899050"), ("sz399006", "sz399006"), ("sh000688", "sh000688"),
            ("sh000698", "sh000698"), ("sz399303", "sz399303"), ("sh000016", "sh000016"),
            ("sz399001", "sz399001"), ("sh000905", "sh000905"), ("sh000852", "sh000852"),
            ("sh000922", "sh000922"), ("sh000993", "sh000993"), ("sz399417", "sz399417"),
            ("sz399967", "sz399967"), ("sz399997", "sz399997"), ("sh000932", "sh000932"),
            ("sz399989", "sz399989"), ("sh000991", "sh000991"), ("sz399975", "sz399975"),
            ("sz399986", "sz399986"), ("sh000819", "sh000819"),
            ("hkHSI", "hkHSI"), ("hkHSTECH", "hkHSTECH"),
            ("nasdaq", "us.NDX"), ("usINX", "us.INX"), ("usDJI", "us.DJI")
        ]
        var fetchedBars: [String: [OHLCVBar]] = [:]
        var latestDt = ""
        await withTaskGroup(of: (String, [OHLCVBar]).self) { g in
            for (aid, code) in pairs {
                g.addTask {
                    let endpoint = code.hasPrefix("us.") ? "usfqkline" : "fqkline"
                    guard let url = URL(string: "https://web.ifzq.gtimg.cn/appstock/app/\(endpoint)/get?param=\(code),day,,,120,qfq") else { return (aid, []) }
                    guard let (bytes, _) = try? await self.fastSession.data(from: url),
                          let root = try? JSONSerialization.jsonObject(with: bytes) as? [String: Any],
                          let node = (root["data"] as? [String: Any])?[code] as? [String: Any],
                          let rows = (node["day"] as? [[Any]]) ?? (node["qfqday"] as? [[Any]]) else { return (aid, []) }
                    let bars: [OHLCVBar] = rows.compactMap { r in
                        guard r.count >= 5, let ds = r[0] as? String,
                              let o = Double("\(r[1])"), let c = Double("\(r[2])"),
                              let h = Double("\(r[3])"), let l = Double("\(r[4])"), c > 0 else { return nil }
                        let v = r.count > 5 ? (Double("\(r[5])") ?? 0) : 0
                        return OHLCVBar(dateStr: String(ds.prefix(10)), open: o, high: h, low: l, close: c, volume: v)
                    }
                    return (aid, MarketPriceGuard.bars(bars, id: aid, prior: previous[aid] ?? [], today: FastDateFmt.ymdShanghai()))
                }
            }
            for await (aid, bars) in g {
                if !bars.isEmpty {
                    fetchedBars[aid] = bars
                    if let d = bars.last?.dateStr, d > latestDt { latestDt = d }
                }
            }
        }
        guard !fetchedBars.isEmpty else {
            return (ChannelStatus(id: "11_idx", name: "中美港核心宽基与行业日K线", ok: false, updated: "缓存", latencyMs: Int(Date().timeIntervalSince(t0) * 1000), note: "使用本地快照"), nil)
        }
        return (ChannelStatus(id: "11_idx", name: "中美港核心宽基与行业日K线", ok: true, updated: latestDt, latencyMs: Int(Date().timeIntervalSince(t0) * 1000), note: "腾讯财经 OHLCV 直连 (\(fetchedBars.count)支)"), { [self] s in
            for (aid, bars) in fetchedBars {
                let pts = bars.map { TimePoint(dateStr: $0.dateStr, value: $0.close) }
                let upd = bars.last?.dateStr ?? ""
                if aid == "hs300" {
                    s.markets.hs300.series = self.merge(s.markets.hs300.series, pts, maxKeep: 1200)
                    s.markets.hs300.updated = s.markets.hs300.series.last?.dateStr ?? upd
                } else if aid == "nasdaq" {
                    s.markets.nasdaq.series = self.merge(s.markets.nasdaq.series, pts, maxKeep: 1500)
                    s.markets.nasdaq.updated = s.markets.nasdaq.series.last?.dateStr ?? upd
                } else {
                    if s.markets.extraSeries == nil { s.markets.extraSeries = [:] }
                    let oldPts = s.markets.extraSeries?[aid]?.series ?? []
                    s.markets.extraSeries?[aid] = SeriesPack(updated: upd, series: self.merge(oldPts, pts, maxKeep: 800))
                }
                if s.ohlcv == nil { s.ohlcv = [:] }
                var map = Dictionary((s.ohlcv?[aid] ?? []).map { ($0.dateStr, $0) }, uniquingKeysWith: { _, new in new })
                for b in bars { map[b.dateStr] = b }
                s.ohlcv?[aid] = Array(map.keys.sorted().compactMap { map[$0] }.suffix(550))
            }
        })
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
            let (dTx, _) = try await bTx; let (dSn, _) = try await bSn

            var updates: [String: (Double, Double)] = [:]
            let txStr = String(data: dTx, encoding: .isoLatin1) ?? ""
            let txKeys: [(key: String, code: String)] = [
                ("v_sh000300=", "000300"), ("v_hkHSI=", "HSI"),
                ("v_usDJI=", "DJIA"), ("v_usINX=", "SPX"), ("v_usNDX=", "NDX")
            ]
            for line in txStr.split(separator: ";") {
                let s = String(line)
                for item in txKeys where s.contains(item.key) {
                    let cols = s.split(separator: "~", omittingEmptySubsequences: false)
                    if cols.count > 32, MarketPriceGuard.matchesQuote(String(item.key.dropFirst(2).dropLast()), response: String(cols[2])),
                       let px = Double(cols[3]), let prev = Double(cols[4]), prev > 0,
                       let pct = Double(cols[32]), abs((px / prev - 1) * 100 - pct) < 0.15,
                       MarketPriceGuard.accepts(px, relativeTo: prev, id: MarketPriceGuard.indexQuotes[item.code] ?? item.code) {
                        updates[item.code] = ((px * 100).rounded() / 100, (pct * 100).rounded() / 100)
                    }
                }
            }
            let snStr = String(data: dSn, encoding: .isoLatin1) ?? ""
            for line in snStr.split(separator: "\n") {
                let s = String(line)
                guard let eqRange = s.range(of: "=\"") else { continue }
                let lhs = String(s[..<eqRange.lowerBound])
                let body = String(s[eqRange.upperBound...]).split(separator: "\"", maxSplits: 1).first.map(String.init) ?? ""
                let cols = body.split(separator: ",", omittingEmptySubsequences: false).map(String.init)
                if lhs.hasSuffix("hf_GC") || lhs.hasSuffix("hf_SI") || lhs.hasSuffix("hf_CL") || lhs.hasSuffix("hf_HG") {
                    if cols.count >= 8, let px = Double(cols[0]), let prev = Double(cols[7]), px > 0, prev > 0 {
                        let pct = (((px / prev) - 1.0) * 10000).rounded() / 100
                        if lhs.hasSuffix("hf_GC") { updates["GC00Y"] = ((px * 100).rounded() / 100, pct) }
                        else if lhs.hasSuffix("hf_SI") { updates["SI00Y"] = ((px * 100).rounded() / 100, pct) }
                        else if lhs.hasSuffix("hf_CL") { updates["CL00Y"] = ((px * 100).rounded() / 100, pct) }
                        else if lhs.hasSuffix("hf_HG") {
                            // GC-008: 与 fetchSinaFuture 一致，区分美元/磅 (<20 -> ×2204.62) 与美分/磅 (<1500 -> ×22.0462)
                            let mult = px < 20 ? 2204.62 : (px < 1500 ? 22.0462 : 1.0)
                            let scaled = ((px * mult) * 10).rounded() / 10
                            updates["HG00Y"] = (scaled, pct)
                        }
                    }
                } else if lhs.hasSuffix("fx_susdcnh"), cols.count >= 4, let px = Double(cols[1]), let prev = Double(cols[3]), px > 0, prev > 0 {
                    updates["USDCNH"] = ((px * 10000).rounded() / 10000, (((px / prev) - 1.0) * 10000).rounded() / 100)
                } else if lhs.hasSuffix("DINIW"), cols.count >= 4, let px = Double(cols[1]), let prev = Double(cols[3]), px > 0, prev > 0 {
                    updates["UDI"] = ((px * 100).rounded() / 100, (((px / prev) - 1.0) * 10000).rounded() / 100)
                }
            }
            guard !updates.isEmpty else { throw URLError(.cannotParseResponse) }
            return (ChannelStatus(id: "12_quotes", name: "全球 15 跨资产盘口", ok: true, updated: "抓取 " + FastDateFmt.ymdHmsShanghai(), latencyMs: Int(Date().timeIntervalSince(t0) * 1000), note: "腾讯+新浪零限流直连"), { s in
                for i in s.markets.quotes.indices {
                    if let (px, pct) = updates[s.markets.quotes[i].code] {
                        s.markets.quotes[i].price = px; s.markets.quotes[i].pct = pct
                    }
                }
            })
        } catch {
            return (ChannelStatus(id: "12_quotes", name: "全球 15 跨资产盘口", ok: false, updated: "缓存", latencyMs: Int(Date().timeIntervalSince(t0) * 1000), note: "使用快照回填"), nil)
        }
    }

    /// 精确实时 A 股宽度（腾讯大盘成交 + 新浪 5,504 股二分法精确涨跌家数与涨跌停数）
    private nonisolated func fetchAShareBreadth() async -> (ChannelStatus, ((inout V5Snapshot) -> Void)?) {
        let t0 = Date()
        do {
            guard let url = URL(string: "https://qt.gtimg.cn/q=sh000001,sz399001,sz399006,sh000688") else { throw URLError(.badURL) }
            var req = URLRequest(url: url); req.setValue("https://gu.qq.com/", forHTTPHeaderField: "Referer")
            let (bytes, _) = try await fastSession.data(for: req)
            let txt = String(data: bytes, encoding: .isoLatin1) ?? ""
            let meta: [(key: String, code: String, name: String)] = [
                ("v_sh000001=", "000001", "上证指数"), ("v_sz399001=", "399001", "深证成指"),
                ("v_sz399006=", "399006", "创业板指"), ("v_sh000688=", "000688", "科创50")
            ]
            var turnover = 0.0
            var tradingDays = Set<String>()
            var idxRows: [BreadthIndexRow] = []
            for line in txt.split(whereSeparator: { $0.isNewline || $0 == ";" }) {
                let s = String(line)
                for m in meta where s.contains(m.key) {
                    let cols = s.split(separator: "~", omittingEmptySubsequences: false)
                    if cols.count > 37, String(cols[2]) == m.code,
                       let px = Double(cols[3]), let pct = Double(cols[32]), let previous = Double(cols[4]),
                       MarketPriceGuard.coherent(price: px, previous: previous, change: pct, id: String(m.key.dropFirst(2).dropLast())),
                       let stamp = QuoteClock.parse(String(cols[30])), stamp.timeIntervalSinceNow <= 120 {
                        tradingDays.insert(FastDateFmt.ymdShanghai(stamp))
                        idxRows.append(BreadthIndexRow(code: m.code, name: m.name, price: px, pct: pct))
                        if (m.code == "000001" || m.code == "399001"), let amtWan = Double(cols[37]), amtWan.isFinite, amtWan >= 0 {
                            turnover += amtWan / 10000.0
                        }
                    }
                }
            }

            // GC-009: 二分法精确统计全市场 A 股实时上涨/下跌/平盘家数（网络中断绝不写回假 50%，极端普涨/普跌正确识别）
            var exactUp: Int? = nil, exactDown: Int? = nil, exactFlat: Int? = nil, exactRatio: Double? = nil
            if let cntURL = URL(string: "https://vip.stock.finance.sina.com.cn/quotes_service/api/json_v2.php/Market_Center.getHQNodeStockCount?node=hs_a"),
               let (cntBytes, _) = try? await fastSession.data(from: cntURL),
               let cntStr = String(data: cntBytes, encoding: .utf8)?.replacingOccurrences(of: "\"", with: "").trimmingCharacters(in: .whitespacesAndNewlines),
               let total = Int(cntStr), total > 1000 {
                let perPage = 80
                let totalPages = max(1, (total + perPage - 1) / perPage)
                var lo = 1, hi = totalPages
                var upCnt = 0, flatCnt = 0
                var foundBoundary = false
                var netFailed = false

                func fetchPage(_ page: Int) async -> [[String: Any]]? {
                    guard page >= 1 && page <= totalPages,
                          let pURL = URL(string: "https://vip.stock.finance.sina.com.cn/quotes_service/api/json_v2.php/Market_Center.getHQNodeData?page=\(page)&num=\(perPage)&sort=changepercent&asc=0&node=hs_a"),
                          let (pBytes, _) = try? await fastSession.data(from: pURL),
                          let pStr = String(data: pBytes, encoding: .isoLatin1)?.data(using: .utf8),
                          let rows = try? JSONSerialization.jsonObject(with: pStr) as? [[String: Any]], !rows.isEmpty else { return nil }
                    return rows
                }

                for _ in 0..<10 where lo <= hi {
                    let mid = (lo + hi) / 2
                    guard let rows = await fetchPage(mid) else {
                        netFailed = true
                        break
                    }
                    let firstP = Self.numVal(rows.first?["changepercent"]) ?? 0
                    let lastP = Self.numVal(rows.last?["changepercent"]) ?? 0
                    if firstP > 0 && lastP > 0 {
                        lo = mid + 1
                    } else if firstP <= 0 && lastP <= 0 {
                        hi = mid - 1
                    } else {
                        let posIn = rows.filter { (Self.numVal($0["changepercent"]) ?? 0) > 0 }.count
                        var zeroIn = rows.filter { abs(Self.numVal($0["changepercent"]) ?? 0) < 1e-6 }.count
                        upCnt = (mid - 1) * perPage + posIn
                        // 若该页末尾仍为平盘，向后扩展最多 2 页补齐跨页平盘家数
                        if abs(lastP) < 1e-6 && mid < totalPages {
                            for extraPage in (mid + 1)...min(totalPages, mid + 2) {
                                guard let nextRows = await fetchPage(extraPage) else { break }
                                let z = nextRows.filter { abs(Self.numVal($0["changepercent"]) ?? 0) < 1e-6 }.count
                                zeroIn += z
                                if z < nextRows.count { break }
                            }
                        }
                        flatCnt = zeroIn
                        foundBoundary = true
                        break
                    }
                }
                if !netFailed {
                    if !foundBoundary {
                        // 极端普涨(lo > totalPages)或极端普跌(hi < 1)
                        if lo > totalPages {
                            upCnt = total; flatCnt = 0; foundBoundary = true
                        } else if hi < 1 {
                            upCnt = 0; flatCnt = 0; foundBoundary = true
                        }
                    }
                    if foundBoundary {
                        exactUp = min(total, max(0, upCnt))
                        exactFlat = min(total - (exactUp ?? 0), max(0, flatCnt))
                        exactDown = max(0, total - (exactUp ?? 0) - (exactFlat ?? 0))
                        exactRatio = ((Double(exactUp ?? 0) / Double(total)) * 1000).rounded() / 10
                    }
                }
            }

            guard tradingDays.count == 1, let nowStr = tradingDays.first, turnover > 100, exactUp != nil else { throw URLError(.cannotParseResponse) }
            return (ChannelStatus(id: "13_breadth", name: "A 股实时涨跌宽度", ok: true, updated: nowStr, latencyMs: Int(Date().timeIntervalSince(t0) * 1000), note: "腾讯成交 + 新浪5504股二分"), { s in
                guard String(s.capital.breadth.updated.prefix(10)).count != 10 || nowStr >= String(s.capital.breadth.updated.prefix(10)) else { return }
                if turnover > 100 { s.capital.breadth.turnoverYi = (turnover * 10).rounded() / 10 }
                if !idxRows.isEmpty { s.capital.breadth.indices = idxRows }
                if let u = exactUp, let d = exactDown, let f = exactFlat, let r = exactRatio {
                    s.capital.breadth.up = u; s.capital.breadth.down = d; s.capital.breadth.flat = f; s.capital.breadth.upRatio = r
                }
                s.capital.breadth.updated = nowStr
            })
        } catch {
            return (ChannelStatus(id: "13_breadth", name: "A 股实时涨跌宽度", ok: false, updated: "缓存", latencyMs: Int(Date().timeIntervalSince(t0) * 1000), note: "使用快照"), nil)
        }
    }

    private nonisolated func fetchTitanSectorAndStockFlow() async -> (ChannelStatus, ((inout V5Snapshot) -> Void)?) {
        let t0 = Date()
        do {
            guard let uInd = URL(string: "https://vip.stock.finance.sina.com.cn/quotes_service/api/json_v2.php/MoneyFlow.ssl_bkzj_bk?page=1&num=50&sort=netamount&asc=0&fenlei=0"),
                  let uCon = URL(string: "https://vip.stock.finance.sina.com.cn/quotes_service/api/json_v2.php/MoneyFlow.ssl_bkzj_bk?page=1&num=30&sort=netamount&asc=0&fenlei=1"),
                  let uSin = URL(string: "https://vip.stock.finance.sina.com.cn/quotes_service/api/json_v2.php/MoneyFlow.ssl_bkzj_ssggzj?page=1&num=20&sort=netamount&asc=0&bankuai=&shichang="),
                  let uSout = URL(string: "https://vip.stock.finance.sina.com.cn/quotes_service/api/json_v2.php/MoneyFlow.ssl_bkzj_ssggzj?page=1&num=20&sort=netamount&asc=1&bankuai=&shichang=") else {
                throw URLError(.badURL)
            }
            @Sendable func req(_ u: URL) -> URLRequest { var r = URLRequest(url: u); r.setValue("https://finance.sina.com.cn/", forHTTPHeaderField: "Referer"); return r }
            async let bInd = fastSession.data(for: req(uInd))
            async let bCon = fastSession.data(for: req(uCon))
            async let bSin = fastSession.data(for: req(uSin))
            async let bSout = fastSession.data(for: req(uSout))
            let (dInd, _) = try await bInd; let (dCon, _) = try await bCon
            let (dSin, _) = try await bSin; let (dSout, _) = try await bSout

            func parseBk(_ data: Data) -> [TitanSectorRow] {
                guard let arr = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { return [] }
                return arr.compactMap { r in
                    guard let name = r["name"] as? String, let net = Self.numVal(r["netamount"]) else { return nil }
                    return TitanSectorRow(
                        code: (r["category"] as? String) ?? name, name: name,
                        pct: ((Self.numVal(r["avg_changeratio"]) ?? 0) * 10000).rounded() / 100,
                        netYi: ((net / 1e8) * 100).rounded() / 100,
                        netPct: ((Self.numVal(r["ratioamount"]) ?? 0) * 10000).rounded() / 100,
                        leadStock: r["ts_name"] as? String,
                        leadPct: Self.numVal(r["ts_changeratio"]).map { ($0 * 10000).rounded() / 100 }
                    )
                }
            }
            func parseStk(_ data: Data) -> [StockFlowRow] {
                guard let arr = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { return [] }
                return arr.compactMap { r in
                    guard let code = r["symbol"] as? String, let name = r["name"] as? String,
                          let net = Self.numVal(r["netamount"]) else { return nil }
                    return StockFlowRow(
                        code: code, name: name,
                        price: Self.numVal(r["trade"]) ?? 0,
                        pct: ((Self.numVal(r["changeratio"]) ?? 0) * 10000).rounded() / 100,
                        netYi: ((net / 1e8) * 100).rounded() / 100,
                        amountYi: (((Self.numVal(r["amount"]) ?? 0) / 1e8) * 100).rounded() / 100,
                        mainRatio: ((Self.numVal(r["ratioamount"]) ?? 0) * 1000).rounded() / 10
                    )
                }
            }
            let inds = parseBk(dInd), cons = parseBk(dCon), sIn = parseStk(dSin), sOut = parseStk(dSout)
            guard !inds.isEmpty else { throw URLError(.cannotParseResponse) }
            let nowStr = "抓取 " + FastDateFmt.ymdHmsShanghai()
            return (ChannelStatus(id: "14_titanflow", name: "50行业/30概念/个股主力", ok: true, updated: nowStr, latencyMs: Int(Date().timeIntervalSince(t0) * 1000), note: "新浪全市场资金直连"), { s in
                s.capital.sectorFlow.inflow = inds.prefix(10).map { SectorFlowRow(code: $0.code, name: $0.name, pct: $0.pct, netYi: $0.netYi, netPct: $0.netPct) }
                s.capital.sectorFlow.outflow = inds.reversed().prefix(10).map { SectorFlowRow(code: $0.code, name: $0.name, pct: $0.pct, netYi: $0.netYi, netPct: $0.netPct) }
                s.capital.sectorFlow.updated = nowStr
                if s.capital.titanFlow != nil {
                    s.capital.titanFlow?.updated = nowStr
                    s.capital.titanFlow?.industriesAll = inds
                    if !cons.isEmpty { s.capital.titanFlow?.concepts = cons }
                    if !sIn.isEmpty { s.capital.titanFlow?.stockInflow = sIn }
                    if !sOut.isEmpty { s.capital.titanFlow?.stockOutflow = sOut }
                }
            })
        } catch {
            return (ChannelStatus(id: "14_titanflow", name: "50行业/30概念/个股主力", ok: false, updated: "缓存", latencyMs: Int(Date().timeIntervalSince(t0) * 1000), note: "使用快照"), nil)
        }
    }

    private nonisolated func fetchChinaBondsAndUSRates() async -> (ChannelStatus, ((inout V5Snapshot) -> Void)?) {
        let t0 = Date()
        let urlStr = "https://datacenter-web.eastmoney.com/api/data/v1/get?reportName=RPTA_WEB_TREASURYYIELD&columns=SOLAR_DATE,EMM00588704,EMM00166466,EMM00166469,EMM01276014,EMG00001310,EMG00001306&pageSize=120&sortColumns=SOLAR_DATE&sortTypes=-1"
        do {
            guard let url = URL(string: urlStr) else { throw URLError(.badURL) }
            let (bytes, _) = try await fastSession.data(from: url)
            guard let root = try JSONSerialization.jsonObject(with: bytes) as? [String: Any],
                  let rows = (root["result"] as? [String: Any])?["data"] as? [[String: Any]], !rows.isEmpty else {
                throw URLError(.cannotParseResponse)
            }
            var cn2: [TimePoint] = [], cn10: [TimePoint] = [], cn30: [TimePoint] = [], sp: [TimePoint] = [], us10: [TimePoint] = [], us2: [TimePoint] = []
            for r in rows {
                guard let ds = (r["SOLAR_DATE"] as? String)?.prefix(10) else { continue }
                let d = String(ds)
                if let v = Self.numVal(r["EMM00588704"]) { cn2.append(TimePoint(dateStr: d, value: v)) }
                if let v = Self.numVal(r["EMM00166466"]) { cn10.append(TimePoint(dateStr: d, value: v)) }
                if let v = Self.numVal(r["EMM00166469"]) { cn30.append(TimePoint(dateStr: d, value: v)) }
                if let v = Self.numVal(r["EMM01276014"]) { sp.append(TimePoint(dateStr: d, value: v)) }
                if let v = Self.numVal(r["EMG00001310"]) { us10.append(TimePoint(dateStr: d, value: v)) }
                if let v = Self.numVal(r["EMG00001306"]) { us2.append(TimePoint(dateStr: d, value: v)) }
            }
            let latest = cn10.map(\.dateStr).max() ?? ""
            guard !latest.isEmpty else { throw URLError(.cannotParseResponse) }
            return (ChannelStatus(id: "15_bonds", name: "中美国债收益率曲线", ok: true, updated: latest, latencyMs: Int(Date().timeIntervalSince(t0) * 1000), note: "东财国债收益率直连"), { [self] s in
                s.cnMacro.bondCn2.series = self.merge(s.cnMacro.bondCn2.series, cn2, maxKeep: 1200); s.cnMacro.bondCn2.updated = s.cnMacro.bondCn2.series.last?.dateStr ?? ""
                s.cnMacro.bondCn10.series = self.merge(s.cnMacro.bondCn10.series, cn10, maxKeep: 1200); s.cnMacro.bondCn10.updated = s.cnMacro.bondCn10.series.last?.dateStr ?? ""
                s.cnMacro.bondCn30.series = self.merge(s.cnMacro.bondCn30.series, cn30, maxKeep: 1200); s.cnMacro.bondCn30.updated = s.cnMacro.bondCn30.series.last?.dateStr ?? ""
                s.cnMacro.bondSpread.series = self.merge(s.cnMacro.bondSpread.series, sp, maxKeep: 1200); s.cnMacro.bondSpread.updated = s.cnMacro.bondSpread.series.last?.dateStr ?? ""
                if !us10.isEmpty { s.usMacro.us10.series = self.merge(s.usMacro.us10.series, us10, maxKeep: 1500); s.usMacro.us10.updated = us10.map(\.dateStr).max() ?? latest }
                if !us2.isEmpty { s.usMacro.us2.series = self.merge(s.usMacro.us2.series, us2, maxKeep: 1500); s.usMacro.us2.updated = us2.map(\.dateStr).max() ?? latest }
            })
        } catch {
            return (ChannelStatus(id: "15_bonds", name: "中美国债收益率曲线", ok: false, updated: "缓存", latencyMs: Int(Date().timeIntervalSince(t0) * 1000), note: error.localizedDescription), nil)
        }
    }

    private nonisolated func fetchChinaMacroSuite() async -> (ChannelStatus, ((inout V5Snapshot) -> Void)?) {
        let t0 = Date()
        do {
            guard let uM = URL(string: "https://datacenter-web.eastmoney.com/api/data/v1/get?reportName=RPT_ECONOMY_CURRENCY_SUPPLY&columns=REPORT_DATE,CURRENCY_SAME,BASIC_CURRENCY_SAME&pageSize=24&sortColumns=REPORT_DATE&sortTypes=-1"),
                  let uShib = URL(string: "https://datacenter-web.eastmoney.com/api/data/v1/get?reportName=RPT_IMP_INTRESTRATEN&columns=REPORT_DATE,IR_RATE&pageSize=120&sortColumns=REPORT_DATE&sortTypes=-1&filter=(MARKET_CODE=%22001%22)(CURRENCY_CODE=%22CNY%22)(INDICATOR_ID=%22001%22)"),
                  let uFx = URL(string: "https://datacenter-web.eastmoney.com/api/data/v1/get?reportName=RPT_ECONOMY_GOLD_CURRENCY&columns=REPORT_DATE,FOREX&pageSize=24&sortColumns=REPORT_DATE&sortTypes=-1"),
                  let uTrade = URL(string: "https://datacenter-web.eastmoney.com/api/data/v1/get?reportName=RPT_ECONOMY_CUSTOMS&columns=REPORT_DATE,EXIT_BASE_SAME,IMPORT_BASE_SAME&pageSize=24&sortColumns=REPORT_DATE&sortTypes=-1"),
                  let uRet = URL(string: "https://datacenter-web.eastmoney.com/api/data/v1/get?reportName=RPT_ECONOMY_TOTAL_RETAIL&columns=REPORT_DATE,RETAIL_TOTAL_SAME&pageSize=24&sortColumns=REPORT_DATE&sortTypes=-1"),
                  let uFai = URL(string: "https://datacenter-web.eastmoney.com/api/data/v1/get?reportName=RPT_ECONOMY_ASSET_INVEST&columns=REPORT_DATE,BASE_SAME&pageSize=24&sortColumns=REPORT_DATE&sortTypes=-1") else {
                throw URLError(.badURL)
            }
            async let bM = fastSession.data(from: uM)
            async let bShib = fastSession.data(from: uShib)
            async let bFx = try? fastSession.data(from: uFx)
            async let bTrade = try? fastSession.data(from: uTrade)
            async let bRet = try? fastSession.data(from: uRet)
            async let bFai = try? fastSession.data(from: uFai)
            let (dM, _) = try await bM; let (dShib, _) = try await bShib
            let dFx = (await bFx)?.0; let dTrade = (await bTrade)?.0
            let dRet = (await bRet)?.0; let dFai = (await bFai)?.0

            var m1: [TimePoint] = [], m2: [TimePoint] = [], shib: [TimePoint] = []
            var fx: [TimePoint] = [], expPts: [TimePoint] = [], impPts: [TimePoint] = [], retPts: [TimePoint] = [], faiPts: [TimePoint] = []
            if let root = try? JSONSerialization.jsonObject(with: dM) as? [String: Any],
               let rows = (root["result"] as? [String: Any])?["data"] as? [[String: Any]] {
                for r in rows {
                    guard let ds = (r["REPORT_DATE"] as? String)?.prefix(7) else { continue }
                    if let v = Self.numVal(r["CURRENCY_SAME"]) { m1.append(TimePoint(dateStr: String(ds), value: v)) }
                    if let v = Self.numVal(r["BASIC_CURRENCY_SAME"]) { m2.append(TimePoint(dateStr: String(ds), value: v)) }
                }
            }
            if let root = try? JSONSerialization.jsonObject(with: dShib) as? [String: Any],
               let rows = (root["result"] as? [String: Any])?["data"] as? [[String: Any]] {
                for r in rows {
                    guard let ds = (r["REPORT_DATE"] as? String)?.prefix(10) else { continue }
                    if let v = Self.numVal(r["IR_RATE"]) { shib.append(TimePoint(dateStr: String(ds), value: v)) }
                }
            }
            if let dFx = dFx, let root = try? JSONSerialization.jsonObject(with: dFx) as? [String: Any],
               let rows = (root["result"] as? [String: Any])?["data"] as? [[String: Any]] {
                for r in rows {
                    guard let ds = (r["REPORT_DATE"] as? String)?.prefix(7), let v = Self.numVal(r["FOREX"]) else { continue }
                    fx.append(TimePoint(dateStr: String(ds), value: v))
                }
            }
            if let dTrade = dTrade, let root = try? JSONSerialization.jsonObject(with: dTrade) as? [String: Any],
               let rows = (root["result"] as? [String: Any])?["data"] as? [[String: Any]] {
                for r in rows {
                    guard let ds = (r["REPORT_DATE"] as? String)?.prefix(7) else { continue }
                    if let v = Self.numVal(r["EXIT_BASE_SAME"]) { expPts.append(TimePoint(dateStr: String(ds), value: v)) }
                    if let v = Self.numVal(r["IMPORT_BASE_SAME"]) { impPts.append(TimePoint(dateStr: String(ds), value: v)) }
                }
            }
            if let dRet = dRet, let root = try? JSONSerialization.jsonObject(with: dRet) as? [String: Any],
               let rows = (root["result"] as? [String: Any])?["data"] as? [[String: Any]] {
                for r in rows {
                    guard let ds = (r["REPORT_DATE"] as? String)?.prefix(7), let v = Self.numVal(r["RETAIL_TOTAL_SAME"]) else { continue }
                    retPts.append(TimePoint(dateStr: String(ds), value: v))
                }
            }
            if let dFai = dFai, let root = try? JSONSerialization.jsonObject(with: dFai) as? [String: Any],
               let rows = (root["result"] as? [String: Any])?["data"] as? [[String: Any]] {
                for r in rows {
                    guard let ds = (r["REPORT_DATE"] as? String)?.prefix(7), let v = Self.numVal(r["BASE_SAME"]) else { continue }
                    faiPts.append(TimePoint(dateStr: String(ds), value: v))
                }
            }
            let latest = shib.map(\.dateStr).max() ?? m2.map(\.dateStr).max() ?? ""
            guard !latest.isEmpty else { throw URLError(.cannotParseResponse) }
            return (ChannelStatus(id: "16_cnmacro", name: "中国全量宏观(M1/M2/SHIBOR/外储/进出口/社零/固投)", ok: true, updated: latest, latencyMs: Int(Date().timeIntervalSince(t0) * 1000), note: "东财宏观中心 6 路并发直连"), { [self] s in
                if !m1.isEmpty { s.cnMacro.m1yoy = self.merge(s.cnMacro.m1yoy, m1, maxKeep: 240) }
                if !m2.isEmpty { s.cnMacro.m2yoy = self.merge(s.cnMacro.m2yoy, m2, maxKeep: 240) }
                if !shib.isEmpty {
                    let prevShib = s.cnEconomy?.shiborOn ?? []
                    s.cnEconomy?.shiborOn = self.merge(prevShib, shib, maxKeep: 240)
                }
                if !fx.isEmpty {
                    let prevFx = s.cnEconomy?.forexReserve ?? []
                    s.cnEconomy?.forexReserve = self.merge(prevFx, fx, maxKeep: 160)
                }
                if !expPts.isEmpty {
                    let prevExp = s.cnEconomy?.exportYoy ?? []
                    s.cnEconomy?.exportYoy = self.merge(prevExp, expPts, maxKeep: 160)
                }
                if !impPts.isEmpty {
                    let prevImp = s.cnEconomy?.importYoy ?? []
                    s.cnEconomy?.importYoy = self.merge(prevImp, impPts, maxKeep: 160)
                }
                if !retPts.isEmpty {
                    let prevRet = s.cnEconomy?.retailYoy ?? []
                    s.cnEconomy?.retailYoy = self.merge(prevRet, retPts, maxKeep: 160)
                }
                if !faiPts.isEmpty {
                    let prevFai = s.cnEconomy?.faiYoy ?? []
                    s.cnEconomy?.faiYoy = self.merge(prevFai, faiPts, maxKeep: 160)
                }
            })
        } catch {
            return (ChannelStatus(id: "16_cnmacro", name: "中国全量宏观(M1/M2/SHIBOR/外储/进出口/社零/固投)", ok: false, updated: "缓存", latencyMs: Int(Date().timeIntervalSince(t0) * 1000), note: error.localizedDescription), nil)
        }
    }

    private nonisolated func fetchLiveBTC() async -> (ChannelStatus, ((inout V5Snapshot) -> Void)?) {
        let t0 = Date()
        // Primary: Bitstamp -> Fallback: Gate.io
        if let url = URL(string: "https://www.bitstamp.net/api/v2/ohlc/btcusd/?step=86400&limit=60"),
           let (bytes, _) = try? await fastSession.data(from: url),
           let root = try? JSONSerialization.jsonObject(with: bytes) as? [String: Any],
           let ohlc = (root["data"] as? [String: Any])?["ohlc"] as? [[String: Any]], !ohlc.isEmpty {
            let pts: [TimePoint] = ohlc.compactMap { x in
                guard let ts = Self.numVal(x["timestamp"]), let c = Self.numVal(x["close"]), c > 0 else { return nil }
                return TimePoint(dateStr: FastDateFmt.ymdShanghai(Date(timeIntervalSince1970: ts)), value: (c * 10).rounded() / 10)
            }
            if let last = pts.last {
                return (ChannelStatus(id: "17_btc", name: "比特币 BTC (7×24)", ok: true, updated: last.dateStr, latencyMs: Int(Date().timeIntervalSince(t0) * 1000), note: "Bitstamp 全球直连"), { [self] s in
                    s.markets.btc.series = self.merge(s.markets.btc.series, pts, maxKeep: 1800)
                    s.markets.btc.updated = s.markets.btc.series.last?.dateStr ?? ""
                })
            }
        }
        return (ChannelStatus(id: "17_btc", name: "比特币 BTC (7×24)", ok: false, updated: "缓存", latencyMs: Int(Date().timeIntervalSince(t0) * 1000), note: "网络受限用快照"), nil)
    }

    private nonisolated func fetchLiveVIX() async -> (ChannelStatus, ((inout V5Snapshot) -> Void)?) {
        let t0 = Date()
        let uStr = "https://quote.cnbc.com/quote-html-webservice/restQuote/symbolType/symbol?symbols=.VIX&requestMethod=itv&noform=1&partnerId=2&fund=1&exthrs=1&output=json"
        do {
            guard let url = URL(string: uStr) else { throw URLError(.badURL) }
            let (bytes, _) = try await fastSession.data(from: url)
            guard let root = try JSONSerialization.jsonObject(with: bytes) as? [String: Any],
                  let q = ((root["FormattedQuoteResult"] as? [String: Any])?["FormattedQuote"] as? [[String: Any]])?.first,
                  let val = Self.numVal(q["last"]), let rawDt = q["last_time"] as? String, rawDt.count >= 10 else {
                throw URLError(.cannotParseResponse)
            }
            let dt = String(rawDt.prefix(10))
            return (ChannelStatus(id: "18_vix", name: "VIX 恐慌指数", ok: true, updated: dt, latencyMs: Int(Date().timeIntervalSince(t0) * 1000), note: "CNBC 实时报价"), { [self] s in
                s.markets.vix.series = self.merge(s.markets.vix.series, [TimePoint(dateStr: dt, value: (val * 100).rounded() / 100)], maxKeep: 1500)
                s.markets.vix.updated = dt
            })
        } catch {
            return (ChannelStatus(id: "18_vix", name: "VIX 恐慌指数", ok: false, updated: "缓存", latencyMs: Int(Date().timeIntervalSince(t0) * 1000), note: "海外源降级快照"), nil)
        }
    }

    private nonisolated func fetchUSTreasuryTIPS() async -> (ChannelStatus, ((inout V5Snapshot) -> Void)?) {
        let t0 = Date()
        let yr = Calendar.current.component(.year, from: Date())
        let uStr = "https://home.treasury.gov/resource-center/data-chart-center/interest-rates/daily-treasury-rates.csv/\(yr)/all?type=daily_treasury_real_yield_curve&field_tdr_date_value=\(yr)&page&_format=csv"
        do {
            guard let url = URL(string: uStr) else { throw URLError(.badURL) }
            let (bytes, _) = try await fastSession.data(from: url)
            guard let txt = String(data: bytes, encoding: .utf8) else { throw URLError(.cannotParseResponse) }
            let lines = txt.split(separator: "\n").map(String.init)
            guard lines.count >= 2 else { throw URLError(.cannotParseResponse) }
            let head = lines[0].split(separator: ",").map { $0.replacingOccurrences(of: "\"", with: "").trimmingCharacters(in: .whitespaces).uppercased() }
            guard let idx10 = head.firstIndex(where: { $0.hasPrefix("10 YR") }) else { throw URLError(.cannotParseResponse) }
            var pts: [TimePoint] = []
            for ln in lines.dropFirst() {
                let cols = ln.split(separator: ",").map { $0.replacingOccurrences(of: "\"", with: "").trimmingCharacters(in: .whitespaces) }
                if cols.count > idx10, let v = Double(cols[idx10]) {
                    let dp = cols[0].split(separator: "/")
                    if dp.count == 3, let m = Int(dp[0]), let d = Int(dp[1]) {
                        pts.append(TimePoint(dateStr: String(format: "%@-%02d-%02d", String(dp[2]), m, d), value: (v * 100).rounded() / 100))
                    }
                }
            }
            guard let last = pts.max(by: { $0.dateStr < $1.dateStr }) else { throw URLError(.cannotParseResponse) }
            return (ChannelStatus(id: "19_tips", name: "美国 10Y TIPS 实际利率", ok: true, updated: last.dateStr, latencyMs: Int(Date().timeIntervalSince(t0) * 1000), note: "US Treasury 官网直连"), { [self] s in
                s.usMacro.realYield.series = self.merge(s.usMacro.realYield.series, pts, maxKeep: 1500)
                s.usMacro.realYield.updated = s.usMacro.realYield.series.last?.dateStr ?? ""
            })
        } catch {
            return (ChannelStatus(id: "19_tips", name: "美国 10Y TIPS 实际利率", ok: false, updated: "缓存", latencyMs: Int(Date().timeIntervalSince(t0) * 1000), note: "海外源降级快照"), nil)
        }
    }

    private nonisolated func fetchUSNationalDebt() async -> (ChannelStatus, ((inout V5Snapshot) -> Void)?) {
        let t0 = Date()
        let uStr = "https://api.fiscaldata.treasury.gov/services/api/fiscal_service/v2/accounting/od/debt_to_penny?sort=-record_date&page[size]=60&fields=record_date,tot_pub_debt_out_amt"
        do {
            guard let url = URL(string: uStr) else { throw URLError(.badURL) }
            let (bytes, _) = try await fastSession.data(from: url)
            guard let root = try JSONSerialization.jsonObject(with: bytes) as? [String: Any],
                  let rows = root["data"] as? [[String: Any]], !rows.isEmpty else { throw URLError(.cannotParseResponse) }
            let pts: [TimePoint] = rows.compactMap { r in
                guard let dt = r["record_date"] as? String, let v = Self.numVal(r["tot_pub_debt_out_amt"]) else { return nil }
                return TimePoint(dateStr: String(dt.prefix(10)), value: ((v / 1e12) * 100).rounded() / 100)
            }
            guard let last = pts.max(by: { $0.dateStr < $1.dateStr }) else { throw URLError(.cannotParseResponse) }
            return (ChannelStatus(id: "20_debt", name: "美国联邦总国债", ok: true, updated: last.dateStr, latencyMs: Int(Date().timeIntervalSince(t0) * 1000), note: "US FiscalData 直连"), { [self] s in
                s.usMacro.debt.series = self.merge(s.usMacro.debt.series, pts, maxKeep: 1000)
                s.usMacro.debt.updated = s.usMacro.debt.series.last?.dateStr ?? ""
            })
        } catch {
            return (ChannelStatus(id: "20_debt", name: "美国联邦总国债", ok: false, updated: "缓存", latencyMs: Int(Date().timeIntervalSince(t0) * 1000), note: "海外源降级快照"), nil)
        }
    }

    /// 21 路：中国实体经济全维实时续更（PMI 制造业/非制造业、CPI 同比/环比、PPI 同比、1Y/5Y LPR、GDP 同比、新增人民币贷款）
    private nonisolated func fetchChinaRealEconomySuite() async -> (ChannelStatus, ((inout V5Snapshot) -> Void)?) {
        let t0 = Date()
        do {
            guard let uPmi = URL(string: "https://datacenter-web.eastmoney.com/api/data/v1/get?reportName=RPT_ECONOMY_PMI&columns=REPORT_DATE,MAKE_INDEX,NMAKE_INDEX&pageSize=24&sortColumns=REPORT_DATE&sortTypes=-1"),
                  let uCpi = URL(string: "https://datacenter-web.eastmoney.com/api/data/v1/get?reportName=RPT_ECONOMY_CPI&columns=REPORT_DATE,NATIONAL_SAME,NATIONAL_SEQUENTIAL&pageSize=24&sortColumns=REPORT_DATE&sortTypes=-1"),
                  let uPpi = URL(string: "https://datacenter-web.eastmoney.com/api/data/v1/get?reportName=RPT_ECONOMY_PPI&columns=REPORT_DATE,BASE_SAME&pageSize=24&sortColumns=REPORT_DATE&sortTypes=-1"),
                  let uLpr = URL(string: "https://datacenter-web.eastmoney.com/api/data/v1/get?reportName=RPTA_WEB_RATE&columns=TRADE_DATE,LPR1Y,LPR5Y&pageSize=24&sortColumns=TRADE_DATE&sortTypes=-1"),
                  let uGdp = URL(string: "https://datacenter-web.eastmoney.com/api/data/v1/get?reportName=RPT_ECONOMY_GDP&columns=REPORT_DATE,SUM_SAME&pageSize=16&sortColumns=REPORT_DATE&sortTypes=-1"),
                  let uLoan = URL(string: "https://datacenter-web.eastmoney.com/api/data/v1/get?reportName=RPT_ECONOMY_RMB_LOAN&columns=REPORT_DATE,RMB_LOAN&pageSize=24&sortColumns=REPORT_DATE&sortTypes=-1") else {
                throw URLError(.badURL)
            }
            async let bPmi = try? fastSession.data(from: uPmi)
            async let bCpi = try? fastSession.data(from: uCpi)
            async let bPpi = try? fastSession.data(from: uPpi)
            async let bLpr = try? fastSession.data(from: uLpr)
            async let bGdp = try? fastSession.data(from: uGdp)
            async let bLoan = try? fastSession.data(from: uLoan)

            let dPmi = (await bPmi)?.0; let dCpi = (await bCpi)?.0; let dPpi = (await bPpi)?.0
            let dLpr = (await bLpr)?.0; let dGdp = (await bGdp)?.0; let dLoan = (await bLoan)?.0

            func parseRows(_ data: Data?) -> [[String: Any]] {
                guard let data = data,
                      let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                      let rows = (root["result"] as? [String: Any])?["data"] as? [[String: Any]] else { return [] }
                return rows
            }

            var pmiM: [TimePoint] = [], pmiN: [TimePoint] = []
            for r in parseRows(dPmi) {
                guard let ds = (r["REPORT_DATE"] as? String)?.prefix(7) else { continue }
                if let v = Self.numVal(r["MAKE_INDEX"]) { pmiM.append(TimePoint(dateStr: String(ds), value: v)) }
                if let v = Self.numVal(r["NMAKE_INDEX"]) { pmiN.append(TimePoint(dateStr: String(ds), value: v)) }
            }
            var cpiY: [TimePoint] = [], cpiM: [TimePoint] = []
            for r in parseRows(dCpi) {
                guard let ds = (r["REPORT_DATE"] as? String)?.prefix(7) else { continue }
                if let v = Self.numVal(r["NATIONAL_SAME"]) { cpiY.append(TimePoint(dateStr: String(ds), value: v)) }
                if let v = Self.numVal(r["NATIONAL_SEQUENTIAL"]) { cpiM.append(TimePoint(dateStr: String(ds), value: v)) }
            }
            var ppiY: [TimePoint] = []
            for r in parseRows(dPpi) {
                guard let ds = (r["REPORT_DATE"] as? String)?.prefix(7), let v = Self.numVal(r["BASE_SAME"]) else { continue }
                ppiY.append(TimePoint(dateStr: String(ds), value: v))
            }
            var lpr1: [TimePoint] = [], lpr5: [TimePoint] = []
            for r in parseRows(dLpr) {
                guard let ds = (r["TRADE_DATE"] as? String)?.prefix(10) else { continue }
                if let v = Self.numVal(r["LPR1Y"]) { lpr1.append(TimePoint(dateStr: String(ds), value: v)) }
                if let v = Self.numVal(r["LPR5Y"]) { lpr5.append(TimePoint(dateStr: String(ds), value: v)) }
            }
            var gdpY: [TimePoint] = []
            for r in parseRows(dGdp) {
                guard let ds = (r["REPORT_DATE"] as? String)?.prefix(7), let v = Self.numVal(r["SUM_SAME"]) else { continue }
                gdpY.append(TimePoint(dateStr: String(ds), value: v))
            }
            var loans: [TimePoint] = []
            for r in parseRows(dLoan) {
                guard let ds = (r["REPORT_DATE"] as? String)?.prefix(7), let v = Self.numVal(r["RMB_LOAN"]) else { continue }
                loans.append(TimePoint(dateStr: String(ds), value: (v * 10.0).rounded() / 10.0))
            }

            let latest = lpr1.map(\.dateStr).max() ?? pmiM.map(\.dateStr).max() ?? cpiY.map(\.dateStr).max() ?? ""
            guard !latest.isEmpty else { throw URLError(.cannotParseResponse) }
            return (ChannelStatus(id: "21_cn_real_econ", name: "中国 PMI/CPI/PPI/LPR/GDP/社融", ok: true, updated: latest, latencyMs: Int(Date().timeIntervalSince(t0) * 1000), note: "东财实体经济 6 路直连"), { [self] s in
                if !pmiM.isEmpty { let p = s.cnEconomy?.pmiMfg ?? []; s.cnEconomy?.pmiMfg = self.merge(p, pmiM, maxKeep: 120) }
                if !pmiN.isEmpty { let p = s.cnEconomy?.pmiNonMfg ?? []; s.cnEconomy?.pmiNonMfg = self.merge(p, pmiN, maxKeep: 120) }
                if !cpiY.isEmpty { let p = s.cnEconomy?.cpiYoy ?? []; s.cnEconomy?.cpiYoy = self.merge(p, cpiY, maxKeep: 120) }
                if !cpiM.isEmpty { let p = s.cnEconomy?.cpiMom ?? []; s.cnEconomy?.cpiMom = self.merge(p, cpiM, maxKeep: 120) }
                if !ppiY.isEmpty { let p = s.cnEconomy?.ppiYoy ?? []; s.cnEconomy?.ppiYoy = self.merge(p, ppiY, maxKeep: 120) }
                if !lpr1.isEmpty { let p = s.cnEconomy?.lpr1y ?? []; s.cnEconomy?.lpr1y = self.merge(p, lpr1, maxKeep: 150) }
                if !lpr5.isEmpty { let p = s.cnEconomy?.lpr5y ?? []; s.cnEconomy?.lpr5y = self.merge(p, lpr5, maxKeep: 150) }
                if !gdpY.isEmpty { let p = s.cnEconomy?.gdpYoy ?? []; s.cnEconomy?.gdpYoy = self.merge(p, gdpY, maxKeep: 80) }
                if !loans.isEmpty { let p = s.cnEconomy?.newLoans ?? []; s.cnEconomy?.newLoans = self.merge(p, loans, maxKeep: 120) }
                s.cnEconomy?.updated = latest
            })
        } catch {
            return (ChannelStatus(id: "21_cn_real_econ", name: "中国 PMI/CPI/PPI/LPR/GDP/社融", ok: false, updated: "缓存", latencyMs: Int(Date().timeIntervalSince(t0) * 1000), note: "使用快照"), nil)
        }
    }

    /// 22 路：云端每日自动刷新快照热同步（GitHub Actions 每日定时更新的 63 指数估值 / GLI-CLI / 联储 / 宏观全库）
    private nonisolated func fetchCloudBaselineSync(force: Bool = false) async -> (ChannelStatus, ((inout V5Snapshot) -> Void)?) {
        let t0 = Date()
        let key = "lr_cloud_baseline_last_epoch_v9"
        let lastEpoch = UserDefaults.standard.double(forKey: key)
        let cooldown: TimeInterval = force ? 300 : 3600 * 4
        if Date().timeIntervalSince1970 - lastEpoch < cooldown {
            let note = force ? "5分钟内已同步" : "4小时内已同步"
            return (ChannelStatus(id: "22_cloud_baseline", name: "云端每日宏观与估值快照", ok: true, updated: note, latencyMs: 1, note: "自动免重装热同步"), nil)
        }
        let urls = [
            "https://cdn.jsdelivr.net/gh/2297603524/liquidity-radar-ios@main/LiquidityRadar/Resources/baseline.json?t=\(Int(Date().timeIntervalSince1970))",
            "https://raw.githubusercontent.com/2297603524/liquidity-radar-ios/main/LiquidityRadar/Resources/baseline.json?t=\(Int(Date().timeIntervalSince1970))"
        ]
        for uStr in urls {
            guard let url = URL(string: uStr) else { continue }
            do {
                let (bytes, resp) = try await cloudSnapshotSession.data(from: url)
                guard let http = resp as? HTTPURLResponse, http.statusCode == 200, bytes.count > 100_000 else { continue }
                let cloud = try JSONDecoder().decode(V5Snapshot.self, from: bytes)
                UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: key)
                let upd = String(cloud.generatedAt.prefix(10))
                return (ChannelStatus(id: "22_cloud_baseline", name: "云端每日宏观与估值快照", ok: true, updated: upd, latencyMs: Int(Date().timeIntervalSince(t0) * 1000), note: "指数估值/联储/GLI云端热同步"), { s in
                    if cloud.generatedAt > s.generatedAt { s.generatedAt = cloud.generatedAt }
                    if cloud.eva.date >= s.eva.date && !cloud.eva.items.isEmpty {
                        var merged = cloud.eva
                        Self.sanitizeAndMergeEva(&merged, fallback: s.eva)
                        for idx in merged.items.indices {
                            let code = merged.items[idx].code
                            if let local = s.eva.items.first(where: { $0.code == code }),
                               let day = local.peAsOf, day >= (merged.items[idx].peAsOf ?? merged.date) {
                                merged.items[idx] = local
                            }
                        }
                        s.eva = merged
                    }
                    if cloud.fed.updated >= s.fed.updated && !cloud.fed.series.isEmpty {
                        s.fed = cloud.fed
                    }
                    if !cloud.capital.etf.funds.isEmpty {
                        Self.mergeEtfPack(&s.capital.etf, incoming: cloud.capital.etf)
                    }
                    // 按各模块真实数据日期比较，避免本地 refreshAll 覆盖 generatedAt 后阻断云端日更合并
                    let cloudGliDate = cloud.liquidityV2.gli.series.last?.dateStr ?? cloud.liquidityV2.gli.date
                    let localGliDate = s.liquidityV2.gli.series.last?.dateStr ?? s.liquidityV2.gli.date
                    let cloudCliDate = cloud.liquidityV2.cli.series.last?.dateStr ?? cloud.liquidityV2.cli.date
                    let localCliDate = s.liquidityV2.cli.series.last?.dateStr ?? s.liquidityV2.cli.date
                    if !cloud.liquidityV2.gli.series.isEmpty && (cloudGliDate >= localGliDate || cloudCliDate >= localCliDate) {
                        s.liquidityV2 = cloud.liquidityV2
                    }
                    let cloudNetDate = cloud.netLiquidity.net.last?.dateStr ?? cloud.netLiquidity.updated
                    let localNetDate = s.netLiquidity.net.last?.dateStr ?? s.netLiquidity.updated
                    if !cloud.netLiquidity.net.isEmpty && cloudNetDate >= localNetDate {
                        s.netLiquidity = cloud.netLiquidity
                    }
                    if let q = cloud.quant, (s.quant?.updated ?? "") <= q.updated {
                        s.quant = q
                    }
                    if let ch = cloud.capital.chips.trend.last, (s.capital.chips.trend.last?.dateStr ?? "") <= ch.dateStr {
                        s.capital.chips = cloud.capital.chips
                    }
                })
            } catch {
                continue
            }
        }
        return (ChannelStatus(id: "22_cloud_baseline", name: "云端每日宏观与估值快照", ok: false, updated: "本地基准", latencyMs: Int(Date().timeIntervalSince(t0) * 1000), note: "使用内置快照"), nil)
    }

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
