import Foundation
import Testing
@testable import TokfuelCore
@testable import TokfuelSync

private let calendar: Calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "Asia/Tokyo")!
    return calendar
}()
private let now = calendar.date(from: DateComponents(year: 2026, month: 7, day: 16, hour: 15))!

private func account(day: String = "2026-07-16", used: Double = 40, resetsAt: Date? = nil,
                     checkedAt: Date = now) -> MacSnapshot.Account {
    MacSnapshot.Account(
        id: "claude", name: "Claude", agent: .claude, colorHex: "#D97757", plan: "Max", billing: .subscription,
        limits: LimitStatus(windows: [.init(id: "5h", label: "5時間", usedPercent: used, resetsAt: resetsAt,
                                            duration: 18_000)], checkedAt: checkedAt),
        today: .init(day: day, tokens: 100, costUSD: nil))
}

private func snapshot(_ accounts: [MacSnapshot.Account], version: Int = 1, writtenAt: Date = now) -> MacSnapshot {
    MacSnapshot(version: version, macID: "mac", macName: "MacBook", writtenAt: writtenAt, accounts: accounts)
}

@Suite struct MacSnapshotTests {
    @Test func roundTrips() throws {
        let original = snapshot([account(resetsAt: now.addingTimeInterval(60))])
        #expect(try MacSnapshot.decoded(original.encoded()) == original)
    }

    @Test func newerVersionThrows() throws {
        let data = try snapshot([], version: 2).encoded()
        #expect(throws: SnapshotError.newerVersion) { try MacSnapshot.decoded(data) }
    }

    @Test func newerVersionWithUnknownShapeStillSaysNewer() {
        let data = Data(#"{"version":2,"somethingElse":true}"#.utf8)
        #expect(throws: SnapshotError.newerVersion) { try MacSnapshot.decoded(data) }
    }

    @Test func yesterdayIsNotToday() {
        #expect(SnapshotReading.today(account(day: "2026-07-15"), now: now, calendar: calendar) == nil)
        #expect(SnapshotReading.today(account(), now: now, calendar: calendar)?.tokens == 100)
    }

    @Test func dayIsWrittenInTheCalendarsTimeZone() {
        #expect(SnapshotReading.day(now, calendar: calendar) == "2026-07-16")
    }

    @Test func resetWindowReadsAsRecovered() {
        let window = SnapshotReading.tightest(account(used: 90, resetsAt: now.addingTimeInterval(-1)), now: now)
        #expect(window?.remaining(at: now) == 100)
    }

    @Test func oldLimitsDateTheValueByWhenTheyWereChecked() {
        let old = now.addingTimeInterval(-10_800)
        #expect(SnapshotReading.asOf(account(checkedAt: old), writtenAt: now) == old)
        #expect(SnapshotReading.asOf(account(checkedAt: now.addingTimeInterval(-600)), writtenAt: now) == now)
    }

    @Test func sameContentIgnoresTimestamps() {
        let later = now.addingTimeInterval(600)
        let first = snapshot([account()])
        #expect(first.hasSameContent(as: snapshot([account(checkedAt: later)], writtenAt: later)))
        #expect(!first.hasSameContent(as: snapshot([account(used: 41)])))
    }

    @Test(arguments: [(30.0, "たった今"), (300, "5分前"), (10_800, "3時間前"), (172_800, "2日前")])
    func ageText(seconds: Double, expected: String) {
        #expect(SnapshotReading.ageText(since: now.addingTimeInterval(-seconds), now: now) == expected)
    }
}
