import Foundation

/// 画面で見る期間。週や月の頭で区切ると月曜や 1 日にグラフが空になるので、今までの長さで区切る。
public enum UsageRange: String, CaseIterable, Identifiable, Sendable {
    case day, week, month, quarter

    public var id: String { rawValue }

    public var days: Int {
        switch self {
        case .day: return 1
        case .week: return 7
        case .month: return 30
        case .quarter: return 90
        }
    }

    public var label: String { self == .day ? "24時間" : "\(days)日" }
    public var shortLabel: String { self == .day ? "24h" : "\(days)日" }

    /// 棒 1 本の長さ。1 日だけは時間ごとに分ける。
    private var step: Calendar.Component { self == .day ? .hour : .day }

    public func interval(now: Date, calendar: Calendar = .current) -> DateInterval {
        let current = calendar.dateInterval(of: step, for: now) ?? DateInterval(start: now, duration: 0)
        let count = self == .day ? 24 : days
        let start = calendar.date(byAdding: step, value: 1 - count, to: current.start) ?? current.start
        return DateInterval(start: start, end: current.end)
    }

    public func steps(now: Date, calendar: Calendar = .current) -> [Date] {
        let interval = interval(now: now, calendar: calendar)
        var steps: [Date] = []
        var date = interval.start
        while date < interval.end {
            steps.append(date)
            guard let next = calendar.date(byAdding: step, value: 1, to: date), next > date else { break }
            date = next
        }
        return steps
    }
}
