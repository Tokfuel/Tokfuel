import Foundation
import TokfuelCore

/// 各 CLI の履歴形式の読み方は T3 Code（MIT, © T3 Tools Inc.）の実装を参考にした。
public enum TranscriptFormat: Sendable {
    case pi, grok, copilot

    /// 会話本文の行まで JSON として解くと重いので、使用量の行だけを先に選り分ける目印。
    var marker: String {
        switch self {
        case .pi: return "\"usage\""
        case .grok: return "\"turn_completed\""
        case .copilot: return "\"session.usage_record\""
        }
    }

    public func records(from object: [String: Any]) -> [AgentUsageRecord] {
        switch self {
        case .pi: return Self.piRecord(object).map { [$0] } ?? []
        case .grok: return Self.grokRecords(object)
        case .copilot: return Self.copilotRecord(object).map { [$0] } ?? []
        }
    }

    private static func piRecord(_ entry: [String: Any]) -> AgentUsageRecord? {
        guard let id = JSONValue.text(entry["id"]),
              let rawTimestamp = JSONValue.text(entry["timestamp"]),
              let timestamp = JSONValue.timestamp(rawTimestamp) else { return nil }
        let source: [String: Any]
        switch entry["type"] as? String {
        case "message":
            guard let message = entry["message"] as? [String: Any],
                  ["assistant", "toolResult"].contains(message["role"] as? String) else { return nil }
            source = message
        case "usage", "compaction", "branch_summary":
            source = entry
        default:
            return nil
        }
        guard let usage = source["usage"] as? [String: Any] else { return nil }
        // "faux" は Pi のテスト用プロバイダで、請求されない作り物の値が入る。
        let vendor = JSONValue.text(source["provider"])
        guard vendor != "faux" else { return nil }
        let model = JSONValue.text(source["responseModel"]) ?? JSONValue.text(source["model"])
            ?? "ツール・要約"
        // Pi は単価不明のとき 0 を書くので、0 を「無料」とは読まない。
        let cost = JSONValue.amount((usage["cost"] as? [String: Any])?["total"])
            .flatMap { $0 > 0 ? $0 : nil }
        let tokens = TokenUsage(input: JSONValue.count(usage["input"]),
                                cacheRead: JSONValue.count(usage["cacheRead"]),
                                cacheWrite: JSONValue.count(usage["cacheWrite"]),
                                output: JSONValue.count(usage["output"]))
        guard tokens.total > 0 || cost != nil else { return nil }
        return AgentUsageRecord(timestamp: timestamp, model: model, tokens: tokens, cost: cost,
                                dedupeKey: "\(id)|\(rawTimestamp)|\(vendor ?? "")|\(model)")
    }

    private static func copilotRecord(_ entry: [String: Any]) -> AgentUsageRecord? {
        guard entry["type"] as? String == "session.usage_record",
              let id = JSONValue.text(entry["id"]),
              let timestamp = JSONValue.timestamp(entry["timestamp"]),
              let usage = (entry["data"] as? [String: Any])?["usage"] as? [String: Any],
              let model = JSONValue.text(usage["model"]) else { return nil }
        let tokens = inclusiveTokens(
            input: usage["inputTokens"], cacheRead: usage["cacheReadTokens"],
            cacheWrite: usage["cacheWriteTokens"], output: usage["outputTokens"])
        guard tokens.total > 0 else { return nil }
        // Copilot が持つ cost はプレミアムリクエスト数でドルではないので、金額にしない。
        return AgentUsageRecord(timestamp: timestamp, model: model, tokens: tokens, cost: nil,
                                dedupeKey: id)
    }

    private static let grokTicksPerDollar = 10_000_000_000.0

    private static func grokRecords(_ entry: [String: Any]) -> [AgentUsageRecord] {
        guard let params = entry["params"] as? [String: Any],
              let update = params["update"] as? [String: Any],
              update["sessionUpdate"] as? String == "turn_completed",
              let usage = update["usage"] as? [String: Any],
              let timestamp = grokTimestamp(entry: entry, params: params) else { return [] }

        let byModel = (usage["modelUsage"] as? [String: Any] ?? [:])
            .compactMap { model, raw -> (model: String, tokens: TokenUsage, cost: Double?)? in
                guard !model.isEmpty, let raw = raw as? [String: Any] else { return nil }
                let tokens = grokTokens(raw)
                return tokens.total > 0 ? (model, tokens, grokCost(raw)) : nil
            }
        let turnCost = grokCost(usage)
        let parts = byModel.isEmpty
            ? [(model: "grok", tokens: grokTokens(usage), cost: turnCost)].filter { $0.tokens.total > 0 }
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
            return AgentUsageRecord(
                timestamp: timestamp, model: part.model, tokens: part.tokens, cost: cost,
                dedupeKey: prompt.map {
                    "\(session)|\($0)|\(timestamp.timeIntervalSince1970)|\(part.model)"
                })
        }
    }

    private static func grokTimestamp(entry: [String: Any], params: [String: Any]) -> Date? {
        if let millis = JSONValue.amount(
            (params["_meta"] as? [String: Any])?["agentTimestampMs"]) {
            return Date(timeIntervalSince1970: millis / 1_000)
        }
        return JSONValue.amount(entry["timestamp"]).map {
            Date(timeIntervalSince1970: $0 > 1e12 ? $0 / 1_000 : $0)
        }
    }

    private static func grokCost(_ usage: [String: Any]) -> Double? {
        JSONValue.amount(usage["costUsdTicks"]).map { $0 / grokTicksPerDollar }
    }

    private static func grokTokens(_ usage: [String: Any]) -> TokenUsage {
        inclusiveTokens(input: usage["inputTokens"], cacheRead: usage["cachedReadTokens"],
                        cacheWrite: usage["cacheCreationTokens"], output: usage["outputTokens"])
    }

    /// input にキャッシュぶんが含まれる形式を、重ならない 4 区分へ直す。
    private static func inclusiveTokens(
        input: Any?, cacheRead: Any?, cacheWrite: Any?, output: Any?
    ) -> TokenUsage {
        let total = JSONValue.count(input)
        let read = min(total, JSONValue.count(cacheRead))
        let write = min(total - read, JSONValue.count(cacheWrite))
        return TokenUsage(input: total - read - write, cacheRead: read, cacheWrite: write,
                          output: JSONValue.count(output))
    }
}
