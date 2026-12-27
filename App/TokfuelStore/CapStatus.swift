import Foundation
import TokfuelCore
import TokfuelSettings

/// キャップを今の利用に当てはめた結果。
public struct CapStatus: Identifiable, Equatable, Sendable {
    public let cap: UsageCap
    public let title: String
    /// コストなら米ドル、トークンなら個数。
    public let used: Double
    public let limit: Double
    public let level: BudgetLevel
    /// 単価が分からず、金額に入れられなかった利用がある。
    public let hasUnpriced: Bool
    /// 対象が定額のアカウントだけで、コストでは測れない。0 のまま黙っていると、見張れていると誤解される。
    public let isUnmeasurable: Bool
    public let interval: DateInterval

    public var id: UUID { cap.id }
    public var fraction: Double { limit > 0 ? used / limit : 0 }
    public var usedText: String { Self.text(used, cap.metric) }
    public var limitText: String { Self.text(limit, cap.metric) }

    public init(cap: UsageCap, title: String, used: Double, limit: Double, hasUnpriced: Bool = false,
                isUnmeasurable: Bool = false, interval: DateInterval) {
        self.cap = cap
        self.title = title
        self.used = used
        self.limit = limit
        self.hasUnpriced = hasUnpriced
        self.isUnmeasurable = isUnmeasurable
        self.interval = interval
        level = BudgetLevel(spend: used, limit: limit, warnPercent: cap.warnPercent)
    }

    private static func text(_ value: Double, _ metric: UsageMetric) -> String {
        metric == .cost ? Money.format(value) : TokenUsage.format(Int(value))
    }
}
