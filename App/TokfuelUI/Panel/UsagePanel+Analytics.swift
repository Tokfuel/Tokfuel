import SwiftUI
import TokfuelCore
import TokfuelStore

extension UsagePanel {
    @ViewBuilder
    var analyticsView: some View {
        // メニューバーの警告色を見て開いたときに、別タブにいてもすぐ気づけるよう最上段に 1 行で出す。
        if let urgent = store.limitWarnings.max(by: { $0.level < $1.level }) {
            LimitWarningStrip(store: store, warning: urgent)
        } else if let capAlert = store.visibleCaps.filter({ $0.level != .ok }).max(by: { $0.level < $1.level }) {
            CapRow(status: capAlert)
                .padding(10)
                .groupedSurface()
        }

        VStack(alignment: .leading, spacing: 12) {
            heroHeader
            if store.hasUsage, settings.isShown(.chart) {
                UsageChart(store: store, hover: $hover)
            }
        }

        Divider()

        BreakdownSection(store: store, stepIndex: hoveredStep)
    }

    private var heroHeader: some View {
        let total = store.total
        let today = store.todayTotal
        let (headlineValue, subtitleText) = heroNumbers(total: total, today: today)
        return HStack(alignment: .top, spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text(headlineValue)
                    .font(.system(size: 30, weight: .semibold))
                    .tracking(-0.5)
                Text(subtitleText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .help(store.currentTab == .cost
                          ? "公開されている API の単価か、エージェント自身の記録による額です。契約ごとの割引は反映しません。" : "")
            }
            .monospacedDigit()
            .lineLimit(1)
            .accessibilityElement(children: .combine)

            Spacer(minLength: 6)

            VStack(alignment: .trailing, spacing: 6) {
                Picker("集計期間", selection: $store.range) {
                    ForEach(UsageRange.allCases) { Text($0.shortLabel).tag($0) }
                }
                .pickerStyle(.segmented)
                .controlSize(.small)
                .labelsHidden()
                .fixedSize()
                .accessibilityLabel("集計期間")

                if store.hasUsage, settings.isShown(.chart) {
                    ChartModePicker(selection: $store.chartMode)
                }
            }
        }
    }

    private func heroNumbers(total: UsageLedger.Amount, today: UsageLedger.Amount) -> (String, String) {
        let formatDouble: (Double) -> String = { value in
            store.metric == .cost ? Money.format(value) : TokenUsage.format(Int(value.rounded()))
        }
        switch hover {
        case .step(let index) where store.steps.indices.contains(index):
            let dateText = UsageChart.detail(store.steps[index], range: store.range)
            if store.chartMode == .cumulative {
                let cumulativeValue = store.chartSeries.reduce(0.0) { acc, series in
                    let values = series.cumulativeValues
                    return acc + (values.indices.contains(index) ? values[index] : 0)
                }
                return (formatDouble(cumulativeValue), "\(dateText)までの累積")
            }
            let sliceAmount = store.total(at: index)
            return (UsageText.amount(sliceAmount, store.metric),
                    "\(dateText) · 合計 \(UsageText.amount(total, store.metric))")
        case .cell(let day, let hour):
            let matrix = store.heatmapMatrix
            let value = (0..<7).contains(day) && (0..<24).contains(hour) ? matrix[day][hour] : 0
            let denom = total.value(store.metric)
            let shareText = denom > 0 && value > 0 ? " · 全体の \(UsageText.percent(value / denom))" : ""
            return (formatDouble(value), "\(UsageChart.weekdayLabels[day])曜 \(hour)時台\(shareText)")
        default:
            let main = UsageText.amount(total, store.metric)
            if store.range == .day {
                return (main, "0時から \(UsageText.amount(today, store.metric))")
            }
            var parts = ["今日 \(UsageText.amount(today, store.metric))"]
            if store.hasUsage, store.metric == .tokens || !total.isCostUnknown {
                let avg = store.metric == .cost
                    ? Money.format(total.cost / Double(store.range.days))
                    : TokenUsage.format(Int((Double(total.tokens) / Double(store.range.days)).rounded()))
                parts.append("平均 \(avg)/日")
            }
            return (main, parts.joined(separator: " · "))
        }
    }
}
