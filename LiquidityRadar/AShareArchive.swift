import SwiftUI
import SQLite3

struct AShareWindow {
    let industry: String
    let day: String
    let close: Double?
    let high: Double?
    let low: Double?
    let return20: Double?
    let flowDay: String
    let net: Double?
    let report: String
    let available: String
    let growth: Double?
    var breakout: Bool {
        guard let close, let high else { return false }
        return close > high
    }
}

struct MarketArchive {
    var windows: [String: AShareWindow] = [:]
    var quotes: [String: LiveQuotePatch] = [:]
    var day = ""
    var covered = 0
    var advances = 0
    var declines = 0
    var breakoutCount = 0
    var sourceDay = ""
    var quoteCount = 0
    var historyDays = 0
    var failed = false
}

extension UniverseDB {
    func archiveSource() -> String? {
        lock.lock()
        defer { lock.unlock() }
        return currentDatabasePath
    }
}

// One writer, separate from the replaceable, read-only bundled database.
actor AShareArchive {
    static let shared = AShareArchive()
    private var connection: OpaquePointer?
    private let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

    private func run(_ sql: String) -> Bool {
        sqlite3_exec(connection, sql, nil, nil, nil) == SQLITE_OK
    }

    private func text(_ s: OpaquePointer?, _ i: Int32) -> String {
        guard let p = sqlite3_column_text(s, i) else { return "" }
        return String(cString: p)
    }

    private func scalar(_ sql: String) -> String {
        var s: OpaquePointer?
        defer { sqlite3_finalize(s) }
        guard sqlite3_prepare_v2(connection, sql, -1, &s, nil) == SQLITE_OK,
              sqlite3_step(s) == SQLITE_ROW else { return "" }
        return text(s, 0)
    }

    private func prepare() -> Bool {
        if connection == nil {
            guard let directory = try? FileManager.default.url(for: .cachesDirectory, in: .userDomainMask, appropriateFor: nil, create: true) else { return false }
            let file = directory.appendingPathComponent("ashare-history-v1.sqlite")
            var handle: OpaquePointer?
            guard sqlite3_open_v2(file.path, &handle, SQLITE_OPEN_CREATE | SQLITE_OPEN_READWRITE | SQLITE_OPEN_URI | SQLITE_OPEN_FULLMUTEX, nil) == SQLITE_OK else {
                sqlite3_close(handle)
                return false
            }
            connection = handle
            sqlite3_busy_timeout(handle, 3000)
        }
        guard let source = UniverseDB.shared.archiveSource() else { return false }
        let uri = URL(fileURLWithPath: source).absoluteString + "?mode=ro"
        var attach: OpaquePointer?
        guard sqlite3_prepare_v2(connection, "ATTACH DATABASE ? AS src", -1, &attach, nil) == SQLITE_OK else { return false }
        sqlite3_bind_text(attach, 1, uri, -1, transient)
        let attached = sqlite3_step(attach) == SQLITE_DONE
        sqlite3_finalize(attach)
        guard attached else { return false }
        defer { _ = run("DETACH DATABASE src") }
        let version = scalar("SELECT v FROM src.meta WHERE k='generated_at'")
        guard !version.isEmpty else { return false }
        if version + ":ohlc2" == scalar("SELECT version FROM source_version") { return true }
        guard let url = Bundle.main.url(forResource: "AShareWindow", withExtension: "txt"),
              let sql = try? String(contentsOf: url, encoding: .utf8), run("BEGIN") else { return false }
        guard run(sql), scalar("SELECT COUNT(*) FROM stock_window") == scalar("SELECT COUNT(*) FROM src.stocks_cn"),
              run("COMMIT") else {
            _ = run("ROLLBACK")
            return false
        }
        return true
    }

    private func save(_ values: [String: LiveQuotePatch]) -> Bool {
        let sql = """
        INSERT INTO observations(symbol,day,stamp,price,pct,previous)
        SELECT ?,?,?,?,?,? WHERE EXISTS(SELECT 1 FROM stock_window WHERE symbol=?)
        ON CONFLICT(symbol,day) DO UPDATE SET stamp=excluded.stamp,price=excluded.price,
        pct=excluded.pct,previous=excluded.previous WHERE excluded.stamp>=observations.stamp
        """
        var s: OpaquePointer?
        defer { sqlite3_finalize(s) }
        guard sqlite3_prepare_v2(connection, sql, -1, &s, nil) == SQLITE_OK, run("BEGIN") else { return false }
        for (symbol, q) in values {
            guard MarketPriceGuard.coherent(price: q.price, previous: q.prevClose, change: q.pct, id: symbol), q.updatedAt.timeIntervalSinceNow <= 120 else { continue }
            sqlite3_reset(s)
            sqlite3_bind_text(s, 1, symbol, -1, transient)
            sqlite3_bind_text(s, 2, q.shanghaiDay, -1, transient)
            sqlite3_bind_double(s, 3, q.updatedAt.timeIntervalSince1970)
            sqlite3_bind_double(s, 4, q.price)
            sqlite3_bind_double(s, 5, q.pct)
            sqlite3_bind_double(s, 6, q.prevClose)
            sqlite3_bind_text(s, 7, symbol, -1, transient)
            guard sqlite3_step(s) == SQLITE_DONE else { _ = run("ROLLBACK"); return false }
        }
        guard run("DELETE FROM observations WHERE day < date('now','+8 hours','-90 days')"), run("COMMIT") else {
            _ = run("ROLLBACK")
            return false
        }
        return true
    }

    func boardSnapshot(_ fresh: [Int: AShareBoard] = [:]) -> [Int: AShareBoard] {
        guard prepare() else { return fresh }
        var s: OpaquePointer?
        defer { sqlite3_finalize(s) }
        let sql = """
        INSERT INTO board_cache(board, stamp, payload) VALUES (?,?,?)
        ON CONFLICT(board) DO UPDATE SET stamp=excluded.stamp,payload=excluded.payload
        WHERE excluded.stamp>=board_cache.stamp
        """
        guard sqlite3_prepare_v2(connection, sql, -1, &s, nil) == SQLITE_OK else { return fresh }
        var combined = fresh
        for (id, fetched) in fresh where fetched.received && !fetched.cached {
            var item = fetched
            var prior: OpaquePointer?
            if sqlite3_prepare_v2(connection, "SELECT payload FROM board_cache WHERE board=?", -1, &prior, nil) == SQLITE_OK {
                sqlite3_bind_int(prior, 1, Int32(id))
                if sqlite3_step(prior) == SQLITE_ROW, let ptr = sqlite3_column_blob(prior, 0) {
                    let bytes = Data(bytes: ptr, count: Int(sqlite3_column_bytes(prior, 0)))
                    if let previous = try? JSONDecoder().decode(AShareBoard.self, from: bytes) {
                        item.preserveLaterRecords(from: previous)
                        combined[id] = item
                    }
                }
            }
            sqlite3_finalize(prior)
            guard let blob = try? JSONEncoder().encode(item) else { continue }
            sqlite3_reset(s)
            sqlite3_bind_int(s, 1, Int32(id))
            sqlite3_bind_double(s, 2, item.fetchedAt.timeIntervalSince1970)
            _ = blob.withUnsafeBytes { bytes in
                sqlite3_bind_blob(s, 3, bytes.baseAddress, Int32(bytes.count), transient)
            }
            _ = sqlite3_step(s)
        }
        sqlite3_finalize(s)
        s = nil
        var output = combined
        guard sqlite3_prepare_v2(connection, "SELECT board,payload FROM board_cache", -1, &s, nil) == SQLITE_OK else { return output }
        while sqlite3_step(s) == SQLITE_ROW {
            let key = Int(sqlite3_column_int(s,0))
            guard let ptr = sqlite3_column_blob(s,1) else { continue }
            let blob = Data(bytes: ptr, count: Int(sqlite3_column_bytes(s,1)))
            guard var item = try? JSONDecoder().decode(AShareBoard.self, from: blob) else { continue }
            if let new = fresh[key], new.received && new.fetchedAt >= item.fetchedAt { continue }
            item.cached = true
            output[key] = item
        }
        return output
    }

    // Compare actual observed sessions only. Never synthesize candles from a single tick.
    func recentQuotes(for symbol: String) -> [LiveQuotePatch] {
        guard prepare() else { return [] }
        var stmt: OpaquePointer?
        defer { sqlite3_finalize(stmt) }
        let sql = """
        SELECT stamp,price,pct,previous FROM observations
        WHERE symbol=? AND day BETWEEN date('now','+8 hours','-90 days') AND date('now','+8 hours')
        ORDER BY day DESC LIMIT 6
        """
        guard sqlite3_prepare_v2(connection, sql, -1, &stmt, nil) == SQLITE_OK else { return [] }
        sqlite3_bind_text(stmt, 1, symbol, -1, transient)
        var rows: [LiveQuotePatch] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            let quote = LiveQuotePatch(price: sqlite3_column_double(stmt,1), pct: sqlite3_column_double(stmt,2),
                prevClose: sqlite3_column_double(stmt,3), updatedAt: Date(timeIntervalSince1970: sqlite3_column_double(stmt,0)))
            if quote.updatedAt.timeIntervalSinceNow <= 120 && MarketPriceGuard.coherent(price: quote.price, previous: quote.prevClose, change: quote.pct, id: symbol) {
                rows.append(quote)
            }
        }
        return rows
    }

    func load(saving values: [String: LiveQuotePatch] = [:]) -> MarketArchive {
        var result = MarketArchive()
        guard prepare() else { result.failed = true; return result }
        if !values.isEmpty { result.failed = !save(values) }
        let sql = """
        SELECT w.*,o.stamp,o.price,o.pct,o.previous,o.day
        FROM stock_window w LEFT JOIN observations o ON o.symbol=w.symbol
          AND o.day=(SELECT MAX(day) FROM observations WHERE symbol=w.symbol
                     AND day BETWEEN MAX(coalesce(w.asof_day,''),date('now','+8 hours','-90 days')) AND date('now','+8 hours'))
        """
        var s: OpaquePointer?
        defer { sqlite3_finalize(s) }
        guard sqlite3_prepare_v2(connection, sql, -1, &s, nil) == SQLITE_OK else { result.failed = true; return result }
        func number(_ i: Int32) -> Double? {
            sqlite3_column_type(s, i) == SQLITE_NULL ? nil : sqlite3_column_double(s, i)
        }
        while sqlite3_step(s) == SQLITE_ROW {
            let symbol = text(s,0), day = text(s,2)
            result.windows[symbol] = AShareWindow(industry: text(s,1), day: day, close: number(4),
                high: number(5), low: number(6), return20: number(7), flowDay: text(s,8), net: number(9),
                report: text(s,10), available: text(s,11), growth: number(12))
            result.day = max(result.day, day)
            if let stamp = number(13), let price = number(14), let pct = number(15) {
                let quote = LiveQuotePatch(price: price, pct: pct, prevClose: number(16) ?? 0, updatedAt: Date(timeIntervalSince1970: stamp))
                guard quote.shanghaiDay == text(s,17), quote.updatedAt.timeIntervalSinceNow <= 120,
                      MarketPriceGuard.coherent(price: price, previous: quote.prevClose, change: pct, id: symbol) else { continue }
                result.quotes[symbol] = quote
                let tradeDay = text(s,17)
                if tradeDay > result.sourceDay {
                    result.sourceDay = tradeDay
                    result.quoteCount = 0
                    result.advances = 0
                    result.declines = 0
                }
                if tradeDay == result.sourceDay {
                    result.quoteCount += 1
                    if pct > 0 { result.advances += 1 }
                    if pct < 0 { result.declines += 1 }
                }
            }
        }
        let day = result.day
        for row in result.windows.values where row.day == day && row.return20 != nil {
            result.covered += 1
            if row.breakout { result.breakoutCount += 1 }
        }
        result.historyDays = Int(scalar("SELECT count(DISTINCT day) FROM observations WHERE day BETWEEN date('now','+8 hours','-90 days') AND date('now','+8 hours')")) ?? 0
        return result
    }
}

/// Only a completed market refresh invalidates the reload modifiers.
@MainActor
final class MarketRevisions: ObservableObject {
    @Published var value = 0
}

private struct ActiveMarketTabKey: EnvironmentKey {
    static let defaultValue = true
}

extension EnvironmentValues {
    var activeMarketTab: Bool {
        get { self[ActiveMarketTabKey.self] }
        set { self[ActiveMarketTabKey.self] = newValue }
    }
}

private struct MarketTaskKey<ID: Equatable>: Equatable {
    let key: ID
    let revision: Int
}

private struct MarketReload<ID: Equatable>: ViewModifier {
    @EnvironmentObject private var revisions: MarketRevisions
    @Environment(\.activeMarketTab) private var visible
    @State private var completed: MarketTaskKey<ID>?
    let id: ID
    let action: @MainActor @Sendable () async -> Void

    func body(content: Content) -> some View {
        let key = MarketTaskKey(key: id, revision: revisions.value)
        // A hidden stack retains its navigation and scroll state. On return only the newest request runs.
        let request: MarketTaskKey<ID>? = visible ? key : nil
        return content.task(id: request) {
            guard visible, key != completed, !Task.isCancelled else { return }
            completed = nil
            await action()
            guard !Task.isCancelled else { return }
            completed = key
        }
        .onDisappear { completed = nil }
    }
}

extension View {
    func marketTask<ID: Equatable>(id: ID, _ action: @escaping @MainActor @Sendable () async -> Void) -> some View {
        modifier(MarketReload(id: id, action: action))
    }
}
