import Foundation
import Testing
@testable import TokfuelCore
@testable import TokfuelSettings
@testable import TokfuelStore
@testable import TokfuelUI

private struct StubSource: UsageSource {
    let agent: Agent
    var reading = SourceReading()
    var isAvailable = true
    var watchedPaths: [String] = []
    var onLoad: @Sendable () -> Void = {}

    func load(isUserInitiated: Bool) async -> SourceReading {
        onLoad()
        return reading
    }
}

private let now = Calendar.current.date(from: DateComponents(year: 2026, month: 7, day: 16, hour: 15))!

private func entry(_ agent: Agent, daysAgo: Int = 0, _ cost: Double, project: String = "/p/a") -> UsageEntry {
    UsageEntry(timestamp: Calendar.current.date(byAdding: .day, value: -daysAgo, to: now)!,
               agent: agent, project: project, model: "m", reportedCost: cost)
}

@MainActor
private func makeSettings(_ prepare: (UserDefaults) -> Void = { _ in }) -> AppSettings {
    let defaults = UserDefaults(suiteName: "tokfuel-tests-\(UUID())")!
    prepare(defaults)
    return AppSettings(defaults: defaults)
}

@MainActor
private func makeStore(_ sources: [StubSource], settings: AppSettings? = nil) -> UsageStore {
    UsageStore(settings: settings ?? makeSettings(), defaults: UserDefaults(suiteName: "tokfuel-tests-\(UUID())")!,
               sources: sources, now: { now })
}

@MainActor
struct UsageStoreTests {
    @Test func 全エージェントを合計する() async {
        let store = makeStore([
            StubSource(agent: .claude, reading: SourceReading(entries: [entry(.claude, 2), entry(.claude, daysAgo: 1, 9)])),
            StubSource(agent: .codex, reading: SourceReading(entries: [entry(.codex, 3)]))
        ])
        await store.refresh().value
        #expect(store.todayCost == 5)
        #expect(store.monthCost == 14)
        #expect(store.hasLoaded)
    }

    @Test func 外したエージェントは読みに行かず見張りもしない() async {
        let settings = makeSettings()
        settings.setIncluded(false, for: .cursor)
        let wasRead = Flag()
        let store = makeStore([
            StubSource(agent: .claude, reading: SourceReading(entries: [entry(.claude, 2)]), watchedPaths: ["/a"]),
            StubSource(agent: .cursor, reading: SourceReading(entries: [entry(.cursor, 9)]), watchedPaths: ["/b"]) {
                wasRead.set()
            }
        ], settings: settings)
        await store.refresh().value
        #expect(store.todayCost == 2)
        #expect(!wasRead.value)
        #expect(store.watchedPaths == ["/a"])
    }

    @Test func 全滅したときだけ金額を不明にする() async {
        let failed = StubSource(agent: .cursor, reading: SourceReading(problem: .signedOut))
        let alone = makeStore([failed])
        #expect(alone.isCostUnknown)
        await alone.refresh().value
        #expect(alone.isCostUnknown)

        let mixed = makeStore([failed, StubSource(agent: .claude)])
        await mixed.refresh().value
        #expect(!mixed.isCostUnknown)
        #expect(mixed.problems == [.cursor: .signedOut])
    }

    @Test func 失敗中はいつまでの分かを添える() async {
        let store = makeStore([StubSource(agent: .cursor, reading: SourceReading(
            entries: [entry(.cursor, 2)], problem: .signedOut, lastSuccess: now))])
        await store.refresh().value
        #expect(store.todayCost == 2)
        #expect(!store.isCostUnknown)
        #expect(store.problemDescription(for: .cursor)?.contains("7月16日") == true)
        #expect(store.problemDescription(for: .claude) == nil)
    }

    @Test func 棒を選ぶとひとつ細かい期間に入る() async {
        let store = makeStore([StubSource(agent: .claude, reading: SourceReading(entries: [entry(.claude, daysAgo: 2, 1)]))])
        await store.refresh().value
        store.selection = "/p/a"
        let bar = store.bars.first { $0.cost > 0 }!
        store.open(bar.interval)
        #expect(store.period.unit == .day)
        #expect(store.periodCost == 1)
        #expect(store.selection == nil)
        // 1 時間より細かい期間は無い。
        store.open(store.bars[0].interval)
        #expect(store.period.unit == .day)
    }

    @Test func まだ来ていない日には入れない() {
        let store = makeStore([])
        let future = store.period.bars.last!
        store.open(future)
        #expect(store.period.unit == .week)
    }

    @Test func メニューのプロジェクトから今日のその行を開く() async {
        let store = makeStore([StubSource(agent: .claude, reading: SourceReading(
            entries: [entry(.claude, 1, project: "/p/a"), entry(.claude, 3, project: "/p/b")]))])
        await store.refresh().value
        store.grouping = .model
        #expect(store.topProjectsToday(limit: 1).map(\.title) == ["b"])
        store.showToday(project: "/p/a")
        #expect(store.period.unit == .day)
        #expect(store.grouping == .project)
        #expect(store.selection == "/p/a")
    }

    @Test func 記録より前には戻れない() async {
        let store = makeStore([StubSource(agent: .claude, reading: SourceReading(entries: [entry(.claude, daysAgo: 8, 1)]))])
        await store.refresh().value
        #expect(store.canGoBack)
        store.go(by: -1)
        #expect(!store.canGoBack)
        #expect(!store.isCurrentPeriod)
        store.goToCurrent()
        #expect(store.isCurrentPeriod)
    }

    @Test func アイコンは先に底をつく予算を示す() async {
        let settings = makeSettings()
        settings.dailyBudgetLimit = 10
        settings.budgetLimit = 100
        let store = makeStore([StubSource(agent: .claude, reading: SourceReading(entries: [entry(.claude, 9)]))],
                              settings: settings)
        await store.refresh().value
        #expect(store.tightestBudget?.scope == .day)
        #expect(store.tightestBudget?.level == .warning)
        #expect(MenuBarImage.statusItem(for: store.tightestBudget).isTemplate == false)
        #expect(MenuBarImage.statusItem(for: nil).isTemplate)
    }
}

private final class Flag: @unchecked Sendable {
    private let lock = NSLock()
    private var stored = false
    var value: Bool { lock.withLock { stored } }
    func set() { lock.withLock { stored = true } }
}

@MainActor
struct AppSettingsTests {
    @Test func 新しいエージェントは設定しなくても数に入る() {
        #expect(Agent.allCases.allSatisfy(makeSettings().isIncluded))
    }

    @Test(arguments: [("claudeOnly", Agent.claude), ("cursorOnly", .cursor), ("codexOnly", .codex)])
    func 旧設定の単独表示を引き継ぐ(mode: String, agent: Agent) {
        let settings = makeSettings { $0.set(mode, forKey: "costSourceMode") }
        #expect(Agent.allCases.filter(settings.isIncluded) == [agent])
    }

    @Test func 旧メニューバー設定を引き継ぐ() {
        #expect(makeSettings().menuBarValue == .today)
        #expect(makeSettings { $0.set("month", forKey: "menuBarMetric") }.menuBarValue == .month)
        #expect(makeSettings { $0.set("iconOnly", forKey: "menuBarRepresentation") }.menuBarValue == .none)
    }

    @Test func 初回起動は一度だけ() {
        let defaults = UserDefaults(suiteName: "tokfuel-tests-\(UUID())")!
        #expect(AppSettings(defaults: defaults).isFirstLaunch)
        #expect(!AppSettings(defaults: defaults).isFirstLaunch)
    }

    @Test func 外したエージェントを永続化する() {
        let defaults = UserDefaults(suiteName: "tokfuel-tests-\(UUID())")!
        AppSettings(defaults: defaults).setIncluded(false, for: .pi)
        #expect(AppSettings(defaults: defaults).excludedAgents == [.pi])
    }

    /// 円で決めた上限が、レートの更新だけで勝手に動かないこと。
    @Test func 円の上限はレート更新後も変わらない() {
        let defaults = UserDefaults(suiteName: "tokfuel-tests-\(UUID())")!
        defaults.set(150.0, forKey: Money.rateKey(for: .jpy))
        let settings = AppSettings(defaults: defaults)
        settings.budgetLimit = 30
        settings.displayCurrency = .jpy
        #expect(settings.budgetLimit == 4500)
        defaults.set(151.2, forKey: Money.rateKey(for: .jpy))
        #expect(settings.budgetLimit == 4500)
        #expect(settings.budgetLimitUSD == 4500 / 151.2)
    }

    /// 換算できないまま通貨だけ変えると、30 ドルの上限が 30 円になり、すぐに超過と判定される。
    @Test func レートが届くまで上限は元の通貨のまま扱う() {
        let defaults = UserDefaults(suiteName: "tokfuel-tests-\(UUID())")!
        let settings = AppSettings(defaults: defaults)
        settings.budgetLimit = 30
        settings.displayCurrency = .eur
        #expect(settings.limitCurrency == .usd)
        #expect(settings.budgetLimitUSD == 30)

        defaults.set(0.9, forKey: Money.rateKey(for: .eur))
        settings.convertLimits()
        #expect(settings.limitCurrency == .eur)
        #expect(settings.budgetLimit == 27)
    }

    @Test func 米ドルを挟まない切り替えも換算する() {
        let defaults = UserDefaults(suiteName: "tokfuel-tests-\(UUID())")!
        defaults.set(150.0, forKey: Money.rateKey(for: .jpy))
        defaults.set(0.9, forKey: Money.rateKey(for: .eur))
        let settings = AppSettings(defaults: defaults)
        settings.displayCurrency = .jpy
        settings.budgetLimit = 1500
        settings.displayCurrency = .eur
        #expect(settings.budgetLimit == 9)
    }

    @Test func 換算済みの旧上限はそのまま使う() {
        let settings = makeSettings {
            $0.set("jpy", forKey: Money.currencyKey)
            $0.set(150.0, forKey: Money.rateKey(for: .jpy))
            $0.set(4500.0, forKey: "budgetLimit")
            $0.set(true, forKey: "budgetLimitCurrencyMigrated")
        }
        #expect(settings.budgetLimit == 4500)
    }

    @Test func ドルで保存された旧上限を一度だけ円に直す() {
        let defaults = UserDefaults(suiteName: "tokfuel-tests-\(UUID())")!
        defaults.set(DisplayCurrency.jpy.rawValue, forKey: Money.currencyKey)
        defaults.set(150.0, forKey: Money.rateKey(for: .jpy))
        defaults.set(10.0, forKey: "budgetLimit")
        #expect(AppSettings(defaults: defaults).budgetLimit == 1500)
        #expect(AppSettings(defaults: defaults).budgetLimit == 1500)
    }
}

struct CSVExportTests {
    @Test func 明細を1行ずつ書き出し数式を無害にする() {
        let day = LocalDay.date(from: "2026-07-16")!
        let csv = CSVExport.csv([
            .init(day: day, agent: .claude, project: "/p/a,b", model: "m", cost: 1.5, tokens: 10),
            .init(day: day, agent: .codex, project: nil, model: "=cmd()", cost: nil, tokens: 2)
        ])
        #expect(csv == """
        date,agent,project,model,cost_usd,tokens
        2026-07-16,Claude Code,"/p/a,b",m,1.500000,10
        2026-07-16,Codex,,'=cmd(),,2

        """)
    }
}

struct TextFormatTests {
    @Test func 単位の境目で1000を出さない() {
        #expect(TokenUsage.format(999) == "999")
        #expect(TokenUsage.format(999_960) == "1.0M")
        #expect(TokenUsage.format(2_300_000_000) == "2.3B")
    }

    @Test func ごく小さい割合を0パーセントと書かない() {
        #expect(CostText.percent(0.004) == "1% 未満")
        #expect(CostText.percent(0) == "0%")
        #expect(CostText.percent(0.256) == "26%")
    }

    @Test func 端数のある目盛りは丸めない() {
        #expect(UsageChart.axisLabel(0.5, currency: .usd, rate: 0) == "$0.50")
        #expect(UsageChart.axisLabel(10, currency: .usd, rate: 0) == "$10")
        #expect(UsageChart.axisLabel(500, currency: .jpy, rate: 150) == "¥500")
    }
}

#if DEBUG
@MainActor
struct ScreenshotRendererTests {
    @Test func 出力先が続かない指定は受け付けない() {
        #expect(ScreenshotRenderer.output(for: "--ui-preview", in: ["Tokfuel", "--ui-preview", "/tmp/x"]) == "/tmp/x")
        #expect(ScreenshotRenderer.output(for: "--ui-preview", in: ["Tokfuel", "--ui-preview", "-A"]) == nil)
        #expect(ScreenshotRenderer.output(for: "--screenshot", in: ["Tokfuel"]) == nil)
    }

    /// プレビューのワークフローは画面名の一覧を別に持つので、ずれると新しい画面がレビューに出ない。
    @Test func ワークフローの一覧と画面がそろっている() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let workflow = try String(
            contentsOf: root.appendingPathComponent(".github/workflows/ui-preview.yml"), encoding: .utf8)
        let order = try #require(workflow.firstMatch(of: /ORDER=\(([^)]*)\)/)).1.split(separator: " ").map(String.init)
        #expect(order == ScreenshotRenderer.screens.map(\.name))
    }
}
#endif

struct ExchangeRateServiceTests {
    @Test func 対応する通貨のレートをまとめて1日1回だけ取る() async {
        let defaults = UserDefaults(suiteName: "tokfuel-tests-\(UUID())")!
        defaults.set("eur", forKey: Money.currencyKey)
        let perform: HTTPClient.Performer = { request in
            let body = #"{"rates":{"JPY":150,"EUR":0.9,"GBP":0.8,"CNY":7}}"#
            return (Data(body.utf8), HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil,
                                                    headerFields: nil)!)
        }
        #expect(await ExchangeRateService.refreshIfNeeded(defaults: defaults, perform: perform))
        #expect(Money.rate(for: .gbp, in: defaults) == 0.8)
        #expect(await !ExchangeRateService.refreshIfNeeded(defaults: defaults, perform: perform))
    }

    @Test func 米ドルのままなら通信しない() async {
        let defaults = UserDefaults(suiteName: "tokfuel-tests-\(UUID())")!
        let fetched = await ExchangeRateService.refreshIfNeeded(defaults: defaults) { _ in
            Issue.record("通信してはいけない")
            throw URLError(.unknown)
        }
        #expect(!fetched)
    }
}
