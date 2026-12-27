import Foundation
import TokfuelCore

/// 履歴ファイルを追記分だけ読み、読んだ結果を手元に残す。
///
/// 残すのは速さのためだけではない。Claude Code は 30 日を過ぎた履歴を消すので、残しておかないと
/// 「今年」や先月との比較が、消えたぶんだけ小さく出てしまう。
actor TranscriptArchive<Parser: TranscriptParser> {
    private struct FileRecord: Codable {
        var modified: Date
        var offset: UInt64
        var parser: Parser
        var entries: [UsageEntry]
    }

    private struct Archive: Codable {
        /// 読み取り方を変えたら上げる。古い保存分は捨てて読み直す。
        static var currentVersion: Int { 1 }
        var version = currentVersion
        var files: [String: FileRecord] = [:]
    }

    private let storeURL: URL?
    private let fileName: String?
    private var archive: Archive
    private var hasUnsavedChanges = false
    private var lastSaved = Date.distantPast

    private static var chunkSize: Int { 4 << 20 }
    static var retention: TimeInterval { 730 * 86_400 }
    /// 全件を書き直すので、使っている間ずっと走ると重い。保存が遅れても、次の起動で続きから読み直せる。
    private static var saveInterval: TimeInterval { 15 * 60 }

    init(storeURL: URL?, fileName: String?) {
        self.storeURL = storeURL
        self.fileName = fileName
        let stored = storeURL.flatMap { try? Data(contentsOf: $0) }
            .flatMap { try? JSONDecoder().decode(Archive.self, from: $0) }
        archive = stored.flatMap { $0.version == Archive.currentVersion ? $0 : nil } ?? Archive()
    }

    func read(under root: URL, now: Date = Date()) -> SourceReading {
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .contentModificationDateKey, .fileSizeKey]
        let files = FileManager.default.enumerator(at: root, includingPropertiesForKeys: Array(keys))
        while let url = files?.nextObject() as? URL {
            guard fileName.map({ $0 == url.lastPathComponent }) ?? (url.pathExtension == "jsonl"),
                  let values = try? url.resourceValues(forKeys: keys), values.isRegularFile == true,
                  let modified = values.contentModificationDate, let size = values.fileSize
            else { continue }
            update(url, modified: modified, size: UInt64(size))
        }
        saveIfNeeded(now: now)
        let latest = archive.files.values.filter { $0.parser.limits != nil }
            .max { ($0.parser.limits?.checkedAt ?? .distantPast) < ($1.parser.limits?.checkedAt ?? .distantPast) }
        return SourceReading(entries: archive.files.values.flatMap(\.entries),
                             limits: latest?.parser.limits, plan: latest?.parser.plan,
                             // 契約の種類が書かれるのは ChatGPT のプランで使ったときだけで、API キーでは空になる。
                             billing: latest?.parser.plan == nil ? nil : .subscription)
    }

    private func update(_ url: URL, modified: Date, size: UInt64) {
        let known = archive.files[url.path]
        if let known, known.modified == modified, known.offset <= size { return }
        // 追記専用の形式なので、縮んでいたら別物に書き換わっている。続きからは読めない。
        var record = known.flatMap { $0.offset <= size ? $0 : nil }
            ?? FileRecord(modified: modified, offset: 0, parser: Parser(), entries: [])
        guard let handle = try? FileHandle(forReadingFrom: url) else { return }
        defer { try? handle.close() }
        guard (try? handle.seek(toOffset: record.offset)) != nil else { return }

        // 1 本で数百 MB ある履歴もある。一度に読んだり、解いた JSON を最後まで抱えたりすると、
        // 初回の読み込みだけでメモリを何 GB も使う。
        var pending = Data()
        var isReading = true
        while isReading {
            isReading = autoreleasepool {
                guard let chunk = try? handle.read(upToCount: Self.chunkSize), !chunk.isEmpty else { return false }
                pending.append(chunk)
                // 書き込み途中の最終行は、次に読むときまで残しておく。
                guard let newline = pending.lastIndex(of: UInt8(ascii: "\n")) else { return true }
                let end = pending.index(after: newline)
                Self.append(pending[..<end], to: &record)
                record.offset += UInt64(pending.distance(from: pending.startIndex, to: end))
                pending = Data(pending[end...])
                return true
            }
        }
        record.modified = modified
        archive.files[url.path] = record
        hasUnsavedChanges = true
    }

    private static func append(_ lines: Data, to record: inout FileRecord) {
        let markers = Parser.markers.map { Data($0.utf8) }
        for line in lines.split(separator: UInt8(ascii: "\n")) {
            guard markers.contains(where: { line.range(of: $0) != nil }),
                  let object = try? JSONSerialization.jsonObject(with: line) as? [String: Any]
            else { continue }
            // 1 つの応答が続けて何行にも書かれる形式があり、そのまま残すと保存データが倍以上になる。
            for entry in record.parser.entries(from: object)
            where entry.key == nil || entry.key != record.entries.last?.key {
                record.entries.append(entry)
            }
        }
    }

    private func saveIfNeeded(now: Date) {
        guard let storeURL, hasUnsavedChanges, now.timeIntervalSince(lastSaved) >= Self.saveInterval
        else { return }
        let limit = now.addingTimeInterval(-Self.retention)
        for path in archive.files.keys { archive.files[path]?.entries.removeAll { $0.timestamp < limit } }
        guard let data = try? JSONEncoder().encode(archive) else { return }
        try? FileManager.default.createDirectory(
            at: storeURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        guard (try? data.write(to: storeURL, options: .atomic)) != nil else { return }
        hasUnsavedChanges = false
        lastSaved = now
    }
}
