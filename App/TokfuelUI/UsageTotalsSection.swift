import SwiftUI
import TokfuelCore
import TokfuelStore

struct UsageTotalsSection: View {
    @ObservedObject var store: UsageStore
    let report: RetokReport

    var body: some View {
        let tokens = store.tokenTotals(for: report)
        VStack(alignment: .leading, spacing: 20) {
            VStack(alignment: .leading, spacing: 8) {
                SectionTitle("合計")
                HStack(alignment: .top, spacing: 16) {
                    metric("今日のコスト", store.todayCostUnavailable ? "—" : PopoverView.money(store.todayCost))
                    metric("処理トークン", TokenUsage.format(tokens.total))
                    metric("キャッシュ入力", TokenUsage.format(tokens.cacheRead))
                    metric("非キャッシュ入力", TokenUsage.format(tokens.input + tokens.cacheWrite))
                    metric("出力", TokenUsage.format(tokens.output))
                }
            }
            if tokens.total > 0 { shareBar(tokens) }
        }
    }

    private func metric(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.system(size: 16, weight: .medium))
                .monospacedDigit()
        }
        .lineLimit(1)
        .minimumScaleFactor(0.8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private struct Segment: Identifiable {
        let label: String
        let count: Int
        let opacity: Double
        var id: String { label }
    }

    private func shareBar(_ tokens: TokenUsage) -> some View {
        let segments = [
            Segment(label: "入力", count: tokens.input, opacity: 0.6),
            Segment(label: "キャッシュ読み取り", count: tokens.cacheRead, opacity: 0.3),
            Segment(label: "キャッシュ書き込み", count: tokens.cacheWrite, opacity: 0.72),
            Segment(label: "出力", count: tokens.output, opacity: 1)
        ].filter { $0.count > 0 }
        return VStack(alignment: .leading, spacing: 10) {
            SectionTitle("トークンの内訳")
            GeometryReader { geometry in
                // 1% に満たない区分も色が見えるよう 4pt を先に配り、残りの幅を比率で分ける。
                let free = geometry.size.width - CGFloat(segments.count - 1) * 2
                    - CGFloat(segments.count) * 4
                HStack(spacing: 2) {
                    ForEach(segments) { segment in
                        Rectangle()
                            .fill(Color.primary.opacity(segment.opacity))
                            .frame(width: 4 + max(0, free) * Double(segment.count) / Double(tokens.total))
                    }
                }
                .clipShape(Capsule())
            }
            .frame(height: 8)
            .accessibilityHidden(true)
            HStack(spacing: 16) {
                ForEach(segments) { segment in
                    HStack(spacing: 6) {
                        RoundedRectangle(cornerRadius: 2)
                            .fill(Color.primary.opacity(segment.opacity))
                            .frame(width: 8, height: 8)
                        Text(segment.label).foregroundStyle(.secondary)
                        Text(TokenUsage.format(segment.count)).monospacedDigit()
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            .font(.caption)
        }
    }
}
