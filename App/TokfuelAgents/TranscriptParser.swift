import Foundation
import TokfuelCore

/// 追記された続きから読めるよう、前の行で決まった状態（モデルや作業ディレクトリ）ごと保存できる形にする。
protocol TranscriptParser: Codable, Sendable {
    init()
    /// 会話本文の行まで JSON として解くと重いので、使う行だけを先に選り分ける目印。
    static var markers: [String] { get }
    mutating func entries(from line: [String: Any]) -> [UsageEntry]
    var limits: LimitStatus? { get }
    var plan: String? { get }
}

extension TranscriptParser {
    var limits: LimitStatus? { nil }
    var plan: String? { nil }
}

/// input にキャッシュぶんが含まれる形式を、重ならない区分へ直す。
private func inclusiveTokens(input: Any?, cacheRead: Any?, cacheWrite: Any?, output: Any?) -> TokenUsage {
    let total = JSONValue.count(input)
    let read = min(total, JSONValue.count(cacheRead))
    let write = min(total - read, JSONValue.count(cacheWrite))
    return TokenUsage(input: total - read - write, cacheRead: read, cacheWrite: write,
                      output: JSONValue.count(output))
}

struct ClaudeParser: TranscriptParser {
    static let markers = ["\"usage\""]

    /// セッション中に cd しても別プロジェクトに割れないよう、最初の場所で固定する。
    private var project: String?

    mutating func entries(from line: [String: Any]) -> [UsageEntry] {
        guard line["type"] as? String == "assistant",
              let message = line["message"] as? [String: Any],
              let usage = message["usage"] as? [String: Any],
              let id = JSONValue.text(message["id"]),
              let model = JSONValue.text(message["model"]), model != "<synthetic>",
              let timestamp = JSONValue.timestamp(line["timestamp"]) else { return [] }
        project = project ?? JSONValue.text(line["cwd"])
        let creation = usage["cache_creation"] as? [String: Any]
        let tokens = TokenUsage(
            input: JSONValue.count(usage["input_tokens"]),
            cacheRead: JSONValue.count(usage["cache_read_input_tokens"]),
            cacheWrite: JSONValue.count(usage["cache_creation_input_tokens"]),
            longCacheWrite: JSONValue.count(creation?["ephemeral_1h_input_tokens"]),
            output: JSONValue.count(usage["output_tokens"]))
        guard tokens.total > 0 else { return [] }
        // 1 つの応答は同じ id と同じ usage で複数行に分けて書かれる。
        return [UsageEntry(timestamp: timestamp, agent: .claude, project: project, model: model,
                           tokens: tokens, isFast: usage["speed"] as? String == "fast", key: id)]
    }
}

struct CodexParser: TranscriptParser {
    static let markers = ["\"session_meta\"", "\"turn_context\"", "\"token_count\""]

    private var session: String?
    private var project: String?
    private var model: String?
    private(set) var limits: LimitStatus?
    private(set) var plan: String?

    mutating func entries(from line: [String: Any]) -> [UsageEntry] {
        guard let payload = line["payload"] as? [String: Any] else { return [] }
        switch line["type"] as? String {
        case "session_meta":
            session = session ?? JSONValue.text(payload["session_id"]) ?? JSONValue.text(payload["id"])
            project = project ?? JSONValue.text(payload["cwd"])
            return []
        case "turn_context":
            model = JSONValue.text(payload["model"]) ?? model
            return []
        case "event_msg" where payload["type"] as? String == "token_count":
            readLimits(payload["rate_limits"], at: JSONValue.timestamp(line["timestamp"]))
            guard let info = payload["info"] as? [String: Any],
                  let last = info["last_token_usage"] as? [String: Any],
                  let rawTimestamp = JSONValue.text(line["timestamp"]),
                  let timestamp = JSONValue.timestamp(rawTimestamp) else { return [] }
            let tokens = inclusiveTokens(
                input: last["input_tokens"], cacheRead: last["cached_input_tokens"],
                cacheWrite: last["cache_write_input_tokens"], output: last["output_tokens"])
            guard tokens.total > 0 else { return [] }
            // 再開したセッションは過去の行を写す。累計は 1 リクエストごとに必ず増えるので、同じ行の目印になる。
            let total = JSONValue.count((info["total_token_usage"] as? [String: Any])?["total_tokens"])
            return [UsageEntry(timestamp: timestamp, agent: .codex, project: project,
                               model: model ?? "モデル不明", tokens: tokens,
                               key: "\(session ?? "")|\(rawTimestamp)|\(total)")]
        default:
            return []
        }
    }

    private mutating func readLimits(_ value: Any?, at date: Date?) {
        // 特定のモデルだけの枠も同じ場所に書かれるので、契約全体の枠だけを採る。
        guard let raw = value as? [String: Any], let date,
              ["codex", nil].contains(JSONValue.text(raw["limit_id"])) else { return }
        plan = JSONValue.text(raw["plan_type"]).map(PlanName.display) ?? plan
        let windows = ["primary", "secondary"].compactMap { key -> LimitStatus.Window? in
            guard let window = raw[key] as? [String: Any],
                  let percent = JSONValue.amount(window["used_percent"]) else { return nil }
            let minutes = JSONValue.count(window["window_minutes"])
            return LimitStatus.Window(
                id: key, label: Self.label(minutes: minutes), usedPercent: percent,
                resetsAt: JSONValue.amount(window["resets_at"]).map { Date(timeIntervalSince1970: $0) },
                duration: minutes > 0 ? Double(minutes) * 60 : nil)
        }
        if !windows.isEmpty { limits = LimitStatus(windows: windows, checkedAt: date) }
    }

    private static func label(minutes: Int) -> String {
        switch minutes {
        case 0: return "上限"
        case 10_080: return "週"
        case 1_440...: return "\(minutes / 1_440)日"
        case 60...: return "\(minutes / 60)時間"
        default: return "\(minutes)分"
        }
    }
}

struct PiParser: TranscriptParser {
    static let markers = ["\"usage\"", "\"session\""]

    private var project: String?

    mutating func entries(from line: [String: Any]) -> [UsageEntry] {
        let source: [String: Any]
        switch line["type"] as? String {
        case "session":
            project = project ?? JSONValue.text(line["cwd"])
            return []
        case "message":
            guard let message = line["message"] as? [String: Any],
                  ["assistant", "toolResult"].contains(message["role"] as? String) else { return [] }
            source = message
        case "usage", "compaction", "branch_summary":
            source = line
        default:
            return []
        }
        // "faux" は Pi のテスト用プロバイダで、請求されない作り物の値が入る。
        guard let id = JSONValue.text(line["id"]),
              let rawTimestamp = JSONValue.text(line["timestamp"]),
              let timestamp = JSONValue.timestamp(rawTimestamp),
              let usage = source["usage"] as? [String: Any],
              source["provider"] as? String != "faux" else { return [] }
        let model = JSONValue.text(source["responseModel"]) ?? JSONValue.text(source["model"])
            ?? "ツールと要約"
        // Pi は単価不明のとき 0 を書くので、0 を「無料」とは読まない。
        let cost = JSONValue.amount((usage["cost"] as? [String: Any])?["total"]).flatMap { $0 > 0 ? $0 : nil }
        let tokens = TokenUsage(input: JSONValue.count(usage["input"]),
                                cacheRead: JSONValue.count(usage["cacheRead"]),
                                cacheWrite: JSONValue.count(usage["cacheWrite"]),
                                longCacheWrite: JSONValue.count(usage["cacheWrite1h"]),
                                output: JSONValue.count(usage["output"]))
        guard tokens.total > 0 || cost != nil else { return [] }
        return [UsageEntry(timestamp: timestamp, agent: .pi, project: project, model: model,
                           tokens: tokens, reportedCost: cost, key: "\(id)|\(rawTimestamp)|\(model)")]
    }
}

struct CopilotParser: TranscriptParser {
    static let markers = ["\"session.usage_record\"", "\"session.start\""]

    private var project: String?

    mutating func entries(from line: [String: Any]) -> [UsageEntry] {
        let data = line["data"] as? [String: Any]
        if line["type"] as? String == "session.start" {
            project = project ?? JSONValue.text((data?["context"] as? [String: Any])?["cwd"])
            return []
        }
        guard line["type"] as? String == "session.usage_record",
              let id = JSONValue.text(line["id"]),
              let timestamp = JSONValue.timestamp(line["timestamp"]),
              let usage = data?["usage"] as? [String: Any],
              let model = JSONValue.text(usage["model"]) else { return [] }
        let tokens = inclusiveTokens(
            input: usage["inputTokens"], cacheRead: usage["cacheReadTokens"],
            cacheWrite: usage["cacheWriteTokens"], output: usage["outputTokens"])
        guard tokens.total > 0 else { return [] }
        // Copilot が持つ cost はプレミアムリクエスト数でドルではないので、使わずに単価から計算する。
        return [UsageEntry(timestamp: timestamp, agent: .copilot, project: project, model: model,
                           tokens: tokens, key: id)]
    }
}

struct GrokParser: TranscriptParser {
    static let markers = ["\"turn_completed\""]
    private static let ticksPerDollar = 10_000_000_000.0

    mutating func entries(from line: [String: Any]) -> [UsageEntry] {
        guard let params = line["params"] as? [String: Any],
              let update = params["update"] as? [String: Any],
              update["sessionUpdate"] as? String == "turn_completed",
              let usage = update["usage"] as? [String: Any],
              let timestamp = Self.timestamp(line: line, params: params) else { return [] }

        let byModel = (usage["modelUsage"] as? [String: Any] ?? [:])
            .compactMap { model, raw -> (model: String, tokens: TokenUsage, cost: Double?)? in
                guard !model.isEmpty, let raw = raw as? [String: Any] else { return nil }
                let tokens = Self.tokens(raw)
                return tokens.total > 0 ? (model, tokens, Self.cost(raw)) : nil
            }
        let turnCost = Self.cost(usage)
        let parts = byModel.isEmpty
            ? [(model: "grok", tokens: Self.tokens(usage), cost: turnCost)].filter { $0.tokens.total > 0 }
            : byModel

        // モデル別の金額が欠けているぶんは、ターン合計の残りをトークン比で割り振る。
        let known = parts.compactMap(\.cost).reduce(0, +)
        let unknownTokens = parts.filter { $0.cost == nil }.reduce(0) { $0 + $1.tokens.total }
        let session = JSONValue.text(params["sessionId"]) ?? ""
        let prompt = JSONValue.text(update["prompt_id"])
        return parts.map { part in
            let cost = part.cost ?? turnCost.map {
                max(0, $0 - known) * Double(part.tokens.total) / Double(max(unknownTokens, 1))
            }
            return UsageEntry(
                timestamp: timestamp, agent: .grok, model: part.model, tokens: part.tokens,
                reportedCost: cost,
                key: prompt.map { "\(session)|\($0)|\(timestamp.timeIntervalSince1970)|\(part.model)" })
        }
    }

    private static func timestamp(line: [String: Any], params: [String: Any]) -> Date? {
        if let millis = JSONValue.amount((params["_meta"] as? [String: Any])?["agentTimestampMs"]) {
            return Date(timeIntervalSince1970: millis / 1_000)
        }
        return JSONValue.amount(line["timestamp"]).map {
            Date(timeIntervalSince1970: $0 > 1e12 ? $0 / 1_000 : $0)
        }
    }

    private static func cost(_ usage: [String: Any]) -> Double? {
        JSONValue.amount(usage["costUsdTicks"]).map { $0 / ticksPerDollar }
    }

    private static func tokens(_ usage: [String: Any]) -> TokenUsage {
        inclusiveTokens(input: usage["inputTokens"], cacheRead: usage["cachedReadTokens"],
                        cacheWrite: usage["cacheCreationTokens"], output: usage["outputTokens"])
    }
}
