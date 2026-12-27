import SwiftUI
import TokfuelCore
import TokfuelStore

struct ComparisonText: View {
    let comparison: UsageStore.Comparison

    var body: some View {
        Text(Self.text(comparison)).monospacedDigit()
    }

    nonisolated static func text(_ comparison: UsageStore.Comparison) -> String {
        if comparison.isSimilar { return "\(comparison.baseline)と同じくらい" }
        let amount = Money.format(abs(comparison.difference))
        return "\(comparison.baseline)より \(amount) \(comparison.difference > 0 ? "多い" : "少ない")"
    }
}
