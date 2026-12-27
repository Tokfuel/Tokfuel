import Foundation
import Testing
@testable import TokfuelCore

private let calendar: Calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "Asia/Tokyo")!
    calendar.firstWeekday = 1
    return calendar
}()

private func date(_ month: Int, _ day: Int, _ hour: Int = 0, _ minute: Int = 0, year: Int = 2026) -> Date {
    calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
}

private func entry(_ timestamp: Date, _ cost: Double?, agent: Agent = .claude, project: String? = "/p/a",
                   model: String = "m", key: String? = nil) -> UsageEntry {
    UsageEntry(timestamp: timestamp, agent: agent, project: project, model: model,
               tokens: TokenUsage(input: 10), reportedCost: cost, key: key)
}

private func ledger(_ entries: [UsageEntry]) -> UsageLedger { UsageLedger(entries: entries, calendar: calendar) }

private func period(_ unit: UsagePeriod.Unit, _ day: Date) -> UsagePeriod {
    UsagePeriod(unit, containing: day, calendar: calendar)
}

struct UsageLedgerTests {
    @Test func 期間の境目は次の期間に入る() {
        let ledger = ledger([entry(date(7, 15, 23, 59), 1), entry(date(7, 16), 2), entry(date(7, 17), 4)])
        #expect(ledger.cost(in: period(.day, date(7, 16)).interval) == 2)
    }

    @Test func 同じ記録は1回だけ数える() {
        let ledger = ledger([entry(date(7, 16, 9), 1, key: "x"), entry(date(7, 16, 9), 1, key: "x"),
                             entry(date(7, 16, 9), 1, agent: .pi, key: "x"), entry(date(7, 16, 9), 1),
                             entry(date(7, 16, 9), 1)])
        // 別のエージェントの同じ目印と、目印の無い記録は、別のものとして数える。
        #expect(ledger.cost(in: period(.day, date(7, 16)).interval) == 4)
    }

    @Test func 切り口ごとに金額順で並べ割合を出す() {
        let ledger = ledger([entry(date(7, 16, 9), 1, project: "/p/a", model: "x"),
                             entry(date(7, 16, 9), 3, agent: .codex, project: "/p/b", model: "x")])
        let day = period(.day, date(7, 16)).interval
        #expect(ledger.rows(in: day, by: .project).map(\.title) == ["b", "a"])
        #expect(ledger.rows(in: day, by: .project).map(\.share) == [0.75, 0.25])
        #expect(ledger.rows(in: day, by: .model).map(\.cost) == [4])
        #expect(ledger.rows(in: day, by: .agent).map(\.title) == ["Codex", "Claude Code"])
    }

    @Test func 同じ名前のフォルダは親の名前で見分ける() {
        let ledger = ledger([entry(date(7, 16), 3, project: "/work/app"), entry(date(7, 16), 2, project: "/home/app"),
                             entry(date(7, 16), 1, project: nil)])
        #expect(ledger.rows(in: period(.day, date(7, 16)).interval, by: .project).map(\.title)
                == ["work/app", "home/app", "プロジェクト不明"])
    }

    @Test func 単価不明は合計に入れず0円とも言わない() {
        let ledger = ledger([entry(date(7, 16), nil, project: "/p/a"), entry(date(7, 16), 0, project: "/p/b"),
                             entry(date(7, 16), 2, project: "/p/c"), entry(date(7, 16), nil, project: "/p/c")])
        let day = period(.day, date(7, 16)).interval
        let rows = Dictionary(uniqueKeysWithValues: ledger.rows(in: day, by: .project).map { ($0.title, $0) })
        #expect(ledger.cost(in: day) == 2)
        #expect(ledger.hasUnpriced(in: day))
        #expect(rows["a"]?.isCostUnknown == true)
        #expect(rows["b"]?.isCostUnknown == false)
        #expect(rows["c"]?.isCostUnknown == false)
    }

    @Test func 棒は期間を隙間なく埋め選んだぶんを分ける() {
        let ledger = ledger([entry(date(7, 13, 9), 1, project: "/p/a"), entry(date(7, 13, 10), 2, project: "/p/b"),
                             entry(date(7, 18, 23), 4, project: "/p/a"), entry(date(7, 19), 8)])
        let bars = ledger.bars(for: period(.week, date(7, 16)), selecting: "/p/a", by: .project)
        #expect(bars.map(\.cost) == [0, 3, 0, 0, 0, 0, 4])
        #expect(bars.map(\.selectedCost) == [0, 1, 0, 0, 0, 0, 4])
        let all = ledger.bars(for: period(.week, date(7, 16)), selecting: nil, by: .project)
        #expect(all.map(\.selectedCost) == all.map(\.cost))
    }

    @Test func 書き出しは1日ごとに畳む() {
        let ledger = ledger([entry(date(7, 16, 9), 1), entry(date(7, 16, 10), 2), entry(date(7, 17), nil)])
        let details = ledger.details(in: period(.month, date(7, 1)).interval)
        #expect(details.map(\.cost) == [3, nil])
        #expect(details.map(\.day) == [date(7, 16), date(7, 17)])
    }
}

struct UsageComparisonTests {
    @Test func いつものこの時刻は同じ時刻までの平均() {
        // 毎日 9 時台に 2、20 時台に 10 使う。昼に比べるなら、まだ使っていない夜の分は含めない。
        let days = (1...6).flatMap { [entry(date(7, $0, 9), 2), entry(date(7, $0, 20), 10)] }
        #expect(ledger(days).typicalCost(until: date(7, 16, 12)) == 2)
        #expect(ledger(days).typicalCost(until: date(7, 16, 20, 30)) == 7)
    }

    @Test func 記録が5日に満たなければいつもとは言わない() {
        #expect(ledger((1...4).map { entry(date(7, $0, 9), 2) }).typicalCost(until: date(7, 16, 12)) == nil)
    }

    @Test func 途中の期間は前の期間も同じところまでで比べる() {
        let ledger = ledger([entry(date(7, 6, 9), 1), entry(date(7, 10, 9), 100), entry(date(7, 13, 9), 5)])
        #expect(ledger.previousCost(for: period(.week, date(7, 16)), now: date(7, 14, 12)) == 1)
        #expect(ledger.previousCost(for: period(.week, date(7, 16)), now: date(8, 1)) == 101)
    }

    @Test func 前の期間に記録が無ければ比べない() {
        let ledger = ledger([entry(date(7, 13, 9), 5)])
        #expect(ledger.previousCost(for: period(.week, date(7, 16)), now: date(7, 16)) == nil)
    }
}

struct UsagePeriodTests {
    @Test func 月の長さが違っても隣へ動ける() {
        let january = period(.month, date(1, 31))
        #expect(january.moved(by: 1).interval.start == date(2, 1))
        #expect(january.bars.count == 31)
        #expect(january.moved(by: 1).bars.count == 28)
    }

    @Test func 棒の本数は単位で決まる() {
        #expect(period(.day, date(7, 16)).bars.count == 24)
        #expect(period(.week, date(7, 16)).bars.count == 7)
        #expect(period(.year, date(7, 16)).bars.count == 12)
    }

    @Test func 見出しは今年なら年を省く() {
        #expect(period(.day, date(7, 16)).title(now: date(7, 20)) == "7月16日(木)")
        #expect(period(.week, date(7, 16)).title(now: date(7, 20)) == "7月12日〜7月18日")
        #expect(period(.month, date(7, 16)).title(now: date(7, 20)) == "2026年7月")
        #expect(period(.day, date(7, 16)).title(now: date(1, 5, year: 2027)).hasPrefix("2026年"))
    }
}
