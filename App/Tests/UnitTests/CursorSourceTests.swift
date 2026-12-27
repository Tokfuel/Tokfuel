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
        let source = CursorSource(stateDBURL: URL(fileURLWithPath: "/nonexistent/state.vscdb"), storage: nil) {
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
        let reading = await CursorSource(stateDBURL: url, storage: nil) { _, _, _ in outcome }.load(isUserInitiated: true)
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
        let source = CursorSource(stateDBURL: url, storage: nil) { from, _, _ in
            let isFirst = requested.append(from)
            return .success(.init(daily: [:], byModel: [:], entries: isFirst ? [old, recent] : [recent]))
        }
        _ = await source.load(isUserInitiated: true)
        let second = await source.load(isUserInitiated: true)
        #expect(second.entries.compactMap(\.reportedCost).reduce(0, +) == 6)
        #expect(requested.values.count == 2)
        #expect(requested.values[0] < requested.values[1])
    }

    /// サインインが切れただけで、昨日まで見えていた金額が消えないこと。起動し直したあとも同じ。
    @Test func 取れなくなっても前回までの分といつの時点かを返す() async throws {
        let url = makeEmptyDB()
        let storage = FileManager.default.temporaryDirectory.appendingPathComponent("cursor-\(UUID().uuidString)")
        defer {
            try? FileManager.default.removeItem(at: url)
            try? FileManager.default.removeItem(at: storage)
        }
        let paid = entry(daysAgo: 1, cost: 5)
        _ = await CursorSource(stateDBURL: url, storage: storage) { _, _, _ in
            .success(.init(daily: [:], byModel: [:], entries: [paid]))
        }.load(isUserInitiated: true)

        let offline = await CursorSource(stateDBURL: url, storage: storage) { _, _, _ in .unreachable }
            .load(isUserInitiated: true)
        #expect(offline.problem == .unreachable)
        #expect(offline.entries.compactMap(\.reportedCost) == [5])
        #expect(offline.lastSuccess != nil)
    }

    @Test func 自動更新では間隔を空けて問い合わせる() async {
        let url = makeEmptyDB()
        defer { try? FileManager.default.removeItem(at: url) }
        let requested = RequestLog()
        let source = CursorSource(stateDBURL: url, storage: nil) { from, _, _ in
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
/// 未サインインと見分けがつかない。ここが壊れると、サインイン済みでも使用量を取れなくなる。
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

    @Test func 開けないパスでも従来どおり空を返す() {
        #expect(CursorSQLite.openReadOnly(path: "/nonexistent/state.vscdb") == nil)
    }
}
