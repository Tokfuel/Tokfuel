import Foundation
import Testing
@testable import TokfuelCore
@testable import TokfuelSettings
@testable import TokfuelClaude
@testable import TokfuelCursor
@testable import TokfuelCodex
@testable import TokfuelBudget
@testable import TokfuelAnalytics
@testable import TokfuelStore
@testable import TokfuelUI
@testable import Tokfuel

struct RetokServiceTests {
    private func localesDir() throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("tokfuel-locales-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try #"{"no_transcripts": "対象期間にトランスクリプトが見つかりませんでした。"}"#
            .write(to: dir.appendingPathComponent("ja.json"), atomically: true, encoding: .utf8)
        return dir
    }

    @Test func ロケール済みの0件メッセージは空として扱う() throws {
        let dir = try localesDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        #expect(RetokService.isNoTranscriptsMessage(
            "対象期間にトランスクリプトが見つかりませんでした。\n", localesDir: dir))
    }

    @Test func 英語の既定メッセージはロケールが読めなくても空として扱う() {
        #expect(RetokService.isNoTranscriptsMessage(
            "No transcripts found in the selected period.", localesDir: nil))
    }

    @Test func 本当の失敗は空として扱わない() throws {
        let dir = try localesDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        #expect(!RetokService.isNoTranscriptsMessage("Traceback (most recent call last):", localesDir: dir))
        #expect(!RetokService.isNoTranscriptsMessage("", localesDir: dir))
    }

    @Test func 集計は当日の0時から始める() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("tokfuel-retok-\(UUID())")
        let project = root.appendingPathComponent("p")
        try FileManager.default.createDirectory(at: project, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let start = RetokService.windowStart(days: 1)
        let lines = [("old", start.addingTimeInterval(-1)), ("new", start.addingTimeInterval(1))].map { id, date in
            """
            {"type":"assistant","sessionId":"s","timestamp":"\(date.ISO8601Format())","message":{"id":"\(id)",\
            "model":"claude-sonnet-4-5","usage":{"input_tokens":1000,"output_tokens":100}}}
            """
        }
        try lines.joined(separator: "\n")
            .write(to: project.appendingPathComponent("s.jsonl"), atomically: true, encoding: .utf8)

        let report = try await RetokService.run(days: 1, lang: "en", projectsDir: root, provider: "claude")
        #expect(report.perModel.values.reduce(0) { $0 + $1.requests } == 1)
        #expect(report.totals.cost > 0)
        #expect(report.daily.count == 1)
    }

    @Test func 空レポートは全てゼロで期間を保つ() {
        let report = RetokReport.empty(periodDays: 30)
        #expect(report.periodDays == 30)
        #expect(report.totals.cost == 0)
        #expect(report.daily.isEmpty && report.perModel.isEmpty && report.topSessions.isEmpty)
    }
}
