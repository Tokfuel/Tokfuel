import AppKit
import Foundation
import TokfuelCore
import TokfuelStore
import UniformTypeIdentifiers

public enum CSVExport {
    /// 表計算でそのまま集計できるよう、見出し 1 行と「日 × エージェント × プロジェクト × モデル」の明細だけにする。
    static func csv(_ rows: [UsageLedger.Detail]) -> String {
        let header = "date,agent,project,model,cost_usd,tokens"
        let lines = rows.map { row in
            [LocalDay.string(from: row.day), row.agent.displayName, row.project ?? "", row.model,
             row.cost.map { String(format: "%.6f", $0) } ?? "", String(row.tokens)]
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
    public static func run(store: UsageStore, window: NSWindow?) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.commaSeparatedText]
        panel.nameFieldStringValue = "Tokfuel \(store.periodTitle).csv"
        guard let window else { return }
        let content = csv(store.ledger.details(in: store.period.interval))
        panel.beginSheetModal(for: window) { response in
            guard response == .OK, let url = panel.url else { return }
            do {
                // BOM が無いと Excel が日本語のフォルダ名を文字化けさせる。
                try (Data([0xEF, 0xBB, 0xBF]) + Data(content.utf8)).write(to: url)
            } catch {
                NSAlert(error: error).beginSheetModal(for: window)
            }
        }
    }
}
