import Foundation
import SQLite3
import zlib

// MARK: - 原生只读 SQLite3 高速查询引擎

final class UniverseDB {
    static let shared = UniverseDB()

    var db: OpaquePointer?
    let lock = NSLock()
    let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
    private(set) var isUsingHotUpdatedDB: Bool = false
    private(set) var currentDatabasePath: String? = nil

    // 高频只读小表内存缓存（热更或重置数据库时自动失效，彻底消除重复磁盘 I/O 与锁竞争）
    private var cachedStats: UniverseDBStats? = nil
    private var cachedCrises: [CrisisCaseItem]? = nil
    private var cachedChapters: [PlaybookChapter]? = nil
    private var cachedCalendar: [MacroCalendarEvent]? = nil
    private var cachedCentralBanks: [CentralBankItem]? = nil
    var cachedQualityAudit: DBQualityAudit? = nil

    private func invalidateReadCaches() {
        cachedStats = nil
        cachedCrises = nil
        cachedChapters = nil
        cachedCalendar = nil
        cachedCentralBanks = nil
        cachedQualityAudit = nil
    }

    private func applyReadOnlyPragmas(to ptr: OpaquePointer?) {
        guard let ptr = ptr else { return }
        sqlite3_exec(ptr, "PRAGMA mmap_size = 67108864; PRAGMA cache_size = -16384; PRAGMA temp_store = MEMORY;", nil, nil, nil)
        // Normalize conflicting snapshot changes before filtering and sorting, never edit the source.
        sqlite3_exec(ptr, """
        CREATE TEMP VIEW checked_stocks AS
        SELECT symbol,code,name,price,
               CASE WHEN prev_close>0 AND abs(pct-(price/prev_close-1)*100)>0.05
                    THEN round((price/prev_close-1)*100,2) ELSE pct END AS pct,
               open,high,low,prev_close,volume,amount_yi,turnover,pe,pb,mktcap_yi,nmc_yi
        FROM main.stocks_cn
        """, nil, nil, nil)
        sqlite3_exec(ptr, """
        CREATE TEMP VIEW checked_quant AS
        SELECT f.code,f.symbol,f.name,f.industry,coalesce(s.price,f.price) AS price,coalesce(s.pct,f.pct) AS pct,f.mktcap_yi,f.pe,f.pb,f.ma20,f.ma60,f.ma250,f.ret5d,f.ret20d,f.ret60d,f.ret1y,f.rsi14,f.macd_hist,f.dd52w,f.vol_ratio_5d,f.ann_vol,f.sharpe,f.trend_state,f.roe_3y_avg,f.profit_accel,f.peg,f.div_years,f.ocf_to_profit,f.upside_pct,f.risk_flags,f.risk_summary,f.tech_score,f.fund_score,f.val_score,f.growth_score,f.chip_score,f.safety_score,f.composite_score,f.strategy_tags
        FROM main.a_share_quant_factors f LEFT JOIN checked_stocks s ON s.symbol=f.symbol
        """, nil, nil, nil)
    }

    private var hotDBURL: URL {
        // GC-029: Store large downloadable DB in Application Support & exclude from iCloud backup
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let dir = base.appendingPathComponent("LiquidityRadarV8", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        var dirURL = dir
        var rv = URLResourceValues()
        rv.isExcludedFromBackup = true
        try? dirURL.setResourceValues(rv)
        return dir.appendingPathComponent("titan_universe_hot.db")
    }

    private func cleanupLegacyDocumentsHotDB() {
        guard let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else { return }
        let legacy = docs.appendingPathComponent("LiquidityRadarV8/titan_universe_hot.db")
        if FileManager.default.fileExists(atPath: legacy.path) {
            try? FileManager.default.removeItem(at: legacy)
        }
    }

    private func readMetaVersionInfo(atPath path: String) -> (tablesCount: Int, generatedAt: String) {
        var ptr: OpaquePointer?
        guard sqlite3_open_v2(path, &ptr, SQLITE_OPEN_READONLY, nil) == SQLITE_OK, let p = ptr else {
            if let p = ptr { sqlite3_close(p) }
            return (0, "")
        }
        defer { sqlite3_close(p) }
        var tablesCount = 0
        var generatedAt = ""
        var stmt: OpaquePointer?
        if sqlite3_prepare_v2(p, "SELECT COUNT(*) FROM sqlite_master WHERE type='table'", -1, &stmt, nil) == SQLITE_OK {
            if sqlite3_step(stmt) == SQLITE_ROW {
                tablesCount = Int(sqlite3_column_int(stmt, 0))
            }
            sqlite3_finalize(stmt)
        }
        if sqlite3_prepare_v2(p, "SELECT v FROM meta WHERE k = 'generated_at' LIMIT 1", -1, &stmt, nil) == SQLITE_OK {
            if sqlite3_step(stmt) == SQLITE_ROW, let c = sqlite3_column_text(stmt, 0) {
                generatedAt = String(cString: c)
            }
            sqlite3_finalize(stmt)
        }
        return (tablesCount, generatedAt)
    }

    private init() {
        cleanupLegacyDocumentsHotDB()
        openDatabase()
    }

    deinit {
        if let ptr = db { sqlite3_close(ptr) }
    }

    private func openDatabase() {
        if let ptr = db {
            sqlite3_close(ptr)
            db = nil
        }
        invalidateReadCaches()
        isUsingHotUpdatedDB = false
        currentDatabasePath = nil

        let fm = FileManager.default
        let bundleURL = Bundle.main.url(forResource: "titan_universe", withExtension: "db")

        // GC-003: 仅当沙盒热更新库严格新于随包内置库（且表数量不少于内置库）时加载热更库，避免新版本 IPA 被旧热更库永久遮蔽
        if fm.fileExists(atPath: hotDBURL.path),
           let attrs = try? fm.attributesOfItem(atPath: hotDBURL.path),
           let sz = attrs[.size] as? NSNumber, sz.int64Value > 1_000_000 {
            let hotMeta = readMetaVersionInfo(atPath: hotDBURL.path)
            let bundleMeta = bundleURL.map { readMetaVersionInfo(atPath: $0.path) } ?? (tablesCount: 0, generatedAt: "")
            let hotIsNewer = hotMeta.tablesCount >= bundleMeta.tablesCount && hotMeta.generatedAt > bundleMeta.generatedAt
            if hotIsNewer {
                var ptr: OpaquePointer?
                if sqlite3_open_v2(hotDBURL.path, &ptr, SQLITE_OPEN_READONLY | SQLITE_OPEN_FULLMUTEX, nil) == SQLITE_OK {
                    applyReadOnlyPragmas(to: ptr)
                    db = ptr
                    currentDatabasePath = hotDBURL.path
                    isUsingHotUpdatedDB = true
                    return
                } else if let p = ptr {
                    sqlite3_close(p)
                }
            } else {
                // 内置随包库更新或表结构已升级，清理过期热更库并回退随包新库
                try? fm.removeItem(at: hotDBURL)
            }
        }

        // 回退到随包内置的 titan_universe.db
        guard let url = bundleURL else { return }
        var ptr: OpaquePointer?
        if sqlite3_open_v2(url.path, &ptr, SQLITE_OPEN_READONLY | SQLITE_OPEN_FULLMUTEX, nil) == SQLITE_OK {
            applyReadOnlyPragmas(to: ptr)
            db = ptr
            currentDatabasePath = url.path
        } else if let p = ptr {
            sqlite3_close(p)
        }
    }

    /// 流式解压下载的 .db.gz 并完成 SQLite 完整性校验后原子热替换（免重装 IPA、免重签，仅占 64KB 内存）
    func installHotDatabase(fromGzippedFile gzURL: URL) -> Bool {
        let fm = FileManager.default
        let tmpDB = hotDBURL.deletingLastPathComponent().appendingPathComponent(UUID().uuidString + ".db")
        defer { try? fm.removeItem(at: tmpDB) }
        guard fm.createFile(atPath: tmpDB.path, contents: nil),
              let outHandle = try? FileHandle(forWritingTo: tmpDB) else { return false }

        var okDecompress = false
        if let gz = gzopen(gzURL.path, "rb") {
            defer { gzclose(gz) }
            var buf = [UInt8](repeating: 0, count: 65536)
            var totalBytes = 0
            var readErr = false
            while true {
                let n = gzread(gz, &buf, UInt32(buf.count))
                if n < 0 { readErr = true; break }
                if n == 0 { break }
                if totalBytes + Int(n) > 1_073_741_824 { readErr = true; break }
                // GC-002: Use throwing FileHandle.write(contentsOf:) so disk-full errors are caught safely
                do {
                    try outHandle.write(contentsOf: buf.prefix(Int(n)))
                } catch {
                    readErr = true
                    break
                }
                totalBytes += Int(n)
            }
            okDecompress = (!readErr && totalBytes > 1_000_000)
        }
        try? outHandle.close()
        guard okDecompress else {
            try? fm.removeItem(at: tmpDB)
            return false
        }

        // 在写锁外进行完整性检查，保留正在使用的库直到新库验证完毕。
        guard Self.validCandidate(tmpDB) else { return false }
        let candidate = readMetaVersionInfo(atPath: tmpDB.path)
        let bundled = Bundle.main.url(forResource: "titan_universe", withExtension: "db")
            .map { readMetaVersionInfo(atPath: $0.path) } ?? (tablesCount: 0, generatedAt: "")
        guard candidate.tablesCount >= bundled.tablesCount,
              candidate.generatedAt > bundled.generatedAt else { return false }
        lock.lock()
        defer { lock.unlock() }
        if isUsingHotUpdatedDB {
            let current = readMetaVersionInfo(atPath: hotDBURL.path)
            guard candidate.tablesCount >= current.tablesCount, candidate.generatedAt > current.generatedAt else { return false }
        }
        if let ptr = db {
            sqlite3_close(ptr)
            db = nil
        }
        do {
            if fm.fileExists(atPath: hotDBURL.path) {
                _ = try fm.replaceItemAt(hotDBURL, withItemAt: tmpDB)
            } else {
                try fm.moveItem(at: tmpDB, to: hotDBURL)
            }
            var fileURL = hotDBURL
            var rv = URLResourceValues()
            rv.isExcludedFromBackup = true
            try? fileURL.setResourceValues(rv)
            openDatabase()
            return db != nil && isUsingHotUpdatedDB
        } catch {
            try? fm.removeItem(at: tmpDB)
            openDatabase()
            return false
        }
    }

    private static func validCandidate(_ file: URL) -> Bool {
        var handle: OpaquePointer?
        defer { if let handle = handle { sqlite3_close(handle) } }
        guard sqlite3_open_v2(file.path, &handle, SQLITE_OPEN_READONLY, nil) == SQLITE_OK else { return false }
        func scalar(_ sql: String) -> String? {
            var stmt: OpaquePointer?
            defer { sqlite3_finalize(stmt) }
            guard sqlite3_prepare_v2(handle, sql, -1, &stmt, nil) == SQLITE_OK,
                  sqlite3_step(stmt) == SQLITE_ROW, let raw = sqlite3_column_text(stmt, 0) else { return nil }
            return String(cString: raw)
        }
        guard scalar("PRAGMA quick_check(1)") == "ok",
              (Int(scalar("SELECT COUNT(*) FROM universe_assets") ?? "") ?? 0) >= 100 else { return false }
        return ["stocks_cn", "funds_cn", "kline_daily", "a_share_quant_factors", "a_share_filing_history", "a_share_risk_lens", "a_share_factor_ic", "a_share_strategy_curves", "index_evidence"].allSatisfy {
            scalar("SELECT 1 FROM \($0) LIMIT 1") == "1"
        }
    }

    /// 清除热更新库，恢复随包内置离线数据库
    func resetToBundledDatabase() {
        lock.lock()
        defer { lock.unlock() }
        if let ptr = db {
            sqlite3_close(ptr)
            db = nil
        }
        try? FileManager.default.removeItem(at: hotDBURL)
        openDatabase()
    }

    var isAvailable: Bool { db != nil }

    /// 0ms 单股实时价格与涨跌快照兜底（按主键 symbol 走 O(log N) 索引，绝不触发 5,504 行全表扫描）
    func fetchCNStockPriceSnapshot(symbolOrCode: String) -> (price: Double, pct: Double)? {
        lock.lock(); defer { lock.unlock() }
        guard let db = db else { return nil }
        // A prefixed index such as sh000001 must never fall back to sz000001.
        let raw = symbolOrCode.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !raw.isEmpty else { return nil }

        func lookupBySymbol(_ sym: String) -> (Double, Double)? {
            var stmt: OpaquePointer?
            defer { sqlite3_finalize(stmt) }
            guard sqlite3_prepare_v2(db, "SELECT price, pct FROM checked_stocks AS stocks_cn WHERE symbol = ? LIMIT 1", -1, &stmt, nil) == SQLITE_OK else { return nil }
            sqlite3_bind_text(stmt, 1, sym, -1, transient)
            if sqlite3_step(stmt) == SQLITE_ROW {
                let p = sqlite3_column_double(stmt, 0)
                if p > 0 { return (p, sqlite3_column_double(stmt, 1)) }
            }
            return nil
        }

        if raw.hasPrefix("sh") || raw.hasPrefix("sz") || raw.hasPrefix("bj") {
            return lookupBySymbol(raw)
        }
        if raw.count == 6 && raw.allSatisfy(\.isNumber) {
            let pfx = (raw.hasPrefix("6") || raw.hasPrefix("5")) ? "sh" : ((raw.hasPrefix("4") || raw.hasPrefix("8") || raw.hasPrefix("92")) ? "bj" : "sz")
            if let hit = lookupBySymbol(pfx + raw) {
                return hit
            }
        }
        var stmt: OpaquePointer?
        defer { sqlite3_finalize(stmt) }
        guard sqlite3_prepare_v2(db, "SELECT price, pct FROM checked_stocks AS stocks_cn WHERE code = ? LIMIT 1", -1, &stmt, nil) == SQLITE_OK else { return nil }
        sqlite3_bind_text(stmt, 1, raw, -1, transient)
        if sqlite3_step(stmt) == SQLITE_ROW {
            let p = sqlite3_column_double(stmt, 0)
            if p > 0 { return (p, sqlite3_column_double(stmt, 1)) }
        }
        return nil
    }

    /// 批量精确读取 A 股价格与涨跌快照（替代自选/总览 N+1 单条查询，返回以原输入键为 key 的字典）
    func fetchBatchCNStockPriceSnapshots(symbolsOrCodes: [String]) -> [String: (price: Double, pct: Double)] {
        lock.lock(); defer { lock.unlock() }
        guard let db = db, !symbolsOrCodes.isEmpty else { return [:] }
        var normalizedSyms: [String] = []
        var bareCodes: [String] = []
        var symSet = Set<String>()
        var codeSet = Set<String>()
        for input in symbolsOrCodes {
            let raw = input.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            guard !raw.isEmpty else { continue }
            if raw.hasPrefix("sh") || raw.hasPrefix("sz") || raw.hasPrefix("bj") {
                if symSet.insert(raw).inserted { normalizedSyms.append(raw) }
            } else if raw.count == 6 && raw.allSatisfy(\.isNumber) {
                let pfx = (raw.hasPrefix("6") || raw.hasPrefix("5")) ? "sh" : ((raw.hasPrefix("4") || raw.hasPrefix("8") || raw.hasPrefix("92")) ? "bj" : "sz")
                let sym = pfx + raw
                if symSet.insert(sym).inserted { normalizedSyms.append(sym) }
                if codeSet.insert(raw).inserted { bareCodes.append(raw) }
            } else {
                if codeSet.insert(raw).inserted { bareCodes.append(raw) }
            }
        }
        var bySymbol: [String: (Double, Double)] = [:]
        var byCode: [String: (Double, Double)] = [:]
        if !normalizedSyms.isEmpty {
            let placeholders = Array(repeating: "?", count: normalizedSyms.count).joined(separator: ",")
            let sql = "SELECT symbol, code, price, pct FROM checked_stocks AS stocks_cn WHERE symbol IN (\(placeholders))"
            var stmt: OpaquePointer?
            defer { sqlite3_finalize(stmt) }
            if sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK {
                for (i, sym) in normalizedSyms.enumerated() {
                    sqlite3_bind_text(stmt, Int32(i + 1), sym, -1, transient)
                }
                while sqlite3_step(stmt) == SQLITE_ROW {
                    let p = sqlite3_column_double(stmt, 2)
                    guard p > 0 else { continue }
                    let snap = (p, sqlite3_column_double(stmt, 3))
                    bySymbol[colText(stmt, 0).lowercased()] = snap
                    byCode[colText(stmt, 1).lowercased()] = snap
                }
            }
        }
        let missingCodes = bareCodes.filter { byCode[$0] == nil }
        if !missingCodes.isEmpty {
            let placeholders = Array(repeating: "?", count: missingCodes.count).joined(separator: ",")
            let sql = "SELECT code, price, pct FROM checked_stocks AS stocks_cn WHERE code IN (\(placeholders))"
            var stmt: OpaquePointer?
            defer { sqlite3_finalize(stmt) }
            if sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK {
                for (i, c) in missingCodes.enumerated() {
                    sqlite3_bind_text(stmt, Int32(i + 1), c, -1, transient)
                }
                while sqlite3_step(stmt) == SQLITE_ROW {
                    let p = sqlite3_column_double(stmt, 1)
                    guard p > 0 else { continue }
                    byCode[colText(stmt, 0).lowercased()] = (p, sqlite3_column_double(stmt, 2))
                }
            }
        }
        var out: [String: (price: Double, pct: Double)] = [:]
        for input in symbolsOrCodes {
            let raw = input.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if raw.hasPrefix("sh") || raw.hasPrefix("sz") || raw.hasPrefix("bj") {
                if let hit = bySymbol[raw] { out[input] = hit }
            } else if raw.count == 6 && raw.allSatisfy(\.isNumber) {
                let pfx = (raw.hasPrefix("6") || raw.hasPrefix("5")) ? "sh" : ((raw.hasPrefix("4") || raw.hasPrefix("8") || raw.hasPrefix("92")) ? "bj" : "sz")
                if let hit = bySymbol[pfx + raw] ?? byCode[raw] { out[input] = hit }
            } else if let hit = byCode[raw] {
                out[input] = hit
            }
        }
        return out
    }

    /// 批量精确读取场内基金（ETF/LOF）价格与涨跌快照
    func fetchBatchCNFundSnapshots(codes: [String]) -> [String: (price: Double, pct: Double)] {
        lock.lock(); defer { lock.unlock() }
        guard let db = db else { return [:] }
        let unique = Array(Set(codes.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }))
        guard !unique.isEmpty else { return [:] }
        let placeholders = Array(repeating: "?", count: unique.count).joined(separator: ",")
        let sql = "SELECT code, price, pct FROM funds_cn WHERE price > 0 AND code IN (\(placeholders))"
        var stmt: OpaquePointer?
        defer { sqlite3_finalize(stmt) }
        var out: [String: (price: Double, pct: Double)] = [:]
        if sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK {
            for (i, code) in unique.enumerated() {
                sqlite3_bind_text(stmt, Int32(i + 1), code, -1, transient)
            }
            while sqlite3_step(stmt) == SQLITE_ROW {
                let code = colText(stmt, 0)
                let p = sqlite3_column_double(stmt, 1)
                if !code.isEmpty, p > 0 {
                    out[code] = (p, sqlite3_column_double(stmt, 2))
                }
            }
        }
        return out
    }

    /// 批量精确读取场内基金完整记录（用于国家队 ETF 与估值对应 ETF，替代 N+1 LIKE 查询）
    func fetchBatchCNFunds(codes: [String]) -> [String: CNFundItem] {
        lock.lock(); defer { lock.unlock() }
        guard let db = db else { return [:] }
        let unique = Array(Set(codes.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }))
        guard !unique.isEmpty else { return [:] }
        let placeholders = Array(repeating: "?", count: unique.count).joined(separator: ",")
        let sql = "SELECT symbol,code,name,fund_type,price,pct,amount_yi,turnover,volume FROM funds_cn WHERE price > 0 AND code IN (\(placeholders))"
        var stmt: OpaquePointer?
        defer { sqlite3_finalize(stmt) }
        var out: [String: CNFundItem] = [:]
        if sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK {
            for (i, code) in unique.enumerated() {
                sqlite3_bind_text(stmt, Int32(i + 1), code, -1, transient)
            }
            while sqlite3_step(stmt) == SQLITE_ROW {
                let item = CNFundItem(
                    symbol: colText(stmt, 0), code: colText(stmt, 1), name: colText(stmt, 2),
                    fundType: colText(stmt, 3), price: sqlite3_column_double(stmt, 4),
                    pct: sqlite3_column_double(stmt, 5), amountYi: sqlite3_column_double(stmt, 6),
                    turnover: sqlite3_column_double(stmt, 7), volume: sqlite3_column_double(stmt, 8)
                )
                if !item.code.isEmpty { out[item.code] = item }
            }
        }
        return out
    }

    /// 批量精确读取全球旗舰资产快照（按小写 symbol 映射）
    func fetchBatchUniverseAssetSnapshots(symbols: [String]) -> [String: (price: Double, pct: Double)] {
        lock.lock(); defer { lock.unlock() }
        guard let db = db else { return [:] }
        let unique = Array(Set(symbols.map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }.filter { !$0.isEmpty }))
        guard !unique.isEmpty else { return [:] }
        let placeholders = Array(repeating: "?", count: unique.count).joined(separator: ",")
        let sql = "SELECT LOWER(symbol), price, pct1d FROM universe_assets WHERE bars_count > 20 AND LOWER(symbol) IN (\(placeholders))"
        var stmt: OpaquePointer?
        defer { sqlite3_finalize(stmt) }
        var out: [String: (price: Double, pct: Double)] = [:]
        if sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK {
            for (i, sym) in unique.enumerated() {
                sqlite3_bind_text(stmt, Int32(i + 1), sym, -1, transient)
            }
            while sqlite3_step(stmt) == SQLITE_ROW {
                let key = colText(stmt, 0)
                if !key.isEmpty {
                    out[key] = (sqlite3_column_double(stmt, 1), sqlite3_column_double(stmt, 2))
                }
            }
        }
        return out
    }

    func colText(_ stmt: OpaquePointer?, _ idx: Int32) -> String {
        guard let c = sqlite3_column_text(stmt, idx) else { return "" }
        return String(cString: c)
    }

    func fetchStats() -> UniverseDBStats {
        lock.lock(); defer { lock.unlock() }
        if let hit = cachedStats { return hit }
        var map: [String: String] = [:]
        guard let db = db else {
            return UniverseDBStats(stocksCount: 0, fundsCount: 0, universeCount: 0, klineBarsCount: 0, crisesCount: 0, chaptersCount: 0, calendarCount: 0, generatedAt: "")
        }
        var stmt: OpaquePointer?
        if sqlite3_prepare_v2(db, "SELECT k, v FROM meta", -1, &stmt, nil) == SQLITE_OK {
            while sqlite3_step(stmt) == SQLITE_ROW {
                map[colText(stmt, 0)] = colText(stmt, 1)
            }
        }
        sqlite3_finalize(stmt)
        let stats = UniverseDBStats(
            stocksCount: Int(map["stocks_cn_count"] ?? "0") ?? 0,
            fundsCount: Int(map["funds_cn_count"] ?? "0") ?? 0,
            universeCount: Int(map["universe_count"] ?? "0") ?? 0,
            klineBarsCount: Int(map["kline_bars_count"] ?? "0") ?? 0,
            crisesCount: Int(map["crises_count"] ?? "0") ?? 0,
            chaptersCount: Int(map["chapters_count"] ?? "0") ?? 0,
            calendarCount: Int(map["calendar_count"] ?? "0") ?? 0,
            generatedAt: map["generated_at"] ?? ""
        )
        cachedStats = stats
        return stats
    }

    func queryCNStocks(query: String, preset: ScreenerPreset, sort: ScreenerSort, limit: Int = 120) -> [CNStockItem] {
        lock.lock(); defer { lock.unlock() }
        guard let db = db else { return [] }
        var clauses: [String] = ["price > 0"]
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if !q.isEmpty {
            clauses.append("(code LIKE ? OR name LIKE ? OR symbol LIKE ?)")
        }
        switch preset {
        case .hotAmount: break
        case .grahamValue: clauses.append("pe > 0 AND pe <= 15 AND pb > 0 AND pb <= 1.5")
        case .blueChip: clauses.append("mktcap_yi >= 500")
        case .momentum: clauses.append("pct >= 3.0")
        case .highTurnover: clauses.append("turnover >= 5.0")
        case .oversold: clauses.append("pct <= -3.5")
        case .midGrowth: clauses.append("mktcap_yi >= 100 AND mktcap_yi <= 500")
        case .highROE: clauses.append("EXISTS (SELECT 1 FROM stocks_cn_profile p WHERE p.code = stocks_cn.code AND p.roe >= 12.0)")
        case .highGrowth: clauses.append("EXISTS (SELECT 1 FROM stocks_cn_profile p WHERE p.code = stocks_cn.code AND p.profit_yoy >= 30.0)")
        case .chipConcentrated: clauses.append("EXISTS (SELECT 1 FROM stocks_cn_profile p WHERE p.code = stocks_cn.code AND p.holder_num > 0 AND p.holder_chg_pct <= -5.0)")
        }
        let orderBy: String
        switch sort {
        case .amountDesc: orderBy = "amount_yi DESC"
        case .mktcapDesc: orderBy = "mktcap_yi DESC"
        case .pctDesc: orderBy = "pct DESC"
        case .pctAsc: orderBy = "pct ASC"
        case .peAsc:
            clauses.append("pe > 0")
            orderBy = "pe ASC"
        case .pbAsc:
            clauses.append("pb > 0")
            orderBy = "pb ASC"
        case .turnoverDesc: orderBy = "turnover DESC"
        }

        let sql = "SELECT symbol,code,name,price,pct,open,high,low,prev_close,volume,amount_yi,turnover,pe,pb,mktcap_yi,nmc_yi FROM checked_stocks AS stocks_cn WHERE \(clauses.joined(separator: " AND ")) ORDER BY \(orderBy) LIMIT \(limit)"
        var stmt: OpaquePointer?
        var out: [CNStockItem] = []
        if sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK {
            if !q.isEmpty {
                let pat = "%\(q)%"
                sqlite3_bind_text(stmt, 1, pat, -1, transient)
                sqlite3_bind_text(stmt, 2, pat, -1, transient)
                sqlite3_bind_text(stmt, 3, pat, -1, transient)
            }
            while sqlite3_step(stmt) == SQLITE_ROW {
                out.append(CNStockItem(
                    symbol: colText(stmt, 0), code: colText(stmt, 1), name: colText(stmt, 2),
                    price: sqlite3_column_double(stmt, 3), pct: sqlite3_column_double(stmt, 4),
                    open: sqlite3_column_double(stmt, 5), high: sqlite3_column_double(stmt, 6),
                    low: sqlite3_column_double(stmt, 7), prevClose: sqlite3_column_double(stmt, 8),
                    volume: sqlite3_column_double(stmt, 9), amountYi: sqlite3_column_double(stmt, 10),
                    turnover: sqlite3_column_double(stmt, 11), pe: sqlite3_column_double(stmt, 12),
                    pb: sqlite3_column_double(stmt, 13), mktcapYi: sqlite3_column_double(stmt, 14),
                    nmcYi: sqlite3_column_double(stmt, 15)
                ))
            }
        }
        sqlite3_finalize(stmt)
        return out
    }

    func queryCNFunds(query: String, fundType: String = "ALL", limit: Int = 120) -> [CNFundItem] {
        lock.lock(); defer { lock.unlock() }
        guard let db = db else { return [] }
        var clauses: [String] = ["price > 0"]
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if !q.isEmpty { clauses.append("(code LIKE ? OR name LIKE ? OR symbol LIKE ?)") }
        if fundType != "ALL" { clauses.append("fund_type = '\(fundType == "LOF" ? "LOF" : "ETF")'") }
        let sql = "SELECT symbol,code,name,fund_type,price,pct,amount_yi,turnover,volume FROM funds_cn WHERE \(clauses.joined(separator: " AND ")) ORDER BY amount_yi DESC LIMIT \(limit)"
        var stmt: OpaquePointer?
        var out: [CNFundItem] = []
        if sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK {
            if !q.isEmpty {
                let pat = "%\(q)%"
                sqlite3_bind_text(stmt, 1, pat, -1, transient)
                sqlite3_bind_text(stmt, 2, pat, -1, transient)
                sqlite3_bind_text(stmt, 3, pat, -1, transient)
            }
            while sqlite3_step(stmt) == SQLITE_ROW {
                out.append(CNFundItem(
                    symbol: colText(stmt, 0), code: colText(stmt, 1), name: colText(stmt, 2),
                    fundType: colText(stmt, 3), price: sqlite3_column_double(stmt, 4),
                    pct: sqlite3_column_double(stmt, 5), amountYi: sqlite3_column_double(stmt, 6),
                    turnover: sqlite3_column_double(stmt, 7), volume: sqlite3_column_double(stmt, 8)
                ))
            }
        }
        sqlite3_finalize(stmt)
        return out
    }

    func queryUniverseAssets(market: String = "ALL", query: String = "", sortBy: String = "trend") -> [UniverseAssetItem] {
        lock.lock(); defer { lock.unlock() }
        guard let db = db else { return [] }
        var clauses: [String] = ["bars_count > 20"]
        if market != "ALL" { clauses.append("market = ?") }
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if !q.isEmpty { clauses.append("(symbol LIKE ? OR name LIKE ? OR sector LIKE ?)") }
        let orderCol: String
        switch sortBy {
        case "ret1y": orderCol = "ret1y DESC"
        case "ret3y": orderCol = "ret3y DESC"
        case "ytd": orderCol = "ytd DESC"
        case "rsiAsc": orderCol = "rsi14 ASC"
        case "sharpe": orderCol = "sharpe DESC"
        case "pct1d": orderCol = "pct1d DESC"
        default: orderCol = "trend_score DESC, ret1y DESC"
        }
        let sql = "SELECT symbol,name,market,sector,price,pct1d,chg20d,chg60d,ytd,ret1y,ret3y,rsi14,macd_hist,dd52w,ann_vol,sharpe,trend_score,signal_tag,bars_count,start_date,end_date FROM universe_assets WHERE \(clauses.joined(separator: " AND ")) ORDER BY \(orderCol)"
        var stmt: OpaquePointer?
        var out: [UniverseAssetItem] = []
        if sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK {
            var bindIdx: Int32 = 1
            if market != "ALL" {
                sqlite3_bind_text(stmt, bindIdx, market, -1, transient); bindIdx += 1
            }
            if !q.isEmpty {
                let pat = "%\(q)%"
                sqlite3_bind_text(stmt, bindIdx, pat, -1, transient); bindIdx += 1
                sqlite3_bind_text(stmt, bindIdx, pat, -1, transient); bindIdx += 1
                sqlite3_bind_text(stmt, bindIdx, pat, -1, transient)
            }
            while sqlite3_step(stmt) == SQLITE_ROW {
                out.append(UniverseAssetItem(
                    symbol: colText(stmt, 0), name: colText(stmt, 1), market: colText(stmt, 2), sector: colText(stmt, 3),
                    price: sqlite3_column_double(stmt, 4), pct1d: sqlite3_column_double(stmt, 5),
                    chg20d: sqlite3_column_double(stmt, 6), chg60d: sqlite3_column_double(stmt, 7),
                    ytd: sqlite3_column_double(stmt, 8), ret1y: sqlite3_column_double(stmt, 9),
                    ret3y: sqlite3_column_double(stmt, 10), rsi14: sqlite3_column_double(stmt, 11),
                    macdHist: sqlite3_column_double(stmt, 12), dd52w: sqlite3_column_double(stmt, 13),
                    annVol: sqlite3_column_double(stmt, 14), sharpe: sqlite3_column_double(stmt, 15),
                    trendScore: Int(sqlite3_column_int(stmt, 16)), signalTag: colText(stmt, 17),
                    barsCount: Int(sqlite3_column_int(stmt, 18)), startDate: colText(stmt, 19), endDate: colText(stmt, 20)
                ))
            }
        }
        sqlite3_finalize(stmt)
        return out
    }

    func fetchKlineBars(symbol: String, limit: Int = 2500) -> [OHLCVBar] {
        lock.lock(); defer { lock.unlock() }
        guard let db = db else { return [] }
        let sql = "SELECT dt, open, high, low, close, volume FROM (SELECT dt, open, high, low, close, volume FROM kline_daily WHERE symbol = ? AND volume >= 0 AND dt <= date('now','+8 hours') AND low > 0 AND high >= low AND open >= low AND open <= high AND close >= low AND close <= high ORDER BY dt DESC LIMIT ?) ORDER BY dt ASC"
        var stmt: OpaquePointer?
        var out: [OHLCVBar] = []
        if sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK {
            sqlite3_bind_text(stmt, 1, symbol, -1, transient)
            sqlite3_bind_int(stmt, 2, Int32(limit))
            while sqlite3_step(stmt) == SQLITE_ROW {
                out.append(OHLCVBar(
                    dateStr: colText(stmt, 0),
                    open: sqlite3_column_double(stmt, 1),
                    high: sqlite3_column_double(stmt, 2),
                    low: sqlite3_column_double(stmt, 3),
                    close: sqlite3_column_double(stmt, 4),
                    volume: sqlite3_column_double(stmt, 5)
                ))
            }
        }
        sqlite3_finalize(stmt)
        return out
    }

    func fetchCrises() -> [CrisisCaseItem] {
        lock.lock(); defer { lock.unlock() }
        if let hit = cachedCrises { return hit }
        guard let db = db else { return [] }
        var stmt: OpaquePointer?
        var out: [CrisisCaseItem] = []
        if sqlite3_prepare_v2(db, "SELECT id,period,title,region,trigger_cause,peak_stats,stocks_impact,gold_impact,bond_impact,fx_impact,lesson FROM crises ORDER BY id ASC", -1, &stmt, nil) == SQLITE_OK {
            while sqlite3_step(stmt) == SQLITE_ROW {
                out.append(CrisisCaseItem(
                    id: colText(stmt, 0), period: colText(stmt, 1), title: colText(stmt, 2),
                    region: colText(stmt, 3), triggerCause: colText(stmt, 4), peakStats: colText(stmt, 5),
                    stocksImpact: colText(stmt, 6), goldImpact: colText(stmt, 7),
                    bondImpact: colText(stmt, 8), fxImpact: colText(stmt, 9), lesson: colText(stmt, 10)
                ))
            }
        }
        sqlite3_finalize(stmt)
        if !out.isEmpty { cachedCrises = out }
        return out
    }

    func fetchResearchChapters() -> [PlaybookChapter] {
        lock.lock(); defer { lock.unlock() }
        if let hit = cachedChapters { return hit }
        guard let db = db else { return [] }
        var stmt: OpaquePointer?
        var out: [PlaybookChapter] = []
        if sqlite3_prepare_v2(db, "SELECT id,cat,title,summary,key_rule FROM research_chapters ORDER BY id ASC", -1, &stmt, nil) == SQLITE_OK {
            while sqlite3_step(stmt) == SQLITE_ROW {
                out.append(PlaybookChapter(
                    id: colText(stmt, 0), cat: colText(stmt, 1), title: colText(stmt, 2),
                    summary: colText(stmt, 3), keyRule: colText(stmt, 4)
                ))
            }
        }
        sqlite3_finalize(stmt)
        if !out.isEmpty { cachedChapters = out }
        return out
    }

    func fetchMacroCalendar() -> [MacroCalendarEvent] {
        lock.lock(); defer { lock.unlock() }
        if let hit = cachedCalendar { return hit }
        guard let db = db else { return [] }
        var stmt: OpaquePointer?
        var out: [MacroCalendarEvent] = []
        if sqlite3_prepare_v2(db, "SELECT id,region,title,schedule,importance,linked_asset,description FROM macro_calendar ORDER BY importance DESC, id ASC", -1, &stmt, nil) == SQLITE_OK {
            while sqlite3_step(stmt) == SQLITE_ROW {
                out.append(MacroCalendarEvent(
                    id: colText(stmt, 0), region: colText(stmt, 1), title: colText(stmt, 2),
                    schedule: colText(stmt, 3), importance: Int(sqlite3_column_int(stmt, 4)),
                    linkedAsset: colText(stmt, 5), description: colText(stmt, 6)
                ))
            }
        }
        sqlite3_finalize(stmt)
        if !out.isEmpty { cachedCalendar = out }
        return out
    }

    /// 按代码自动拼装完整基本面/量化指标元信息（供全局 Router 跳转 UniverseStockDetailView 使用）
    func buildMetaForSymbol(_ symbol: String, market: String, fallbackPrice: Double) -> [(String, String)] {
        let u = queryUniverseAssets(market: "ALL", query: symbol)
        if let hit = u.first(where: { $0.symbol.caseInsensitiveCompare(symbol) == .orderedSame }) {
            return [
                ("趋势评分", "\(hit.trendScore)分 (\(hit.signalTag))"),
                ("RSI(14)", Fmt.num(hit.rsi14, digits: 1)),
                ("近1年回报", Fmt.signed(hit.ret1y, digits: 1, suffix: "%")),
                ("近3年回报", Fmt.signed(hit.ret3y, digits: 1, suffix: "%")),
                ("距52W高回撤", "\(Fmt.num(hit.dd52w, digits: 1))%"),
                ("年化夏普", Fmt.num(hit.sharpe, digits: 2))
            ]
        }
        let st = queryCNStocks(query: symbol, preset: .hotAmount, sort: .amountDesc, limit: 3)
        if let s = st.first(where: { $0.symbol.caseInsensitiveCompare(symbol) == .orderedSame || $0.code == symbol }) {
            return [
                ("市盈率 PE", s.pe > 0 ? Fmt.num(s.pe, digits: 1) : "亏损"),
                ("市净率 PB", Fmt.num(s.pb, digits: 2)),
                ("总市值", "\(Fmt.num(s.mktcapYi, digits: 1))亿"),
                ("流通市值", "\(Fmt.num(s.nmcYi, digits: 1))亿"),
                ("成交额", "\(Fmt.num(s.amountYi, digits: 2))亿"),
                ("换手率", "\(Fmt.num(s.turnover, digits: 2))%")
            ]
        }
        let f = queryCNFunds(query: symbol, limit: 3)
        if let fn = f.first(where: { $0.symbol.caseInsensitiveCompare(symbol) == .orderedSame || $0.code == symbol }) {
            return [
                ("基金类型", fn.fundType),
                ("最新价", "¥\(Fmt.num(fn.price, digits: 4))"),
                ("成交额", "\(Fmt.num(fn.amountYi, digits: 2))亿"),
                ("换手率", "\(Fmt.num(fn.turnover, digits: 2))%")
            ]
        }
        return [("代码", symbol), ("市场", market), ("参考价", Fmt.num(fallbackPrice, digits: 2))]
    }

    private static let liveSession: URLSession = {
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 8.0
        cfg.timeoutIntervalForResource = 14.0
        cfg.httpAdditionalHeaders = [
            "User-Agent": "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/132.0.0.0 Safari/537.36"
        ]
        return URLSession(configuration: cfg)
    }()

    /// 永不停更实时日 K 线尾根缝合器：支持 A股/ETF（新浪）、港股/美股（腾讯）、主流加密（Gate.io）
    static func fetchLiveKlineTail(symbol: String, market: String) async -> [OHLCVBar] {
        if symbol.hasPrefix("sh") || symbol.hasPrefix("sz") || symbol.hasPrefix("bj") {
            return await fetchLiveCNKline(symbol: symbol)
        }
        if symbol.hasPrefix("hk") {
            guard let url = URL(string: "https://web.ifzq.gtimg.cn/appstock/app/fqkline/get?param=\(symbol),day,,,20,qfq") else { return [] }
            var req = URLRequest(url: url); req.timeoutInterval = 6
            req.setValue("https://gu.qq.com/", forHTTPHeaderField: "Referer")
            if let (data, resp) = try? await liveSession.data(for: req),
               (resp as? HTTPURLResponse)?.statusCode == 200,
               let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let node = (root["data"] as? [String: Any])?[symbol] as? [String: Any],
               let rows = (node["qfqday"] as? [[Any]]) ?? (node["day"] as? [[Any]]) {
                return rows.compactMap { r in
                    guard r.count >= 5, let dt = r[0] as? String,
                          let o = Double("\(r[1])"), let c = Double("\(r[2])"),
                          let h = Double("\(r[3])"), let l = Double("\(r[4])"), c > 0 else { return nil }
                    let v = r.count > 5 ? (Double("\(r[5])") ?? 0) : 0
                    return OHLCVBar(dateStr: String(dt.prefix(10)), open: o, high: h, low: l, close: c, volume: v)
                }
            }
            return []
        }
        if symbol.hasSuffix("-USD") || market == "CRYPTO" {
            let base = symbol.replacingOccurrences(of: "-USD", with: "").uppercased()
            let pairGt = "\(base)_USDT"
            if let url = URL(string: "https://api.gateio.ws/api/v4/spot/candlesticks?currency_pair=\(pairGt)&interval=1d&limit=20") {
                var req = URLRequest(url: url); req.timeoutInterval = 6
                if let (data, resp) = try? await liveSession.data(for: req),
                   (resp as? HTTPURLResponse)?.statusCode == 200,
                   let arr = try? JSONSerialization.jsonObject(with: data) as? [[Any]], !arr.isEmpty {
                    return arr.compactMap { x in
                        guard x.count >= 7,
                              let ts = Double("\(x[0])"),
                              let c = Double("\(x[2])"), let h = Double("\(x[3])"),
                              let l = Double("\(x[4])"), let o = Double("\(x[5])"), c > 0 else { return nil }
                        let v = Double("\(x[6])") ?? 0
                        return OHLCVBar(dateStr: FastDateFmt.ymdUTC(Date(timeIntervalSince1970: ts)), open: o, high: h, low: l, close: c, volume: v)
                    }
                }
            }
            return []
        }
        // 中国国内商品/国债/股指期货（如 RB0/CU0/T0/TL0/IF0/LC0/EC0）实时尾根缝合
        if market == "FUT" && symbol.hasSuffix("0") {
            if let url = URL(string: "https://stock2.finance.sina.com.cn/futures/api/jsonp.php/var%20_x=/InnerFuturesNewService.getDailyKLine?symbol=\(symbol)") {
                var req = URLRequest(url: url); req.timeoutInterval = 7
                req.setValue("https://finance.sina.com.cn/", forHTTPHeaderField: "Referer")
                if let (data, resp) = try? await liveSession.data(for: req),
                   (resp as? HTTPURLResponse)?.statusCode == 200,
                   let txt = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1),
                   let a = txt.firstIndex(of: "["), let b = txt.lastIndex(of: "]"),
                   let jData = String(txt[a...b]).data(using: .utf8),
                   let arr = try? JSONSerialization.jsonObject(with: jData) as? [[String: Any]] {
                    return arr.suffix(20).compactMap { r in
                        guard let dt = r["d"] as? String,
                              let o = Double("\(r["o"] ?? "")"), let h = Double("\(r["h"] ?? "")"),
                              let l = Double("\(r["l"] ?? "")"), let c = Double("\(r["c"] ?? "")"), c > 0 else { return nil }
                        let v = Double("\(r["v"] ?? "0")") ?? 0
                        return OHLCVBar(dateStr: String(dt.prefix(10)), open: o, high: h, low: l, close: c, volume: v)
                    }
                }
            }
            return []
        }
        if market == "US" || (symbol.first?.isLetter == true && !symbol.contains("_") && !symbol.contains("-")) {
            let txSym = "us\(symbol)"
            guard let url = URL(string: "https://web.ifzq.gtimg.cn/appstock/app/usfqkline/get?param=\(txSym),day,,,20,qfq") else { return [] }
            var req = URLRequest(url: url); req.timeoutInterval = 6
            req.setValue("https://gu.qq.com/", forHTTPHeaderField: "Referer")
            if let (data, resp) = try? await liveSession.data(for: req),
               (resp as? HTTPURLResponse)?.statusCode == 200,
               let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let node = (root["data"] as? [String: Any])?[txSym] as? [String: Any],
               let rows = (node["qfqday"] as? [[Any]]) ?? (node["day"] as? [[Any]]) {
                return rows.compactMap { r in
                    guard r.count >= 5, let dt = r[0] as? String,
                          let o = Double("\(r[1])"), let c = Double("\(r[2])"),
                          let h = Double("\(r[3])"), let l = Double("\(r[4])"), c > 0 else { return nil }
                    let v = r.count > 5 ? (Double("\(r[5])") ?? 0) : 0
                    return OHLCVBar(dateStr: String(dt.prefix(10)), open: o, high: h, low: l, close: c, volume: v)
                }
            }
        }
        return []
    }

    func fetchCentralBanks() -> [CentralBankItem] {
        lock.lock(); defer { lock.unlock() }
        if let hit = cachedCentralBanks { return hit }
        guard let db = db else { return [] }
        var out: [CentralBankItem] = []
        var stmt: OpaquePointer?
        if sqlite3_prepare_v2(db, "SELECT id, region, bank_name, policy_rate, yield_10y, stance, linked_symbol, commentary FROM central_banks", -1, &stmt, nil) == SQLITE_OK {
            while sqlite3_step(stmt) == SQLITE_ROW {
                out.append(CentralBankItem(
                    id: colText(stmt, 0), region: colText(stmt, 1), bankName: colText(stmt, 2),
                    policyRate: sqlite3_column_double(stmt, 3), yield10y: sqlite3_column_double(stmt, 4),
                    stance: colText(stmt, 5), linkedSymbol: colText(stmt, 6), commentary: colText(stmt, 7)
                ))
            }
            sqlite3_finalize(stmt)
        }
        if !out.isEmpty { cachedCentralBanks = out }
        return out
    }

    func fetchAShareLHB() -> [LHBStockItem] {
        lock.lock(); defer { lock.unlock() }
        guard let db = db else { return [] }
        var out: [LHBStockItem] = []
        var stmt: OpaquePointer?
        if sqlite3_prepare_v2(db, "SELECT id, symbol, code, name, trade_date, close_price, chg_pct, net_buy_wan, reason FROM a_share_lhb ORDER BY net_buy_wan DESC", -1, &stmt, nil) == SQLITE_OK {
            while sqlite3_step(stmt) == SQLITE_ROW {
                out.append(LHBStockItem(
                    id: colText(stmt, 0), symbol: colText(stmt, 1), code: colText(stmt, 2),
                    name: colText(stmt, 3), tradeDate: colText(stmt, 4),
                    closePrice: sqlite3_column_double(stmt, 5), chgPct: sqlite3_column_double(stmt, 6),
                    netBuyWan: sqlite3_column_double(stmt, 7), reason: colText(stmt, 8)
                ))
            }
            sqlite3_finalize(stmt)
        }
        return out
    }

    func fetchAShareBlockTrades() -> [BlockTradeItem] {
        lock.lock(); defer { lock.unlock() }
        guard let db = db else { return [] }
        var out: [BlockTradeItem] = []
        var stmt: OpaquePointer?
        if sqlite3_prepare_v2(db, "SELECT id, symbol, code, name, trade_date, deal_price, premium_pct, deal_amt_wan FROM a_share_block ORDER BY deal_amt_wan DESC", -1, &stmt, nil) == SQLITE_OK {
            while sqlite3_step(stmt) == SQLITE_ROW {
                out.append(BlockTradeItem(
                    id: colText(stmt, 0), symbol: colText(stmt, 1), code: colText(stmt, 2),
                    name: colText(stmt, 3), tradeDate: colText(stmt, 4),
                    dealPrice: sqlite3_column_double(stmt, 5), premiumPct: sqlite3_column_double(stmt, 6),
                    dealAmtWan: sqlite3_column_double(stmt, 7)
                ))
            }
            sqlite3_finalize(stmt)
        }
        return out
    }

    /// 实时直连东财数据中心刷新最新 A 股龙虎榜与大宗交易（永不停更 · 双路并发）
    static func fetchLiveLHBAndBlock() async -> (lhb: [LHBStockItem], block: [BlockTradeItem]) {
        async let lhbTask: [LHBStockItem] = {
            var lhbOut: [LHBStockItem] = []
            guard let u1 = URL(string: "https://datacenter-web.eastmoney.com/api/data/v1/get?reportName=RPT_DAILYBILLBOARD_DETAILSNEW&columns=TRADE_DATE,SECURITY_CODE,SECURITY_NAME_ABBR,CHANGE_RATE,CLOSE_PRICE,BILLBOARD_NET_AMT,EXPLANATION&pageSize=60&sortColumns=TRADE_DATE,BILLBOARD_NET_AMT&sortTypes=-1,-1") else { return [] }
            var r1 = URLRequest(url: u1)
            r1.timeoutInterval = 8
            r1.setValue("https://data.eastmoney.com/", forHTTPHeaderField: "Referer")
            guard let (d1, resp1) = try? await liveSession.data(for: r1),
                  (resp1 as? HTTPURLResponse)?.statusCode == 200,
                  let root = try? JSONSerialization.jsonObject(with: d1) as? [String: Any],
                  let rows = (root["result"] as? [String: Any])?["data"] as? [[String: Any]] else { return [] }
            var seen = Set<String>()
            for r in rows {
                guard let code = r["SECURITY_CODE"] as? String,
                      let name = r["SECURITY_NAME_ABBR"] as? String,
                      let dtRaw = r["TRADE_DATE"] as? String else { continue }
                let dt = String(dtRaw.prefix(10))
                let key = "\(code)_\(dt)"
                if !seen.insert(key).inserted { continue }
                let pfx = code.hasPrefix("6") || code.hasPrefix("5") || code.hasPrefix("11") ? "sh" : ((code.hasPrefix("4") || code.hasPrefix("8") || code.hasPrefix("92")) ? "bj" : "sz")
                let close = (r["CLOSE_PRICE"] as? NSNumber)?.doubleValue ?? 0
                let pct = (r["CHANGE_RATE"] as? NSNumber)?.doubleValue ?? 0
                let netW = (((r["BILLBOARD_NET_AMT"] as? NSNumber)?.doubleValue ?? 0) / 10000.0)
                let reason = String(((r["EXPLANATION"] as? String) ?? "").prefix(90))
                lhbOut.append(LHBStockItem(id: "\(pfx)\(code)_\(dt)", symbol: "\(pfx)\(code)", code: code, name: name, tradeDate: dt, closePrice: close, chgPct: pct, netBuyWan: netW, reason: reason))
                if lhbOut.count >= 50 { break }
            }
            return lhbOut
        }()

        async let blkTask: [BlockTradeItem] = {
            var blkOut: [BlockTradeItem] = []
            guard let u2 = URL(string: "https://datacenter-web.eastmoney.com/api/data/v1/get?reportName=RPT_DATA_BLOCKTRADE&columns=TRADE_DATE,SECURITY_CODE,SECURITY_NAME_ABBR,DEAL_PRICE,PREMIUM_RATIO,DEAL_AMT&pageSize=45&sortColumns=TRADE_DATE,DEAL_AMT&sortTypes=-1,-1") else { return [] }
            var r2 = URLRequest(url: u2)
            r2.timeoutInterval = 8
            r2.setValue("https://data.eastmoney.com/", forHTTPHeaderField: "Referer")
            guard let (d2, resp2) = try? await liveSession.data(for: r2),
                  (resp2 as? HTTPURLResponse)?.statusCode == 200,
                  let root = try? JSONSerialization.jsonObject(with: d2) as? [String: Any],
                  let rows = (root["result"] as? [String: Any])?["data"] as? [[String: Any]] else { return [] }
            for (idx, r) in rows.prefix(40).enumerated() {
                guard let code = r["SECURITY_CODE"] as? String,
                      let name = r["SECURITY_NAME_ABBR"] as? String,
                      let dtRaw = r["TRADE_DATE"] as? String else { continue }
                let dt = String(dtRaw.prefix(10))
                let pfx = code.hasPrefix("6") || code.hasPrefix("5") ? "sh" : ((code.hasPrefix("4") || code.hasPrefix("8") || code.hasPrefix("92")) ? "bj" : "sz")
                let px = (r["DEAL_PRICE"] as? NSNumber)?.doubleValue ?? 0
                let prem = ((r["PREMIUM_RATIO"] as? NSNumber)?.doubleValue ?? 0) * 100.0
                let amt = ((r["DEAL_AMT"] as? NSNumber)?.doubleValue ?? 0) / 10000.0
                blkOut.append(BlockTradeItem(id: "blk_\(idx)_\(code)_\(dt)", symbol: "\(pfx)\(code)", code: code, name: name, tradeDate: dt, dealPrice: px, premiumPct: prem, dealAmtWan: amt))
            }
            return blkOut
        }()

        return await (lhbTask, blkTask)
    }

    /// 对未预装离线长历史 K 线的 5,500+ 只 A 股/ETF，实时按需直连拉取最近 480 日真实 OHLCV 日K线
    static func fetchLiveCNKline(symbol: String) async -> [OHLCVBar] {
        guard let url = URL(string: "https://money.finance.sina.com.cn/quotes_service/api/json_v2.php/CN_MarketData.getKLineData?symbol=\(symbol)&scale=240&ma=no&datalen=480") else { return [] }
        var req = URLRequest(url: url)
        req.timeoutInterval = 8
        req.setValue("https://finance.sina.com.cn/", forHTTPHeaderField: "Referer")
        do {
            let (data, resp) = try await liveSession.data(for: req)
            guard (resp as? HTTPURLResponse)?.statusCode == 200,
                  let arr = try JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { return [] }
            return arr.compactMap { r in
                guard let dt = r["day"] as? String,
                      let o = Double("\(r["open"] ?? "")"),
                      let h = Double("\(r["high"] ?? "")"),
                      let l = Double("\(r["low"] ?? "")"),
                      let c = Double("\(r["close"] ?? "")"), c > 0 else { return nil }
                let v = Double("\(r["volume"] ?? "0")") ?? 0
                return OHLCVBar(dateStr: String(dt.prefix(10)), open: o, high: h, low: l, close: c, volume: v)
            }
        } catch {
            return []
        }
    }
}
