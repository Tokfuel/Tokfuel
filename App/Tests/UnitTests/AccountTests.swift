import Foundation
import Testing
@testable import TokfuelAgents
@testable import TokfuelCore
@testable import TokfuelCursor

private func withHome(_ body: (URL) async throws -> Void) async throws {
    let home = FileManager.default.temporaryDirectory.appendingPathComponent("tokfuel-home-\(UUID())")
    try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: home) }
    try await body(home)
}

private func makeFolder(_ path: String, in home: URL) throws -> URL {
    let url = home.appendingPathComponent(path)
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}

struct AccountFolderTests {
    @Test func 並んだ設定フォルダを別のアカウントとして見つける() async throws {
        try await withHome { home in
            for path in [".claude/projects", ".claude-enterprise/projects", ".codex-work/sessions",
                         // 履歴の無いフォルダは、バックアップや別の道具のものかもしれない。
                         ".claude-backup", ".claude-mem/logs"] { _ = try makeFolder(path, in: home) }
            let folders = AccountFolder.discover(home: home)
            #expect(folders.map(\.account.id) == ["claude", "claude:enterprise", "codex", "codex:work"])
            #expect(folders.map(\.account.defaultName) == ["Claude", "Claude Enterprise", "Codex", "Codex Work"])
        }
    }

    @Test func 足したフォルダは重ねず名前がぶつかれば分ける() async throws {
        try await withHome { home in
            _ = try makeFolder(".claude-work/projects", in: home)
            let folders = AccountFolder.discover(home: home, extra: [
                home.appendingPathComponent(".claude").path: .claude, "/clients/a/work": .claude, "/x/team": .codex
            ])
            #expect(folders.map(\.account.id) == ["claude", "claude:work", "codex", "claude:a-work", "codex:team"])
        }
    }
}

struct LimitReadingTests {
    private let account = """
    "oauthAccount":{"accountUuid":"u","organizationType":"claude_enterprise","emailAddress":"secret@example.com"}
    """

    @Test func Claudeの残りと契約と単価を読む() async throws {
        try await withHome { home in
            let folder = try makeFolder(".claude", in: home)
            _ = try makeFolder(".claude/projects", in: home)
            try Data("""
            {\(account),"cachedUsageUtilization":{"accountUuid":"u","fetchedAtMs":1783684800000,"utilization":{
            "limits":[
            {"kind":"session","group":"session","percent":53,"resets_at":"2026-07-10T16:00:00+00:00","scope":null},
            {"kind":"weekly_scoped","group":"weekly","percent":11,"percent_precise":11.4,
             "resets_at":"2026-07-14T15:00:00.123456+00:00","scope":{"model":{"display_name":"Opus"}}}],
            "spend":{"enabled":true,"limit":{"amount_minor":100},"percent":40}}},
            "additionalModelCostsCache":{"claude-new-9-20270101":{"inputTokens":4,"outputTokens":20,
            "promptCacheWriteTokens":5,"promptCacheReadTokens":0.4}}}
            """.utf8).write(to: home.appendingPathComponent(".claude.json"))
            let reading = await TranscriptSource.claude(directory: folder, storage: nil).load(isUserInitiated: false)
            let windows = try #require(reading.limits?.windows)
            #expect(windows.map(\.label) == ["5時間", "週（Opus）", "利用額"])
            #expect(windows.map(\.usedPercent) == [53, 11.4, 40])
            #expect(windows[0].resetsAt == Date(timeIntervalSince1970: 1_783_699_200))
            #expect(windows[1].resetsAt != nil)
            #expect(reading.limits?.checkedAt == Date(timeIntervalSince1970: 1_783_684_800))
            #expect(reading.plan == "Enterprise")
            #expect(reading.rates["claude-new-9"]?.longCacheWrite == 8)
            #expect(reading.billing == .subscription)
        }
    }

    @Test func 前にサインインしていた人の残りは使わない() async throws {
        try await withHome { home in
            let folder = try makeFolder(".claude-work", in: home)
            try Data("""
            {\(account),"cachedUsageUtilization":{"accountUuid":"other","fetchedAtMs":1,"utilization":{"limits":[
            {"kind":"session","group":"session","percent":53}]}}}
            """.utf8).write(to: folder.appendingPathComponent(".claude.json"))
            let reading = await TranscriptSource.claude(directory: folder, storage: nil).load(isUserInitiated: false)
            #expect(reading.limits == nil)
            #expect(reading.plan == "Enterprise")
            // 時間の枠が無い Enterprise は、使ったぶんだけ払う契約。
            #expect(reading.billing == .metered)
        }
    }

    @Test func Codexは最後に書かれた契約全体の残りを使う() async throws {
        try await withHome { home in
            func line(_ hour: Int, _ limits: String) -> String {
                """
                {"type":"event_msg","timestamp":"2026-07-10T\(hour):00:00.000Z","payload":{"type":"token_count",\
                "info":null,"rate_limits":\(limits)}}

                """
            }
            let sessions = try makeFolder(".codex/sessions", in: home)
            try Data((line(12, #"{"limit_id":"codex","plan_type":"plus","primary":{"used_percent":20,"window_minutes":300,"resets_at":1783699200},"secondary":{"used_percent":5,"window_minutes":10080}}"#)
                + line(13, "null")
                + line(14, #"{"limit_id":"codex_other","primary":{"used_percent":99,"window_minutes":300}}"#)).utf8)
                .write(to: sessions.appendingPathComponent("new.jsonl"))
            try Data(line(10, #"{"primary":{"used_percent":70,"window_minutes":300}}"#).utf8)
                .write(to: sessions.appendingPathComponent("old.jsonl"))
            let reading = await TranscriptSource.codex(directory: home.appendingPathComponent(".codex"), storage: nil)
                .load(isUserInitiated: false)
            #expect(reading.limits?.windows.map(\.label) == ["5時間", "週"])
            #expect(reading.limits?.windows.map(\.usedPercent) == [20, 5])
            #expect(reading.plan == "Plus")
            #expect(reading.billing == .subscription)
        }
    }

    @Test func Cursorは契約の利用枠を読み何も送らない() async {
        let limits = await CursorDashboardService.fetchLimits(dbPath: "", accessToken: "t") { request in
            #expect(request.httpBody == Data("{}".utf8))
            let body = #"{"billingCycleStart":"1782864000000","billingCycleEnd":"1785542400000","planUsage":{"totalPercentUsed":41.5,"apiPercentUsed":12}}"#
            return (Data(body.utf8), HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil,
                                                    headerFields: nil)!)
        }
        #expect(limits?.windows.map(\.label) == ["月", "月（API）"])
        #expect(limits?.windows.first?.usedPercent == 41.5)
        #expect(limits?.windows.first?.duration == 2_678_400.0)
    }

    @Test func Cursorの応答が想定と違えば残りは出さない() {
        #expect(CursorDashboardService.parseLimits(Data("{}".utf8), now: Date()) == nil)
    }
}
