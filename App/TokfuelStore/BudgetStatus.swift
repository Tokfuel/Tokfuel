import Foundation
import TokfuelCore

public struct BudgetStatus: Equatable, Sendable {
    public enum Scope: Sendable { case day, month }

    public let scope: Scope
    public let spend: Double
    public let limit: Double
    public let level: BudgetLevel

    public init(scope: Scope, spend: Double, limit: Double, warnPercent: Int) {
        self.scope = scope
        self.spend = spend
        self.limit = limit
        level = BudgetLevel(spend: spend, limit: limit, warnPercent: warnPercent)
    }

    public var title: String { scope == .day ? "今日の予算" : "今月の予算" }
    public var usedFraction: Double { min(max(spend / limit, 0), 1) }
    public var remainingFraction: Double { 1 - usedFraction }
    public var summary: String {
        level == .over ? "\(Money.format(spend - limit)) 超過" : "残り \(Money.format(limit - spend))"
    }
}

extension UsageStore {
    public var dailyBudget: BudgetStatus? {
        guard settings.dailyBudgetLimit > 0 else { return nil }
        return BudgetStatus(scope: .day, spend: todayCost, limit: settings.dailyBudgetLimitUSD,
                            warnPercent: settings.budgetWarnPercent)
    }

    public var monthlyBudget: BudgetStatus? {
        guard settings.budgetLimit > 0 else { return nil }
        return BudgetStatus(scope: .month, spend: monthCost, limit: settings.budgetLimitUSD,
                            warnPercent: settings.budgetWarnPercent)
    }

    /// アイコンのゲージは 1 つしか出せないので、先に底をつくほうを見せる。
    public var tightestBudget: BudgetStatus? {
        [dailyBudget, monthlyBudget].compactMap { $0 }.min { $0.remainingFraction < $1.remainingFraction }
    }
}
