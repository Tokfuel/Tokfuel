import Foundation

/// 並びはそのまま登録画面と設定の表示順になる。`rawValue` は `CostDriver.id` と保存キーを兼ねるので変えない。
public enum UsageProvider: String, CaseIterable, Identifiable, Sendable, Hashable {
    case claude, codex, cursor, opencode, copilot, grok, pi

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .claude: return "Claude"
        case .codex: return "Codex"
        case .cursor: return "Cursor"
        case .opencode: return "OpenCode"
        case .copilot: return "GitHub Copilot"
        case .grok: return "Grok Build"
        case .pi: return "Pi"
        }
    }

    public var readsDescription: String {
        switch self {
        case .claude: return "セッション履歴（~/.claude/projects）"
        case .codex: return "セッション履歴（~/.codex/sessions）"
        case .cursor: return "Cursor のサインイン情報で使用量 API を照会"
        case .opencode: return "使用量データベース（~/.local/share/opencode）"
        case .copilot: return "セッション履歴（~/.copilot）・トークン数のみ"
        case .grok: return "セッション履歴（~/.grok/sessions）"
        case .pi: return "セッション履歴（~/.pi/agent/sessions）"
        }
    }

    /// 登録画面ができる前から集計していたソース。既存ユーザーの合計を更新だけで変えないための既定値。
    public static let legacyDefaults: Set<UsageProvider> = [.claude, .codex, .cursor]
}

public enum ProviderRegistration: String, Sendable {
    /// 新規インストール。答えるまで何も読まない。
    case pending
    /// 登録画面ができる前からの利用者。集計は続けたまま、選択を一度だけ確認する。
    case review
    case done
}
