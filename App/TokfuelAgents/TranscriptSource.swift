import Foundation
import TokfuelCore

public struct TranscriptSource: UsageSource {
    public let agent: Agent
    public let root: URL
    private let readEntries: @Sendable () async -> [UsageEntry]

    private init<Parser: TranscriptParser>(
        _ agent: Agent, root: URL, parser: Parser.Type, fileName: String? = nil, storage: URL?
    ) {
        self.agent = agent
        self.root = root
        let archive = TranscriptArchive<Parser>(
            storeURL: storage?.appendingPathComponent("\(agent.rawValue).json"), fileName: fileName)
        readEntries = { await archive.entries(under: root) }
    }

    /// `storage` を渡さなければ何も保存しない（テストと撮影用）。
    public static func claude(directory: URL, storage: URL?) -> TranscriptSource {
        TranscriptSource(.claude, root: directory.appendingPathComponent("projects"),
                         parser: ClaudeParser.self, storage: storage)
    }

    public static func codex(home: URL, storage: URL?) -> TranscriptSource {
        TranscriptSource(.codex, root: home.appendingPathComponent(".codex/sessions"),
                         parser: CodexParser.self, storage: storage)
    }

    public static func copilot(home: URL, storage: URL?) -> TranscriptSource {
        TranscriptSource(.copilot, root: home.appendingPathComponent(".copilot/session-state"),
                         parser: CopilotParser.self, fileName: "events.jsonl", storage: storage)
    }

    public static func grok(home: URL, storage: URL?) -> TranscriptSource {
        TranscriptSource(.grok, root: home.appendingPathComponent(".grok/sessions"),
                         parser: GrokParser.self, fileName: "updates.jsonl", storage: storage)
    }

    public static func pi(home: URL, storage: URL?) -> TranscriptSource {
        TranscriptSource(.pi, root: home.appendingPathComponent(".pi/agent/sessions"),
                         parser: PiParser.self, storage: storage)
    }

    public var isAvailable: Bool { FileManager.default.fileExists(atPath: root.path) }
    public var watchedPaths: [String] { [root.path] }

    public func load(isUserInitiated: Bool) async -> SourceReading {
        SourceReading(entries: await readEntries())
    }
}

public enum UsageHistoryStorage {
    public static var directory: URL {
        AppSupport.directory.appendingPathComponent("history", isDirectory: true)
    }

    public static func deleteAll() throws {
        guard FileManager.default.fileExists(atPath: directory.path) else { return }
        try FileManager.default.removeItem(at: directory)
    }
}
