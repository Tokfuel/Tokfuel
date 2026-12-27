import Foundation
import TokfuelCore

public enum RetokService {
    private final class ProcessHolder: @unchecked Sendable {
        private let lock = NSLock()
        private var process: Process?

        func install(_ process: Process) {
            lock.lock()
            self.process = process
            lock.unlock()
        }

        func clear() {
            lock.lock()
            process = nil
            lock.unlock()
        }

        func terminate() {
            lock.lock()
            let running = process
            lock.unlock()
            if running?.isRunning == true {
                running?.terminate()
            }
        }
    }

    public enum RetokError: LocalizedError {
        case scriptMissing
        case pythonMissing
        case runFailed(String)

        public var errorDescription: String? {
            switch self {
            case .scriptMissing: return "同梱の retok スクリプトが見つかりません"
            case .pythonMissing: return "python3 が見つかりません（Xcode Command Line Tools が必要です）"
            case .runFailed(let msg): return "retok の実行に失敗しました: \(msg)"
            }
        }
    }

    // retok は 0 件のとき専用の終了コードを持たず、ロケール済みの文を stderr に出して
    // exit 1 するだけ。同梱物を改変できないので、文面で空と本当の失敗を見分ける。
    static func isNoTranscriptsMessage(_ stderr: String, localesDir: URL?) -> Bool {
        let text = stderr.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return false }
        var known: Set<String> = ["No transcripts found in the selected period."]
        if let localesDir,
           let files = try? FileManager.default.contentsOfDirectory(
               at: localesDir, includingPropertiesForKeys: nil) {
            for file in files where file.pathExtension == "json" {
                guard let data = try? Data(contentsOf: file),
                      let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                      let message = json["no_transcripts"] as? String else { continue }
                known.insert(message)
            }
        }
        return known.contains(text)
    }

    private static func findPython() -> String? {
        let candidates = [
            "/opt/homebrew/bin/python3",
            "/usr/local/bin/python3",
            "/usr/bin/python3"
        ]
        for path in candidates where FileManager.default.isExecutableFile(atPath: path) {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: path)
            p.arguments = ["-c", "pass"]
            p.standardError = FileHandle.nullDevice
            p.standardOutput = FileHandle.nullDevice
            do {
                try p.run()
                p.waitUntilExit()
                if p.terminationStatus == 0 { return path }
            } catch { continue }
        }
        return nil
    }

    /// retok の `--days N` は「今から N×24 時間」なので、そのまま使うとモデル別やトークンに前日分が混ざり、
    /// 日別の合計と食い違う。同梱の retok は編集できないため、窓の計算だけを差し替えて呼び出す。
    static let launcher = """
    import importlib.util, sys
    from datetime import datetime, timezone
    path, start = sys.argv.pop(1), float(sys.argv.pop(1))
    spec = importlib.util.spec_from_file_location("retok", path)
    retok = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(retok)
    retok.timedelta = lambda days: datetime.now(timezone.utc) - datetime.fromtimestamp(start, timezone.utc)
    retok.main()
    """

    static func windowStart(days: Int, now: Date = Date(), calendar: Calendar = .current) -> Date {
        let today = calendar.startOfDay(for: now)
        return calendar.date(byAdding: .day, value: -(days - 1), to: today) ?? today
    }

    public static func run(days: Int, lang: String, projectsDir: URL? = nil, provider: String? = nil) async throws -> RetokReport {
        guard let script = Bundle.module.url(forResource: "retok", withExtension: "py") else {
            throw RetokError.scriptMissing
        }
        guard let python = findPython() else {
            throw RetokError.pythonMissing
        }

        let holder = ProcessHolder()
        let worker = Task.detached(priority: .utility) {
            try Task.checkCancellation()
            let process = Process()
            holder.install(process)
            defer { holder.clear() }
            process.executableURL = URL(fileURLWithPath: python)
            // -B が無いと署名済みのアプリバンドル内に __pycache__ を書き、署名を壊す。
            var arguments = ["-B", "-c", launcher, script.path,
                             "\(windowStart(days: days).timeIntervalSince1970)", "--json", "--days", "\(days)", "--lang", lang]
            if let projectsDir {
                arguments += ["--dirs", projectsDir.path]
            }
            if let provider {
                arguments += ["--provider", provider]
            }
            process.arguments = arguments
            let stdout = Pipe()
            let stderr = Pipe()
            process.standardOutput = stdout
            process.standardError = stderr
            let stdoutReader = Task.detached {
                stdout.fileHandleForReading.readDataToEndOfFile()
            }
            let stderrReader = Task.detached {
                stderr.fileHandleForReading.readDataToEndOfFile()
            }
            try process.run()
            if Task.isCancelled { process.terminate() }
            process.waitUntilExit()
            let data = await stdoutReader.value
            let errorData = await stderrReader.value
            try Task.checkCancellation()
            guard process.terminationStatus == 0 else {
                let msg = String(data: errorData, encoding: .utf8) ?? "unknown"
                if isNoTranscriptsMessage(
                    msg, localesDir: script.deletingLastPathComponent().appendingPathComponent("locales")) {
                    return RetokReport.empty(periodDays: days)
                }
                throw RetokError.runFailed(String(msg.prefix(200)))
            }
            return try JSONDecoder().decode(RetokReport.self, from: data)
        }
        return try await withTaskCancellationHandler {
            try await worker.value
        } onCancel: {
            worker.cancel()
            holder.terminate()
        }
    }
}
