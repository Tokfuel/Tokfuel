import Foundation
import SQLite3
import TokfuelCore

/// DB の読み方は T3 Code（MIT, © T3 Tools Inc.）の実装を参考にした。
public struct OpenCodeCostDriver: CostDriver {
    public let provider = UsageProvider.opencode
    public let root: URL

    public init(root: URL = AgentHome.directory.appendingPathComponent(".local/share/opencode")) {
        self.root = root
    }

    /// 配布チャンネルごとに `opencode-<channel>.db` と別名の DB を作る。
    private var databases: [URL] {
        ((try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.pathExtension == "db" && $0.lastPathComponent.hasPrefix("opencode") }
    }

    public var isAvailable: Bool { !databases.isEmpty }

    public func snapshot(from: String, to: String) async -> CostSnapshot {
        let databases = databases
        guard !databases.isEmpty, let start = LocalDay.date(from: from) else { return .empty }
        return await Task.detached(priority: .utility) {
            let results = databases.map { Self.records(in: $0, since: start) }
            var snapshot = CostSnapshot(records: results.compactMap { $0 }.joined(), from: from, to: to)
            if results.contains(where: { $0 == nil }) {
                snapshot.health = .degraded(.historyUnreadable)
            }
            return snapshot
        }.value
    }

    /// nil は読み取り失敗。使用中の DB がロックされているときなど、$0 と区別する必要がある。
    private static func records(in database: URL, since start: Date) -> [AgentUsageRecord]? {
        var db: OpaquePointer?
        defer { sqlite3_close(db) }
        guard sqlite3_open_v2(database.path, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK, let db
        else { return nil }
        sqlite3_busy_timeout(db, 100)
        // OpenCode 1 は message、2 は session_message に書く。片方しか無いのが普通。
        let legacy = rows(db, table: "message", filter: "", since: start)
        let current = rows(db, table: "session_message",
                           filter: "AND type IN ('assistant', 'compaction')", since: start)
        guard legacy != nil || current != nil else { return nil }
        return (legacy ?? []) + (current ?? [])
    }

    private static func rows(
        _ db: OpaquePointer, table: String, filter: String, since start: Date
    ) -> [AgentUsageRecord]? {
        // 本文は数百 MB になりうるので、使う項目だけを SQLite 側で抜き出す。
        let sql = """
        SELECT time_created, json_object(
            'role', json_extract(data, '$.role'), 'tokens', json_extract(data, '$.tokens'),
            'cost', json_extract(data, '$.cost'), 'model', json_extract(data, '$.model'),
            'modelID', json_extract(data, '$.modelID'), 'providerID', json_extract(data, '$.providerID'))
        FROM \(table)
        WHERE time_created >= ? AND json_valid(data) \(filter)
        """
        var stmt: OpaquePointer?
        defer { sqlite3_finalize(stmt) }
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return nil }
        sqlite3_bind_int64(stmt, 1, Int64(start.timeIntervalSince1970 * 1_000))
        var records: [AgentUsageRecord] = []
        var status = sqlite3_step(stmt)
        while status == SQLITE_ROW {
            if let raw = sqlite3_column_text(stmt, 1) {
                let created = sqlite3_column_int64(stmt, 0)
                if let record = record(json: String(cString: raw), createdMillis: created) {
                    records.append(record)
                }
            }
            status = sqlite3_step(stmt)
        }
        return status == SQLITE_DONE ? records : nil
    }

    static func record(json: String, createdMillis: Int64) -> AgentUsageRecord? {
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
        // 定額プランや単価不明でも 0 が書かれるので、無料モデル以外の 0 は「金額不明」として扱う。
        let isFree = vendor.hasPrefix("opencode") && model.hasSuffix("-free")
        let cost = reported.flatMap { $0 > 0 || isFree ? $0 : nil }
        guard tokens.total > 0 || cost != nil else { return nil }
        // 分岐したセッションは元の発言を作成時刻と内容ごと写すので、その組で同一とみなす。
        return AgentUsageRecord(
            timestamp: Date(timeIntervalSince1970: Double(createdMillis) / 1_000),
            model: model, tokens: tokens, cost: cost,
            dedupeKey: "\(createdMillis)|\(vendor)|\(model)|\(tokens)|\(reported ?? -1)")
    }
}
