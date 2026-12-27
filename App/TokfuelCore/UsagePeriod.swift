import Foundation

public struct UsagePeriod: Equatable, Sendable {
    public enum Unit: String, CaseIterable, Identifiable, Sendable {
        case day, week, month, year

        public var id: String { rawValue }

        public var label: String {
            switch self {
            case .day: return "日"
            case .week: return "週"
            case .month: return "月"
            case .year: return "年"
            }
        }

        var component: Calendar.Component {
            switch self {
            case .day: return .day
            case .week: return .weekOfYear
            case .month: return .month
            case .year: return .year
            }
        }

        /// グラフの棒 1 本が表す長さ。
        public var barComponent: Calendar.Component {
            switch self {
            case .day: return .hour
            case .week, .month: return .day
            case .year: return .month
            }
        }

        /// 棒を選んだときに入る、ひとつ細かい単位。
        public var finer: Unit? {
            switch self {
            case .day: return nil
            case .week, .month: return .day
            case .year: return .month
            }
        }
    }

    public let unit: Unit
    public let interval: DateInterval
    private let calendar: Calendar

    /// 週の始まりはシステム設定（`Calendar.current`）に従う。
    public init(_ unit: Unit, containing date: Date, calendar: Calendar = .current) {
        self.unit = unit
        self.calendar = calendar
        interval = calendar.dateInterval(of: unit.component, for: date)
            ?? DateInterval(start: date, duration: 0)
    }

    public func moved(by value: Int) -> UsagePeriod {
        let date = calendar.date(byAdding: unit.component, value: value, to: interval.start) ?? interval.start
        return UsagePeriod(unit, containing: date, calendar: calendar)
    }

    /// `DateInterval.contains` は終端も含むので、隣り合う期間の境目がどちらにも入ってしまう。
    public func contains(_ date: Date) -> Bool { date >= interval.start && date < interval.end }

    public var bars: [DateInterval] {
        var result: [DateInterval] = []
        var start = interval.start
        while start < interval.end,
              let end = calendar.date(byAdding: unit.barComponent, value: 1, to: start), end > start {
            result.append(DateInterval(start: start, end: min(end, interval.end)))
            start = end
        }
        return result
    }

    public func title(now: Date = Date()) -> String {
        let locale = Locale(identifier: "ja_JP")
        func text(_ date: Date, _ template: String) -> String {
            let formatter = DateFormatter()
            formatter.locale = locale
            formatter.calendar = calendar
            formatter.timeZone = calendar.timeZone
            formatter.setLocalizedDateFormatFromTemplate(template)
            return formatter.string(from: date)
        }
        let isThisYear = calendar.isDate(interval.start, equalTo: now, toGranularity: .year)
        switch unit {
        case .day:
            return text(interval.start, isThisYear ? "MMMdEEE" : "yMMMdEEE")
        case .week:
            let last = calendar.date(byAdding: .day, value: -1, to: interval.end) ?? interval.end
            return text(interval.start, isThisYear ? "MMMd" : "yMMMd") + "〜" + text(last, "MMMd")
        case .month:
            return text(interval.start, "yMMM")
        case .year:
            return text(interval.start, "y")
        }
    }
}
