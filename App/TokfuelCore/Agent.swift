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
}
