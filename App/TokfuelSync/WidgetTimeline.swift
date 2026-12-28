import Foundation

/// 同期を待たずに表示が変わる時刻（回復、日付の変わり目、「○分前」の更新）。
public enum WidgetTimeline {
    public static func dates(for macs: [MacSnapshot], now: Date, calendar: Calendar) -> [Date] {
        let end = now.addingTimeInterval(3_600)
        let steps = (0...4).map { now.addingTimeInterval(Double($0) * 900) }
        let resets = macs.flatMap(\.accounts).flatMap { $0.limits?.windows ?? [] }.compactMap(\.resetsAt)
        let midnight = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now))
        let events = (resets + [midnight].compactMap { $0 }).filter { $0 > now && $0 < end }
        return Set(steps + events).sorted()
    }
}
