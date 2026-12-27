import Foundation

public enum BudgetLevel: Int, Comparable, Sendable {
    case ok = 0
    case warning = 1
    case over = 2

    public init(spend: Double, limit: Double, warnPercent: Int) {
        guard limit > 0 else { self = .ok; return }
        self = spend >= limit ? .over : spend >= limit * Double(warnPercent) / 100 ? .warning : .ok
    }

    public static func < (lhs: BudgetLevel, rhs: BudgetLevel) -> Bool { lhs.rawValue < rhs.rawValue }
}
