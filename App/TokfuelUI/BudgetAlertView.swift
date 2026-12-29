import SwiftUI
import TokfuelBudget
import TokfuelCore
import TokfuelStore

public struct BudgetAlertView: View {
    public let status: CapStatus
    public var onClose: () -> Void = {}
    public var onOpenSettings: () -> Void = {}

    private var accent: Color { status.level.color ?? .accentColor }

    public var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: status.level == .over
                      ? "exclamationmark.octagon.fill" : "exclamationmark.triangle.fill")
                    .font(.system(size: 30))
                    .foregroundStyle(accent)
                    .accessibilityHidden(true)
                Text(BudgetMonitor.headline(for: status))
                    .font(.headline)
                    .fixedSize(horizontal: false, vertical: true)
            }
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline) {
                    Text(status.usedText)
                        .font(.system(size: 26, weight: .semibold))
                    Text("/ \(status.limitText)")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text(UsageText.percent(status.fraction))
                        .font(.callout.weight(.medium))
                }
                .monospacedDigit()
                LimitMeter(fraction: status.fraction, level: status.level)
                    .accessibilityHidden(true)
            }
            HStack {
                Spacer()
                Button("キャップの設定を開く", action: onOpenSettings)
                Button("閉じる", action: onClose)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 380)
    }
}
