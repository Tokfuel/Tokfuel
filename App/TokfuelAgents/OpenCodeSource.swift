import Foundation
import SQLite3
import TokfuelCore

public struct OpenCodeSource: UsageSource {
    public let account = UsageAccount(agent: .opencode)
    public let root: URL
    private let cache = OpenCodeCache()

    public init(home: URL) {
        root = home.appendingPathComponent(".local/share/opencode")
    }

    /// 配布チャンネルごとに `opencode-<channel>.db` と別名の DB を作る。
    private var databases: [URL] {
        ((try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.pathExtension == "db" && $0.lastPathComponent.hasPrefix("opencode") }
    }

    public var isAvailable: Bool { !databases.isEmpty }
    public var location: String? { UserHome.abbreviate(root.path) }
    public var watchedPaths: [String] { [root.path] }

    public func load(isUserInitiated: Bool) async -> SourceReading {
        var reading = SourceReading()
        for database in databases {
            if let entries = await cache.entries(in: database) {
                reading.entries += entries
            } else {
                reading.problem = .unreadable
            }
        }
        return reading
    }
}

private actor OpenCodeCache {
    private var stored: [URL: (stamp: [Date?], entries: [UsageEntry])] = [:]

    func entries(in database: URL) -> [UsageEntry]? {
        // 書き込みは先に WAL へ入るので、本体の更新日時だけでは変化に気づけない。
        let stamp = ["", "-wal"].map { suffix in
            try? FileManager.default.attributesOfItem(atPath: database.path + suffix)[.modificationDate] as? Date
        }
        if let hit = stored[database], hit.stamp == stamp { return hit.entries }
        guard let entries = OpenCodeDatabase.entries(in: database) else { return nil }
        stored[database] = (stamp, entries)
        return entries
    }
}

enum OpenCodeDatabase {
    /// nil は読み取り失敗。使用中の DB がロックされているときなど、「使っていない」と区別する必要がある。
    static func entries(in database: URL) -> [UsageEntry]? {
        // OpenCode を閉じると WAL の補助ファイルも消える。sandbox の中ではそれを作り直せず普通には開けないが、
        // 誰も書いていないので、変わらないファイルとして開いてよい。
        if let entries = entries(dsn: database.path) { return entries }
        guard !FileManager.default.fileExists(atPath: database.path + "-wal") else { return nil }
        return entries(dsn: database.absoluteString + "?immutable=1")
    }

    private static func entries(dsn: String) -> [UsageEntry]? {
        var db: OpaquePointer?
        defer { sqlite3_close(db) }
        guard sqlite3_open_v2(dsn, &db, SQLITE_OPEN_READONLY | SQLITE_OPEN_URI, nil) == SQLITE_OK, let db
        else { return nil }
        sqlite3_busy_timeout(db, 100)
        // OpenCode 1 は message、2 は session_message に書く。片方しか無いのが普通。
        let legacy = rows(db, table: "message", filter: "")
        let current = rows(db, table: "session_message", filter: "AND type IN ('assistant', 'compaction')")
        guard legacy != nil || current != nil else { return nil }
        return (legacy ?? []) + (current ?? [])
    }

    private static func rows(_ db: OpaquePointer, table: String, filter: String) -> [UsageEntry]? {
        // 本文は数百 MB になりうるので、使う項目だけを SQLite 側で抜き出す。
        let sql = """
        SELECT time_created, json_object(
            'role', json_extract(data, '$.role'), 'tokens', json_extract(data, '$.tokens'),
            'cost', json_extract(data, '$.cost'), 'model', json_extract(data, '$.model'),
            'modelID', json_extract(data, '$.modelID'), 'providerID', json_extract(data, '$.providerID'),
            'root', json_extract(data, '$.path.root'))
        FROM \(table)
        WHERE json_valid(data) \(filter)
        """
        var stmt: OpaquePointer?
        defer { sqlite3_finalize(stmt) }
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return nil }
        var entries: [UsageEntry] = []
        var status = sqlite3_step(stmt)
        while status == SQLITE_ROW {
            if let raw = sqlite3_column_text(stmt, 1),
               let entry = entry(json: String(cString: raw), createdMillis: sqlite3_column_int64(stmt, 0)) {
                entries.append(entry)
            }
            status = sqlite3_step(stmt)
        }
        return status == SQLITE_DONE ? entries : nil
    }

    private static func entry(json: String, createdMillis: Int64) -> UsageEntry? {
        guard let message = try? JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any]
        else { return nil }
        if let role = message["role"] as? String, role != "assistant" { return nil }
        let reference = message["model"] as? [String: Any] ?? [:]
        guard let model = JSONValue.text(reference["id"]) ?? JSONValue.text(reference["modelID"])
                ?? JSONValue.text(message["modelID"]) else { return nil }
        let vendor = JSONValue.text(reference["providerID"]) ?? JSONValue.text(message["providerID"]) ?? ""
        let usage = message["tokens"] as? [String: Any] ?? [:]
        let cache = usage["cache"] as? [String: Any] ?? [:]
        let tokens = TokenUsage(
            input: JSONValue.count(usage["input"]),
            cacheRead: JSONValue.count(cache["read"]), cacheWrite: JSONValue.count(cache["write"]),
            output: JSONValue.count(usage["output"]) + JSONValue.count(usage["reasoning"]))
        let reported = JSONValue.amount(message["cost"])
        // 定額プランや単価不明でも 0 が書かれるので、無料モデル以外の 0 は「金額の記録なし」として扱う。
        let isFree = vendor.hasPrefix("opencode") && model.hasSuffix("-free")
        let cost = reported.flatMap { $0 > 0 || isFree ? $0 : nil }
        guard tokens.total > 0 || cost != nil else { return nil }
        // 分岐したセッションは元の発言を作成時刻と内容ごと写すので、その組で同一とみなす。
        return UsageEntry(
            timestamp: Date(timeIntervalSince1970: Double(createdMillis) / 1_000), agent: .opencode,
            project: JSONValue.text(message["root"]).flatMap { $0 == "/" ? nil : $0 },
            model: model, tokens: tokens, reportedCost: cost,
            key: "\(createdMillis)|\(vendor)|\(model)|\(tokens.total)|\(reported ?? -1)")
    }
}
