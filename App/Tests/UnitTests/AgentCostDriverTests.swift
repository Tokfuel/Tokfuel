import Foundation
import SQLite3
import Testing
@testable import TokfuelAgents
@testable import TokfuelCore

private func temporaryDirectory() throws -> URL {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("tokfuel-agents-\(UUID())")
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}

private func write(_ lines: [String], to url: URL) throws {
    try FileManager.default.createDirectory(
        at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data(lines.joined(separator: "\n").utf8).write(to: url)
}

private let noon = LocalDay.date(from: "2026-07-10")!.addingTimeInterval(12 * 3600)
private var isoNoon: String { noon.ISO8601Format(.iso8601.year().month().day()
    .time(includingFractionalSeconds: true)) }

struct TranscriptCostDriverTests {
    private func piLine(id: String, cost: Double, at timestamp: String = isoNoon,
                        provider: String = "anthropic") -> String {
        """
        {"type":"message","id":"\(id)","timestamp":"\(timestamp)","message":{"role":"assistant",\
        "provider":"\(provider)","model":"claude-x","usage":{"input":10,"output":5,"cacheRead":80,\
        "cacheWrite":5,"cost":{"total":\(cost)}}}}
        """
    }

    @Test func Piは記録済みの金額とトークンを読む() async throws {
        let home = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: home) }
        let sessions = home.appendingPathComponent(".pi/agent/sessions/project")
        try write([#"{"type":"session","id":"s1"}"#, "壊れた行 \"usage\"",
                   piLine(id: "a", cost: 0.5), piLine(id: "b", cost: 0.25),
                   piLine(id: "f", cost: 99, provider: "faux")],
                  to: sessions.appendingPathComponent("one.jsonl"))
        // 分岐したセッションは元の行をそのまま写す。
        try write([piLine(id: "a", cost: 0.5)], to: sessions.appendingPathComponent("fork.jsonl"))

        let snapshot = await TranscriptCostDriver.pi(home: home).snapshot(from: "2026-07-10", to: "2026-07-10")
        #expect(snapshot.daily == ["2026-07-10": 0.75])
        #expect(snapshot.byModel == ["claude-x": 0.75])
        #expect(snapshot.tokensByModel["claude-x"]
                == TokenUsage(input: 20, cacheRead: 160, cacheWrite: 10, output: 10))
    }

    @Test func 期間外の記録は数えない() async throws {
        let home = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: home) }
        try write([piLine(id: "a", cost: 1)],
                  to: home.appendingPathComponent(".pi/agent/sessions/p/one.jsonl"))
        let snapshot = await TranscriptCostDriver.pi(home: home).snapshot(from: "2026-07-11", to: "2026-07-12")
        #expect(snapshot == .empty)
    }

    @Test func 追記されたファイルは読み直す() async throws {
        let home = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: home) }
        let file = home.appendingPathComponent(".pi/agent/sessions/p/one.jsonl")
        let driver = TranscriptCostDriver.pi(home: home)
        try write([piLine(id: "a", cost: 1)], to: file)
        _ = await driver.snapshot(from: "2026-07-10", to: "2026-07-10")
        try write([piLine(id: "a", cost: 1), piLine(id: "b", cost: 2)], to: file)
        let snapshot = await driver.snapshot(from: "2026-07-10", to: "2026-07-10")
        #expect(snapshot.daily == ["2026-07-10": 3])
    }

    @Test func Piの0円は単価不明として扱う() throws {
        let object = try #require(try JSONSerialization.jsonObject(
            with: Data(piLine(id: "a", cost: 0).utf8)) as? [String: Any])
        let record = try #require(TranscriptFormat.pi.records(from: object).first)
        #expect(record.cost == nil)
        #expect(record.tokens.total == 100)
    }

    @Test func Copilotはトークンだけを数える() async throws {
        let home = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: home) }
        try write(["""
        {"type":"session.usage_record","id":"u1","timestamp":"\(isoNoon)","data":{"usage":{\
        "accounting":{"sourceSessionId":"s"},"model":"gpt-x","inputTokens":100,"outputTokens":7,\
        "cacheReadTokens":60,"cacheWriteTokens":10,"cost":3}}}
        """], to: home.appendingPathComponent(".copilot/session-state/s/events.jsonl"))
        let snapshot = await TranscriptCostDriver.copilot(home: home)
            .snapshot(from: "2026-07-10", to: "2026-07-10")
        #expect(snapshot.daily.isEmpty)
        #expect(snapshot.tokensByModel
                == ["gpt-x": TokenUsage(input: 30, cacheRead: 60, cacheWrite: 10, output: 7)])
    }

    @Test func Grokは欠けたモデル別金額をターン合計から割り振る() async throws {
        let home = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: home) }
        let millis = Int(noon.timeIntervalSince1970 * 1000)
        try write(["""
        {"params":{"sessionId":"s","_meta":{"agentTimestampMs":\(millis)},"update":{\
        "sessionUpdate":"turn_completed","prompt_id":"p","usage":{"costUsdTicks":30000000000,\
        "modelUsage":{"grok-a":{"inputTokens":10,"outputTokens":0,"costUsdTicks":10000000000},\
        "grok-b":{"inputTokens":20,"cachedReadTokens":5,"outputTokens":10}}}}}}
        """], to: home.appendingPathComponent(".grok/sessions/s/updates.jsonl"))
        let snapshot = await TranscriptCostDriver.grok(home: home)
            .snapshot(from: "2026-07-10", to: "2026-07-10")
        #expect(snapshot.byModel == ["grok-a": 1, "grok-b": 2])
        #expect(snapshot.tokensByModel["grok-b"] == TokenUsage(input: 15, cacheRead: 5, output: 10))
    }

    @Test func 履歴が無ければ利用不可() {
        let missing = FileManager.default.temporaryDirectory.appendingPathComponent("none-\(UUID())")
        #expect(!TranscriptCostDriver.pi(home: missing).isAvailable)
        #expect(!OpenCodeCostDriver(root: missing).isAvailable)
    }
}

struct OpenCodeCostDriverTests {
    private func makeDatabase(at url: URL, statements: [String]) {
        var db: OpaquePointer?
        defer { sqlite3_close(db) }
        #expect(sqlite3_open(url.path, &db) == SQLITE_OK)
        for sql in statements { #expect(sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK) }
    }

    private var millis: Int { Int(noon.timeIntervalSince1970 * 1000) }

    private func message(model: String, cost: Double, vendor: String = "anthropic", role: String = "assistant") -> String {
        """
        {"role":"\(role)","modelID":"\(model)","providerID":"\(vendor)","cost":\(cost),\
        "tokens":{"input":10,"output":4,"reasoning":1,"cache":{"read":80,"write":5}}}
        """
    }

    @Test func assistantの発言だけを数え0円は単価不明にする() async throws {
        let root = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        makeDatabase(at: root.appendingPathComponent("opencode.db"), statements: [
            "CREATE TABLE message (id TEXT, session_id TEXT, time_created INTEGER, data TEXT)",
            "INSERT INTO message VALUES ('a','s',\(millis),'\(message(model: "claude-x", cost: 0.5))')",
            "INSERT INTO message VALUES ('b','s',\(millis),'\(message(model: "claude-x", cost: 9, role: "user"))')",
            "INSERT INTO message VALUES ('c','s',\(millis),'\(message(model: "sub", cost: 0))')",
            "INSERT INTO message VALUES ('d','s',\(millis),'\(message(model: "m-free", cost: 0, vendor: "opencode"))')",
            "INSERT INTO message VALUES ('e','s',1000,'\(message(model: "old", cost: 7))')"
        ])
        let snapshot = await OpenCodeCostDriver(root: root).snapshot(from: "2026-07-10", to: "2026-07-10")
        #expect(snapshot.health == .ok)
        #expect(snapshot.daily == ["2026-07-10": 0.5])
        #expect(snapshot.byModel == ["claude-x": 0.5, "m-free": 0])
        #expect(Set(snapshot.tokensByModel.keys) == ["claude-x", "sub", "m-free"])
        #expect(snapshot.tokensByModel["claude-x"]
                == TokenUsage(input: 10, cacheRead: 80, cacheWrite: 5, output: 5))
    }

    @Test func バージョン2の分岐で写された発言は1回だけ数える() async throws {
        let root = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let data = #"{"model":{"id":"gpt-x","providerID":"openai"},"cost":2,"tokens":{"input":1}}"#
        makeDatabase(at: root.appendingPathComponent("opencode-next.db"), statements: [
            "CREATE TABLE session_message (id TEXT, session_id TEXT, type TEXT, time_created INTEGER, data TEXT)",
            "INSERT INTO session_message VALUES ('a','s','assistant',\(millis),'\(data)')",
            "INSERT INTO session_message VALUES ('b','fork','assistant',\(millis),'\(data)')",
            "INSERT INTO session_message VALUES ('c','s','user',\(millis),'\(data)')"
        ])
        let snapshot = await OpenCodeCostDriver(root: root).snapshot(from: "2026-07-10", to: "2026-07-10")
        #expect(snapshot.byModel == ["gpt-x": 2])
    }

    @Test func 知らない形のDBは0円ではなく読み取り失敗にする() async throws {
        let root = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        makeDatabase(at: root.appendingPathComponent("opencode.db"), statements: ["CREATE TABLE x (y)"])
        let snapshot = await OpenCodeCostDriver(root: root).snapshot(from: "2026-07-10", to: "2026-07-10")
        #expect(snapshot.health == .degraded(.historyUnreadable))
    }
}
