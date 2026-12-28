import Foundation
import Testing
@testable import TokfuelCore
@testable import TokfuelSync

private let calendar: Calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "Asia/Tokyo")!
    return calendar
}()

private func date(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
    calendar.date(from: DateComponents(year: 2026, month: 7, day: day, hour: hour, minute: minute))!
}

private func mac(resetsAt: Date) -> MacSnapshot {
    let limits = LimitStatus(windows: [.init(id: "w", label: "w", usedPercent: 1, resetsAt: resetsAt, duration: nil)],
                             checkedAt: resetsAt)
    return MacSnapshot(macID: "m", macName: "m", writtenAt: resetsAt, accounts: [
        .init(id: "claude", name: "Claude", agent: .claude, colorHex: "#D97757", plan: nil, billing: .metered,
              limits: limits, today: .init(day: "2026-07-16", tokens: 1, costUSD: nil))])
}

struct WidgetTimelineTests {
    @Test func startsWithNowAndIsSorted() {
        let dates = WidgetTimeline.dates(for: [], now: date(16, 15), calendar: calendar)
        #expect(dates == [date(16, 15), date(16, 15, 15), date(16, 15, 30), date(16, 15, 45), date(16, 16)])
    }

    @Test func includesResetTime() {
        let dates = WidgetTimeline.dates(for: [mac(resetsAt: date(16, 15, 20))], now: date(16, 15), calendar: calendar)
        #expect(dates.contains(date(16, 15, 20)))
        #expect(dates == dates.sorted())
    }

    @Test func includesMidnight() {
        let dates = WidgetTimeline.dates(for: [], now: date(16, 23, 40), calendar: calendar)
        #expect(dates.contains(date(17, 0)))
    }
}
