import Foundation
import SQLite3
import TokfuelCore

/// ダッシュボード API が無いとローカル DB の tokenCount はほぼ 0 のままなので、必ず `problem` を添える。
public struct CursorSource: UsageSource {
    public let agent = Agent.cursor
    public let stateDBURL: URL

    public typealias DashboardFetch = @Sendable (
        _ from: String, _ to: String, _ dbPath: String
    ) async -> CursorDashboardService.FetchOutcome

    private let feed: CursorFeed

    public init(stateDBURL: URL = CursorSource.defaultStateDBURL, fetchDashboard: DashboardFetch? = nil) {
        self.stateDBURL = stateDBURL
        feed = CursorFeed(path: stateDBURL.path, fetch: fetchDashboard ?? { from, to, dbPath in
            await CursorDashboardService.fetch(from: from, to: to, dbPath: dbPath)
        })
    }

    public static var defaultStateDBURL: URL {
        if let override = ProcessInfo.processInfo.environment["TOKFUEL_CURSOR_DB"], !override.isEmpty {
            return URL(fileURLWithPath: override)
        }
        return FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/Cursor/User/globalStorage/state.vscdb")
    }

    /// サインインは Cursor 自身の画面に任せる（他アプリの認証を代行しない）。
    public static let bundleID = "com.todesktop.230313mzl4w4u92"

    public var isAvailable: Bool { FileManager.default.fileExists(atPath: stateDBURL.path) }
    /// Cursor は操作のたびに DB へ書くので、変化を合図にすると API を呼び続けてしまう。
    public var watchedPaths: [String] { [] }

    public func load(isUserInitiated: Bool) async -> SourceReading {
        guard isAvailable else { return SourceReading() }
        return await feed.read(isForced: isUserInitiated)
    }
}

/// 過ぎた日の請求は変わらないので、一度取ったら直近だけを取り直す。
private actor CursorFeed {
    private let path: String
    private let fetch: CursorSource.DashboardFetch
    private var settled: [UsageEntry] = []
    private var settledUntil: Date?
    private var last: (date: Date, reading: SourceReading)?

    private static let refreshInterval: TimeInterval = 9 * 60
    private static let unsettledDays = 2

    init(path: String, fetch: @escaping CursorSource.DashboardFetch) {
        self.path = path
        self.fetch = fetch
    }

    func read(isForced: Bool, now: Date = Date()) async -> SourceReading {
        if !isForced, let last, now.timeIntervalSince(last.date) < Self.refreshInterval {
            return last.reading
        }
        await CursorPricingService.refreshIfNeeded()
        let reading = await fetchReading(now: now)
        last = (now, reading)
        return reading
    }

    private func fetchReading(now: Date) async -> SourceReading {
        let calendar = Calendar.current
        let start = settledUntil ?? Self.firstDay(now: now, calendar: calendar)
        let (from, to) = (LocalDay.string(from: start), LocalDay.string(from: now))
        let problem: SourceProblem
        switch await fetch(from, to, path) {
        case .success(let snapshot):
            let entries = settled + snapshot.entries
            let cutoff = calendar.date(
                byAdding: .day, value: -Self.unsettledDays, to: calendar.startOfDay(for: now)) ?? start
            if cutoff > start {
                settled = entries.filter { $0.timestamp < cutoff }
                settledUntil = cutoff
            }
            return SourceReading(entries: entries)
        case .noCredentials: problem = .signedOut
        case .unauthorized: problem = .credentialsRejected
        case .unreachable: problem = .unreachable
        }
        let path = path
        let local = await Task.detached(priority: .utility) {
            CursorUsageReader.scanAll(dbPath: path, from: from, to: to).entries
        }.value
        return SourceReading(entries: settled + local, problem: problem)
    }

    /// 今年の合計と、年始でも先月との比較が出せるところまで。
    private static func firstDay(now: Date, calendar: Calendar) -> Date {
        let year = calendar.dateInterval(of: .year, for: now)?.start ?? now
        let recent = calendar.date(byAdding: .day, value: -62, to: now) ?? now
        return min(year, calendar.startOfDay(for: recent))
    }
}

/// WAL がある間は readonly で開ける。immutable=1 は常用しない（読み取り専用の宣言が強すぎる）。
public enum CursorSQLite {
    public static func openReadOnly(path: String) -> OpaquePointer? {
        if let db = open(dsn: path, flags: SQLITE_OPEN_READONLY) {
            if canQuery(db) { return db }
            sqlite3_close(db)
        }
        let encoded = path.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? path
        if let db = open(dsn: "file:\(encoded)?immutable=1",
                         flags: SQLITE_OPEN_READONLY | SQLITE_OPEN_URI) {
            if canQuery(db) { return db }
            sqlite3_close(db)
        }
        return nil
    }

    private static func open(dsn: String, flags: Int32) -> OpaquePointer? {
        var db: OpaquePointer?
        guard sqlite3_open_v2(dsn, &db, flags, nil) == SQLITE_OK, let db else {
            sqlite3_close(db)
            return nil
        }
        return db
    }

    private static func canQuery(_ db: OpaquePointer) -> Bool {
        var stmt: OpaquePointer?
        defer { sqlite3_finalize(stmt) }
        return sqlite3_prepare_v2(db, "SELECT 1 FROM sqlite_master LIMIT 1", -1, &stmt, nil)
            == SQLITE_OK
    }
}

public enum CursorUsageReader {
    public struct ScanResult: Sendable {
        public let daily: [String: Double]
        public let entries: [UsageEntry]

        public static let empty = ScanResult(daily: [:], entries: [])
    }

    public static func scan(dbPath: String, from: String, to: String) -> [String: Double] {
        scanAll(dbPath: dbPath, from: from, to: to).daily
    }

    public static func scanAll(dbPath: String, from: String, to: String) -> ScanResult {
        guard let db = CursorSQLite.openReadOnly(path: dbPath) else { return .empty }
        defer { sqlite3_close(db) }

        let composers = loadComposers(db: db)

        var stmt: OpaquePointer?
        let sql = "SELECT key, value FROM cursorDiskKV WHERE key LIKE 'bubbleId:%'"
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else {
            return .empty
        }
        defer { sqlite3_finalize(stmt) }

        var totals: [String: Double] = [:]
        var entries: [UsageEntry] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            guard let keyRaw = sqlite3_column_text(stmt, 0),
                  let valueRaw = sqlite3_column_text(stmt, 1) else { continue }
            let key = String(cString: keyRaw)
            let composer = composerId(fromBubbleKey: key)
            guard let cost = costEntry(
                fromBubbleJSON: String(cString: valueRaw),
                composerModelID: composer.flatMap { composers[$0] }
            ) else { continue }
            guard cost.date >= from, cost.date <= to else { continue }
            totals[cost.date, default: 0] += cost.amount
            entries.append(UsageEntry(timestamp: cost.timestamp, agent: .cursor, model: cost.model,
                                      tokens: cost.tokens,
                                      reportedCost: cost.amount > 0 ? cost.amount : nil))
        }
        return ScanResult(daily: totals, entries: entries)
    }

    public struct DatedCost {
        let timestamp: Date
        let amount: Double
        let model: String
        let tokens: TokenUsage

        var date: String { LocalDay.string(from: timestamp) }
    }

    public static func costEntry(fromBubbleJSON json: String, composerModelID: String? = nil) -> DatedCost? {
        guard let data = json.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return nil }

        guard let timestamp = date(fromCreatedAt: object["createdAt"]) else { return nil }

        let (input, output) = tokenCounts(from: object)
        guard input > 0 || output > 0 else { return nil }

        let modelID = modelID(from: object) ?? composerModelID
        let amount = CursorPricing.cost(modelID: modelID, inputTokens: input, outputTokens: output)
        return DatedCost(timestamp: timestamp, amount: amount, model: modelID ?? "モデル不明",
                         tokens: TokenUsage(input: input, output: output))
    }

    public static func composerId(fromBubbleKey key: String) -> String? {
        let parts = key.split(separator: ":", maxSplits: 2, omittingEmptySubsequences: false)
        guard parts.count == 3, parts[0] == "bubbleId", !parts[1].isEmpty else { return nil }
        return String(parts[1])
    }

    private static func loadComposers(db: OpaquePointer) -> [String: String] {
        var stmt: OpaquePointer?
        let sql = "SELECT key, value FROM cursorDiskKV WHERE key LIKE 'composerData:%'"
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else {
            return [:]
        }
        defer { sqlite3_finalize(stmt) }

        var composers: [String: String] = [:]
        while sqlite3_step(stmt) == SQLITE_ROW {
            guard let keyRaw = sqlite3_column_text(stmt, 0),
                  let valueRaw = sqlite3_column_text(stmt, 1) else { continue }
            let key = String(cString: keyRaw)
            guard key.hasPrefix("composerData:") else { continue }
            let composerId = String(key.dropFirst("composerData:".count))
            guard !composerId.isEmpty,
                  let data = String(cString: valueRaw).data(using: .utf8),
                  let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
            else { continue }
            composers[composerId] = modelID(fromComposer: object)
        }
        return composers
    }

    private static func tokenCounts(from object: [String: Any]) -> (Int, Int) {
        if let nested = object["tokenCount"] as? [String: Any] {
            let input = intValue(nested["inputTokens"]) ?? 0
            let output = intValue(nested["outputTokens"]) ?? 0
            if input > 0 || output > 0 {
                return (input, output)
            }
        }
        return (intValue(object["inputTokens"]) ?? 0, intValue(object["outputTokens"]) ?? 0)
    }

    private static func modelID(from object: [String: Any]) -> String? {
        if let info = object["modelInfo"] as? [String: Any],
           let name = stringValue(info["modelName"]) ?? stringValue(info["model"]) {
            return name
        }
        return stringValue(object["modelName"])
            ?? stringValue(object["model"])
            ?? stringValue(object["modelId"])
    }

    private static func modelID(fromComposer object: [String: Any]) -> String? {
        if let config = object["modelConfig"] as? [String: Any],
           let name = stringValue(config["modelName"]) ?? stringValue(config["model"]) {
            return name
        }
        return modelID(from: object)
    }

    private static func date(fromCreatedAt value: Any?) -> Date? {
        switch value {
        case let n as NSNumber:
            return date(fromEpochMillis: n.doubleValue)
        case let s as String:
            if let millis = Double(s), millis > 0, !s.contains("-"), !s.contains("T") {
                return date(fromEpochMillis: millis)
            }
            return isoDateFormatter.date(from: s) ?? isoDateFormatterNoFraction.date(from: s)
        default:
            return nil
        }
    }

    private static func date(fromEpochMillis millis: Double) -> Date? {
        guard millis > 0 else { return nil }
        let seconds = millis > 1_000_000_000_000 ? millis / 1000 : millis
        return Date(timeIntervalSince1970: seconds)
    }

    nonisolated(unsafe) private static let isoDateFormatter: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()

    nonisolated(unsafe) private static let isoDateFormatterNoFraction: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f
    }()

    private static func intValue(_ value: Any?) -> Int? {
        switch value {
        case let n as NSNumber: return n.intValue
        case let s as String: return Int(s)
        default: return nil
        }
    }

    private static func stringValue(_ value: Any?) -> String? {
        (value as? String).flatMap { $0.isEmpty ? nil : $0 }
    }
}
