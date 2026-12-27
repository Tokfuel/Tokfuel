import SQLite3
import Foundation
import Testing
@testable import TokfuelCore
@testable import TokfuelSettings
@testable import TokfuelCursor
@testable import TokfuelBudget
@testable import TokfuelAnalytics
@testable import TokfuelStore
@testable import TokfuelUI
@testable import Tokfuel

private func localDateString(epochMillis: Double) -> String {
    LocalDay.string(from: Date(timeIntervalSince1970: epochMillis / 1000))
}

private func localDateString(iso: String) -> String {
    let f = ISO8601DateFormatter()
    f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    let date = f.date(from: iso)!
    return LocalDay.string(from: date)
}

/// 自分が足したキーだけ剥がす（差分マージなので他の並行テストのキーは壊さない）。
/// キーは呼び出し側で重ならないようにする——同じキーを共有すると、片方の後始末が
/// もう片方の実行中にキーを剥がしてしまう。
private func withPricing(_ rates: [(key: String, input: Double, output: Double)], _ body: () -> Void) {
    let cached = rates.map {
        CursorPricingService.CachedRate(key: $0.key, input: $0.input, output: $0.output)
    }
    CursorPricingService.setCachedRatesForTesting(cached)
    defer { CursorPricingService.removeCachedRatesForTesting(keys: rates.map(\.key)) }
    body()
}

/// costEntry の金額は CursorPricing 経由でキャッシュを見るので、
/// 金額を検証するテストはここでキャッシュを差し込んでから読む。
struct CursorCostDriverParsingTests {
    private static let epoch: Double = 1785312000000
    private static let iso = "2025-10-02T06:19:31.163Z"

    @Test func 実データ形_tokenCountとISOとmodelInfoでコストを返す() {
        withPricing([("utest1-claude-4.5-sonnet", 3.0, 15.0)]) {
            let json = """
            {"createdAt": "\(Self.iso)", "tokenCount": {"inputTokens": 1000000, "outputTokens": 500000}, "modelInfo": {"modelName": "utest1-claude-4.5-sonnet-thinking"}}
            """
            let entry = CursorUsageReader.costEntry(fromBubbleJSON: json)
            #expect(entry?.date == localDateString(iso: Self.iso))
            #expect(entry?.amount == 3.0 + 7.5)   // 1M*$3 + 0.5M*$15
        }
    }

    @Test func bubbleにモデルが無くてもcomposerModelIDで価格化できる() {
        withPricing([("utest2-claude-4-sonnet", 3.0, 15.0)]) {
            let json = """
            {"createdAt": "\(Self.iso)", "tokenCount": {"inputTokens": 1000000, "outputTokens": 0}}
            """
            let entry = CursorUsageReader.costEntry(
                fromBubbleJSON: json,
                composerModelID: "utest2-claude-4-sonnet"
            )
            #expect(entry?.date == localDateString(iso: Self.iso))
            #expect(entry?.amount == 3.0)
        }
    }

    @Test func モデル不明ならコストはゼロだが日付は取れる() {
        withPricing([("utest3-claude-4-sonnet", 3.0, 15.0)]) {
            let json = """
            {"createdAt": "\(Self.iso)", "tokenCount": {"inputTokens": 100, "outputTokens": 50}, "modelInfo": {"modelName": "utest3-some-future-model"}}
            """
            let entry = CursorUsageReader.costEntry(fromBubbleJSON: json)
            #expect(entry?.date == localDateString(iso: Self.iso))
            #expect(entry?.amount == 0)
        }
    }

    @Test func 未登録のモデルはコストはゼロ() {
        let json = """
        {"createdAt": "\(Self.iso)", "tokenCount": {"inputTokens": 1000000, "outputTokens": 500000}, "modelInfo": {"modelName": "utest4-never-cached-\(UUID().uuidString)"}}
        """
        let entry = CursorUsageReader.costEntry(fromBubbleJSON: json)
        #expect(entry?.date == localDateString(iso: Self.iso))
        #expect(entry?.amount == 0)
    }

    @Test func createdAtが無ければnil() {
        let json = """
        {"tokenCount": {"inputTokens": 100, "outputTokens": 50}, "modelInfo": {"modelName": "claude-sonnet-4-5"}}
        """
        #expect(CursorUsageReader.costEntry(fromBubbleJSON: json) == nil)
    }

    @Test func トークンが両方ゼロならnil() {
        let json = """
        {"createdAt": "\(Self.iso)", "tokenCount": {"inputTokens": 0, "outputTokens": 0}, "modelInfo": {"modelName": "claude-sonnet-4-5"}}
        """
        #expect(CursorUsageReader.costEntry(fromBubbleJSON: json) == nil)
    }

    @Test func epochミリ秒のcreatedAtも受け付ける() {
        withPricing([("utest5-claude-sonnet-4-5", 3.0, 15.0)]) {
            let json = """
            {"createdAt": \(Self.epoch), "tokenCount": {"inputTokens": 1000000, "outputTokens": 0}, "modelInfo": {"modelName": "utest5-claude-sonnet-4-5"}}
            """
            let entry = CursorUsageReader.costEntry(fromBubbleJSON: json)
            #expect(entry?.date == localDateString(epochMillis: Self.epoch))
            #expect(entry?.amount == 3.0)
        }
    }

    @Test func 壊れたJSONはnil() {
        #expect(CursorUsageReader.costEntry(fromBubbleJSON: "{not json") == nil)
    }

    @Test func 想定外の型でもクラッシュしない() {
        let json = """
        {"createdAt": "not-a-date", "tokenCount": {"inputTokens": "lots"}, "modelInfo": {"modelName": 42}}
        """
        #expect(CursorUsageReader.costEntry(fromBubbleJSON: json) == nil)
    }

    @Test func unifiedModeはモデル名として使わない() {
        // stringValue() の時点で弾かれ、そもそも価格表を引く対象にならない——キャッシュは不要。
        let json = """
        {"createdAt": "\(Self.iso)", "tokenCount": {"inputTokens": 1000000, "outputTokens": 0}, "unifiedMode": 2}
        """
        let entry = CursorUsageReader.costEntry(fromBubbleJSON: json)
        #expect(entry?.amount == 0)
    }

    @Test func composerIdをbubbleキーから抜ける() {
        #expect(
            CursorUsageReader.composerId(
                fromBubbleKey: "bubbleId:0041d255-daf2-4e88-8bc0-0e39dafe297d:0919d59a-f84a-41de-a6eb-b0acaef894e9"
            ) == "0041d255-daf2-4e88-8bc0-0e39dafe297d"
        )
        #expect(CursorUsageReader.composerId(fromBubbleKey: "composerData:x") == nil)
    }
}

private func makeCursorFixtureDB(rows: [(key: String, value: String)]) -> URL {
    let url = FileManager.default.temporaryDirectory
        .appendingPathComponent("cursor-fixture-\(UUID().uuidString).sqlite")
    var db: OpaquePointer?
    #expect(sqlite3_open(url.path, &db) == SQLITE_OK)
    defer { sqlite3_close(db) }
    #expect(sqlite3_exec(db, "CREATE TABLE cursorDiskKV (key TEXT PRIMARY KEY, value TEXT)",
                         nil, nil, nil) == SQLITE_OK)
    for row in rows {
        var stmt: OpaquePointer?
        #expect(sqlite3_prepare_v2(db, "INSERT INTO cursorDiskKV (key, value) VALUES (?, ?)",
                                   -1, &stmt, nil) == SQLITE_OK)
        sqlite3_bind_text(stmt, 1, row.key, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self))
        sqlite3_bind_text(stmt, 2, row.value, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self))
        #expect(sqlite3_step(stmt) == SQLITE_DONE)
        sqlite3_finalize(stmt)
    }
    return url
}

struct CursorUsageReaderScanTests {
    private func makeFixtureDB(rows: [(key: String, value: String)]) -> URL {
        makeCursorFixtureDB(rows: rows)
    }

    private static let iso = "2025-10-02T06:19:31.163Z"

    @Test func bubbleId行だけ拾ってcomposerモデルで日別に合算する() {
        let db = makeFixtureDB(rows: [
            ("composerData:c1", """
             {"modelConfig": {"modelName": "utest6-claude-4-sonnet"}}
             """),
            ("bubbleId:c1:b1", """
             {"createdAt": "\(Self.iso)", "tokenCount": {"inputTokens": 1000000, "outputTokens": 0}}
             """),
            ("bubbleId:c1:b2", """
             {"createdAt": "\(Self.iso)", "tokenCount": {"inputTokens": 1000000, "outputTokens": 0}}
             """),
            ("composerData:other", "{\"modelConfig\": {\"modelName\": \"utest6-gpt-5\"}}"),
            ("bubbleId:c1:broken", "{not json")
        ])
        defer { try? FileManager.default.removeItem(at: db) }

        withPricing([("utest6-claude-4-sonnet", 3.0, 15.0), ("utest6-gpt-5", 1.25, 10.0)]) {
            let day = localDateString(iso: Self.iso)
            let month = String(day.prefix(7))
            let totals = CursorUsageReader.scan(dbPath: db.path, from: "\(month)-01", to: "\(month)-31")
            #expect(totals[day] == 6.0)   // 1M + 1M input * $3/MTok
            #expect(totals.count == 1)
        }
    }

    @Test func bubbleのmodelInfoがcomposerより優先される() {
        let db = makeFixtureDB(rows: [
            ("composerData:c1", """
             {"modelConfig": {"modelName": "utest7-gpt-5"}}
             """),
            ("bubbleId:c1:b1", """
             {"createdAt": "\(Self.iso)", "tokenCount": {"inputTokens": 1000000, "outputTokens": 0}, "modelInfo": {"modelName": "utest7-claude-4-sonnet"}}
             """)
        ])
        defer { try? FileManager.default.removeItem(at: db) }

        withPricing([("utest7-claude-4-sonnet", 3.0, 15.0), ("utest7-gpt-5", 1.25, 10.0)]) {
            let day = localDateString(iso: Self.iso)
            let totals = CursorUsageReader.scan(dbPath: db.path, from: day, to: day)
            #expect(totals[day] == 3.0)
        }
    }

    @Test func 期間の外は集計に含めない() {
        let db = makeFixtureDB(rows: [
            ("bubbleId:c1:b1", """
             {"createdAt": "\(Self.iso)", "tokenCount": {"inputTokens": 1000000, "outputTokens": 0}, "modelInfo": {"modelName": "utest8-claude-sonnet-4-5"}}
             """)
        ])
        defer { try? FileManager.default.removeItem(at: db) }

        let totals = CursorUsageReader.scan(dbPath: db.path, from: "2020-01-01", to: "2020-01-31")
        #expect(totals.isEmpty)
    }

    @Test func テーブルが無いDBでも空を返す() {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("cursor-empty-\(UUID().uuidString).sqlite")
        var db: OpaquePointer?
        #expect(sqlite3_open(url.path, &db) == SQLITE_OK)
        sqlite3_close(db)
        defer { try? FileManager.default.removeItem(at: url) }

        let totals = CursorUsageReader.scan(dbPath: url.path, from: "2026-01-01", to: "2026-12-31")
        #expect(totals.isEmpty)
    }

    @Test func 存在しないパスでも空を返す() {
        let totals = CursorUsageReader.scan(dbPath: "/nonexistent/state.vscdb",
                                            from: "2026-01-01", to: "2026-12-31")
        #expect(totals.isEmpty)
    }
}

struct CursorSourceTests {
    private func makeEmptyDB() -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("cursor-source-\(UUID().uuidString).sqlite")
        FileManager.default.createFile(atPath: url.path, contents: Data())
        return url
    }

    private func entry(daysAgo: Int, cost: Double) -> UsageEntry {
        UsageEntry(timestamp: Calendar.current.date(byAdding: .day, value: -daysAgo, to: Date())!,
                   agent: .cursor, model: "gpt", reportedCost: cost)
    }

    @Test func 未インストールなら問題としては扱わない() async {
        let source = CursorSource(stateDBURL: URL(fileURLWithPath: "/nonexistent/state.vscdb")) {
            _, _, _ in .unreachable
        }
        #expect(!source.isAvailable)
        let reading = await source.load(isUserInitiated: true)
        #expect(reading.entries.isEmpty)
        #expect(reading.problem == nil)
    }

    @Test(arguments: [
        (CursorDashboardService.FetchOutcome.noCredentials, SourceProblem.signedOut),
        (.unauthorized, .credentialsRejected),
        (.unreachable, .unreachable)
    ])
    func 取れなかった理由を区別して伝える(outcome: CursorDashboardService.FetchOutcome, problem: SourceProblem) async {
        let url = makeEmptyDB()
        defer { try? FileManager.default.removeItem(at: url) }
        let reading = await CursorSource(stateDBURL: url) { _, _, _ in outcome }.load(isUserInitiated: true)
        #expect(reading.problem == problem)
        #expect(reading.entries.isEmpty)
    }

    @Test func サインインで直る問題だけにサインインを勧める() {
        #expect(SourceProblem.credentialsRejected.isResolvedBySigningIn)
        #expect(SourceProblem.signedOut.isResolvedBySigningIn)
        #expect(!SourceProblem.unreachable.isResolvedBySigningIn)
    }

    @Test func 二度目からは直近だけを取り直し過去分は保つ() async {
        let url = makeEmptyDB()
        defer { try? FileManager.default.removeItem(at: url) }
        let requested = RequestLog()
        let (old, recent) = (entry(daysAgo: 20, cost: 5), entry(daysAgo: 0, cost: 1))
        let source = CursorSource(stateDBURL: url) { from, _, _ in
            let isFirst = requested.append(from)
            return .success(.init(daily: [:], byModel: [:], entries: isFirst ? [old, recent] : [recent]))
        }
        _ = await source.load(isUserInitiated: true)
        let second = await source.load(isUserInitiated: true)
        #expect(second.entries.compactMap(\.reportedCost).reduce(0, +) == 6)
        #expect(requested.values.count == 2)
        #expect(requested.values[0] < requested.values[1])
    }

    @Test func 自動更新では間隔を空けて問い合わせる() async {
        let url = makeEmptyDB()
        defer { try? FileManager.default.removeItem(at: url) }
        let requested = RequestLog()
        let source = CursorSource(stateDBURL: url) { from, _, _ in
            _ = requested.append(from)
            return .success(.init(daily: [:], byModel: [:]))
        }
        for _ in 0..<3 { _ = await source.load(isUserInitiated: false) }
        #expect(requested.values.count == 1)
    }
}

private final class RequestLog: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: [String] = []
    var values: [String] { lock.withLock { stored } }
    /// 最初の 1 件なら true。
    func append(_ value: String) -> Bool { lock.withLock { stored.append(value); return stored.count == 1 } }
}

/// `SQLITE_OPEN_READONLY` は WAL 残存 DB を開けず、失敗は `prepare` で起きるので、
/// 「テーブルが無い DB」と同じ静かな空返しに紛れる。ここが壊れると Cursor は常に 0 円になる。
struct CursorSQLiteWALTests {
    /// この 3 点が揃ったときだけ素の読み取り専用が `SQLITE_CANTOPEN` になるので、
    private func makeCheckpointedWALDB(extraSQL: String) -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("cursor-wal-\(UUID().uuidString).sqlite")
        var db: OpaquePointer?
        #expect(sqlite3_open(url.path, &db) == SQLITE_OK)
        #expect(sqlite3_exec(db, "PRAGMA journal_mode=WAL", nil, nil, nil) == SQLITE_OK)
        #expect(sqlite3_exec(db, extraSQL, nil, nil, nil) == SQLITE_OK)
        #expect(sqlite3_exec(db, "PRAGMA wal_checkpoint(TRUNCATE)", nil, nil, nil) == SQLITE_OK)
        sqlite3_close(db)
        for suffix in ["-wal", "-shm"] {
            try? FileManager.default.removeItem(atPath: url.path + suffix)
        }
        var plain: OpaquePointer?
        #expect(sqlite3_open_v2(url.path, &plain, SQLITE_OPEN_READONLY, nil) == SQLITE_OK)
        var stmt: OpaquePointer?
        let prepared = sqlite3_prepare_v2(plain, "SELECT 1 FROM sqlite_master LIMIT 1",
                                          -1, &stmt, nil)
        sqlite3_finalize(stmt)
        sqlite3_close(plain)
        #expect(prepared == SQLITE_CANTOPEN)
        return url
    }

    @Test func チェックポイント済みWALでもトークンを読める() {
        let url = makeCheckpointedWALDB(extraSQL: """
        CREATE TABLE ItemTable (key TEXT PRIMARY KEY, value TEXT);
        INSERT INTO ItemTable VALUES ('cursorAuth/accessToken', 'wal-token');
        """)
        defer { try? FileManager.default.removeItem(at: url) }

        #expect(CursorDashboardService.readAccessToken(dbPath: url.path) == "wal-token")
    }

    @Test func チェックポイント済みWALでもbubbleを走査できる() {
        withPricing([("utest-wal-claude-4-sonnet", 3.0, 15.0)]) {
            let json = """
            {"createdAt": "2025-10-02T06:19:31.163Z", "tokenCount": {"inputTokens": 1000000, "outputTokens": 0}, "modelInfo": {"modelName": "utest-wal-claude-4-sonnet"}}
            """
            let url = makeCheckpointedWALDB(extraSQL: """
            CREATE TABLE cursorDiskKV (key TEXT PRIMARY KEY, value TEXT);
            INSERT INTO cursorDiskKV VALUES ('bubbleId:c1:b1', '\(json)');
            """)
            defer { try? FileManager.default.removeItem(at: url) }

            let daily = CursorUsageReader.scan(dbPath: url.path,
                                               from: "2025-01-01", to: "2025-12-31")
            #expect(daily.values.reduce(0, +) == 3.0)
        }
    }

    @Test func 開けないパスでも従来どおり空を返す() {
        #expect(CursorSQLite.openReadOnly(path: "/nonexistent/state.vscdb") == nil)
    }
}
