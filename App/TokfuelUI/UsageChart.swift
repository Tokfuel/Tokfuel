import Charts
import SwiftUI
import TokfuelCore
import TokfuelStore

struct UsageChart: View {
    @ObservedObject var store: UsageStore
    let currency: DisplayCurrency
    @State private var hovered: UsageLedger.Bar.ID?

    var body: some View {
        let bars = store.bars
        let unit = store.period.unit
        Chart {
            ForEach(bars) { bar in
                BarMark(x: .value("時期", bar.interval.start, unit: unit.barComponent),
                        y: .value("コスト", amount(bar.selectedCost)))
                    .foregroundStyle(Color.accentColor)
                    .opacity(opacity(of: bar))
                    .accessibilityLabel(Self.label(for: bar.interval, unit: unit))
                    .accessibilityValue(Money.format(bar.cost))
                if bar.selectedCost < bar.cost {
                    BarMark(x: .value("時期", bar.interval.start, unit: unit.barComponent),
                            y: .value("コスト", amount(bar.cost - bar.selectedCost)))
                        .foregroundStyle(Color.secondary.opacity(0.25))
                        .accessibilityHidden(true)
                }
            }
            if let bar = bars.first(where: { $0.id == hovered }), bar.cost > 0 {
                // 吹き出しをつけるためだけの透明な印。
                RectangleMark(x: .value("時期", bar.interval.start, unit: unit.barComponent),
                              yStart: .value("コスト", amount(bar.cost)), yEnd: .value("コスト", amount(bar.cost)))
                    .opacity(0)
                    .annotation(position: .top, spacing: 4,
                                overflowResolution: .init(x: .fit(to: .chart), y: .fit(to: .chart))) {
                        callout(for: bar, unit: unit)
                    }
                    .accessibilityHidden(true)
            }
        }
        .chartXScale(domain: store.period.interval.start...store.period.interval.end)
        .chartXAxis { xAxis(unit: unit) }
        .chartYAxis { yAxis }
        .chartOverlay { proxy in pointerLayer(proxy: proxy, bars: bars) }
        .animation(.snappy(duration: 0.25), value: store.selection)
        .accessibilityLabel("\(store.periodTitle)のコストの推移")
    }

    private func opacity(of bar: UsageLedger.Bar) -> Double {
        hovered == nil || hovered == bar.id ? 1 : 0.5
    }

    private func callout(for bar: UsageLedger.Bar, unit: UsagePeriod.Unit) -> some View {
        VStack(spacing: 0) {
            Text(Self.label(for: bar.interval, unit: unit)).foregroundStyle(.secondary)
            Text(Money.format(bar.cost)).fontWeight(.medium).monospacedDigit()
        }
        .font(.callout)
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(.background, in: RoundedRectangle(cornerRadius: 6))
        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(.separator))
    }

    @AxisContentBuilder
    private func xAxis(unit: UsagePeriod.Unit) -> some AxisContent {
        switch unit {
        case .day:
            AxisMarks(values: .stride(by: .hour, count: 6)) { value in
                AxisGridLine()
                AxisValueLabel(anchor: .topLeading) {
                    if let date = value.as(Date.self) { Text(date, format: Self.format.hour()) }
                }
            }
        case .week:
            AxisMarks(values: .stride(by: .day)) { value in
                AxisValueLabel(centered: true) {
                    if let date = value.as(Date.self) { Text(date, format: Self.format.weekday(.abbreviated)) }
                }
            }
        case .month:
            AxisMarks(values: .stride(by: .day, count: 7)) { value in
                AxisGridLine()
                AxisValueLabel(anchor: .topLeading) {
                    if let date = value.as(Date.self) { Text(date, format: Self.format.day()) }
                }
            }
        case .year:
            AxisMarks(values: .stride(by: .month)) { value in
                AxisValueLabel(centered: true) {
                    if let date = value.as(Date.self) { Text(date, format: Self.format.month(.abbreviated)) }
                }
            }
        }
    }

    /// 表示通貨に直してから描くので、円でも 0 / 500 / 1000 のようなきりのよい目盛りになる。
    @AxisContentBuilder
    private var yAxis: some AxisContent {
        AxisMarks(position: .trailing, values: .automatic(desiredCount: 4)) { value in
            AxisGridLine()
            AxisValueLabel {
                if let amount = value.as(Double.self) {
                    Text(verbatim: Self.axisLabel(amount, currency: currency, rate: Money.currentRate()))
                        .monospacedDigit()
                }
            }
        }
    }

    private func pointerLayer(proxy: ChartProxy, bars: [UsageLedger.Bar]) -> some View {
        GeometryReader { geometry in
            Rectangle()
                .fill(.clear)
                .contentShape(Rectangle())
                .onContinuousHover { phase in
                    guard case let .active(location) = phase else { hovered = nil; return }
                    hovered = bar(at: location, proxy: proxy, geometry: geometry, bars: bars)?.id
                }
                .onTapGesture { location in
                    guard let bar = bar(at: location, proxy: proxy, geometry: geometry, bars: bars),
                          bar.cost > 0 else { return }
                    hovered = nil
                    store.open(bar.interval)
                }
                .accessibilityHidden(true)
        }
    }

    private func bar(at location: CGPoint, proxy: ChartProxy, geometry: GeometryProxy,
                     bars: [UsageLedger.Bar]) -> UsageLedger.Bar? {
        guard let frame = proxy.plotFrame,
              let date: Date = proxy.value(atX: location.x - geometry[frame].minX) else { return nil }
        return bars.first { date >= $0.interval.start && date < $0.interval.end }
    }

    private func amount(_ usd: Double) -> Double {
        Money.displayAmount(forUSD: usd, currency: currency, rate: Money.currentRate())
    }

    private static let format = Date.FormatStyle(locale: Locale(identifier: "ja_JP"))

    nonisolated static func label(for interval: DateInterval, unit: UsagePeriod.Unit) -> String {
        let format = Date.FormatStyle(locale: Locale(identifier: "ja_JP"))
        switch unit {
        case .day: return interval.start.formatted(format.hour())
        case .week, .month: return interval.start.formatted(format.month().day().weekday())
        case .year: return interval.start.formatted(format.year().month())
        }
    }

    /// 1 ドル未満の目盛りを整数に丸めると「$0」が並ぶので、端数があるときだけ小数で出す。
    nonisolated static func axisLabel(_ amount: Double, currency: DisplayCurrency, rate: Double) -> String {
        let shown = rate > 0 ? currency : .usd
        if shown != .jpy, amount != amount.rounded() { return shown.symbol + String(format: "%.2f", amount) }
        return Money.formatAxis(amount, currency: currency, rate: rate)
    }
}
