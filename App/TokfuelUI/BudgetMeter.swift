import SwiftUI
import TokfuelCore
import TokfuelStore

extension BudgetLevel {
    /// オレンジと赤は予算の警告だけに使う。ほかの意味に流用すると、見た瞬間に分からなくなる。
    var tint: Color {
        switch self {
        case .ok: return .accentColor
        case .warning: return .orange
        case .over: return .red
        }
    }
}

struct BudgetMeter: View {
    let status: BudgetStatus

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 4) {
                Text(status.title).foregroundStyle(.secondary)
                Spacer()
                // 色だけに頼らず、記号でも状態を伝える。
                if status.level != .ok {
                    Image(systemName: status.level == .over
                          ? "exclamationmark.octagon.fill" : "exclamationmark.triangle.fill")
                        .foregroundStyle(status.level.tint)
                        .accessibilityHidden(true)
                }
                Text(status.summary).monospacedDigit()
            }
            .font(.callout)
            ProgressView(value: status.usedFraction)
                .tint(status.level.tint)
                .accessibilityHidden(true)
        }
        .accessibilityElement(children: .combine)
    }
}
