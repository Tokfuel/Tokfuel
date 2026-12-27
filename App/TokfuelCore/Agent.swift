import Foundation

/// `rawValue` は設定と保存済み履歴のキーを兼ねるので変えない。
public enum Agent: String, CaseIterable, Identifiable, Sendable, Codable {
    case claude, codex, cursor, opencode, copilot, grok, pi

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .claude: return "Claude Code"
        case .codex: return "Codex"
        case .cursor: return "Cursor"
        case .opencode: return "OpenCode"
        case .copilot: return "GitHub Copilot"
        case .grok: return "Grok Build"
        case .pi: return "Pi"
        }
    }

    /// メニューバーや一覧で使う短い名前。
    public var shortName: String {
        switch self {
        case .claude: return "Claude"
        case .copilot: return "Copilot"
        case .grok: return "Grok"
        default: return displayName
        }
    }

    /// 各社のロゴは使わず、見分けるための印だけを持つ。
    public var symbolName: String {
        switch self {
        case .claude: return "asterisk"
        case .codex: return "terminal.fill"
        case .cursor: return "cursorarrow"
        case .opencode: return "curlybraces"
        case .copilot: return "person.2.fill"
        case .grok: return "bolt.fill"
        case .pi: return "function"
        }
    }
}
