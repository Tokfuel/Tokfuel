import Foundation

/// 契約プランの利用上限。割合はエージェント自身が受け取った値で、Tokfuel が推定したものではない。
public struct LimitStatus: Sendable, Equatable, Codable {
    public struct Window: Sendable, Equatable, Codable, Identifiable {
        public let id: String
        public let label: String
        public let usedPercent: Double
        public let resetsAt: Date?
        public let duration: TimeInterval?

        public init(id: String, label: String, usedPercent: Double, resetsAt: Date?, duration: TimeInterval?) {
            self.id = id
            self.label = label
            self.usedPercent = min(max(usedPercent, 0), 100)
            self.resetsAt = resetsAt
            self.duration = duration
        }

        /// 記録してからリセット時刻を過ぎていれば、枠は戻っている。古い割合を出し続けると、使えるのに
        /// 「残りわずか」と読めてしまう。
        public func used(at now: Date) -> Double {
            if let resetsAt, resetsAt <= now { return 0 }
            return usedPercent
        }

        public func remaining(at now: Date) -> Double { 100 - used(at: now) }

        /// 期間がどれだけ残っているか（0〜1）。均等に使った場合の残量の目印になる。
        public func timeLeft(at now: Date) -> Double? {
            guard let resetsAt, let duration, duration > 0, resetsAt > now else { return nil }
            return min(resetsAt.timeIntervalSince(now) / duration, 1)
        }
    }

    public let windows: [Window]
    public let checkedAt: Date

    public init(windows: [Window], checkedAt: Date) {
        self.windows = windows
        self.checkedAt = checkedAt
    }

    /// 先に尽きる枠。メニューバーのように 1 つしか出せない場所で使う。
    public func tightest(at now: Date) -> Window? {
        windows.min { $0.remaining(at: now) < $1.remaining(at: now) }
    }
}
