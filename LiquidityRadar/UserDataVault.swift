import Foundation

// MARK: - 观潮 v12.0 永久用户数据保险库（Documents 原子双持久化 + 向前/向后兼容 Schema + 一键导入导出）

struct UserDataBackupPayload: Codable {
    var schemaVersion: Int
    var exportedAt: String
    var universalWatchlist: [UniversalWatchItem]
    var watchlistIds: [String]
    var alerts: [PriceAlert]
    var positions: [PortfolioPosition]
    var executions: [DCAExecutionRecord] = []
    var monthlyDCALimit: Double?
    var dcaPlans: [DCAPlanItem]
    var searchHistory: [String]
    var themeRaw: String?
    var intlColors: Bool?
    var glassOpacity: Double?

    init(
        schemaVersion: Int = 13,
        exportedAt: String = UserDataVault.isoNow(),
        universalWatchlist: [UniversalWatchItem] = [],
        watchlistIds: [String] = [],
        alerts: [PriceAlert] = [],
        positions: [PortfolioPosition] = [],
        dcaPlans: [DCAPlanItem] = [],
        searchHistory: [String] = [],
        themeRaw: String? = nil,
        intlColors: Bool? = nil,
        glassOpacity: Double? = nil
    ) {
        self.schemaVersion = schemaVersion
        self.exportedAt = exportedAt
        self.universalWatchlist = universalWatchlist
        self.watchlistIds = watchlistIds
        self.alerts = alerts
        self.positions = positions
        self.dcaPlans = dcaPlans
        self.searchHistory = searchHistory
        self.themeRaw = themeRaw
        self.intlColors = intlColors
        self.glassOpacity = glassOpacity
    }

    private enum CodingKeys: String, CodingKey {
        case schemaVersion, exportedAt, universalWatchlist, watchlistIds, alerts, positions, dcaPlans, executions, monthlyDCALimit, searchHistory, themeRaw, intlColors, glassOpacity
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.schemaVersion = (try? c.decodeIfPresent(Int.self, forKey: .schemaVersion)) ?? 13
        self.exportedAt = (try? c.decodeIfPresent(String.self, forKey: .exportedAt)) ?? ""
        self.universalWatchlist = (try? c.decodeIfPresent([UniversalWatchItem].self, forKey: .universalWatchlist)) ?? []
        self.watchlistIds = (try? c.decodeIfPresent([String].self, forKey: .watchlistIds)) ?? []
        self.alerts = (try? c.decodeIfPresent([PriceAlert].self, forKey: .alerts)) ?? []
        self.positions = (try? c.decodeIfPresent([PortfolioPosition].self, forKey: .positions)) ?? []
        self.monthlyDCALimit = try? c.decodeIfPresent(Double.self, forKey: .monthlyDCALimit)
        self.executions = (try? c.decodeIfPresent([DCAExecutionRecord].self, forKey: .executions)) ?? []
        self.dcaPlans = (try? c.decodeIfPresent([DCAPlanItem].self, forKey: .dcaPlans)) ?? []
        self.searchHistory = (try? c.decodeIfPresent([String].self, forKey: .searchHistory)) ?? []
        self.themeRaw = try? c.decodeIfPresent(String.self, forKey: .themeRaw)
        self.intlColors = try? c.decodeIfPresent(Bool.self, forKey: .intlColors)
        self.glassOpacity = try? c.decodeIfPresent(Double.self, forKey: .glassOpacity)
    }
}

/// 跨版本永不丢数据守护引擎：将自选、持仓、预警、搜索历史与偏好同步镜像至 Documents/GuanChaoUserVault/user_state_v1.json
final class UserDataVault {
    static let shared = UserDataVault()

    private let lock = NSLock()
    private let seededKey = "lr.v12.hasSeededDefaults"
    private let searchHistoryKey = "lr.v12.search.history"

    private var vaultDirURL: URL? {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first?
            .appendingPathComponent("GuanChaoUserVault", isDirectory: true)
    }

    private var vaultFileURL: URL? {
        vaultDirURL?.appendingPathComponent("user_state_v1.json")
    }

    private init() {
        if let dir = vaultDirURL {
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }
    }

    static func isoNow() -> String {
        FastDateFmt.ymdHms()
    }

    var hasSeededBefore: Bool {
        if UserDefaults.standard.bool(forKey: seededKey) { return true }
        if let u = vaultFileURL, FileManager.default.fileExists(atPath: u.path) { return true }
        return false
    }

    func markSeeded() {
        UserDefaults.standard.set(true, forKey: seededKey)
    }

    /// 读取持久化镜像文件（若不存在返回 nil）
    func loadVault() -> UserDataBackupPayload? {
        lock.lock(); defer { lock.unlock() }
        guard let url = vaultFileURL,
              let data = try? Data(contentsOf: url),
              let payload = try? JSONDecoder().decode(UserDataBackupPayload.self, from: data) else {
            return nil
        }
        return payload
    }

    /// 原子更新保险库（支持局部字段更新，避免互相覆盖）
    func updateVault(
        universalWatchlist: [UniversalWatchItem]? = nil,
        watchlistIds: [String]? = nil,
        alerts: [PriceAlert]? = nil,
        positions: [PortfolioPosition]? = nil,
        dcaPlans: [DCAPlanItem]? = nil,
        executions: [DCAExecutionRecord]? = nil,
        monthlyDCALimit: Double? = nil,
        searchHistory: [String]? = nil
    ) {
        lock.lock()
        var current = loadVaultUnlocked() ?? UserDataBackupPayload()
        if let uw = universalWatchlist { current.universalWatchlist = uw }
        if let wi = watchlistIds { current.watchlistIds = wi }
        if let al = alerts { current.alerts = al }
        if let po = positions { current.positions = po }
        if let dp = dcaPlans { current.dcaPlans = dp }
        if let executions { current.executions = executions }
        if let monthlyDCALimit { current.monthlyDCALimit = monthlyDCALimit }
        if let sh = searchHistory { current.searchHistory = sh }
        current.exportedAt = Self.isoNow()
        current.themeRaw = UserDefaults.standard.string(forKey: "lr.v5.theme")
        current.intlColors = UserDefaults.standard.bool(forKey: "lr.v5.intlColors")
        let gOp = UserDefaults.standard.double(forKey: "lr.v12.glassOpacity")
        if gOp > 0 { current.glassOpacity = gOp }
        saveVaultUnlocked(current)
        UserDefaults.standard.set(true, forKey: seededKey)
        lock.unlock()
    }

    func loadSearchHistory() -> [String] {
        if let arr = UserDefaults.standard.stringArray(forKey: searchHistoryKey) {
            return arr
        }
        if let v = loadVault(), !v.searchHistory.isEmpty {
            UserDefaults.standard.set(v.searchHistory, forKey: searchHistoryKey)
            return v.searchHistory
        }
        return []
    }

    func saveSearchHistory(_ items: [String]) {
        let trimmed = Array(items.prefix(12))
        UserDefaults.standard.set(trimmed, forKey: searchHistoryKey)
        updateVault(searchHistory: trimmed)
    }

    func exportJSONString(
        universalWatchlist: [UniversalWatchItem],
        watchlistIds: [String],
        alerts: [PriceAlert],
        positions: [PortfolioPosition],
        dcaPlans: [DCAPlanItem]? = nil
    ) -> String {
        var payload = UserDataBackupPayload(
            schemaVersion: 13,
            exportedAt: Self.isoNow(),
            universalWatchlist: universalWatchlist,
            watchlistIds: watchlistIds,
            alerts: alerts,
            positions: positions,
            dcaPlans: dcaPlans ?? (loadVault()?.dcaPlans ?? []),
            searchHistory: loadSearchHistory(),
            themeRaw: UserDefaults.standard.string(forKey: "lr.v5.theme"),
            intlColors: UserDefaults.standard.bool(forKey: "lr.v5.intlColors"),
            glassOpacity: UserDefaults.standard.object(forKey: "lr.v12.glassOpacity") as? Double ?? 0.70
        )
        let archived = loadVault()
        payload.executions = archived?.executions ?? []
        payload.monthlyDCALimit = UserDefaults.standard.object(forKey: "lr.v13.dca.limit") as? Double ?? archived?.monthlyDCALimit
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? enc.encode(payload), let str = String(data: data, encoding: .utf8) else {
            return "{}"
        }
        return str
    }

    func parseImportJSON(_ raw: String) -> Result<UserDataBackupPayload, Error> {
        guard let data = raw.trimmingCharacters(in: .whitespacesAndNewlines).data(using: .utf8) else {
            return .failure(NSError(domain: "UserDataVault", code: 1, userInfo: [NSLocalizedDescriptionKey: "备份文本编码无效"]))
        }
        do {
            let decoder = JSONDecoder()
            let payload = try decoder.decode(UserDataBackupPayload.self, from: data)
            guard payload.dcaPlans.allSatisfy({ !$0.code.isEmpty && (0.01...1e10).contains($0.baseMonthlyAmount) && (1...28).contains($0.paydayDay) && (0...1000000).contains($0.totalExecutedCount) && $0.totalExecutedAmount >= 0 }),
                  Set(payload.dcaPlans.map(\.id)).count == payload.dcaPlans.count,
                  Set(payload.dcaPlans.map { $0.code.uppercased() }).count == payload.dcaPlans.count,
                  payload.executions.allSatisfy({ (0.01...1e10).contains($0.amount) && !$0.planId.isEmpty && PlanCalendar.period($0.date, frequency: "每月") != nil }),
                  Set(payload.executions.map(\.id)).count == payload.executions.count else {
                throw NSError(domain: "UserDataVault", code: 4, userInfo: [NSLocalizedDescriptionKey: "计划重复或金额、日期无效"])
            }
            // 对外部导入严格验证，不能让兼容旧镜像的容错解码把坏备份当作恢复成功。
            guard let fields = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                  (1...13).contains(payload.schemaVersion),
                  fields["schemaVersion"] == nil || fields["schemaVersion"] as? Int == payload.schemaVersion,
                  fields["universalWatchlist"] == nil || (fields["universalWatchlist"] as? [Any])?.count == payload.universalWatchlist.count,
                  fields["positions"] == nil || (fields["positions"] as? [Any])?.count == payload.positions.count,
                  fields["alerts"] == nil || (fields["alerts"] as? [Any])?.count == payload.alerts.count,
                  fields["monthlyDCALimit"] == nil || (0...1e10).contains(payload.monthlyDCALimit ?? -1),
                  fields["executions"] == nil || (fields["executions"] as? [Any])?.count == payload.executions.count,
                  fields["dcaPlans"] == nil || (fields["dcaPlans"] as? [Any])?.count == payload.dcaPlans.count,
                  fields["watchlistIds"] == nil || (fields["watchlistIds"] as? [String]) == payload.watchlistIds,
                  fields["searchHistory"] == nil || (fields["searchHistory"] as? [String]) == payload.searchHistory,
                  !payload.universalWatchlist.isEmpty || !payload.positions.isEmpty || !payload.alerts.isEmpty || !payload.dcaPlans.isEmpty ||
                    !payload.searchHistory.isEmpty || !payload.watchlistIds.isEmpty || !payload.executions.isEmpty || payload.monthlyDCALimit != nil || payload.themeRaw != nil ||
                    payload.intlColors != nil || payload.glassOpacity != nil,
                  payload.positions.allSatisfy({ !$0.symbol.isEmpty && $0.shares > 0 && $0.costPrice >= 0 }),
                  payload.universalWatchlist.allSatisfy({ !$0.key.isEmpty }),
                  payload.alerts.allSatisfy({ !$0.assetId.isEmpty }),
                  Set(payload.positions.map(\.id)).count == payload.positions.count,
                  Set(payload.alerts.map(\.id)).count == payload.alerts.count,
                  Set(payload.universalWatchlist.map(\.id)).count == payload.universalWatchlist.count,
                  (0.0...1.0).contains(payload.glassOpacity ?? 0.7) else {
                return .failure(NSError(domain: "UserDataVault", code: 3, userInfo: [NSLocalizedDescriptionKey: "备份内容为空、重复、损坏或版本不兼容。未更改当前数据。"]))
            }
            return .success(payload)
        } catch {
            return .failure(NSError(domain: "UserDataVault", code: 2, userInfo: [NSLocalizedDescriptionKey: "JSON 格式解析失败：\(error.localizedDescription)"]))
        }
    }

    private func loadVaultUnlocked() -> UserDataBackupPayload? {
        guard let url = vaultFileURL,
              let data = try? Data(contentsOf: url),
              let payload = try? JSONDecoder().decode(UserDataBackupPayload.self, from: data) else {
            return nil
        }
        return payload
    }

    private func saveVaultUnlocked(_ payload: UserDataBackupPayload) {
        guard let dir = vaultDirURL, let url = vaultFileURL else { return }
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(payload) {
            try? data.write(to: url, options: .atomic)
        }
    }
}
