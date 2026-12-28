import SwiftUI
import WidgetKit

struct WidgetContent: View {
    let entry: Entry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        if let line = entry.focus {
            switch family {
            case .systemMedium: medium
            case .accessoryCircular: circular(line)
            case .accessoryRectangular: rectangular(line)
            default: small(line)
            }
        } else {
            Text(family == .accessoryCircular ? "—" : "Mac の Tokfuel で\niPhone 表示をオン")
                .font(.caption).multilineTextAlignment(.center)
        }
    }

    private func small(_ line: AccountLine) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            AccountName(account: line.account).font(.caption.bold())
            Spacer(minLength: 0)
            if let window = line.window(at: entry.date) {
                Text("\(window.label)の残り").font(.caption2).foregroundStyle(.secondary)
                Text(percentText(window, at: entry.date))
                    .font(.system(.largeTitle, design: .rounded).bold())
                    .foregroundStyle(warningColor(window.remaining(at: entry.date)) ?? .primary)
                ProgressView(value: window.remaining(at: entry.date), total: 100)
                    .tint(warningColor(window.remaining(at: entry.date)))
            } else {
                Text("今日").font(.caption2).foregroundStyle(.secondary)
                Text(line.todayText(at: entry.date)).font(.title3.bold()).minimumScaleFactor(0.6)
            }
            Text(line.ageText(at: entry.date)).font(.caption2).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var medium: some View {
        VStack(spacing: 6) {
            ForEach(entry.ordered.prefix(4)) { line in
                HStack {
                    AccountName(account: line.account)
                    Spacer()
                    if let window = line.window(at: entry.date) {
                        if let color = warningColor(window.remaining(at: entry.date)) {
                            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(color)
                        }
                        Text("\(window.label) 残り \(percentText(window, at: entry.date))").monospacedDigit()
                    } else {
                        Text("今日 \(line.todayText(at: entry.date))").monospacedDigit()
                    }
                }
                .font(.caption)
            }
            Spacer(minLength: 0)
            // 複数の Mac が混ざるので、一番古い時刻を出す。
            if let oldest = entry.ordered.prefix(4).min(by: { $0.writtenAt < $1.writtenAt }) {
                Text(oldest.ageText(at: entry.date)).font(.caption2).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
        }
    }

    @ViewBuilder
    private func circular(_ line: AccountLine) -> some View {
        if let window = line.window(at: entry.date) {
            Gauge(value: window.remaining(at: entry.date), in: 0...100) {
                Image(systemName: line.account.agent.symbolName)
            } currentValueLabel: {
                Text("\(Int(window.remaining(at: entry.date).rounded()))")
            }
            .gaugeStyle(.accessoryCircular)
        } else {
            Image(systemName: line.account.agent.symbolName)
        }
    }

    private func rectangular(_ line: AccountLine) -> some View {
        VStack(alignment: .leading) {
            Text(line.account.name).font(.headline).lineLimit(1)
            if let window = line.window(at: entry.date) {
                Text("\(window.label) 残り \(percentText(window, at: entry.date))")
            } else {
                Text("今日 \(line.todayText(at: entry.date))")
            }
            Text(line.ageText(at: entry.date)).font(.caption)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
