import Charts
import SwiftUI
import TokfuelCore
import TokfuelStore

/// 期間の両端だけを書いた棒グラフ。1 本ずつの日時と値は、指したときに上の行へ出す。
struct UsageChart: View {
    @ObservedObject var store: UsageStore
    @Binding var hovered: Int?

    private struct Bar: Identifiable {
        let id: String
        let account: String
        let index: Int
        let from: Double
        let to: Double
    }

    private var bars: [Bar] {
        var tops = Array(repeating: 0.0, count: store.steps.count)
        return store.series.flatMap { series in
            series.values.indices.compactMap { index in
                let value = series.values[index]
                guard value > 0 else { return nil }
                defer { tops[index] += value }
                return Bar(id: "\(series.id)|\(index)", account: series.id, index: index,
                           from: tops[index], to: tops[index] + value)
            }
        }
    }

    var body: some View {
        let steps = store.steps
        VStack(spacing: 4) {
            Chart {
                ForEach(bars) { bar in
                    // 棒の幅を間隔に合わせて変えたいので、BarMark ではなく四角形で積む。
                    RectangleMark(
                        xStart: .value("日時", Double(bar.index) - 0.36), xEnd: .value("日時", Double(bar.index) + 0.36),
                        yStart: .value("利用", bar.from), yEnd: .value("利用", bar.to))
                        .foregroundStyle(store.color(of: bar.account))
                        .opacity(hovered == nil || hovered == bar.index ? 1 : 0.4)
                        .cornerRadius(steps.count > 40 ? 1 : 2)
                }
            }
            .chartXScale(domain: -0.5...(Double(steps.count) - 0.5))
            .chartXAxis(.hidden)
            .chartYAxis(.hidden)
            .chartLegend(.hidden)
            .chartOverlay { proxy in
                GeometryReader { geometry in
                    Rectangle().fill(.clear).contentShape(.rect)
                        .onContinuousHover { phase in
                            guard case .active(let point) = phase, let plot = proxy.plotFrame,
                                  let value: Double = proxy.value(atX: point.x - geometry[plot].minX)
                            else { hovered = nil; return }
                            let index = Int(value.rounded())
                            hovered = steps.indices.contains(index) ? index : nil
                        }
                }
            }
            .frame(height: 130)
            .accessibilityLabel("\(store.metric.label)の推移")
            HStack {
                Text(steps.first.map { Self.label($0, range: store.range) } ?? "")
                Spacer()
                Text(steps.last.map { Self.label($0, range: store.range) } ?? "")
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
    }

    static func label(_ date: Date, range: UsageRange) -> String {
        let style = Date.FormatStyle(locale: Locale(identifier: "ja_JP"))
        return range == .day ? "\(Calendar.current.component(.hour, from: date))時"
            : date.formatted(style.month().day())
    }

    static func detail(_ date: Date, range: UsageRange) -> String {
        let style = Date.FormatStyle(locale: Locale(identifier: "ja_JP")).month().day()
        guard range == .day else { return date.formatted(style.weekday()) }
        return "\(date.formatted(style)) \(label(date, range: .day))台"
    }
}
