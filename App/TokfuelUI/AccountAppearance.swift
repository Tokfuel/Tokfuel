import AppKit
import SwiftUI
import TokfuelCore
import TokfuelStore

extension UsageStore {
    func color(of id: String) -> Color {
        Color(nsColor: NSColor(hex: settings.accountColors[id] ?? defaultColor(of: id)) ?? .secondaryLabelColor)
    }

    func color(of account: UsageAccount) -> Color { color(of: account.id) }

    func seriesColor(for key: String) -> Color {
        if key.hasPrefix("account:") {
            return color(of: String(key.dropFirst("account:".count)))
        }
        // オレンジと赤は上限とキャップの警告だけに残すため、モデルやプロジェクトの色分けには寒色と無彩色を使う。
        let palette = ["#3B82F6", "#8B5CF6", "#14B8A6", "#6366F1", "#808080"]
        let index = key.hasPrefix("palette:") ? (Int(key.dropFirst("palette:".count)) ?? 4) : 4
        let hex = palette[min(max(index, 0), palette.count - 1)]
        return Color(nsColor: NSColor(hex: hex) ?? .secondaryLabelColor)
    }

    private func defaultColor(of id: String) -> String {
        guard let account = detectedAccounts.first(where: { $0.id == id }) else { return "#8A8F98" }
        // 同じエージェントの 2 つ目以降まで同じ色にすると、グラフで個人用と会社用を見分けられない。
        let siblings = detectedAccounts.filter { $0.agent == account.agent }.map(\.id).sorted()
        let index = siblings.firstIndex(of: id) ?? 0
        guard index > 0 else { return account.agent.colorHex }
        let extras = ["#9C2FA8", "#2A9D8F", "#C9A227"]
        return extras[(index - 1) % extras.count]
    }
}

private extension Agent {
    /// 先に並びやすい Claude 2 つと Codex、Cursor は、P・D・T 型の見え方でも色差（ΔE00）が 15 を切らず、
    /// 明暗どちらのカード背景に対しても非テキストコントラスト比 3:1 以上を保つ組にしてある。
    var colorHex: String {
        switch self {
        case .claude: return "#D97757"
        case .codex: return "#5398E8"
        case .cursor: return "#808080"
        case .opencode: return "#C9A227"
        case .copilot: return "#BE62BB"
        case .grok: return "#8C6A4F"
        case .pi: return "#4D9F8A"
        }
    }
}

extension NSColor {
    convenience init?(hex: String) {
        guard hex.hasPrefix("#"), hex.count == 7, let value = Int(hex.dropFirst(), radix: 16) else { return nil }
        self.init(srgbRed: CGFloat(value >> 16 & 0xFF) / 255, green: CGFloat(value >> 8 & 0xFF) / 255,
                  blue: CGFloat(value & 0xFF) / 255, alpha: 1)
    }

    var hex: String? {
        guard let color = usingColorSpace(.sRGB) else { return nil }
        let parts = [color.redComponent, color.greenComponent, color.blueComponent]
            .map { Int((min(max($0, 0), 1) * 255).rounded()) }
        return String(format: "#%02X%02X%02X", parts[0], parts[1], parts[2])
    }
}

extension BudgetLevel {
    var color: Color? {
        switch self {
        case .ok: return nil
        case .warning: return .orange
        case .over: return .red
        }
    }
}
