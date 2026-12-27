import AppKit
import Foundation
import TokfuelCore
import TokfuelStore
import UniformTypeIdentifiers

public enum CSVExport {
    /// 表計算でそのまま集計できるよう、見出し 1 行と「日 × アカウント × プロジェクト × モデル」の明細だけにする。
    static func csv(_ rows: [UsageLedger.Detail], flat: Set<String> = [], name: (String) -> String = { $0 }) -> String {
        let header = "date,account,billing,project,model,cost_usd,tokens"
        let lines = rows.map { row in
            [LocalDay.string(from: row.day), name(row.account), flat.contains(row.account) ? "subscription" : "metered", row.project ?? "", row.model,
             row.amount.isCostUnknown || flat.contains(row.account) ? "" : String(format: "%.6f", row.amount.cost), String(row.amount.tokens)]
                .map(escape).joined(separator: ",")
        }
        return ([header] + lines).joined(separator: "\n") + "\n"
    }

    /// 先頭が記号の値は表計算ソフトが数式として実行するので、文字として読ませる。
    private static func escape(_ field: String) -> String {
        let safe = field.first.map { "=+-@".contains($0) } == true ? "'" + field : field
        guard safe.contains(where: { ",\"\n\r".contains($0) }) else { return safe }
        return "\"" + safe.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }

    @MainActor
    public static func run(store: UsageStore) {
        let names = Dictionary(store.detectedAccounts.map { ($0.id, store.settings.name(of: $0)) },
                               uniquingKeysWith: { $1 })
        let flat = Set(store.accounts.filter { store.billing(of: $0) == .subscription }.map(\.id))
        let content = csv(store.ledger.details(in: store.interval, store.filter), flat: flat) { names[$0] ?? $0 }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.commaSeparatedText]
        panel.nameFieldStringValue = "Tokfuel \(LocalDay.string(from: store.now())) \(store.range.label).csv"
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            // BOM が無いと Excel が日本語のフォルダ名を文字化けさせる。
            try (Data([0xEF, 0xBB, 0xBF]) + Data(content.utf8)).write(to: url)
        } catch {
            NSAlert(error: error).runModal()
        }
    }
}
