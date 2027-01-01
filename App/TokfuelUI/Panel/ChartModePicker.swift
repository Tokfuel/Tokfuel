import SwiftUI
import TokfuelCore
import TokfuelStore

struct ChartModePicker: View {
    @Binding var selection: UsageChartMode

    var body: some View {
        HStack(spacing: 2) {
            ForEach(UsageChartMode.allCases) { mode in
                let isSelected = selection == mode
                Button {
                    selection = mode
                } label: {
                    Text(mode.label)
                        .font(.caption2.weight(isSelected ? .semibold : .regular))
                        .foregroundStyle(isSelected ? .primary : .secondary)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(
                            isSelected ? Color.primary.opacity(0.1) : Color.clear,
                            in: .capsule
                        )
                        .contentShape(.capsule)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("グラフ表示: \(mode.label)")
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("グラフの種類")
    }
}
