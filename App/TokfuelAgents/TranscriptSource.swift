import Foundation
import TokfuelCore

public struct TranscriptSource: UsageSource {
    public let account: UsageAccount
    public let root: URL
    private let read: @Sendable () async -> SourceReading

    private init<Parser: TranscriptParser>(
        _ account: UsageAccount, root: URL, parser: Parser.Type, fileName: String? = nil, storage: URL?,
        accountFile: URL? = nil
    ) {
        self.account = account
        self.root = root
        let name = account.id.replacingOccurrences(of: ":", with: "-").replacingOccurrences(of: "/", with: "-")
        let archive = TranscriptArchive<Parser>(
            storeURL: storage?.appendingPathComponent("\(name).json"), fileName: fileName)
        read = {
            var reading = await archive.read(under: root)
            guard let accountFile else { return reading }
            let account = ClaudeAccountFile.reading(at: accountFile)
            (reading.limits, reading.plan) = (account.limits, account.plan)
            (reading.billing, reading.rates) = (account.billing, account.rates)
            return reading
        }
    }

    /// `storage` を渡さなければ何も保存しない（テストと撮影用）。
    public static func claude(directory: URL, account: UsageAccount = UsageAccount(agent: .claude),
                              storage: URL?) -> TranscriptSource {
        TranscriptSource(account, root: directory.appendingPathComponent("projects"),
                         parser: ClaudeParser.self, storage: storage,
                         accountFile: ClaudeAccountFile.url(forConfigDirectory: directory))
    }

    public static func codex(directory: URL, account: UsageAccount = UsageAccount(agent: .codex),
                             storage: URL?) -> TranscriptSource {
        TranscriptSource(account, root: directory.appendingPathComponent("sessions"),
                         parser: CodexParser.self, storage: storage)
    }

    public static func copilot(home: URL, storage: URL?) -> TranscriptSource {
        TranscriptSource(UsageAccount(agent: .copilot), root: home.appendingPathComponent(".copilot/session-state"),
                         parser: CopilotParser.self, fileName: "events.jsonl", storage: storage)
    }

    public static func grok(home: URL, storage: URL?) -> TranscriptSource {
        TranscriptSource(UsageAccount(agent: .grok), root: home.appendingPathComponent(".grok/sessions"),
                         parser: GrokParser.self, fileName: "updates.jsonl", storage: storage)
    }

    public static func pi(home: URL, storage: URL?) -> TranscriptSource {
        TranscriptSource(UsageAccount(agent: .pi), root: home.appendingPathComponent(".pi/agent/sessions"),
                         parser: PiParser.self, storage: storage)
    }

    public var isAvailable: Bool { FileManager.default.fileExists(atPath: root.path) }
    public var location: String? { (root.deletingLastPathComponent().path as NSString).abbreviatingWithTildeInPath }
    public var watchedPaths: [String] { [root.path] }

    public func load(isUserInitiated: Bool) async -> SourceReading { await read() }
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
