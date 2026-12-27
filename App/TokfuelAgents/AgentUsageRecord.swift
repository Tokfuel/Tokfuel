import Foundation
import TokfuelCore

public struct AgentUsageRecord: Sendable, Equatable {
    public let date: String
    public let model: String
    public let tokens: TokenUsage
    /// nil は「履歴に金額が無い」。推測の単価で埋めず、トークン数だけを出す。
    public let cost: Double?
    /// セッションの分岐や再開で同じ記録が別ファイルへ写されるため、横断で 1 回だけ数えるのに使う。
    public let dedupeKey: String?

    public init(timestamp: Date, model: String, tokens: TokenUsage, cost: Double?, dedupeKey: String?) {
        self.date = LocalDay.string(from: timestamp)
        self.model = model
        self.tokens = tokens
        self.cost = cost
        self.dedupeKey = dedupeKey
    }
}

extension CostSnapshot {
    init(records: some Sequence<AgentUsageRecord>, from: String, to: String) {
        self.init()
        var seen = Set<String>()
        for record in records where record.date >= from && record.date <= to {
            if let key = record.dedupeKey, !seen.insert(key).inserted { continue }
            tokensByModel[record.model, default: TokenUsage()] += record.tokens
            guard let cost = record.cost else { continue }
            daily[record.date, default: 0] += cost
            byModel[record.model, default: 0] += cost
        }
    }
}

enum JSONValue {
    static func count(_ value: Any?) -> Int {
        guard let number = value as? NSNumber, number.doubleValue.isFinite,
              number.doubleValue > 0, number.doubleValue < 1e15 else { return 0 }
        return number.intValue
    }

    static func amount(_ value: Any?) -> Double? {
        guard let number = value as? NSNumber, number.doubleValue.isFinite,
              number.doubleValue >= 0 else { return nil }
        return number.doubleValue
    }

    static func text(_ value: Any?) -> String? {
        (value as? String).flatMap { $0.isEmpty ? nil : $0 }
    }

    static func timestamp(_ value: Any?) -> Date? {
        guard let text = value as? String else { return nil }
        return (try? Date(text, strategy: .iso8601.year().month().day()
            .time(includingFractionalSeconds: true)))
            ?? (try? Date(text, strategy: .iso8601))
    }
}
