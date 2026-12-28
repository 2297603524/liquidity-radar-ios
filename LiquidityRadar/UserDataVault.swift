import Foundation

// MARK: - 观潮 v12.0 永久用户数据保险库（Documents 原子双持久化 + 向前/向后兼容 Schema + 一键导入导出）

struct UserDataBackupPayload: Codable {
    var schemaVersion: Int
    var exportedAt: String
    var universalWatchlist: [UniversalWatchItem]
    var watchlistIds: [String]
    var alerts: [PriceAlert]
    var positions: [PortfolioPosition]
    var searchHistory: [String]
    var themeRaw: String?
    var intlColors: Bool?
    var glassOpacity: Double?

    init(
        schemaVersion: Int = 12,
        exportedAt: String = UserDataVault.isoNow(),
        universalWatchlist: [UniversalWatchItem] = [],
        watchlistIds: [String] = [],
        alerts: [PriceAlert] = [],
        positions: [PortfolioPosition] = [],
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
        self.searchHistory = searchHistory
        self.themeRaw = themeRaw
        self.intlColors = intlColors
        self.glassOpacity = glassOpacity
    }

    private enum CodingKeys: String, CodingKey {
        case schemaVersion, exportedAt, universalWatchlist, watchlistIds, alerts, positions, searchHistory, themeRaw, intlColors, glassOpacity
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.schemaVersion = (try? c.decodeIfPresent(Int.self, forKey: .schemaVersion)) ?? 12
        self.exportedAt = (try? c.decodeIfPresent(String.self, forKey: .exportedAt)) ?? ""
        self.universalWatchlist = (try? c.decodeIfPresent([UniversalWatchItem].self, forKey: .universalWatchlist)) ?? []
        self.watchlistIds = (try? c.decodeIfPresent([String].self, forKey: .watchlistIds)) ?? []
        self.alerts = (try? c.decodeIfPresent([PriceAlert].self, forKey: .alerts)) ?? []
        self.positions = (try? c.decodeIfPresent([PortfolioPosition].self, forKey: .positions)) ?? []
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
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return f.string(from: Date())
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
        searchHistory: [String]? = nil
    ) {
        lock.lock()
        var current = loadVaultUnlocked() ?? UserDataBackupPayload()
        if let uw = universalWatchlist { current.universalWatchlist = uw }
        if let wi = watchlistIds { current.watchlistIds = wi }
        if let al = alerts { current.alerts = al }
        if let po = positions { current.positions = po }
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
        if let arr = UserDefaults.standard.stringArray(forKey: searchHistoryKey), !arr.isEmpty {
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
        positions: [PortfolioPosition]
    ) -> String {
        let payload = UserDataBackupPayload(
            schemaVersion: 12,
            exportedAt: Self.isoNow(),
            universalWatchlist: universalWatchlist,
            watchlistIds: watchlistIds,
            alerts: alerts,
            positions: positions,
            searchHistory: loadSearchHistory(),
            themeRaw: UserDefaults.standard.string(forKey: "lr.v5.theme"),
            intlColors: UserDefaults.standard.bool(forKey: "lr.v5.intlColors"),
            glassOpacity: UserDefaults.standard.object(forKey: "lr.v12.glassOpacity") as? Double ?? 0.70
        )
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
            let payload = try JSONDecoder().decode(UserDataBackupPayload.self, from: data)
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
