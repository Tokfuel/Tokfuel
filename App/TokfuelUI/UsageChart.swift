import Charts
import SwiftUI
import TokfuelCore
import TokfuelStore

struct UsageChart: View {
    @ObservedObject var store: UsageStore
    @State private var hovered: Date?

    private struct Point: Identifiable {
        let id: String
        let account: String
        let date: Date
        let value: Double
    }

    private var currency: DisplayCurrency { Money.currentCurrency() }

    private func shown(_ value: Double) -> Double {
        store.metric == .cost
            ? Money.displayAmount(forUSD: value, currency: currency, rate: Money.currentRate()) : value
    }

    var body: some View {
        let steps = store.steps
        let series = store.series
        let points = series.flatMap { series in
            zip(steps, series.values).map { date, value in
                Point(id: "\(series.id)|\(date.timeIntervalSince1970)", account: series.id,
                      date: date, value: shown(value))
            }
        }
        VStack(alignment: .leading, spacing: 6) {
            caption(steps: steps, series: series)
            Chart {
                ForEach(points) { point in
                    let color = store.color(of: point.account)
                    AreaMark(x: .value("日時", point.date), y: .value("利用", point.value),
                             series: .value("アカウント", point.account), stacking: .unstacked)
                        .foregroundStyle(color.opacity(0.14))
                        .interpolationMethod(.monotone)
                    LineMark(x: .value("日時", point.date), y: .value("利用", point.value),
                             series: .value("アカウント", point.account))
                        .foregroundStyle(color)
                        .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round))
                        .interpolationMethod(.monotone)
                    if steps.count == 1 {
                        PointMark(x: .value("日時", point.date), y: .value("利用", point.value))
                            .foregroundStyle(color)
                    }
                }
                if let step = step(at: hovered, in: steps) {
                    RuleMark(x: .value("日時", step)).foregroundStyle(.tertiary)
                }
            }
            .chartXSelection(value: $hovered)
            .chartLegend(.hidden)
            .chartYAxis {
                AxisMarks(position: .trailing, values: .automatic(desiredCount: 3)) { value in
                    AxisGridLine()
                    AxisValueLabel {
                        if let amount = value.as(Double.self) {
                            Text(verbatim: UsageText.axis(amount, metric: store.metric, currency: currency,
                                                          rate: Money.currentRate()))
                                .monospacedDigit()
                        }
                    }
                }
            }
            .chartXAxis {
                AxisMarks(values: labeledSteps(steps)) { value in
                    AxisValueLabel {
                        if let date = value.as(Date.self) { Text(verbatim: label(date, isShort: true)) }
                    }
                }
            }
            .frame(height: 110)
            .accessibilityLabel("\(store.metric.label)の推移")
        }
    }

    /// 指した時点の値を、グラフの上の決まった行に出す。吹き出しは小さなグラフでは線を隠してしまう。
    private func caption(steps: [Date], series: [UsageStore.Series]) -> some View {
        let step = step(at: hovered, in: steps)
        let index = step.flatMap(steps.firstIndex)
        return HStack(spacing: 10) {
            Text(step.map { label($0, isShort: false) } ?? (store.range == .today ? "1 時間ごと" : "1 日ごと"))
                .foregroundStyle(.secondary)
            Spacer()
            ForEach(series.prefix(4)) { series in
                HStack(spacing: 4) {
                    Circle().fill(store.color(of: series.account)).frame(width: 7, height: 7)
                    Text(index.map { value(series.values[$0]) } ?? store.settings.name(of: series.account))
                        .monospacedDigit()
                        .lineLimit(1)
                }
            }
        }
        .font(.caption)
    }

    private func value(_ value: Double) -> String {
        store.metric == .cost ? Money.format(value) : TokenUsage.format(Int(value))
    }

    /// 右端に近い日付は文字が枠からはみ出して「12/…」と切れるので、手前までに等間隔で置く。
    private func labeledSteps(_ steps: [Date]) -> [Date] {
        let stride = max(Int((Double(steps.count) / 5).rounded(.up)), 1)
        return steps.indices.filter { $0 % stride == 0 && Double($0) <= Double(steps.count) * 0.9 }.map { steps[$0] }
    }

    private func step(at date: Date?, in steps: [Date]) -> Date? {
        guard let date else { return nil }
        return steps.min { abs($0.timeIntervalSince(date)) < abs($1.timeIntervalSince(date)) }
    }

    private func label(_ date: Date, isShort: Bool) -> String {
        let style = Date.FormatStyle(locale: Locale(identifier: "ja_JP"))
        if store.range == .today { return "\(Calendar.current.component(.hour, from: date))時" }
        return date.formatted(isShort ? style.month(.defaultDigits).day() : style.month().day().weekday())
    }
}
