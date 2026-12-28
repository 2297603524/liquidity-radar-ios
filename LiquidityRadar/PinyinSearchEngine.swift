import Foundation

// MARK: - 观潮 v12.0 顶级金融终端全库拼音秒搜引擎（支持首字母缩写如 zjky → 紫金矿业/招金矿业、期货/指数缩写、代码与中文多维相关性排序）

enum OmniSearchCategory: String, CaseIterable, Identifiable {
    case all = "全部"
    case stock = "A股"
    case index = "指数"
    case etf = "ETF"
    case global = "全球期货"
    case cbond = "可转债"
    case valuation = "估值"
    case macro = "宏观"
    case industry = "行业"
    case research = "研报危机"

    var id: String { rawValue }
}

enum OmniSearchKind: String, Hashable {
    case catalog
    case stock
    case etf
    case flagship
    case cbond
    case valuation
    case industry
    case chapter
    case crisis

    var category: OmniSearchCategory {
        switch self {
        case .stock:     return .stock
        case .etf:       return .etf
        case .flagship:  return .global
        case .cbond:     return .cbond
        case .valuation: return .valuation
        case .industry:  return .industry
        case .chapter, .crisis: return .research
        case .catalog:   return .macro
        }
    }

    var badgeText: String {
        switch self {
        case .catalog:   return "宏观/指数"
        case .stock:     return "A股"
        case .etf:       return "ETF"
        case .flagship:  return "全球"
        case .cbond:     return "转债"
        case .valuation: return "估值"
        case .industry:  return "行业"
        case .chapter:   return "书库"
        case .crisis:    return "危机"
        }
    }
}

struct OmniSearchEntry: Identifiable, Hashable {
    let id: String
    let kind: OmniSearchKind
    let category: OmniSearchCategory
    let code: String
    let symbol: String
    let name: String
    let subtitle: String
    let market: String
    let currency: String
    let price: Double
    let pct: Double
    let weightMetric: Double   // 成交额/市值权重，用于同分排序把紫金矿业等龙头排最前
    let initials: String       // 拼音首字母，如 "zjky"
    let fullPinyin: String     // 完整无音调拼音，如 "zijinkuangye"
    let aliases: String        // 额外常用金融缩写别名，如 "au gc hj gold"
    let extraTargetSymbol: String // 可转债正股等附加目标
    let extraTargetName: String

    var watchItem: UniversalWatchItem? {
        switch kind {
        case .catalog:
            return UniversalWatchItem(kind: .catalog, key: symbol, title: name, subtitle: subtitle, market: "MACRO", currency: currency)
        case .stock:
            return UniversalWatchItem(kind: .stock, key: symbol, title: name, subtitle: subtitle, market: "CN", currency: "¥", extraCode: code)
        case .etf:
            return UniversalWatchItem(kind: .etf, key: symbol, title: name, subtitle: subtitle, market: "ETF", currency: "¥", extraCode: code)
        case .flagship:
            return UniversalWatchItem(kind: .global, key: symbol, title: name, subtitle: subtitle, market: market, currency: currency, extraCode: code)
        case .valuation:
            return UniversalWatchItem(kind: .valuation, key: code, title: name, subtitle: subtitle, market: "EVA", currency: "", extraCode: code)
        case .industry:
            return UniversalWatchItem(kind: .sector, key: symbol, title: name, subtitle: subtitle, market: "SECTOR", currency: "", extraCode: symbol)
        case .cbond, .chapter, .crisis:
            return nil
        }
    }
}

enum PinyinHelper {
    private static let polyphoneOverrides: [(String, String)] = [
        ("银行", "yh"), ("重庆", "cq"), ("长春", "cc"), ("长沙", "cs"),
        ("长城", "cc"), ("长安", "ca"), ("长电", "cd"), ("长江", "cj"),
        ("厦门", "xm"), ("西藏", "xz"), ("乐视", "ls"), ("乐普", "lp"),
        ("中行", "zh"), ("建行", "jh"), ("工行", "gh"), ("农行", "nh"),
        ("招行", "zh"), ("兴业", "xy"), ("重工", "zg"), ("重汽", "zq")
    ]

    /// 使用系统 CoreFoundation CFStringTransform 将中文转为首字母缩写与全拼（0 第三方依赖，覆盖全部汉字）
    static func initialsAndFull(_ text: String) -> (initials: String, full: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return ("", "") }

        // 纯 ASCII 直接返回
        if trimmed.unicodeScalars.allSatisfy({ $0.isASCII }) {
            let low = trimmed.lowercased().filter { $0.isLetter || $0.isNumber }
            return (low, low)
        }

        let mutable = NSMutableString(string: trimmed) as CFMutableString
        CFStringTransform(mutable, nil, kCFStringTransformToLatin, false)
        CFStringTransform(mutable, nil, kCFStringTransformStripDiacritics, false)
        let latin = (mutable as String).lowercased()

        var initials = ""
        var full = ""
        let tokens = latin.components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }
        for tok in tokens {
            if let first = tok.first {
                initials.append(first)
            }
            full.append(tok)
        }

        // 常见金融多音字首字母补充（如 "银行" 可能是 yx/yh）
        var altInitials = initials
        for (zh, py) in polyphoneOverrides where trimmed.contains(zh) {
            if !altInitials.contains(py) {
                altInitials.append(" ")
                altInitials.append(py)
            }
        }
        return (altInitials, full)
    }

    /// 快捷匹配：用于各页面本地过滤框（支持中文、代码、拼音首字母、全拼）
    static func matches(query: String, name: String, code: String = "", extra: String = "") -> Bool {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return true }
        if name.lowercased().contains(q) || code.lowercased().contains(q) || extra.lowercased().contains(q) {
            return true
        }
        if q.unicodeScalars.allSatisfy({ $0.isASCII }) {
            let (ini, full) = initialsAndFull(name)
            if ini.contains(q) || full.contains(q) { return true }
            if !extra.isEmpty {
                let (eIni, eFull) = initialsAndFull(extra)
                if eIni.contains(q) || eFull.contains(q) { return true }
            }
        }
        return false
    }
}

final class PinyinSearchEngine {
    static let shared = PinyinSearchEngine()

    private let lock = NSLock()
    private let buildLock = NSLock()

    func invalidate() {
        buildLock.lock(); defer { buildLock.unlock() }
        lock.lock(); defer { lock.unlock() }
        isBuilt = false
        staticEntries = []
    }
    private var staticEntries: [OmniSearchEntry] = []
    private var isBuilt: Bool = false

    private init() {}

    private static let catalogAliases: [String: String] = [
        "gold": "au gc hj huangjin comex gold",
        "silver": "ag si by baiyin silver",
        "oil": "cl wti yy yuanyou oil",
        "brent": "blt brent yy yuanyou",
        "natgas": "ng trq tianranqi gas",
        "copper": "cu hg tong comex copper",
        "sh000001": "szzs shangzheng dapan 000001",
        "hs300": "hs300 hushen300 000300 300",
        "sh000510": "zza500 a500 000510",
        "sh000016": "sz50 shangzheng50 000016",
        "sz399001": "szcz shencheng 399001",
        "sz399006": "cyb cybz chuangyeban 399006",
        "sh000688": "kc50 kechuang50 000688",
        "sh000698": "kc100 kechuang100 000698",
        "bj899050": "bz50 beizheng50 899050",
        "sh000905": "zz500 zhongzheng500 000905",
        "sh000852": "zz1000 zhongzheng1000 000852",
        "sz399303": "gz2000 guozheng2000 399303",
        "sh000922": "zzhl hongli 000922",
        "hkHSI": "hz hsi hengzhi hengsheng",
        "hkHSTECH": "hskj hstech hengshengkeji",
        "nasdaq": "nz ndx qqq nasdaq nasidake",
        "usINX": "bp500 spx spy sp500 biaopu",
        "usDJI": "dqs dji dajiangsi",
        "dxy": "myzs dxy meiyuan",
        "usdcnh": "rmb cnh renminbi huilv",
        "btc": "btb btc bitcoin bitebi",
        "vix": "khzs vix konghuang",
        "realYield": "tips sjll shijililv",
        "netLiq": "jldx netliq meiyuan",
        "hs300Erp": "erp gzerp guzhai",
        "margin": "lr liangrong rongzi"
    ]

    private static let indexCatalogIds: Set<String> = [
        "sh000001", "hs300", "sh000510", "sh000016", "sz399001", "sz399006",
        "sh000688", "sh000698", "bj899050", "sh000905", "sh000852", "sz399303", "sh000922",
        "sh000993", "sz399417", "sz399967", "sz399997", "sh000932", "sz399989", "sh000991",
        "sz399975", "sz399986", "sh000819", "hkHSI", "hkHSTECH", "nasdaq", "usINX", "usDJI"
    ]

    /// 确保全库拼音索引已构建（后台调用，约 60–90ms 一次性完成，后续搜索 < 3ms）
    func ensureIndexBuilt() {
        buildLock.lock(); defer { buildLock.unlock() }
        lock.lock()
        let ready = isBuilt
        lock.unlock()
        if ready { return }

        var built: [OmniSearchEntry] = []
        built.reserveCapacity(8600)

        // 1. 61 项核心宏观、指数与大宗期货
        for d in MarketStore.catalog {
            let (ini, full) = PinyinHelper.initialsAndFull(d.title)
            let isIdx = Self.indexCatalogIds.contains(d.id)
            built.append(OmniSearchEntry(
                id: "cat:\(d.id)",
                kind: .catalog,
                category: isIdx ? .index : .macro,
                code: d.id,
                symbol: d.id,
                name: d.title,
                subtitle: d.subtitle,
                market: isIdx ? "IDX" : "MACRO",
                currency: d.unit,
                price: 0,
                pct: 0,
                weightMetric: isIdx ? 950 : 800,
                initials: ini,
                fullPinyin: full,
                aliases: Self.catalogAliases[d.id] ?? "",
                extraTargetSymbol: "",
                extraTargetName: ""
            ))
        }

        // 2. 527 全球旗舰（美股 / 港股 / A股核心 / 期货外汇 / 加密）
        for u in UniverseDB.shared.queryUniverseAssets(market: "ALL", query: "", sortBy: "trend") {
            let (ini, full) = PinyinHelper.initialsAndFull(u.name)
            let cur: String = {
                switch u.market {
                case "US", "CRYPTO": return "$"
                case "HK": return "HK$"
                case "FUT": return u.symbol.hasSuffix("0") ? "¥" : ""
                default: return "¥"
                }
            }()
            built.append(OmniSearchEntry(
                id: "fl:\(u.symbol)",
                kind: .flagship,
                category: .global,
                code: u.symbol,
                symbol: u.symbol,
                name: u.name,
                subtitle: "\(u.market) · \(u.sector) · \(u.signalTag)",
                market: u.market,
                currency: cur,
                price: u.price,
                pct: u.pct1d,
                weightMetric: Double(u.trendScore) + 300,
                initials: ini,
                fullPinyin: full,
                aliases: "\(u.symbol.lowercased()) \(u.sector.lowercased())",
                extraTargetSymbol: "",
                extraTargetName: ""
            ))
        }

        // 3. 5,504 只全市场 A 股
        for st in UniverseDB.shared.queryCNStocks(query: "", preset: .hotAmount, sort: .mktcapDesc, limit: 6000) {
            let (ini, full) = PinyinHelper.initialsAndFull(st.name)
            built.append(OmniSearchEntry(
                id: "cn:\(st.symbol)",
                kind: .stock,
                category: .stock,
                code: st.code,
                symbol: st.symbol,
                name: st.name,
                subtitle: "A股 \(st.code) · 市值 \(Fmt.num(st.mktcapYi, digits: 0))亿 · PE \(st.pe > 0 ? Fmt.num(st.pe, digits: 1) : "亏")",
                market: "CN",
                currency: "¥",
                price: st.price,
                pct: st.pct,
                weightMetric: min(500.0, log10(max(st.mktcapYi, 1.0)) * 90.0 + min(st.amountYi, 100.0)),
                initials: ini,
                fullPinyin: full,
                aliases: st.symbol.lowercased(),
                extraTargetSymbol: "",
                extraTargetName: ""
            ))
        }

        // 4. 2,041 只场内 ETF / LOF
        for fn in UniverseDB.shared.queryCNFunds(query: "", limit: 2200) {
            let (ini, full) = PinyinHelper.initialsAndFull(fn.name)
            built.append(OmniSearchEntry(
                id: "etf:\(fn.symbol)",
                kind: .etf,
                category: .etf,
                code: fn.code,
                symbol: fn.symbol,
                name: fn.name,
                subtitle: "\(fn.fundType) \(fn.code) · 日额 \(Fmt.num(fn.amountYi, digits: 2))亿",
                market: "ETF",
                currency: "¥",
                price: fn.price,
                pct: fn.pct,
                weightMetric: min(400.0, fn.amountYi * 20.0 + 50.0),
                initials: ini,
                fullPinyin: full,
                aliases: "\(fn.fundType.lowercased()) \(fn.symbol.lowercased())",
                extraTargetSymbol: "",
                extraTargetName: ""
            ))
        }

        // 5. 304 只可转债
        for cb in UniverseDB.shared.fetchAShareCBonds(sortBy: "doubleLow") {
            let (ini, full) = PinyinHelper.initialsAndFull(cb.name)
            built.append(OmniSearchEntry(
                id: "cb:\(cb.code)",
                kind: .cbond,
                category: .cbond,
                code: cb.code,
                symbol: cb.symbol,
                name: cb.name,
                subtitle: "转债 \(cb.code) · 双低 \(Fmt.num(cb.doubleLow, digits: 1)) · 正股 \(cb.stockName)",
                market: "CN",
                currency: "¥",
                price: cb.price,
                pct: cb.chgPct,
                weightMetric: 120.0,
                initials: ini,
                fullPinyin: full,
                aliases: "\(cb.stockCode) \(cb.stockName)",
                extraTargetSymbol: cb.stockSymbol.isEmpty ? cb.symbol : cb.stockSymbol,
                extraTargetName: cb.stockName.isEmpty ? cb.name : cb.stockName
            ))
        }

        // 6. 129 个申万二级行业
        for ind in UniverseDB.shared.fetchIndustryStats(query: "", sortBy: "mktcap", limit: 150) {
            let (ini, full) = PinyinHelper.initialsAndFull(ind.industry)
            built.append(OmniSearchEntry(
                id: "ind:\(ind.industry)",
                kind: .industry,
                category: .industry,
                code: "\(ind.stockCount)股",
                symbol: ind.industry,
                name: ind.industry,
                subtitle: "申万行业 · \(ind.stockCount)股 · 中位PE \(Fmt.num(ind.medianPe, digits: 1))x",
                market: "SECTOR",
                currency: "",
                price: 0,
                pct: ind.avgPct,
                weightMetric: 220.0,
                initials: ini,
                fullPinyin: full,
                aliases: ind.leadName,
                extraTargetSymbol: "",
                extraTargetName: ""
            ))
        }

        // 7. 60 章投研书库 + 30 场百年危机
        for ch in UniverseDB.shared.fetchResearchChapters() {
            let (ini, full) = PinyinHelper.initialsAndFull(ch.title)
            built.append(OmniSearchEntry(
                id: "ch:\(ch.id)",
                kind: .chapter,
                category: .research,
                code: ch.cat,
                symbol: ch.id,
                name: ch.title,
                subtitle: "\(ch.cat) · \(ch.keyRule)",
                market: "BOOK",
                currency: "",
                price: 0,
                pct: 0,
                weightMetric: 60.0,
                initials: ini,
                fullPinyin: full,
                aliases: ch.cat,
                extraTargetSymbol: "",
                extraTargetName: ""
            ))
        }
        for cr in UniverseDB.shared.fetchCrises() {
            let (ini, full) = PinyinHelper.initialsAndFull(cr.title)
            built.append(OmniSearchEntry(
                id: "cr:\(cr.id)",
                kind: .crisis,
                category: .research,
                code: cr.period,
                symbol: cr.id,
                name: "\(cr.period) · \(cr.title)",
                subtitle: cr.peakStats,
                market: "CRISIS",
                currency: "",
                price: 0,
                pct: 0,
                weightMetric: 70.0,
                initials: ini,
                fullPinyin: full,
                aliases: cr.region,
                extraTargetSymbol: "",
                extraTargetName: ""
            ))
        }

        lock.lock()
        staticEntries = built
        isBuilt = true
        lock.unlock()
    }

    func lookup(_ query: String, evaItems: [EvaItem] = [], historical: Bool = false) async -> [OmniSearchEntry] {
        guard !query.isEmpty else { return [] }
        try? await Task.sleep(nanoseconds: 90_000_000)
        guard !Task.isCancelled else { return [] }
        return await Task.detached(priority: .userInitiated) {
            self.search(query: query, evaItems: evaItems, tradableOnly: historical, limit: 80).filter { item in
                guard historical else { return item.watchItem != nil }
                if item.kind == .catalog { return FullHistoryKlineLoader.tencentSymbol(forCatalogId: item.symbol) != nil }
                return item.kind != .cbond
            }
        }.value
    }

    /// 顶级金融软件级多维度相关性搜索（代码精确 > 拼音首字母完全命中如 zjky > 首字母前缀 > 中文前缀 > 全拼/别名）
    func search(
        query: String,
        category: OmniSearchCategory = .all,
        evaItems: [EvaItem] = [],
        tradableOnly: Bool = false,
        limit: Int = 60
    ) -> [OmniSearchEntry] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty && limit > 0 else { return [] }
        ensureIndexBuilt()

        lock.lock()
        var pool = staticEntries
        lock.unlock()

        // 动态补充 57 只估值指数（随最新数据实时更新 PE/温度）
        if !tradableOnly && (category == .all || category == .valuation || category == .index) {
            for ev in evaItems {
                let (ini, full) = PinyinHelper.initialsAndFull(ev.name)
                pool.append(OmniSearchEntry(
                    id: "eva:\(ev.code)",
                    kind: .valuation,
                    category: .valuation,
                    code: ev.code,
                    symbol: ev.code,
                    name: ev.name,
                    subtitle: "估值 \(ev.code) · PE \(Fmt.num(ev.pe, digits: 1)) · 分位 \(Fmt.num(ev.pePct, digits: 0))%",
                    market: "EVA",
                    currency: "",
                    price: ev.pe,
                    pct: ev.pePct,
                    weightMetric: 420.0,
                    initials: ini,
                    fullPinyin: full,
                    aliases: Self.catalogAliases[ev.code.lowercased()] ?? "",
                    extraTargetSymbol: "",
                    extraTargetName: ""
                ))
            }
        }

        var scored: [(score: Double, entry: OmniSearchEntry)] = []
        scored.reserveCapacity(128)

        for entry in pool {
            if tradableOnly {
                if entry.kind == .chapter || entry.kind == .crisis || entry.kind == .industry || entry.kind == .valuation {
                    continue
                }
            }
            if category != .all && entry.category != category {
                continue
            }

            let codeLow = entry.code.lowercased()
            let symLow = entry.symbol.lowercased()
            let nameLow = entry.name.lowercased()
            let iniTokens = entry.initials.split(separator: " ")

            var baseScore = 0.0
            if codeLow == q || symLow == q {
                baseScore = 1200
            } else if nameLow == q {
                baseScore = 1150
            } else if iniTokens.contains(where: { $0 == q }) {
                // 如输入 zjky 精确匹配 紫金矿业 / 招金矿业
                baseScore = 1050
            } else if iniTokens.contains(where: { $0.hasPrefix(q) }) {
                baseScore = 920
            } else if nameLow.hasPrefix(q) {
                baseScore = 880
            } else if codeLow.hasPrefix(q) || symLow.hasPrefix(q) {
                baseScore = 840
            } else if entry.aliases.split(separator: " ").contains(where: { $0 == q }) {
                baseScore = 820
            } else if entry.fullPinyin.hasPrefix(q) {
                baseScore = 760
            } else if nameLow.contains(q) {
                baseScore = 700
            } else if entry.initials.contains(q) {
                baseScore = 660
            } else if codeLow.contains(q) || symLow.contains(q) {
                baseScore = 620
            } else if entry.fullPinyin.contains(q) || entry.aliases.contains(q) {
                baseScore = 560
            } else if entry.subtitle.lowercased().contains(q) {
                baseScore = 420
            }

            if baseScore > 0 {
                let primary = entry.kind == .stock || entry.kind == .etf
                let total = baseScore + (primary ? 10.0 : 0.0) + min(999.0, max(0, entry.weightMetric)) * 0.01
                scored.append((total, entry))
            }
        }

        scored.sort { $0.score == $1.score ? $0.entry.id < $1.entry.id : $0.score > $1.score }
        var seenKey = Set<String>()
        var result: [OmniSearchEntry] = []
        result.reserveCapacity(limit)
        for (_, item) in scored {
            let instrument = item.kind == .etf || item.kind == .stock || item.kind == .flagship
            let group = instrument ? "security" : item.kind.rawValue
            let dedup = "\(group)|\(item.symbol.lowercased())"
            if seenKey.insert(dedup).inserted {
                result.append(item)
                if result.count >= limit { break }
            }
        }
        return result
    }
}
