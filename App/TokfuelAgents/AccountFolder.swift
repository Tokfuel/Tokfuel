import Foundation
import TokfuelCore

/// エージェントの設定フォルダ。`CLAUDE_CONFIG_DIR` や `CODEX_HOME` で分けた個人用と会社用を、別のアカウントとして扱う。
public struct AccountFolder: Hashable, Sendable {
    public let account: UsageAccount
    public let url: URL

    /// 分けられるのは、フォルダごと切り替える仕組みを持つこの 2 つだけ。
    public static let supportedAgents: [Agent] = [.claude, .codex]

    /// `~/.claude` と並ぶ `~/.claude-enterprise` のようなフォルダは、登録しなくても見つける。
    /// `extra` はそれ以外の場所にあるものを、設定で足したぶん。
    public static func discover(home: URL, extra: [String: Agent] = [:]) -> [AccountFolder] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: home.path))?.sorted() ?? []
        var folders: [AccountFolder] = []
        for agent in supportedAgents {
            let base = ".\(agent.rawValue)"
            // まだ使っていなくても見張れるよう、既定の場所だけは無くても返す。
            folders.append(AccountFolder(account: UsageAccount(agent: agent), url: home.appendingPathComponent(base)))
            for name in names where name.hasPrefix(base + "-") || name.hasPrefix(base + "_") {
                let url = home.appendingPathComponent(name)
                guard holdsHistory(url, of: agent) else { continue }
                folders.append(AccountFolder(
                    account: UsageAccount(agent: agent, suffix: String(name.dropFirst(base.count + 1))), url: url))
            }
        }
        for (path, agent) in extra.sorted(by: { $0.key < $1.key }) {
            let url = URL(fileURLWithPath: path).standardizedFileURL
            guard !folders.contains(where: { $0.url.standardizedFileURL.path == url.path }) else { continue }
            var name = url.lastPathComponent
            while name.hasPrefix(".") { name.removeFirst() }
            var account = UsageAccount(agent: agent, suffix: name)
            if folders.contains(where: { $0.account.id == account.id }) {
                account = UsageAccount(agent: agent, suffix: "\(url.deletingLastPathComponent().lastPathComponent)-\(name)")
            }
            guard !folders.contains(where: { $0.account.id == account.id }) else { continue }
            folders.append(AccountFolder(account: account, url: url))
        }
        return folders
    }

    public static func holdsHistory(_ url: URL, of agent: Agent) -> Bool {
        FileManager.default.fileExists(
            atPath: url.appendingPathComponent(agent == .claude ? "projects" : "sessions").path)
    }

    public func source(storage: URL?) -> any UsageSource {
        account.agent == .claude
            ? TranscriptSource.claude(directory: url, account: account, storage: storage)
            : TranscriptSource.codex(directory: url, account: account, storage: storage)
    }
}
