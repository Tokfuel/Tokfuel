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

private func write(_ lines: [String], to url: URL, terminated: Bool = true) throws {
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data((lines.joined(separator: "\n") + (terminated ? "\n" : "")).utf8).write(to: url)
}

private let time = "2026-07-10T12:00:00.000Z"

struct ClaudeSourceTests {
    private func line(id: String, output: Int = 5, model: String = "claude-opus-5-6",
                      cwd: String = "/p/app", speed: String = "standard") -> String {
        """
        {"type":"assistant","timestamp":"\(time)","cwd":"\(cwd)","message":{"id":"\(id)","model":"\(model)",\
        "usage":{"input_tokens":10,"cache_read_input_tokens":80,"cache_creation_input_tokens":30,\
        "cache_creation":{"ephemeral_1h_input_tokens":20,"ephemeral_5m_input_tokens":10},\
        "output_tokens":\(output),"speed":"\(speed)"}}}
        """
    }

    private func load(_ source: TranscriptSource) async -> [UsageEntry] {
        await source.load(isUserInitiated: false).entries.sorted { ($0.key ?? "") < ($1.key ?? "") }
    }

    @Test func 応答の使用量と作業フォルダを読む() async throws {
        let root = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        try write([#"{"type":"user","message":{"content":"\"usage\" という語を含む会話"}}"#, "壊れた行 \"usage\"",
                   line(id: "a", speed: "fast"), line(id: "b", cwd: "/p/app/sub"),
                   line(id: "c", model: "<synthetic>")],
                  to: root.appendingPathComponent("projects/p/s.jsonl"))
        let entries = await load(.claude(directory: root, storage: nil))
        #expect(entries.map(\.key) == ["a", "b"])
        #expect(entries[0].tokens
                == TokenUsage(input: 10, cacheRead: 80, cacheWrite: 30, longCacheWrite: 20, output: 5))
        #expect(entries.map(\.isFast) == [true, false])
        // 途中で cd しても、セッションを始めた場所のプロジェクトのまま。
        #expect(entries.map(\.project) == ["/p/app", "/p/app"])
    }

    @Test func サブエージェントの履歴も数える() async throws {
        let root = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        try write([line(id: "a")], to: root.appendingPathComponent("projects/p/s/subagents/agent-1.jsonl"))
        #expect(await load(.claude(directory: root, storage: nil)).count == 1)
    }

    @Test func 追記分だけを足し書きかけの行は次に回す() async throws {
        let root = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appendingPathComponent("projects/p/s.jsonl")
        let source = TranscriptSource.claude(directory: root, storage: nil)
        let second = line(id: "b")
        try write([line(id: "a"), String(second.prefix(60))], to: file, terminated: false)
        #expect(await load(source).map(\.key) == ["a"])
        try write([line(id: "a"), second], to: file)
        #expect(await load(source).map(\.key) == ["a", "b"])
    }

    /// 大きなファイルは分けて読むので、行が読み取りの切れ目をまたいでも落とさない。
    @Test func 分けて読んでも行を落とさない() async throws {
        let root = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let filler = #"{"type":"user","message":{"content":""# + String(repeating: "x", count: 3 << 20) + #""}}"#
        let long = #"{"type":"user","message":{"content":""# + String(repeating: "y", count: 9 << 20) + #""}}"#
        try write([line(id: "a"), filler, line(id: "b"), filler, line(id: "c"), long, line(id: "d")],
                  to: root.appendingPathComponent("projects/p/s.jsonl"))
        let source = TranscriptSource.claude(directory: root, storage: nil)
        #expect(await load(source).map(\.key) == ["a", "b", "c", "d"])
        #expect(await load(source).map(\.key) == ["a", "b", "c", "d"])
    }

    @Test func 縮んだファイルは最初から読み直す() async throws {
        let root = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appendingPathComponent("projects/p/s.jsonl")
        let source = TranscriptSource.claude(directory: root, storage: nil)
        try write([line(id: "a"), line(id: "b")], to: file)
        _ = await load(source)
        try write([line(id: "c")], to: file)
        #expect(await load(source).map(\.key) == ["c"])
    }

    /// Claude Code は 30 日で履歴を消す。消えたあとも、起動し直したあとも、過去の合計を変えない。
    @Test func 消された履歴も保存分から数え続ける() async throws {
        let root = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let storage = root.appendingPathComponent("history")
        let file = root.appendingPathComponent("projects/p/s.jsonl")
        try write([line(id: "a")], to: file)
        _ = await load(.claude(directory: root, storage: storage))
        try FileManager.default.removeItem(at: file)
        #expect(await load(.claude(directory: root, storage: storage)).map(\.key) == ["a"])
        // 保存するのは集計に要る項目だけで、会話の本文は含めない。
        let stored = try String(contentsOf: storage.appendingPathComponent("claude.json"), encoding: .utf8)
        #expect(!stored.contains("content"))
    }

    @Test func 壊れた保存データは捨てて読み直す() async throws {
        let root = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let storage = root.appendingPathComponent("history")
        try write(["{"], to: storage.appendingPathComponent("claude.json"))
        try write([line(id: "a")], to: root.appendingPathComponent("projects/p/s.jsonl"))
        #expect(await load(.claude(directory: root, storage: storage)).count == 1)
    }
}

struct OtherTranscriptTests {
    private func entries(_ source: TranscriptSource) async -> [UsageEntry] {
        await source.load(isUserInitiated: false).entries
    }

    @Test func Codexは直前のモデルで計算し読み飛ばしの行を無視する() async throws {
        let home = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: home) }
        try write([
            #"{"type":"session_meta","payload":{"session_id":"s","cwd":"/p/app"}}"#,
            #"{"type":"turn_context","payload":{"model":"gpt-5.6-terra"}}"#,
            #"{"type":"event_msg","timestamp":"\#(time)","payload":{"type":"token_count","info":null}}"#,
            """
            {"type":"event_msg","timestamp":"\(time)","payload":{"type":"token_count","info":{\
            "total_token_usage":{"total_tokens":120},"last_token_usage":{"input_tokens":100,\
            "cached_input_tokens":60,"cache_write_input_tokens":10,"output_tokens":20}}}}
            """
        ], to: home.appendingPathComponent(".codex/sessions/2026/07/10/r.jsonl"))
        let entry = try #require(await entries(.codex(directory: home.appendingPathComponent(".codex"), storage: nil)).first)
        #expect(entry.model == "gpt-5.6-terra")
        #expect(entry.project == "/p/app")
        #expect(entry.tokens == TokenUsage(input: 30, cacheRead: 60, cacheWrite: 10, output: 20))
        #expect(entry.cost() != nil)
    }

    @Test func Piは記録済みの金額を使い0円は単価不明とみなす() async throws {
        let home = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: home) }
        func line(_ id: String, cost: Double, provider: String = "x") -> String {
            """
            {"type":"message","id":"\(id)","timestamp":"\(time)","message":{"role":"assistant",\
            "provider":"\(provider)","model":"m","usage":{"input":10,"output":5,"cost":{"total":\(cost)}}}}
            """
        }
        try write([#"{"type":"session","id":"s","cwd":"/p/app"}"#, line("a", cost: 0.5), line("b", cost: 0),
                   line("c", cost: 9, provider: "faux")],
                  to: home.appendingPathComponent(".pi/agent/sessions/p/s.jsonl"))
        let result = await entries(.pi(home: home, storage: nil))
        #expect(result.map(\.reportedCost) == [0.5, nil])
        #expect(result.first?.project == "/p/app")
    }

    @Test func Copilotはプレミアムリクエスト数を金額にしない() async throws {
        let home = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: home) }
        try write(["""
        {"type":"session.usage_record","id":"u","timestamp":"\(time)","data":{"usage":{"model":"claude-opus-5.6",\
        "inputTokens":1000000,"outputTokens":0,"cost":3}}}
        """], to: home.appendingPathComponent(".copilot/session-state/s/events.jsonl"))
        let entry = try #require(await entries(.copilot(home: home, storage: nil)).first)
        #expect(entry.reportedCost == nil)
        #expect(entry.cost() == 4)
    }

    @Test func Grokは欠けたモデル別金額をターン合計から割り振る() async throws {
        let home = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: home) }
        try write(["""
        {"params":{"sessionId":"s","_meta":{"agentTimestampMs":1783684800000},"update":{\
        "sessionUpdate":"turn_completed","prompt_id":"p","usage":{"costUsdTicks":30000000000,\
        "modelUsage":{"grok-a":{"inputTokens":10,"outputTokens":0,"costUsdTicks":10000000000},\
        "grok-b":{"inputTokens":20,"cachedReadTokens":5,"outputTokens":10}}}}}}
        """], to: home.appendingPathComponent(".grok/sessions/s/updates.jsonl"))
        let result = await entries(.grok(home: home, storage: nil)).sorted { $0.model < $1.model }
        #expect(result.map(\.reportedCost) == [1, 2])
        #expect(result.last?.tokens == TokenUsage(input: 15, cacheRead: 5, output: 10))
    }
}

struct OpenCodeSourceTests {
    private func makeDatabase(home: URL, _ statements: [String]) throws {
        let root = home.appendingPathComponent(".local/share/opencode")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        var db: OpaquePointer?
        defer { sqlite3_close(db) }
        #expect(sqlite3_open(root.appendingPathComponent("opencode.db").path, &db) == SQLITE_OK)
        for sql in statements { #expect(sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK) }
    }

    private func message(_ model: String, cost: Double, vendor: String = "x", role: String = "assistant") -> String {
        """
        {"role":"\(role)","modelID":"\(model)","providerID":"\(vendor)","cost":\(cost),"path":{"root":"/p/app"},\
        "tokens":{"input":10,"output":4,"reasoning":1,"cache":{"read":80,"write":5}}}
        """
    }

    @Test func assistantの発言だけを数え0円は無料モデルだけ信じる() async throws {
        let home = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: home) }
        try makeDatabase(home: home, [
            "CREATE TABLE message (id TEXT, session_id TEXT, time_created INTEGER, data TEXT)",
            "INSERT INTO message VALUES ('a','s',1000,'\(message("paid", cost: 0.5))')",
            "INSERT INTO message VALUES ('b','s',1000,'\(message("paid", cost: 9, role: "user"))')",
            "INSERT INTO message VALUES ('c','s',1000,'\(message("plan", cost: 0))')",
            "INSERT INTO message VALUES ('d','s',1000,'\(message("m-free", cost: 0, vendor: "opencode"))')"
        ])
        let source = OpenCodeSource(home: home)
        #expect(source.isAvailable)
        let reading = await source.load(isUserInitiated: false)
        #expect(reading.problem == nil)
        let costs = Dictionary(uniqueKeysWithValues: reading.entries.map { ($0.model, $0.reportedCost) })
        #expect(costs == ["paid": 0.5, "plan": nil, "m-free": 0])
        #expect(reading.entries.first?.project == "/p/app")
        #expect(reading.entries.first?.tokens == TokenUsage(input: 10, cacheRead: 80, cacheWrite: 5, output: 5))
    }

    @Test func 書き込めない場所にあるWALのDBも読める() async throws {
        let home = try temporaryDirectory()
        let root = home.appendingPathComponent(".local/share/opencode")
        defer {
            try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: root.path)
            try? FileManager.default.removeItem(at: home)
        }
        try makeDatabase(home: home, [
            "PRAGMA journal_mode = WAL",
            "CREATE TABLE message (id TEXT, session_id TEXT, time_created INTEGER, data TEXT)",
            "INSERT INTO message VALUES ('a','s',1000,'\(message("paid", cost: 0.5))')"
        ])
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: root.path)
        let reading = await OpenCodeSource(home: home).load(isUserInitiated: false)
        #expect(reading.problem == nil)
        #expect(reading.entries.map(\.model) == ["paid"])
    }

    @Test func 知らない形のDBは使っていないことにしない() async throws {
        let home = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: home) }
        try makeDatabase(home: home, ["CREATE TABLE x (y)"])
        #expect(await OpenCodeSource(home: home).load(isUserInitiated: false).problem == .unreadable)
    }
}
