import SwiftUI
import TokfuelCore
import TokfuelStore

enum UsageBreakdown: String, CaseIterable, Identifiable {
    case model, day, session

    var id: String { rawValue }

    var label: String {
        switch self {
        case .model: return "モデル"
        case .day: return "日"
        case .session: return "セッション"
        }
    }
}

struct UsageBreakdownSection: View {
    @ObservedObject var store: UsageStore
    let report: RetokReport
    @State var breakdown: UsageBreakdown

    private static let amountWidth: CGFloat = 80

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                SectionTitle("内訳")
                Spacer()
                Picker("内訳の切り口", selection: $breakdown) {
                    ForEach(UsageBreakdown.allCases) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented)
                .controlSize(.small)
                .labelsHidden()
                .fixedSize()
            }
            switch breakdown {
            case .model: modelTable
            case .day: dayTable
            case .session: sessionTable
            }
        }
    }

    nonisolated static func percent(_ share: Double) -> String {
        if share > 0, share < 0.01 { return "<1%" }
        return "\(Int((share * 100).rounded()))%"
    }

    private var modelTable: some View {
        let rows = store.modelRows(for: report)
        let peak = rows.compactMap(\.cost).max() ?? 0
        return VStack(spacing: 0) {
            header {
                Text("#").frame(width: 20, alignment: .leading)
                Text("モデル")
                Spacer()
                column("コスト")
                column("割合", width: 48)
                column("トークン", width: 72)
            }
            if rows.isEmpty { emptyRow }
            ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                line {
                    Text("\(index + 1)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .frame(width: 20, alignment: .leading)
                    VStack(alignment: .leading, spacing: 5) {
                        HStack(spacing: 8) {
                            ProviderDot(provider: row.provider)
                                .help(row.provider.displayName)
                            Text(row.model)
                                .lineLimit(1)
                                .truncationMode(.middle)
                                .help("\(row.provider.displayName) · \(row.model)")
                        }
                        if let cost = row.cost, cost > 0, peak > 0 {
                            Capsule()
                                .fill(row.provider.color)
                                .frame(width: max(8, 190 * cost / peak), height: 2)
                                .accessibilityHidden(true)
                        }
                    }
                    Spacer(minLength: 8)
                    column(row.cost.map(PopoverView.money) ?? "単価不明",
                           isPrimary: row.cost != nil)
                    column(row.cost == nil ? "" : Self.percent(row.share), width: 48)
                    column(row.tokens.map { TokenUsage.format($0.total) } ?? "—", width: 72)
                }
            }
        }
    }

    private var dayTable: some View {
        let rows = store.dayRows(for: report)
        let used = Set(rows.flatMap(\.costs.keys))
        let providers = UsageProvider.allCases.filter(used.contains)
        return VStack(spacing: 0) {
            header {
                Text("日付")
                Spacer()
                ForEach(providers) { column($0.displayName) }
                column("合計")
            }
            if rows.isEmpty { emptyRow }
            ForEach(rows) { row in
                line {
                    Text(UsageChartSection.shortDate(row.date)).monospacedDigit()
                    Spacer(minLength: 8)
                    ForEach(providers) { column(PopoverView.money(row.costs[$0] ?? 0)) }
                    column(PopoverView.money(row.total), isPrimary: true)
                }
            }
        }
    }

    private var sessionTable: some View {
        let rows = store.topSessionRows(for: report)
        return VStack(spacing: 0) {
            header {
                Text("コストの高いセッション")
                Spacer()
                column("コスト")
            }
            if rows.isEmpty { emptyRow }
            ForEach(rows) { row in
                line {
                    ProviderDot(provider: row.provider)
                    Text(row.title)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Text(row.isEstimated ? "\(row.provider.displayName)（推定）" : row.provider.displayName)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize()
                    Spacer(minLength: 8)
                    column(PopoverView.money(row.cost), isPrimary: true)
                }
            }
        }
    }

    private var emptyRow: some View {
        Text("この期間の利用はありません")
            .font(.system(size: 13))
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 24)
    }

    private func column(_ text: String, width: CGFloat = amountWidth, isPrimary: Bool = false) -> some View {
        Text(text)
            .monospacedDigit()
            .foregroundStyle(isPrimary ? .primary : .secondary)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .frame(width: width, alignment: .trailing)
    }

    private func header<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 8, content: content)
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(.vertical, 7)
            Divider()
        }
    }

    private func line<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 8, content: content)
                .font(.system(size: 13))
                .padding(.vertical, 9)
            Divider().opacity(0.5)
        }
        .accessibilityElement(children: .combine)
    }
}
