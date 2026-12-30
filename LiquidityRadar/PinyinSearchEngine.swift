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
    var badgeMetric: String = ""
    var badgeTone: Int = 0        // 1=红/强, 2=绿/低估, -1=警示, 0=中性

    // 央行、日历卡片只有关联资产，并没有自己的行情代码。
    var isRelatedRecord: Bool { kind == .catalog && (id.hasPrefix("cbk:") || id.hasPrefix("cal:")) }

    var watchItem: UniversalWatchItem? {
        guard !isRelatedRecord else { return nil }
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
    private static let polyphoneOverrides: [(String, String, String)] = [
        ("银行", "yx", "yh"), ("重庆", "zq", "cq"), ("长春", "zc", "cc"), ("长沙", "zs", "cs"),
        ("长城", "zc", "cc"), ("长安", "za", "ca"), ("长电", "zd", "cd"), ("长江", "zj", "cj"),
        ("长虹", "zh", "ch"), ("厦门", "sm", "xm"), ("西藏", "xc", "xz"), ("乐视", "ys", "ls"),
        ("乐普", "yp", "lp"), ("乐鑫", "yx", "lx"), ("盛和", "ch", "sh"), ("中行", "zx", "zh"),
        ("建行", "jx", "jh"), ("工行", "gx", "gh"), ("农行", "nx", "nh"), ("招行", "zx", "zh"),
        ("交行", "jx", "jh"), ("兴业", "xy", "xy"), ("参股", "sg", "cg"), ("朝阳", "cy", "zy"),
        ("重工", "cg", "zg"), ("重汽", "cq", "zq"), ("乾照", "gz", "qz"), ("广发", "gf", "gf")
    ]

    /// 使用系统 CoreFoundation CFStringTransform 将中文转为首字母缩写与全拼（含完整词级多音字替换，如招商银行→zsyh）
    private final class Reading: NSObject {
        let pair: (initials: String, full: String)
        init(_ pair: (initials: String, full: String)) { self.pair = pair }
    }
    private static let readings: NSCache<NSString, Reading> = {
        let cache = NSCache<NSString, Reading>()
        cache.countLimit = 12000
        cache.totalCostLimit = 4 * 1024 * 1024
        return cache
    }()

    static func initialsAndFull(_ text: String) -> (initials: String, full: String) {
        let key = text as NSString
        if let hit = readings.object(forKey: key) { return hit.pair }
        let result = transliterate(text)
        readings.setObject(Reading(result), forKey: key, cost: 96 + text.utf8.count + result.initials.utf8.count + result.full.utf8.count)
        return result
    }

    private static func transliterate(_ text: String) -> (initials: String, full: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return ("", "") }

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

        // 词级多音字整词替换，确保 "招商银行" 同时命中 zsyx 与 zsyh、"重庆啤酒" 同时命中 zqpj 与 cqpj
        var variants: [String] = [initials]
        for (zh, wrongInit, rightInit) in polyphoneOverrides where trimmed.contains(zh) {
            if wrongInit != rightInit {
                var added: [String] = []
                for v in variants where v.contains(wrongInit) {
                    let replaced = v.replacingOccurrences(of: wrongInit, with: rightInit)
                    if !variants.contains(replaced) && !added.contains(replaced) {
                        added.append(replaced)
                    }
                }
                variants.append(contentsOf: added)
            }
            // 按字符下标精准替换（应对 CFStringTransform 把 "银" 转为 yin、"行" 转为 xing/hang 不同的情况）
            if let range = trimmed.range(of: zh) {
                let startOffset = trimmed.distance(from: trimmed.startIndex, to: range.lowerBound)
                let endOffset = startOffset + zh.count
                if initials.count == trimmed.count && endOffset <= initials.count {
                    var chars = Array(initials)
                    let rChars = Array(rightInit)
                    if rChars.count == zh.count {
                        for k in 0..<rChars.count {
                            chars[startOffset + k] = rChars[k]
                        }
                        let exact = String(chars)
                        if !variants.contains(exact) {
                            variants.append(exact)
                        }
                    }
                }
            }
        }
        return (variants.joined(separator: " "), full)
    }

    /// 有序子序列模糊匹配（如输入 "zy" 匹配 "zsyh"，输入 "gzt" 匹配 "gzmt"）
    static func isSubsequence(_ q: String, in target: String) -> Bool {
        guard !q.isEmpty, q.count <= target.count else { return false }
        var qi = q.startIndex
        for ch in target {
            if ch == q[qi] {
                qi = q.index(after: qi)
                if qi == q.endIndex { return true }
            }
        }
        return false
    }

    static func normalized(_ raw: String) -> String {
        let folded = raw.folding(options: [.widthInsensitive, .diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en_US_POSIX")).lowercased()
        return folded.split(whereSeparator: { $0.isWhitespace || "，,、；;".contains($0) })
            .map(normalizedWord).filter { !$0.isEmpty }.joined(separator: " ")
    }

    private static func normalizedWord(_ word: Substring) -> String {
        var t = String(word).trimmingCharacters(in: CharacterSet(charactersIn: "$＄"))
        let exchange = t.split(separator: ":", maxSplits: 1)
        if exchange.count == 2 {
            switch exchange[0] {
            case "nasdaq", "nyse", "amex", "us": t = String(exchange[1])
            case "sh", "sse": t = "sh" + String(exchange[1])
            case "sz", "szse": t = "sz" + String(exchange[1])
            case "bj", "bse": t = "bj" + String(exchange[1])
            case "hk", "hkex": t = "hk" + String(exchange[1])
            default: break
            }
        }
        if t.hasPrefix("hk") {
            let digits = t.dropFirst(2).drop(while: { $0 == "." })
            if (1...5).contains(digits.count), digits.allSatisfy(\.isNumber) {
                return "hk" + String(repeating: "0", count: 5 - digits.count) + String(digits)
            }
        }
        let parts = t.split(separator: ".")
        if parts.count == 2, parts[0].count == 6, parts[0].allSatisfy(\.isNumber),
           ["sh","sz","bj","ss"].contains(String(parts[1])) {
            return (parts[1] == "ss" ? "sh" : String(parts[1])) + String(parts[0])
        }
        if t.hasPrefix("sh.") || t.hasPrefix("sz.") || t.hasPrefix("bj.") { return t.replacingOccurrences(of: ".", with: "") }
        if t.hasSuffix(".hk"), let digits = parts.first, digits.count <= 5, digits.allSatisfy(\.isNumber) {
            return "hk" + String(repeating: "0", count: 5 - digits.count) + String(digits)
        }
        return t.hasSuffix(".us") ? String(t.dropLast(3)) : t
    }

    /// 快捷匹配：用于各页面本地过滤框（支持中文、代码、多音字首字母、全拼与空格分词）
    static func matches(query: String, name: String, code: String = "", extra: String = "") -> Bool {
        matchesNormalized(normalized(query), name: name, code: code, extra: extra)
    }

    static func matchesNormalized(_ q: String, name: String, code: String = "", extra: String = "") -> Bool {
        guard !q.isEmpty else { return true }
        let parts = q.split(separator: " ").map(String.init)
        if parts.count > 1 {
            return parts.allSatisfy { matchesNormalized($0, name: name, code: code, extra: extra) }
        }
        if name.lowercased().contains(q) || code.lowercased().contains(q) || extra.lowercased().contains(q) {
            return true
        }
        if q.utf8.allSatisfy({ $0 < 128 }) && q.utf8.contains(where: { (97...122).contains($0) }) {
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
    private var valuationCache: (items: [EvaItem], entries: [IndexedEntry])?

    func invalidate() {
        buildLock.lock(); defer { buildLock.unlock() }
        lock.lock(); defer { lock.unlock() }
        isBuilt = false
        staticEntries = []
        valuationCache = nil
    }
    // 在后台构建时统一归一化；每次键入只读字符串和首字母切片。
    private struct IndexedEntry {
        let entry: OmniSearchEntry
        let code: String
        let symbol: String
        let name: String
        let subtitle: String
        let initials: [Substring]
        let aliases: String
        let badge: String

        init(_ entry: OmniSearchEntry) {
            self.entry = entry
            code = entry.code.lowercased()
            symbol = entry.symbol.lowercased()
            name = entry.name.lowercased()
            subtitle = entry.subtitle.lowercased()
            initials = entry.initials.split(separator: " ")
            aliases = " " + entry.aliases.lowercased() + " "
            badge = entry.badgeMetric.lowercased()
        }

        func contains(_ token: String) -> Bool {
            name.contains(token) || code.contains(token) || symbol.contains(token)
                || entry.initials.contains(token) || entry.fullPinyin.contains(token)
                || aliases.contains(token) || subtitle.contains(token) || badge.contains(token)
        }
    }
    private var staticEntries: [IndexedEntry] = []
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
        "hs300": "hs300 hushen300 000300 sh000300 300",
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

    /// 同时到达的后台搜索共用一份索引。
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
                aliases: "\(u.symbol.lowercased()) \(u.sector.lowercased())" + (u.market == "US" ? " us\(u.symbol.lowercased())" : ""),
                extraTargetSymbol: "",
                extraTargetName: ""
            ))
        }

        // 3. 5,504 只全市场 A 股（融合量化因子与深度 Alpha 标签）
        let deepMap: [String: (ind: String, f: Int, rank: Int, tags: String, cb: String)] = Dictionary(
            UniverseDB.shared.queryQuantDeepRadar(preset: "全部", query: "", minFScore: 0, maxIndustryPePct: 100, minSmartMoney: 0, onlySafe: false, sortBy: "alpha", limit: 20000)
                .map { ($0.code, ($0.industry, $0.piotroskiF, $0.alphaRank, $0.catalystTags, $0.cbondName)) },
            uniquingKeysWith: { first, _ in first }
        )
        let riskMap = UniverseDB.shared.riskObservations()
        for st in UniverseDB.shared.queryCNStocks(query: "", preset: .hotAmount, sort: .mktcapDesc, limit: 20000) {
            let (ini, full) = PinyinHelper.initialsAndFull(st.name)
            let dm = deepMap[st.code]
            var signals: [String] = []
            if let observation = riskMap[st.code] {
                if observation.defense >= 80 { signals.append("低波 防御") }
                if observation.excess > 0 { signals.append("跑赢沪深300 超额") }
                if let net = observation.net, net > 0 { signals.append("主力净流入 资金流入") }
            }
            if let dm, dm.f >= 7 { signals.append("高质量 绩优") }
            if st.pe > 0 && st.pe < 15 { signals.append("低pe") }
            let signalText = signals.joined(separator: " ")
            let indPart = (dm?.ind.isEmpty == false) ? " · \(dm?.ind ?? "")" : ""
            let fPart = (dm != nil && (dm?.f ?? 0) > 0) ? " · F\(dm?.f ?? 0)" : ""
            let tagPart = (dm?.tags.isEmpty == false) ? " \(dm?.tags.replacingOccurrences(of: ",", with: " ") ?? "")" : ""
            let cbPart = (dm?.cb.isEmpty == false) ? " \(dm?.cb ?? "")" : ""
            built.append(OmniSearchEntry(
                id: "cn:\(st.symbol)",
                kind: .stock,
                category: .stock,
                code: st.code,
                symbol: st.symbol,
                name: st.name,
                subtitle: "A股 \(st.code)\(indPart) · 市值 \(Fmt.num(st.mktcapYi, digits: 0))亿 · PE \(st.pe > 0 ? Fmt.num(st.pe, digits: 1) : "亏")\(fPart)",
                market: "CN",
                currency: "¥",
                price: st.price,
                pct: st.pct,
                weightMetric: min(520.0, log10(max(st.mktcapYi, 1.0)) * 90.0 + min(st.amountYi, 100.0)),
                initials: ini,
                fullPinyin: full,
                aliases: "\(st.symbol.lowercased()) \(dm?.ind ?? "")\(tagPart)\(cbPart) \(signalText)".lowercased(),
                extraTargetSymbol: "",
                extraTargetName: "",
                badgeMetric: (dm != nil && (dm?.rank ?? 9999) > 0) ? "α#\(dm?.rank ?? 0) F\(dm?.f ?? 0)" : "",
                badgeTone: ((dm?.rank ?? 9999) <= 300) ? 1 : (((dm?.f ?? 0) >= 7) ? 2 : 0)
            ))
        }

        // 4. 2,041 只场内 ETF / LOF
        for fn in UniverseDB.shared.queryCNFunds(query: "", limit: 10000) {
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
                extraTargetName: cb.stockName.isEmpty ? cb.name : cb.stockName,
                badgeMetric: cb.doubleLow > 0 && cb.doubleLow < 900 ? "双低\(Fmt.num(cb.doubleLow, digits: 0))" : "",
                badgeTone: (cb.doubleLow > 0 && cb.doubleLow < 130) ? 2 : 0
            ))
        }

        // 6. 129 个申万二级行业（融合 RRG 四象限轮动标签）
        let rotMap = Dictionary(UniverseDB.shared.fetchSectorRotation().map { ($0.industry, $0) }, uniquingKeysWith: { a, _ in a })
        for ind in UniverseDB.shared.fetchIndustryStats(query: "", sortBy: "mktcap", limit: 150) {
            let (ini, full) = PinyinHelper.initialsAndFull(ind.industry)
            let rot = rotMap[ind.industry]
            let qTag = rot?.quadrant ?? ""
            let rsTxt = rot.map { " · RS60 \(Fmt.signed($0.rs60d, digits: 1, suffix: "%"))" } ?? ""
            built.append(OmniSearchEntry(
                id: "ind:\(ind.industry)",
                kind: .industry,
                category: .industry,
                code: "\(ind.stockCount)股",
                symbol: ind.industry,
                name: ind.industry,
                subtitle: "申万行业 · \(ind.stockCount)股 · PE \(Fmt.num(ind.medianPe, digits: 1))x\(rsTxt)",
                market: "SECTOR",
                currency: "",
                price: 0,
                pct: ind.avgPct,
                weightMetric: 220.0 + (qTag == "领涨主升" ? 40.0 : 0.0),
                initials: ini,
                fullPinyin: full,
                aliases: "\(ind.leadName) \(qTag)".lowercased(),
                extraTargetSymbol: "",
                extraTargetName: "",
                badgeMetric: qTag,
                badgeTone: qTag == "领涨主升" ? 1 : (qTag == "筑底反转" ? 2 : (qTag == "弱势寻底" ? -1 : 0))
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

        for cb in UniverseDB.shared.fetchCentralBanks() {
            let (ini, full) = PinyinHelper.initialsAndFull(cb.bankName)
            built.append(OmniSearchEntry(
                id: "cbk:\(cb.id)",
                kind: .catalog,
                category: .macro,
                code: cb.region,
                symbol: cb.linkedSymbol.isEmpty ? "realYield" : cb.linkedSymbol,
                name: cb.bankName,
                subtitle: "央行利率 \(Fmt.num(cb.policyRate, digits: 2))% · 10Y国债 \(Fmt.num(cb.yield10y, digits: 2))% · \(cb.stance)",
                market: "MACRO",
                currency: "%",
                price: cb.policyRate,
                pct: 0,
                weightMetric: 140.0,
                initials: ini,
                fullPinyin: full,
                aliases: "央行 \(cb.region) \(cb.stance)",
                extraTargetSymbol: "",
                extraTargetName: ""
            ))
        }
        for ev in UniverseDB.shared.fetchMacroCalendar() {
            let (ini, full) = PinyinHelper.initialsAndFull(ev.title)
            built.append(OmniSearchEntry(
                id: "cal:\(ev.id)",
                kind: .catalog,
                category: .macro,
                code: ev.region,
                symbol: ev.linkedAsset.isEmpty ? "realYield" : ev.linkedAsset,
                name: ev.title,
                subtitle: "宏观日历 · \(ev.schedule) · \(ev.description)",
                market: "MACRO",
                currency: "",
                price: 0,
                pct: 0,
                weightMetric: 90.0 + Double(ev.importance) * 10.0,
                initials: ini,
                fullPinyin: full,
                aliases: "日历 \(ev.region) \(ev.schedule)",
                extraTargetSymbol: "",
                extraTargetName: ""
            ))
        }

        let index = built.map(IndexedEntry.init)
        lock.lock()
        staticEntries = index
        isBuilt = true
        lock.unlock()
    }

    func lookup(_ query: String, evaItems: [EvaItem] = [], historical: Bool = false) async -> [OmniSearchEntry] {
        guard !query.isEmpty else { return [] }
        try? await Task.sleep(nanoseconds: 90_000_000)
        guard !Task.isCancelled else { return [] }
        let worker = Task.detached(priority: .userInitiated) {
            self.searchWithCounts(query: query, evaItems: evaItems, tradableOnly: historical, limit: 80, selectionOnly: true).entries
        }
        return await withTaskCancellationHandler(operation: {
            await worker.value
        }, onCancel: {
            worker.cancel()
        })
    }

    /// 顶级金融软件级多维度相关性搜索（支持量化语义意图如"低估/冰点/双低/F8/领涨/反转" + 分类命中计数）
    func searchWithCounts(
        query: String,
        category: OmniSearchCategory = .all,
        evaItems: [EvaItem] = [],
        tradableOnly: Bool = false,
        limit: Int = 60,
        selectionOnly: Bool = false
    ) -> (entries: [OmniSearchEntry], counts: [OmniSearchCategory: Int]) {
        let q = PinyinHelper.normalized(query)
        guard !q.isEmpty && limit > 0 else { return ([], [:]) }
        ensureIndexBuilt()

        lock.lock()
        let pool = staticEntries
        let previous = valuationCache
        lock.unlock()
        var valuations: [IndexedEntry] = []
        valuations.reserveCapacity(evaItems.count)

        if !tradableOnly, let previous, previous.items == evaItems {
            valuations = previous.entries
        } else if !tradableOnly && !evaItems.isEmpty {
            for ev in evaItems {
                let (ini, full) = PinyinHelper.initialsAndFull(ev.name)
                let rep = ValuationDCAEngine.analyze(item: ev, snapshot: nil)
                if Task.isCancelled { return ([], [:]) }
                let entry = OmniSearchEntry(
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
                    weightMetric: 420.0 + max(0, 100.0 - rep.temperature),
                    initials: ini,
                    fullPinyin: full,
                    aliases: "\(Self.catalogAliases[ev.code.lowercased()] ?? "") \(rep.stage.title) \(rep.temperature < 30 ? "低估 冰点" : (rep.temperature > 75 ? "高估 过热" : ""))".lowercased(),
                    extraTargetSymbol: "",
                    extraTargetName: "",
                    badgeMetric: "\(Fmt.num(rep.temperature, digits: 0))° \(rep.stage.title)",
                    badgeTone: rep.temperature < 30 ? 2 : (rep.temperature > 75 ? -1 : 0)
                )
                valuations.append(IndexedEntry(entry))
            }
            lock.lock()
            valuationCache = (evaItems, valuations)
            lock.unlock()
        }

        // 自然语义量化意图扩展词
        let semanticBoost: [String] = {
            if q == "冰点" || q == "低估" { return ["低估", "冰点"] }
            if q == "双低" { return ["双低"] }
            if q == "高股息" || q == "红利" { return ["高息", "分红", "红利"] }
            if q == "北向" { return ["北向"] }
            if q == "回购" { return ["回购"] }
            if q == "领涨" { return ["领涨主升"] }
            if q == "反转" { return ["筑底反转"] }
            if q == "f9" || q == "f8" { return ["f-\(q.suffix(1))", q] }
            return []
        }()

        var allScored: [(score: Double, entry: OmniSearchEntry)] = []
        allScored.reserveCapacity(160)
        let tokens = q.split(separator: " ").map(String.init)
        let isMulti = tokens.count > 1
        let codeOnly = q.utf8.allSatisfy { (48...57).contains($0) }

        let fuzzy = (2...6).contains(q.count) && q.utf8.allSatisfy { (97...122).contains($0) }
        let aliasWord = " \(q) "
        let hkSymbol = codeOnly && (4...5).contains(q.count) ? "hk" + String(repeating: "0", count: 5 - q.count) + q : ""
        for record in [pool, valuations].joined() {
            let entry = record.entry
            if Task.isCancelled { return ([], [:]) }
            if tradableOnly || selectionOnly {
                if entry.kind == .chapter || entry.kind == .crisis || entry.isRelatedRecord { continue }
                if tradableOnly && (entry.kind == .industry || entry.kind == .valuation) { continue }
                if selectionOnly && entry.kind == .cbond { continue }
            }

            let codeLow = record.code
            let symLow = record.symbol
            let nameLow = record.name
            let subLow = record.subtitle
            let iniTokens = record.initials

            var baseScore = 0.0
            if isMulti {
                if tokens.allSatisfy({ record.contains($0) || ($0 == "高股息" && record.contains("红利")) }) {
                    baseScore = 880.0
                }
            } else if !entry.isRelatedRecord && (codeLow == q || symLow == q || (!hkSymbol.isEmpty && symLow == hkSymbol) || (q == "sh000300" && symLow == "hs300")) {
                baseScore = 1200
            } else if nameLow == q {
                baseScore = 1150
            } else if entry.fullPinyin == q {
                baseScore = 1100
            } else if entry.category == .index && codeOnly && q.count == 6 && symLow.hasSuffix(q) {
                baseScore = 1090
            } else if entry.category == .index && record.aliases.contains(aliasWord) {
                baseScore = 1080
            } else if iniTokens.contains(where: { $0 == q }) {
                baseScore = 1050
            } else if iniTokens.contains(where: { $0.hasPrefix(q) }) {
                baseScore = 920
            } else if nameLow.hasPrefix(q) {
                baseScore = 880
            } else if !entry.isRelatedRecord && (codeLow.hasPrefix(q) || symLow.hasPrefix(q)) {
                baseScore = 840
            } else if record.aliases.contains(aliasWord) {
                baseScore = 820
            } else if entry.fullPinyin.hasPrefix(q) {
                baseScore = 760
            } else if nameLow.contains(q) {
                baseScore = 700
            } else if entry.initials.contains(q) {
                baseScore = 660
            } else if codeLow.contains(q) || symLow.contains(q) {
                baseScore = 620
            } else if entry.fullPinyin.contains(q) || record.aliases.contains(q) {
                baseScore = 560
            } else if !codeOnly && subLow.contains(q) {
                baseScore = 420
            } else if !semanticBoost.isEmpty {
                if semanticBoost.contains(where: { record.aliases.contains($0) || record.badge.contains($0) || subLow.contains($0) }) {
                    baseScore = 600
                }
            } else if fuzzy && iniTokens.contains(where: { PinyinHelper.isSubsequence(q, in: String($0)) }) {
                baseScore = 360
            }

            if baseScore > 0 {
                if selectionOnly && tradableOnly && entry.kind == .catalog &&
                    FullHistoryKlineLoader.tencentSymbol(forCatalogId: entry.symbol) == nil { continue }
                let primary = entry.kind == .stock || entry.kind == .etf
                let weight = entry.weightMetric.isFinite ? min(999.0, max(0, entry.weightMetric)) : 0
                let total = baseScore + (primary ? 10.0 : 0.0) + weight * 0.01
                allScored.append((total, entry))
            }
        }

        if Task.isCancelled { return ([], [:]) }
        allScored.sort { $0.score == $1.score ? $0.entry.id < $1.entry.id : $0.score > $1.score }
        var counts: [OmniSearchCategory: Int] = [:]
        var seenKey = Set<String>()
        var allUnique: [OmniSearchEntry] = []
        for (_, item) in allScored {
            if Task.isCancelled { return ([], [:]) }
            let instrument = item.kind == .etf || item.kind == .stock || item.kind == .flagship
            let group = instrument ? "security" : item.kind.rawValue
            let dedup = item.isRelatedRecord ? item.id : "\(group)|\(item.symbol.lowercased())"
            let categoryKey = item.category.rawValue + "|" + dedup
            if seenKey.insert(categoryKey).inserted {
                counts[item.category, default: 0] += 1
                if category == item.category && allUnique.count < limit { allUnique.append(item) }
            }
            if seenKey.insert(dedup).inserted {
                counts[.all, default: 0] += 1
                if category == .all && allUnique.count < limit { allUnique.append(item) }
            }
        }
        return (allUnique, counts)
    }

    func search(
        query: String,
        category: OmniSearchCategory = .all,
        evaItems: [EvaItem] = [],
        tradableOnly: Bool = false,
        limit: Int = 60
    ) -> [OmniSearchEntry] {
        searchWithCounts(query: query, category: category, evaItems: evaItems, tradableOnly: tradableOnly, limit: limit).entries
    }
}
