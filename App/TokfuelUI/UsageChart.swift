import Charts
import SwiftUI
import TokfuelCore
import TokfuelStore

struct UsageChart: View {
    @ObservedObject var store: UsageStore
    @Binding var hovered: Int?

    private struct Bar: Identifiable {
        let id: String
        let account: String
        let accountName: String
        let index: Int
        let value: Double
        let from: Double
        let to: Double
    }

    private var plotData: (bars: [Bar], peak: Double) {
        let names = Dictionary(store.detectedAccounts.map { ($0.id, store.settings.name(of: $0)) },
                               uniquingKeysWith: { $1 })
        var tops = Array(repeating: 0.0, count: store.steps.count)
        let bars: [Bar] = store.series.flatMap { series -> [Bar] in
            let accountName = names[series.id] ?? series.account.defaultName
            return series.values.indices.compactMap { index -> Bar? in
                let value = series.values[index]
                guard value > 0 else { return nil }
                defer { tops[index] += value }
                return Bar(id: "\(series.id)|\(index)", account: series.id, accountName: accountName,
                           index: index, value: value, from: tops[index], to: tops[index] + value)
            }
        }
        return (bars, tops.max() ?? 0)
    }

    private func format(_ value: Double) -> String {
        store.metric == .cost ? Money.format(value) : TokenUsage.format(Int(value.rounded()))
    }

    var body: some View {
        let steps = store.steps
        let (bars, peak) = plotData
        let ticks = Self.tickIndices(count: steps.count, range: store.range)
        VStack(spacing: 4) {
            Chart {
                if peak > 0 {
                    RuleMark(y: .value("最大", peak))
                        .foregroundStyle(.quaternary)
                        .lineStyle(StrokeStyle(lineWidth: 0.75, dash: [3, 3]))
                        .annotation(position: .top, alignment: .trailing, spacing: 2) {
                            Text(format(peak))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                        }
                        .accessibilityHidden(true)
                }
                if let hovered, steps.indices.contains(hovered) {
                    RuleMark(x: .value("日時", Double(hovered)))
                        .foregroundStyle(.secondary.opacity(0.4))
                        .lineStyle(StrokeStyle(lineWidth: 1))
                        .accessibilityHidden(true)
                }
                ForEach(bars) { bar in
                    // 棒の幅を間隔に合わせて変えたいので、BarMark ではなく四角形で積む。
                    RectangleMark(
                        xStart: .value("日時", Double(bar.index) - 0.36), xEnd: .value("日時", Double(bar.index) + 0.36),
                        yStart: .value("利用", bar.from), yEnd: .value("利用", bar.to))
                        .foregroundStyle(store.color(of: bar.account))
                        .opacity(hovered == nil || hovered == bar.index ? 1 : 0.38)
                        .cornerRadius(steps.count > 40 ? 1 : 2)
                        .accessibilityLabel("\(Self.detail(steps[bar.index], range: store.range))、\(bar.accountName)")
                        .accessibilityValue(format(bar.value))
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
            .frame(height: 134)
            .accessibilityLabel("\(store.range.label)の\(store.metric.label)推移グラフ")
            .accessibilityValue(hovered.flatMap { steps.indices.contains($0) ? $0 : nil }.map { index in
                "\(Self.detail(steps[index], range: store.range))、\(UsageText.amount(store.total(at: index), store.metric))"
            } ?? (peak > 0 ? "最大 \(format(peak))" : ""))
            .accessibilityAdjustableAction { direction in
                guard !steps.isEmpty else { return }
                switch direction {
                case .increment:
                    hovered = min((hovered ?? -1) + 1, steps.count - 1)
                case .decrement:
                    hovered = max((hovered ?? steps.count) - 1, 0)
                @unknown default:
                    break
                }
            }
            GeometryReader { geometry in
                let width = geometry.size.width
                let count = max(steps.count, 1)
                ZStack(alignment: .leading) {
                    ForEach(ticks, id: \.self) { index in
                        if index == 0 {
                            Text(Self.label(steps[index], range: store.range))
                                .frame(maxWidth: .infinity, alignment: .leading)
                        } else if index == steps.count - 1 {
                            Text(Self.label(steps[index], range: store.range))
                                .frame(maxWidth: .infinity, alignment: .trailing)
                        } else {
                            Text(Self.label(steps[index], range: store.range))
                                .position(x: (CGFloat(index) + 0.5) / CGFloat(count) * width, y: 7)
                        }
                    }
                }
            }
            .frame(height: 14)
            .font(.caption)
            .foregroundStyle(.secondary)
            .monospacedDigit()
            .accessibilityHidden(true)
        }
    }

    static func tickIndices(count: Int, range: UsageRange) -> [Int] {
        guard count > 1 else { return count == 1 ? [0] : [] }
        let candidates: [Int]
        switch range {
        case .day: candidates = [0, 6, 12, 18, count - 1]
        case .week: candidates = [0, 2, 4, count - 1]
        case .month: candidates = [0, 9, 19, count - 1]
        case .quarter: candidates = [0, 29, 59, count - 1]
        }
        return Array(Set(candidates.filter { $0 >= 0 && $0 < count })).sorted()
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
