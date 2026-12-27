import Foundation
import SQLite3
import TokfuelCore

/// Cursor の使用量はダッシュボード API だけから取る。ローカルの DB にも会話ごとのトークン数の欄はあるが、
/// 現行版ではほぼ空のうえ、数 GB の DB を全件読むことになり、CPU を使い切るわりに何も分からない。
public struct CursorSource: UsageSource {
    public let account = UsageAccount(agent: .cursor)
    public let stateDBURL: URL

    public typealias DashboardFetch = @Sendable (
        _ from: String, _ to: String, _ dbPath: String
    ) async -> CursorDashboardService.FetchOutcome
    public typealias LimitFetch = @Sendable (_ dbPath: String) async -> LimitStatus?

    private let feed: CursorFeed

    /// `storage` を渡さなければ何も保存しない（テスト用）。
    public init(stateDBURL: URL = CursorSource.defaultStateDBURL, storage: URL?,
                fetchDashboard: DashboardFetch? = nil, fetchLimits: LimitFetch? = nil) {
        self.stateDBURL = stateDBURL
        feed = CursorFeed(
            path: stateDBURL.path, storeURL: storage?.appendingPathComponent("cursor.json"),
            fetch: fetchDashboard ?? { from, to, dbPath in
                await CursorDashboardService.fetch(from: from, to: to, dbPath: dbPath)
            },
            // 請求だけを差し替えた人（テスト）に、残りの枠で本物の通信をさせない。
            fetchLimits: fetchLimits ?? { dbPath in
                fetchDashboard == nil ? await CursorDashboardService.fetchLimits(dbPath: dbPath) : nil
            })
    }

    public static var defaultStateDBURL: URL {
        if let override = ProcessInfo.processInfo.environment["TOKFUEL_CURSOR_DB"], !override.isEmpty {
            return URL(fileURLWithPath: override)
        }
        return FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/Cursor/User/globalStorage/state.vscdb")
    }

    public var isAvailable: Bool { FileManager.default.fileExists(atPath: stateDBURL.path) }
    /// Cursor は操作のたびに DB へ書くので、変化を合図にすると API を呼び続けてしまう。
    public var watchedPaths: [String] { [] }

    public func load(isUserInitiated: Bool) async -> SourceReading {
        guard isAvailable else { return SourceReading() }
        return await feed.read(isForced: isUserInitiated)
    }
}

/// 過ぎた日の請求は変わらないので、一度取ったら直近だけを取り直す。取った結果は保存し、
/// サインインが切れている間や、つながらない場所で起動したときも、前回までの分を見せる。
private actor CursorFeed {
    private struct State: Codable {
        var entries: [UsageEntry] = []
        var settledUntil: Date?
        var lastSuccess: Date?
        var limits: LimitStatus?
    }

    private let path: String
    private let storeURL: URL?
    private let fetch: CursorSource.DashboardFetch
    private let fetchLimits: CursorSource.LimitFetch
    private var state: State
    private var last: (date: Date, reading: SourceReading)?

    private static let refreshInterval: TimeInterval = 9 * 60
    private static let unsettledDays = 2

    init(path: String, storeURL: URL?, fetch: @escaping CursorSource.DashboardFetch,
         fetchLimits: @escaping CursorSource.LimitFetch) {
        self.path = path
        self.storeURL = storeURL
        self.fetch = fetch
        self.fetchLimits = fetchLimits
        state = storeURL.flatMap { try? Data(contentsOf: $0) }
            .flatMap { try? JSONDecoder().decode(State.self, from: $0) } ?? State()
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
        let start = state.settledUntil ?? Self.firstDay(now: now, calendar: calendar)
        let problem: SourceProblem
        switch await fetch(LocalDay.string(from: start), LocalDay.string(from: now), path) {
        case .success(let snapshot):
            state.entries = state.entries.filter { $0.timestamp < start } + snapshot.entries
            state.settledUntil = calendar.date(
                byAdding: .day, value: -Self.unsettledDays, to: calendar.startOfDay(for: now))
            state.lastSuccess = now
            state.limits = await fetchLimits(path) ?? state.limits
            save()
            return SourceReading(entries: state.entries, lastSuccess: now, limits: state.limits)
        case .noCredentials: problem = .signedOut
        case .unauthorized: problem = .credentialsRejected
        case .unreachable: problem = .unreachable
        }
        return SourceReading(entries: state.entries, problem: problem, lastSuccess: state.lastSuccess,
                             limits: state.limits)
    }

    private func save() {
        guard let storeURL, let data = try? JSONEncoder().encode(state) else { return }
        try? FileManager.default.createDirectory(
            at: storeURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: storeURL, options: .atomic)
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
