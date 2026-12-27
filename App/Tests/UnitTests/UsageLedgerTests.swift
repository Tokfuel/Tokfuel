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

private func entry(_ timestamp: Date, _ cost: Double?, account: String = "claude", agent: Agent = .claude,
                   project: String? = "/p/a", model: String = "m", key: String? = nil) -> UsageEntry {
    var entry = UsageEntry(timestamp: timestamp, agent: agent, project: project, model: model,
                           tokens: TokenUsage(input: 10), reportedCost: cost, key: key)
    entry.account = account
    return entry
}

private func ledger(_ entries: [UsageEntry]) -> UsageLedger { UsageLedger(entries: entries, calendar: calendar) }

private func range(_ range: UsageRange, _ now: Date) -> DateInterval { range.interval(now: now, calendar: calendar) }

struct UsageLedgerTests {
    private let day = UsageCap.Period.day.interval(containing: date(7, 16), calendar: calendar)

    @Test func 期間の境目は次の期間に入る() {
        let ledger = ledger([entry(date(7, 15, 23, 59), 1), entry(date(7, 16), 2), entry(date(7, 17), 4)])
        #expect(ledger.total(in: day).cost == 2)
    }

    @Test func 同じ記録は1回だけ数える() {
        let ledger = ledger([entry(date(7, 16, 9), 1, key: "x"), entry(date(7, 16, 9), 1, account: "b", key: "x"),
                             entry(date(7, 16, 9), 1, agent: .pi, key: "x"), entry(date(7, 16, 9), 1),
                             entry(date(7, 16, 9), 1)])
        // 別のエージェントの同じ目印と、目印の無い記録は、別のものとして数える。
        #expect(ledger.total(in: day).cost == 4)
    }

    @Test func 切り口ごとに選んだ値の順で並べ割合を出す() {
        let ledger = ledger([entry(date(7, 16, 9), 1, project: "/p/a", model: "x"),
                             entry(date(7, 16, 10), 1, project: "/p/a", model: "x"),
                             entry(date(7, 16, 9), 6, account: "codex", project: "/p/b", model: "x")])
        let rows = ledger.rows(in: day, by: .project, metric: .cost)
        #expect(rows.map(\.title) == ["b", "a"])
        #expect(rows.map(\.share) == [0.75, 0.25])
        #expect(rows.map(\.account) == ["codex", "claude"])
        #expect(ledger.rows(in: day, by: .project, metric: .tokens).map(\.title) == ["a", "b"])
        let models = ledger.rows(in: day, by: .model, metric: .cost)
        #expect(models.map(\.amount.cost) == [8])
        #expect(models[0].orderedShares(by: ["claude", "codex"]) == [
            .init(account: "claude", fraction: 0.25),
            .init(account: "codex", fraction: 0.75)
        ])
    }

    @Test func 同じ名前のフォルダは親の名前で見分ける() {
        let ledger = ledger([entry(date(7, 16), 3, project: "/work/app"), entry(date(7, 16), 2, project: "/home/app"),
                             entry(date(7, 16), 1, project: nil),
                             entry(date(7, 16), 0.5, project: NSHomeDirectory())])
        #expect(ledger.rows(in: day, by: .project, metric: .cost).map(\.title)
                == ["work/app", "home/app", "プロジェクト不明", "ホームフォルダ"])
    }

    @Test func 単価不明は合計に入れず0円とも言わない() {
        let ledger = ledger([entry(date(7, 16), nil, project: "/p/a"), entry(date(7, 16), 0, project: "/p/b"),
                             entry(date(7, 16), 2, project: "/p/c"), entry(date(7, 16), nil, project: "/p/c")])
        let rows = Dictionary(uniqueKeysWithValues: ledger.rows(in: day, by: .project, metric: .cost)
            .map { ($0.title, $0.amount) })
        #expect(ledger.total(in: day) == .init(cost: 2, tokens: 40, breakdown: .init(input: 40), hasUnpriced: true))
        #expect(rows["a"]?.isCostUnknown == true)
        #expect(rows["b"]?.isCostUnknown == false)
        #expect(rows["c"]?.isCostUnknown == false)
    }

    @Test func 単価表に無いモデルはエージェントの単価で計算する() {
        let rate = ModelRate(input: 100_000, cacheRead: 0, cacheWrite: 0, longCacheWrite: 0, output: 0)
        let ledger = UsageLedger(entries: [entry(date(7, 16), nil, model: "claude-new-9")],
                                 extraRates: ["claude-new-9": rate], calendar: calendar)
        #expect(ledger.total(in: day) == .init(cost: 1, tokens: 10, breakdown: .init(input: 10)))
    }

    /// 1 件ごとに正規表現を組み立てていた頃は、この件数で数秒かかり、使っている間ずっと CPU を使い切っていた。
    @Test func 件数が多くても更新のたびに重くならない() {
        let entries = (0..<20_000).map { entry(date(7, 16, 9), nil, model: "claude-opus-5-6", key: "\($0)") }
        let clock = ContinuousClock()
        #expect(clock.measure { _ = ledger(entries) } < .seconds(2))
    }

    @Test func 推移は使わなかった日も0で埋める() {
        let ledger = ledger([entry(date(7, 13, 9), 1), entry(date(7, 13, 10), 2), entry(date(7, 16, 9), 4),
                             entry(date(7, 14, 9), 8, account: "codex"), entry(date(7, 9), 16)])
        let now = date(7, 16, 15)
        let steps = UsageRange.week.steps(now: now, calendar: calendar)
        let series = ledger.series(steps: steps, end: range(.week, now).end, metric: .cost)
        #expect(series == ["claude": [0, 0, 0, 3, 0, 0, 4], "codex": [0, 0, 0, 0, 8, 0, 0]])
    }

    @Test func トークンの内訳を足し上げる() {
        var first = entry(date(7, 16, 9), 1)
        first.tokens = TokenUsage(input: 1, cacheRead: 20, cacheWrite: 300, longCacheWrite: 100, output: 4_000)
        let total = ledger([first, entry(date(7, 16, 10), 1)]).total(in: day)
        #expect(total.breakdown == .init(input: 11, cachedInput: 20, cacheWrite: 300, output: 4_000))
        #expect(total.tokens == 4_331)
    }

    @Test func 切り口ごとの推移と時間帯分布を出す() {
        var first = entry(date(7, 16, 14), 4, model: "m1")
        first.tokens = TokenUsage(input: 10, cacheRead: 90, output: 20)
        let second = entry(date(7, 16, 14), 2, model: "m2")
        let third = entry(date(7, 15, 9), 1, model: "m3")
        let ledger = ledger([first, second, third])
        let now = date(7, 16, 15)
        let steps = UsageRange.week.steps(now: now, calendar: calendar)
        let end = range(.week, now).end
        let grouped = ledger.groupedSeries(steps: steps, end: end, by: .model, topKeys: ["m1"],
                                           otherKey: "other", metric: .cost)
        #expect(grouped["m1"] == [0, 0, 0, 0, 0, 0, 4])
        #expect(grouped["other"] == [0, 0, 0, 0, 0, 1, 2])

        let tokenSeries = ledger.tokenKindSeries(steps: steps, end: end)
        #expect(tokenSeries["cached"]?.last == 90)
        #expect(tokenSeries["output"]?.last == 20)

        let grid = ledger.heatmap(in: range(.week, now), metric: .cost)
        // 2026-07-15 は水曜（2）、2026-07-16 は木曜（3）。
        #expect(grid[2][9] == 1)
        #expect(grid[3][14] == 6)
    }

    @Test func 書き出しは1日ごとに畳む() {
        let ledger = ledger([entry(date(7, 15, 9), 1), entry(date(7, 15, 10), 2), entry(date(7, 16), nil)])
        let details = ledger.details(in: range(.month, date(7, 16)))
        #expect(details.map(\.amount.cost) == [3, 0])
        #expect(details.map(\.amount.isCostUnknown) == [false, true])
        #expect(details.map(\.day) == [date(7, 15), date(7, 16)])
    }
}

struct UsageRangeTests {
    @Test func 今日を含む日数で区切る() {
        #expect(range(.week, date(7, 16, 15)) == DateInterval(start: date(7, 10), end: date(7, 17)))
        #expect(UsageRange.month.steps(now: date(7, 16, 15), calendar: calendar).count == 30)
    }

    @Test func 二十四時間は今の1時間を最後に数える() {
        let steps = UsageRange.day.steps(now: date(7, 16, 15, 30), calendar: calendar)
        #expect(steps.count == 24)
        #expect(steps.first == date(7, 15, 16))
        #expect(steps.last == date(7, 16, 15))
        #expect(range(.day, date(7, 16, 15, 30)).end == date(7, 16, 16))
    }
}

struct LimitStatusTests {
    private func window(_ used: Double, resetsAt: Date?) -> LimitStatus.Window {
        .init(id: "\(used)", label: "", usedPercent: used, resetsAt: resetsAt, duration: 5 * 3_600)
    }

    /// リセットを過ぎた記録をそのまま出すと、使えるのに「残りわずか」と読める。
    @Test func リセットを過ぎた枠は戻ったものとして扱う() {
        let window = window(98, resetsAt: date(7, 16, 12))
        #expect(window.remaining(at: date(7, 16, 11)) == 2)
        #expect(window.remaining(at: date(7, 16, 12)) == 100)
        #expect(window.timeLeft(at: date(7, 16, 12)) == nil)
    }

    @Test func 残り時間の割合を出す() {
        #expect(window(0, resetsAt: date(7, 16, 12)).timeLeft(at: date(7, 16, 11)) == 0.2)
        #expect(window(0, resetsAt: nil).timeLeft(at: date(7, 16)) == nil)
    }
}
