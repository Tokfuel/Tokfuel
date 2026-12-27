import Charts
import SwiftUI
import TokfuelCore
import TokfuelStore

enum ChartHover: Equatable {
    case step(Int)
    case cell(day: Int, hour: Int)
}

struct UsageChart: View {
    @ObservedObject var store: UsageStore
    @Binding var hover: ChartHover?

    static let weekdayLabels = ["月", "火", "水", "木", "金", "土", "日"]

    private struct Segment: Identifiable {
        let id: String
        let label: String
        let colorKey: String
        let index: Int
        let value: Double
        let from: Double
        let to: Double
    }

    private var hoveredStep: Int? {
        if case .step(let index) = hover, store.steps.indices.contains(index) { return index }
        return nil
    }

    private var barPlot: (segments: [Segment], peak: Double) {
        let stepCount = store.steps.count
        var tops = Array(repeating: 0.0, count: stepCount)
        let segments: [Segment] = store.chartSeries.flatMap { series -> [Segment] in
            series.values.indices.compactMap { index -> Segment? in
                guard index < stepCount else { return nil }
                let value = series.values[index]
                guard value > 0 else { return nil }
                defer { tops[index] += value }
                return Segment(id: "\(series.id)|\(index)", label: series.label, colorKey: series.colorKey,
                               index: index, value: value, from: tops[index], to: tops[index] + value)
            }
        }
        return (segments, tops.max() ?? 0)
    }

    private var cumulativePlot: (segments: [Segment], totals: [Double], finalTotal: Double) {
        let stepCount = store.steps.count
        var tops = Array(repeating: 0.0, count: stepCount)
        let segments: [Segment] = store.chartSeries.flatMap { series -> [Segment] in
            let cumulative = series.cumulativeValues
            return cumulative.indices.compactMap { index -> Segment? in
                guard index < stepCount else { return nil }
                let value = cumulative[index]
                defer { tops[index] += value }
                return Segment(id: "\(series.id)|\(index)", label: series.label, colorKey: series.colorKey,
                               index: index, value: value, from: tops[index], to: tops[index] + value)
            }
        }
        return (segments, tops, tops.last ?? 0)
    }

    private func format(_ value: Double) -> String {
        store.metric == .cost ? Money.format(value) : TokenUsage.format(Int(value.rounded()))
    }

    var body: some View {
        switch store.chartMode {
        case .bars:
            barsView
        case .cumulative:
            cumulativeView
        case .heatmap:
            heatmapView
        }
    }

    private var barsView: some View {
        let steps = store.steps
        let (segments, peak) = barPlot
        let activeStep = hoveredStep
        return VStack(spacing: 4) {
            Chart {
                if peak > 0 {
                    RuleMark(y: .value("最大", peak))
                        .foregroundStyle(.quaternary)
                        .lineStyle(StrokeStyle(lineWidth: 0.75, dash: [3, 3]))
                        .annotation(position: .top, alignment: .trailing, spacing: 2) {
                            Text(format(peak))
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                        }
                        .accessibilityHidden(true)
                }
                if let activeStep {
                    RuleMark(x: .value("日時", Double(activeStep)))
                        .foregroundStyle(.secondary.opacity(0.35))
                        .lineStyle(StrokeStyle(lineWidth: 1))
                        .accessibilityHidden(true)
                }
                ForEach(segments) { bar in
                    // 棒の幅を刻み数に合わせて保ちたいので、BarMark ではなく四角形で積む。
                    RectangleMark(
                        xStart: .value("日時", Double(bar.index) - 0.28), xEnd: .value("日時", Double(bar.index) + 0.28),
                        yStart: .value("利用", bar.from), yEnd: .value("利用", bar.to))
                        .foregroundStyle(store.seriesColor(for: bar.colorKey))
                        .opacity(activeStep == nil || activeStep == bar.index ? 1 : 0.35)
                        .cornerRadius(steps.count > 40 ? 1 : 2)
                        .accessibilityLabel("\(Self.detail(steps[bar.index], range: store.range))、\(bar.label)")
                        .accessibilityValue(format(bar.value))
                }
            }
            .chartXScale(domain: -0.5...(Double(max(steps.count, 1)) - 0.5))
            .chartXAxis(.hidden)
            .chartYAxis(.hidden)
            .chartLegend(.hidden)
            .chartOverlay { proxy in stepHoverOverlay(proxy: proxy, count: steps.count) }
            .frame(height: 124)
            .accessibilityLabel("\(store.range.label)の\(store.metric.label)推移グラフ")
            .accessibilityValue(activeStep.map {
                "\(Self.detail(steps[$0], range: store.range))、\(UsageText.amount(store.total(at: $0), store.metric))"
            } ?? (peak > 0 ? "最大 \(format(peak))" : ""))
            .accessibilityAdjustableAction { stepAdjust($0, count: steps.count) }
            axisLabels(steps: steps)
        }
    }

    private var cumulativeView: some View {
        let steps = store.steps
        let (segments, totals, finalTotal) = cumulativePlot
        let activeStep = hoveredStep
        return VStack(spacing: 4) {
            Chart {
                ForEach(segments) { point in
                    AreaMark(
                        x: .value("日時", Double(point.index)),
                        yStart: .value("利用", point.from),
                        yEnd: .value("利用", point.to),
                        series: .value("区分", point.colorKey)
                    )
                    .foregroundStyle(store.seriesColor(for: point.colorKey).opacity(0.55))
                    .accessibilityHidden(true)
                }
                ForEach(Array(totals.enumerated()), id: \.offset) { index, totalValue in
                    LineMark(x: .value("日時", Double(index)), y: .value("合計", totalValue))
                        .foregroundStyle(Color.primary.opacity(0.75))
                        .lineStyle(StrokeStyle(lineWidth: 1.5))
                        .accessibilityLabel(Self.detail(steps[index], range: store.range))
                        .accessibilityValue("累積 \(format(totalValue))")
                }
                if let activeStep, totals.indices.contains(activeStep) {
                    RuleMark(x: .value("日時", Double(activeStep)))
                        .foregroundStyle(.secondary.opacity(0.4))
                        .lineStyle(StrokeStyle(lineWidth: 1))
                        .accessibilityHidden(true)
                    PointMark(x: .value("日時", Double(activeStep)), y: .value("合計", totals[activeStep]))
                        .foregroundStyle(.primary)
                        .symbolSize(36)
                        .accessibilityHidden(true)
                }
            }
            .chartXScale(domain: 0...Double(max(steps.count - 1, 1)))
            .chartYScale(domain: 0...max(finalTotal, 0.0001))
            .chartXAxis(.hidden)
            .chartYAxis(.hidden)
            .chartLegend(.hidden)
            .chartOverlay { proxy in
                ZStack {
                    if finalTotal > 0, steps.count > 1 {
                        // 期間の頭から終わりまでの対角線を敷き、ペースの前倒しや急増が一目で分かるようにする。
                        GeometryReader { geometry in
                            if let plot = proxy.plotFrame {
                                let rect = geometry[plot]
                                Path { path in
                                    path.move(to: CGPoint(x: rect.minX, y: rect.maxY))
                                    path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
                                }
                                .stroke(Color.primary.opacity(0.28), style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
                            }
                        }
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                    }
                    stepHoverOverlay(proxy: proxy, count: steps.count)
                }
            }
            .frame(height: 124)
            .accessibilityLabel("\(store.range.label)の\(store.metric.label)累積グラフ")
            .accessibilityValue(activeStep.flatMap { totals.indices.contains($0) ? $0 : nil }.map {
                "\(Self.detail(steps[$0], range: store.range))までの累積 \(format(totals[$0]))"
            } ?? "合計 \(format(finalTotal))")
            .accessibilityAdjustableAction { stepAdjust($0, count: steps.count) }
            axisLabels(steps: steps)
        }
    }

    private var heatmapView: some View {
        let matrix = store.heatmapMatrix
        let peak = matrix.flatMap { $0 }.max() ?? 0
        let peakSlot: (day: Int, hour: Int)? = {
            guard peak > 0 else { return nil }
            for day in 0..<matrix.count {
                if let hour = matrix[day].firstIndex(of: peak) { return (day, hour) }
            }
            return nil
        }()
        return VStack(spacing: 4) {
            VStack(spacing: 2.5) {
                ForEach(0..<7, id: \.self) { day in
                    HStack(spacing: 4) {
                        Text(Self.weekdayLabels[day])
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .frame(width: 14, alignment: .leading)
                            .accessibilityHidden(true)
                        HStack(spacing: 2) {
                            ForEach(0..<24, id: \.self) { hour in
                                let value = matrix[day][hour]
                                let isHovered = hover == .cell(day: day, hour: hour)
                                RoundedRectangle(cornerRadius: 2.5)
                                    .fill(cellColor(value: value, peak: peak))
                                    .overlay {
                                        if isHovered {
                                            RoundedRectangle(cornerRadius: 2.5)
                                                .strokeBorder(.primary, lineWidth: 1)
                                        }
                                    }
                                    .frame(maxWidth: .infinity)
                                    .frame(height: 14)
                                    .contentShape(.rect)
                                    .onHover { active in
                                        if active {
                                            hover = .cell(day: day, hour: hour)
                                        } else if hover == .cell(day: day, hour: hour) {
                                            hover = nil
                                        }
                                    }
                                    .accessibilityHidden(true)
                            }
                        }
                    }
                }
            }
            .frame(height: 118)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(store.range.label)の曜日と時間帯別ヒートマップ")
            .accessibilityValue(peakSlot.map {
                "最も多いのは\(Self.weekdayLabels[$0.day])曜 \($0.hour)時台で \(format(peak))"
            } ?? "利用なし")
            HStack {
                Spacer().frame(width: 18)
                ZStack {
                    Text("0時").frame(maxWidth: .infinity, alignment: .leading)
                    Text("6時").frame(maxWidth: .infinity, alignment: .leading).padding(.leading, 90)
                    Text("12時").frame(maxWidth: .infinity, alignment: .center)
                    Text("18時").frame(maxWidth: .infinity, alignment: .trailing).padding(.trailing, 74)
                    Text("23時").frame(maxWidth: .infinity, alignment: .trailing)
                }
            }
            .frame(height: 14)
            .font(.caption2)
            .foregroundStyle(.secondary)
            .monospacedDigit()
            .accessibilityHidden(true)
        }
    }

    private func cellColor(value: Double, peak: Double) -> Color {
        guard value > 0, peak > 0 else { return Color.primary.opacity(0.05) }
        let ratio = value / peak
        let alpha = ratio < 0.25 ? 0.24 : ratio < 0.5 ? 0.46 : ratio < 0.75 ? 0.7 : 0.94
        return Color.accentColor.opacity(alpha)
    }

    private func stepHoverOverlay(proxy: ChartProxy, count: Int) -> some View {
        GeometryReader { geometry in
            Rectangle().fill(.clear).contentShape(.rect)
                .onContinuousHover { phase in
                    guard case .active(let point) = phase, let plot = proxy.plotFrame,
                          let value: Double = proxy.value(atX: point.x - geometry[plot].minX)
                    else { hover = nil; return }
                    let index = Int(value.rounded())
                    hover = (0..<count).contains(index) ? .step(index) : nil
                }
        }
    }

    private func stepAdjust(_ direction: AccessibilityAdjustmentDirection, count: Int) {
        guard count > 0 else { return }
        let current = hoveredStep
        switch direction {
        case .increment:
            hover = .step(min((current ?? -1) + 1, count - 1))
        case .decrement:
            hover = .step(max((current ?? count) - 1, 0))
        @unknown default:
            break
        }
    }

    private func axisLabels(steps: [Date]) -> some View {
        let ticks = Self.tickIndices(count: steps.count, range: store.range)
        return GeometryReader { geometry in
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
        .font(.caption2)
        .foregroundStyle(.secondary)
        .monospacedDigit()
        .accessibilityHidden(true)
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
