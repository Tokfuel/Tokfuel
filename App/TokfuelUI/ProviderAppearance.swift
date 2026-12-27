import SwiftUI
import TokfuelCore

/// 配色は T3 Code（MIT, © T3 Tools Inc.）の使用量画面に合わせる。
extension UsageProvider {
    public var color: Color {
        switch self {
        case .claude: return Color(red: 0xD9 / 255, green: 0x77 / 255, blue: 0x57 / 255)
        case .codex: return .primary
        case .cursor: return Color(red: 0x8B / 255, green: 0x8B / 255, blue: 0x8B / 255)
        case .opencode: return Color(red: 0x5B / 255, green: 0x9B / 255, blue: 0xBD / 255)
        case .copilot: return Color(red: 0xBE / 255, green: 0x62 / 255, blue: 0xBB / 255)
        case .grok: return .primary.opacity(0.72)
        case .pi: return Color(red: 0x4D / 255, green: 0x9F / 255, blue: 0x8A / 255)
        }
    }
}

struct ProviderDot: View {
    let provider: UsageProvider

    var body: some View {
        Circle()
            .fill(provider.color)
            .frame(width: 8, height: 8)
            .accessibilityHidden(true)
    }
}

struct SectionTitle: View {
    let text: String

    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text)
            .font(.system(size: 13, weight: .medium))
            .accessibilityAddTraits(.isHeader)
    }
}
