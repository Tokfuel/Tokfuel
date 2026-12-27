import AppKit
import SwiftUI
import TokfuelCore
import TokfuelStore

struct UsageBreakdown: View {
    @ObservedObject var store: UsageStore
    @State private var sortOrder = [KeyPathComparator(\UsageLedger.Row.cost, order: .reverse)]

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Picker("分け方", selection: $store.grouping) {
                    ForEach(UsageLedger.Grouping.allCases) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
                .accessibilityLabel("分け方")
                Spacer()
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 10)
            Divider()
            table
            if store.ledger.hasUnpriced(in: store.period.interval) {
                Divider()
                Label("「—」は単価が分からない利用です。合計には含まれていません。", systemImage: "info.circle")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 8)
            }
        }
    }

    private var table: some View {
        Table(store.rows.sorted(using: sortOrder), selection: $store.selection, sortOrder: $sortOrder) {
            TableColumn(store.grouping.label, value: \.title) { row in
                Text(row.title)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .help(row.id.isEmpty ? "作業フォルダが記録されていない利用です" : row.id)
            }
            .width(min: 160, ideal: 320)
            TableColumn("コスト", value: \.cost) { row in
                number(row.isCostUnknown ? "—" : Money.formatAligned(row.cost), isPrimary: true)
            }
            .width(min: 70, ideal: 90)
            TableColumn("割合", value: \.share) { row in
                number(row.isCostUnknown ? "" : CostText.percent(row.share))
            }
            .width(min: 60, ideal: 70)
            TableColumn("トークン", value: \.tokens) { row in
                number(row.tokens > 0 ? TokenUsage.format(row.tokens) : "—")
            }
            .width(min: 70, ideal: 80)
        }
        .tableStyle(.inset(alternatesRowBackgrounds: true))
        .contextMenu(forSelectionType: UsageLedger.Row.ID.self) { ids in
            if let row = store.rows.first(where: { ids.contains($0.id) }) {
                if store.grouping == .project, FileManager.default.fileExists(atPath: row.id) {
                    Button("Finder に表示") {
                        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: row.id)])
                    }
                }
                Button("コピー") { Self.copy([row]) }
            }
        }
        .overlay {
            if store.rows.isEmpty {
                Text("この期間の利用はありません").foregroundStyle(.secondary)
            }
        }
    }

    private func number(_ text: String, isPrimary: Bool = false) -> some View {
        Text(text)
            .monospacedDigit()
            .foregroundStyle(isPrimary ? .primary : .secondary)
            .frame(maxWidth: .infinity, alignment: .trailing)
    }

    static func copy(_ rows: [UsageLedger.Row]) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(
            rows.map { "\($0.title)\t\(CostText.text($0))" }.joined(separator: "\n"), forType: .string)
    }
}
