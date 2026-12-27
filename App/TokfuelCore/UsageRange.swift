import Foundation

/// 画面で見る期間。週や月の頭で区切ると月曜や 1 日にグラフが空になるので、今日までの日数で区切る。
public enum UsageRange: String, CaseIterable, Identifiable, Sendable {
    case today, week, month, quarter

    public var id: String { rawValue }

    public var days: Int {
        switch self {
        case .today: return 1
        case .week: return 7
        case .month: return 30
        case .quarter: return 90
        }
    }

    public var label: String { self == .today ? "今日" : "\(days)日" }

    public func interval(now: Date, calendar: Calendar = .current) -> DateInterval {
        let today = calendar.startOfDay(for: now)
        let start = calendar.date(byAdding: .day, value: 1 - days, to: today) ?? today
        let end = calendar.date(byAdding: .day, value: 1, to: today) ?? now
        return DateInterval(start: start, end: end)
    }

    /// グラフの刻み。今日だけは 1 時間ごと、ほかは 1 日ごと。
    public func steps(now: Date, calendar: Calendar = .current) -> [Date] {
        let interval = interval(now: now, calendar: calendar)
        let component: Calendar.Component = self == .today ? .hour : .day
        var steps: [Date] = []
        var date = interval.start
        // まだ来ていない時間を 0 で描くと、線が落ち込んで「使うのをやめた」ように見える。
        while date < interval.end, date <= now {
            steps.append(date)
            guard let next = calendar.date(byAdding: component, value: 1, to: date), next > date else { break }
            date = next
        }
        return steps
    }
}
