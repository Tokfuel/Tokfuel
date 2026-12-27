import Charts
import SwiftUI
import TokfuelCore
import TokfuelSettings
import TokfuelStore

struct UsageChartSection: View {
    @ObservedObject var store: UsageStore
    @ObservedObject var settings: AppSettings
    let report: RetokReport
    @State private var hoveredIndex: Int?

    private static let plotHeight: CGFloat = 210

    var body: some View {
        let dates = UsageStore.windowDates(days: report.periodDays)
        let rows = store.chartRows(for: report)
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                SectionTitle(store.costChartStyle == .daily ? "日別コスト" : "累積コスト")
                Spacer()
                Picker("グラフの形式", selection: chartStyleSelection) {
                    ForEach(CostChartStyle.allCases) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented)
                .controlSize(.small)
                .labelsHidden()
                .fixedSize()
            }
            Group {
                switch store.costChartStyle {
                case .daily: dailyChart(rows: rows, dates: dates)
                case .cumulative: cumulativeChart(rows: rows, dates: dates)
                }
            }
            .chartXAxis(.hidden)
            // 系列を表示通貨建てで描くので、automatic の目盛りも円なら 0 / 500 / 1000
            // のようにきれいな整数になる（USD 目盛りをラベルだけ換算すると端数が残る）。
            .chartYAxis {
                let currency = settings.displayCurrency
                let rate = Money.currentRate()
                AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) { value in
                    AxisGridLine().foregroundStyle(Color.primary.opacity(0.1))
                    AxisValueLabel {
                        if let amount = value.as(Double.self) {
                            Text(verbatim: Self.axisLabel(amount, currency: currency, rate: rate))
                                .font(.system(size: 10))
                                .monospacedDigit()
                        }
                    }
                }
            }
            .chartLegend(.hidden)
            .chartOverlay { hoverLayer(proxy: $0, dayCount: dates.count) }
            .overlay(alignment: .topTrailing) {
                if let hoveredIndex, dates.indices.contains(hoveredIndex), store.costChartStyle == .daily {
                    let date = dates[hoveredIndex]
                    ChartTooltip(date: date, rows: rows.filter { $0.date == date })
                }
            }
            .id(settings.displayCurrency)
            .frame(height: Self.plotHeight)
            HStack {
                ForEach(Array(Self.edgeLabels(dates).enumerated()), id: \.offset) { index, label in
                    if index > 0 { Spacer() }
                    Text(label)
                }
            }
            .font(.system(size: 10))
            .foregroundStyle(.secondary)
            .monospacedDigit()
            .padding(.leading, 24)
            .accessibilityHidden(true)
            if case let .monthEndProjection(amount) = store.cumulativeBudgetAnnotation,
               store.costChartStyle == .cumulative {
                Text("月末の見込み 約\(PopoverView.money(amount))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder
    private func dailyChart(rows: [UsageStore.ChartRow], dates: [String]) -> some View {
        if dates.count < 2 {
            // 1 日だけの線は点になって見えないので、期間が 1 日のときは棒で比べる。
            Chart(rows) { row in
                BarMark(x: .value("プロバイダ", row.provider.displayName),
                        y: .value("コスト", chartAmount(row.cost)), width: 32)
                    .foregroundStyle(row.provider.color)
                    .cornerRadius(3)
            }
        } else {
            let costs = Dictionary(grouping: rows, by: \.provider)
                .mapValues { Dictionary(uniqueKeysWithValues: $0.map { ($0.date, $0.cost) }) }
            // 小さい系列が大きい面の下に隠れないよう、合計の大きい順に奥から描く。
            let providers = costs.keys.sorted {
                (costs[$0]?.values.reduce(0, +) ?? 0) > (costs[$1]?.values.reduce(0, +) ?? 0)
            }
            Chart {
                ForEach(providers) { provider in
                    ForEach(Array(dates.enumerated()), id: \.element) { index, date in
                        let amount = chartAmount(costs[provider]?[date] ?? 0)
                        AreaMark(x: .value("日付", index), y: .value("コスト", amount),
                                 series: .value("プロバイダ", provider.displayName), stacking: .unstacked)
                            .foregroundStyle(provider.color.opacity(0.12))
                        LineMark(x: .value("日付", index), y: .value("コスト", amount),
                                 series: .value("プロバイダ", provider.displayName))
                            .foregroundStyle(provider.color)
                            .lineStyle(StrokeStyle(lineWidth: 2))
                    }
                    .interpolationMethod(.monotone)
                }
                if let hoveredIndex {
                    RuleMark(x: .value("日付", hoveredIndex))
                        .foregroundStyle(.secondary)
                        .lineStyle(StrokeStyle(lineWidth: 1))
                }
            }
            // 日付をカテゴリにすると両端に余白が入り、線が枠の端まで届かない。
            .chartXScale(domain: 0...(dates.count - 1))
        }
    }

    /// 上限の参照線は、予算窓と表示窓が一致するときだけ引く — ずれた期間に線を引くと嘘になる。
    private func cumulativeChart(rows: [UsageStore.ChartRow], dates: [String]) -> some View {
        Chart {
            ForEach(Array(UsageStore.cumulativeRows(from: rows, over: dates).enumerated()),
                    id: \.element.id) { index, point in
                LineMark(x: .value("日付", index), y: .value("コスト", chartAmount(point.total)))
                    .symbol(.circle)
                    .symbolSize(dates.count < 2 ? 30 : 0)
            }
            .foregroundStyle(Color.accentColor)
            .lineStyle(StrokeStyle(lineWidth: 2))
            if case let .referenceLine(limit) = store.cumulativeBudgetAnnotation {
                RuleMark(y: .value("コスト", chartAmount(limit)))
                    .foregroundStyle(.tertiary)
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                    // プロット領域の外へはみ出すと金額軸や余白に食い込むため、チャート内に収める。
                    .annotation(position: .topLeading,
                                overflowResolution: .init(x: .fit(to: .chart), y: .fit(to: .chart))) {
                        Text("予算 \(PopoverView.money(limit))")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
            }
        }
        .chartXScale(domain: 0...max(dates.count - 1, 1))
    }

    private func hoverLayer(proxy: ChartProxy, dayCount: Int) -> some View {
        GeometryReader { geometry in
            Rectangle()
                .fill(.clear)
                .contentShape(Rectangle())
                .onContinuousHover { phase in
                    guard case let .active(location) = phase, let frame = proxy.plotFrame,
                          dayCount > 1 else {
                        hoveredIndex = nil
                        return
                    }
                    let plot = geometry[frame]
                    let fraction = (location.x - plot.minX) / max(plot.width, 1)
                    let index = Int((fraction * Double(dayCount - 1)).rounded())
                    hoveredIndex = min(max(index, 0), dayCount - 1)
                }
        }
    }

    private func chartAmount(_ usd: Double) -> Double {
        Money.displayAmount(forUSD: usd, currency: settings.displayCurrency, rate: Money.currentRate())
    }

    private var chartStyleSelection: Binding<CostChartStyle> {
        Binding(get: { store.costChartStyle },
                set: { style in
                    store.costChartStyle = style
                    UsageEventLog.shared.log(.periodChange,
                                             meta: ["picker": "cost-style", "style": style.rawValue])
                })
    }

    /// 1 ドル未満の目盛りを整数に丸めると「$0」が並ぶので、小さい値だけ小数で出す。
    nonisolated static func axisLabel(_ amount: Double, currency: DisplayCurrency, rate: Double) -> String {
        if currency == .usd, amount > 0, amount != amount.rounded() {
            return String(format: "$%.2f", amount)
        }
        return Money.formatAxis(amount, currency: currency, rate: rate)
    }

    nonisolated static func edgeLabels(_ dates: [String]) -> [String] {
        guard dates.count > 2 else { return dates.map(shortDate) }
        return [dates[0], dates[dates.count / 2], dates[dates.count - 1]].map(shortDate)
    }

    nonisolated static func shortDate(_ date: String) -> String {
        let parts = date.split(separator: "-").compactMap { Int($0) }
        return parts.count == 3 ? "\(parts[1])/\(parts[2])" : date
    }
}

private struct ChartTooltip: View {
    let date: String
    let rows: [UsageStore.ChartRow]

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(UsageChartSection.shortDate(date))
                .foregroundStyle(.secondary)
            ForEach(rows.sorted { $0.cost > $1.cost }) { row in
                HStack(spacing: 6) {
                    ProviderDot(provider: row.provider)
                    line(row.provider.displayName, row.cost)
                }
            }
            Divider()
            line("合計", rows.reduce(0) { $0 + $1.cost })
        }
        .font(.caption)
        .padding(8)
        .frame(width: 160)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(.quaternary))
        .allowsHitTesting(false)
    }

    private func line(_ name: String, _ cost: Double) -> some View {
        HStack {
            Text(name).foregroundStyle(.secondary)
            Spacer()
            Text(PopoverView.money(cost)).monospacedDigit()
        }
    }
}
