import Foundation
import TokfuelCore

/// Claude Code が自分の画面のために残している `.claude.json`。上限の残りはここにしか無く、読むだけなら
/// サインイン情報にも通信にも触れずに済む。名前やメールアドレスも入っているが、使わないので取り出さない。
enum ClaudeAccountFile {
    static func url(forConfigDirectory directory: URL) -> URL {
        // 既定のフォルダのときだけ、フォルダの中ではなくホーム直下に置かれる。
        let inside = directory.appendingPathComponent(".claude.json")
        guard directory.lastPathComponent == ".claude",
              !FileManager.default.fileExists(atPath: inside.path) else { return inside }
        return directory.deletingLastPathComponent().appendingPathComponent(".claude.json")
    }

    static func reading(at url: URL) -> SourceReading {
        guard let data = try? Data(contentsOf: url),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return SourceReading() }
        let owner = root["oauthAccount"] as? [String: Any] ?? [:]
        let plan = JSONValue.text(owner["organizationType"])
        let limits = limits(root["cachedUsageUtilization"] as? [String: Any],
                            owner: JSONValue.text(owner["accountUuid"]))
        // 5 時間や週の枠で区切られる契約は定額。Enterprise には両方の契約があり、名前だけでは決まらない。
        let hasWindows = limits?.windows.contains { $0.duration != nil } ?? false
        let isFlat = hasWindows || ["claude_pro", "claude_max", "claude_team"].contains(plan)
        return SourceReading(
            limits: limits, plan: plan.map(PlanName.display), billing: isFlat ? .subscription : .metered,
            rates: rates(root["additionalModelCostsCache"] as? [String: Any] ?? [:]))
    }

    private static func limits(_ cache: [String: Any]?, owner: String?) -> LimitStatus? {
        // サインインし直した直後は、前のアカウントの残りが入ったままになっている。
        guard let cache, JSONValue.text(cache["accountUuid"]) == owner,
              let fetched = JSONValue.amount(cache["fetchedAtMs"]),
              let usage = cache["utilization"] as? [String: Any] else { return nil }
        var windows: [LimitStatus.Window] = []
        for limit in usage["limits"] as? [[String: Any]] ?? [] {
            guard let kind = JSONValue.text(limit["kind"]),
                  let percent = JSONValue.amount(limit["percent_precise"]) ?? JSONValue.amount(limit["percent"])
            else { continue }
            let isSession = JSONValue.text(limit["group"]) == "session"
            let scope = scopeName(limit["scope"])
            let base = isSession ? "5時間" : "週"
            windows.append(LimitStatus.Window(
                id: [kind, scope].compactMap { $0 }.joined(separator: "|"),
                label: scope.map { "\(base)（\($0)）" } ?? base, usedPercent: percent,
                resetsAt: JSONValue.timestamp(limit["resets_at"]), duration: isSession ? 5 * 3_600 : 7 * 86_400))
        }
        if let spend = usage["spend"] as? [String: Any], spend["enabled"] as? Bool == true,
           spend["limit"] is [String: Any], let percent = JSONValue.amount(spend["percent"]) {
            // Enterprise のように枠ではなく金額で区切る契約は、ここにだけ残りが出る。
            windows.append(LimitStatus.Window(id: "spend", label: "利用額", usedPercent: percent,
                                              resetsAt: nil, duration: nil))
        }
        guard !windows.isEmpty else { return nil }
        return LimitStatus(windows: windows, checkedAt: Date(timeIntervalSince1970: fetched / 1_000))
    }

    /// 特定のモデルだけの枠。形は公開されていないので、名前らしいものだけを拾う。
    private static func scopeName(_ value: Any?) -> String? {
        if let text = JSONValue.text(value) { return text }
        guard let scope = value as? [String: Any] else { return nil }
        for key in ["display_name", "name", "model"] {
            if let text = JSONValue.text(scope[key]) { return text }
            if let nested = scope[key] as? [String: Any],
               let text = JSONValue.text(nested["display_name"]) ?? JSONValue.text(nested["name"]) { return text }
        }
        return nil
    }

    private static func rates(_ cache: [String: Any]) -> [String: ModelRate] {
        var rates: [String: ModelRate] = [:]
        for (model, value) in cache {
            guard let cost = value as? [String: Any],
                  let input = JSONValue.amount(cost["inputTokens"]), let output = JSONValue.amount(cost["outputTokens"]),
                  let read = JSONValue.amount(cost["promptCacheReadTokens"]),
                  let write = JSONValue.amount(cost["promptCacheWriteTokens"]) else { continue }
            rates[ModelPricing.canonicalName(model)] = ModelRate(
                input: input, cacheRead: read, cacheWrite: write,
                longCacheWrite: JSONValue.amount(cost["promptCacheWrite1hTokens"]) ?? input * 2, output: output)
        }
        return rates
    }
}

enum PlanName {
    /// `claude_enterprise` → `Enterprise`。知らない契約名も、読める形にしてそのまま見せる。
    static func display(_ raw: String) -> String {
        let name = raw.hasPrefix("claude_") ? String(raw.dropFirst("claude_".count)) : raw
        return name.split(separator: "_").map { $0.prefix(1).uppercased() + $0.dropFirst() }.joined(separator: " ")
    }
}
