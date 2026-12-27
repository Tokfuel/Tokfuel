import Foundation
import TokfuelCore

public struct TranscriptCostDriver: CostDriver {
    public let provider: UsageProvider
    public let root: URL
    private let format: TranscriptFormat
    private let fileName: String?
    private let cache = TranscriptRecordCache()

    public init(provider: UsageProvider, root: URL, format: TranscriptFormat, fileName: String? = nil) {
        self.provider = provider
        self.root = root
        self.format = format
        self.fileName = fileName
    }

    public static func pi(home: URL = AgentHome.directory) -> TranscriptCostDriver {
        TranscriptCostDriver(provider: .pi, root: home.appendingPathComponent(".pi/agent/sessions"),
                             format: .pi)
    }

    public static func grok(home: URL = AgentHome.directory) -> TranscriptCostDriver {
        TranscriptCostDriver(provider: .grok, root: home.appendingPathComponent(".grok/sessions"),
                             format: .grok, fileName: "updates.jsonl")
    }

    public static func copilot(home: URL = AgentHome.directory) -> TranscriptCostDriver {
        TranscriptCostDriver(provider: .copilot,
                             root: home.appendingPathComponent(".copilot/session-state"),
                             format: .copilot, fileName: "events.jsonl")
    }

    public var isAvailable: Bool { FileManager.default.fileExists(atPath: root.path) }

    public func snapshot(from: String, to: String) async -> CostSnapshot {
        guard isAvailable, let start = LocalDay.date(from: from) else { return .empty }
        let records = await cache.records(in: root, fileName: fileName, format: format, since: start)
        return CostSnapshot(records: records, from: from, to: to)
    }
}

public enum AgentHome {
    public static var directory: URL { FileManager.default.homeDirectoryForCurrentUser }
}

/// 追従モードでは 1 分ごとに呼ばれるので、変わっていないファイルは読み直さない。
actor TranscriptRecordCache {
    private struct Entry {
        let modified: Date
        let size: Int
        let records: [AgentUsageRecord]
    }

    private var entries: [String: Entry] = [:]

    func records(
        in root: URL, fileName: String?, format: TranscriptFormat, since start: Date
    ) -> [AgentUsageRecord] {
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .contentModificationDateKey, .fileSizeKey]
        guard let files = FileManager.default.enumerator(
            at: root, includingPropertiesForKeys: Array(keys)) else { return [] }
        var result: [AgentUsageRecord] = []
        var found = Set<String>()
        for case let url as URL in files {
            guard fileName.map({ $0 == url.lastPathComponent }) ?? (url.pathExtension == "jsonl"),
                  let values = try? url.resourceValues(forKeys: keys), values.isRegularFile == true,
                  let modified = values.contentModificationDate, let size = values.fileSize
            else { continue }
            found.insert(url.path)
            // 追記専用なので、期間より前に最後の書き込みがあったファイルに期間内の記録は無い。
            guard modified >= start else { continue }
            if let entry = entries[url.path], entry.modified == modified, entry.size == size {
                result += entry.records
                continue
            }
            let records = Self.parse(url, format: format)
            entries[url.path] = Entry(modified: modified, size: size, records: records)
            result += records
        }
        entries = entries.filter { found.contains($0.key) }
        return result
    }

    private static func parse(_ url: URL, format: TranscriptFormat) -> [AgentUsageRecord] {
        guard let data = try? Data(contentsOf: url, options: .mappedIfSafe) else { return [] }
        let marker = Data(format.marker.utf8)
        return data.split(separator: UInt8(ascii: "\n")).flatMap { line -> [AgentUsageRecord] in
            guard line.range(of: marker) != nil,
                  let object = try? JSONSerialization.jsonObject(with: line) as? [String: Any]
            else { return [] }
            return format.records(from: object)
        }
    }
}
