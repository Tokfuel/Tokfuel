import Foundation
import Testing
@testable import TokfuelCore
@testable import TokfuelSettings
@testable import TokfuelStore
@testable import TokfuelUI

private struct StubSource: UsageSource {
    let account: UsageAccount
    var reading = SourceReading()
    var isAvailable = true
    var watchedPaths: [String] = []
    var onLoad: @Sendable () -> Void = {}

    init(_ agent: Agent, _ suffix: String? = nil, reading: SourceReading = SourceReading(), isAvailable: Bool = true,
         watchedPaths: [String] = [], onLoad: @escaping @Sendable () -> Void = {}) {
        account = UsageAccount(agent: agent, suffix: suffix)
        self.reading = reading
        self.isAvailable = isAvailable
        self.watchedPaths = watchedPaths
        self.onLoad = onLoad
    }

    func load(isUserInitiated: Bool) async -> SourceReading {
        onLoad()
        return reading
    }
}

private let now = Calendar.current.date(from: DateComponents(year: 2026, month: 7, day: 16, hour: 15))!

private func entry(_ agent: Agent, daysAgo: Int = 0, _ cost: Double?, model: String = "m",
                   key: String? = nil) -> UsageEntry {
    UsageEntry(timestamp: Calendar.current.date(byAdding: .day, value: -daysAgo, to: now)!,
               agent: agent, project: "/p/a", model: model, tokens: TokenUsage(input: 100), reportedCost: cost, key: key)
}

private func limits(_ used: Double..., resetsIn: TimeInterval = 3_600) -> LimitStatus {
    LimitStatus(windows: used.enumerated().map {
        .init(id: "\($0)", label: "\($0)", usedPercent: $1, resetsAt: now.addingTimeInterval(resetsIn), duration: 7_200)
    }, checkedAt: now)
}

private func scratchDefaults() -> UserDefaults { UserDefaults(suiteName: "tokfuel-tests-\(UUID())")! }

@MainActor
private func makeSettings(_ prepare: (UserDefaults) -> Void = { _ in }) -> AppSettings {
    let defaults = scratchDefaults()
    prepare(defaults)
    return AppSettings(defaults: defaults)
}

@MainActor
private func loadedStore(_ sources: [StubSource], settings: AppSettings? = nil) async -> UsageStore {
    let store = UsageStore(settings: settings ?? makeSettings(), defaults: scratchDefaults(),
                           sources: sources, now: { now })
    await store.refresh().value
    return store
}

private let company = "claude:enterprise"

@MainActor
struct UsageStoreTests {
    @Test func アカウントごとに分け合計も出す() async {
        let store = await loadedStore([
            StubSource(.claude, reading: SourceReading(entries: [entry(.claude, 2), entry(.claude, daysAgo: 1, 9)])),
            StubSource(.claude, "enterprise", reading: SourceReading(entries: [entry(.claude, 3)]))
        ])
        #expect(store.total.cost == 14)
        #expect(store.accounts.map { store.amount(of: $0).cost } == [11, 3])
        #expect(store.accounts.map { store.today(of: $0).cost } == [2, 3])
        store.showOnly(store.accounts[1])
        #expect(store.rows(by: .model).map(\.amount.cost) == [3])
        #expect(store.series.map(\.id) == [company])
        #expect(store.total.cost == 3)
        #expect(store.activeAccounts.map(\.id) == [company])
        // メニューバーに出すものは設定で決めるので、画面の絞り込みには左右されない。
        #expect(store.menuBarItems.count == 2)
        store.showOnly(store.accounts[1])
        #expect(!store.isFiltered)
    }

    @Test func 定額の利用は金額にせず従量の額と混ぜない() async {
        let settings = makeSettings()
        settings.menuBarValue = .cost
        settings.caps = [UsageCap(amount: 100), UsageCap(accounts: ["claude"], amount: 100),
                         UsageCap(accounts: ["claude"], metric: .tokens, amount: 1_000)]
        let store = await loadedStore([
            StubSource(.claude, reading: SourceReading(entries: [entry(.claude, 50)], limits: limits(30),
                                                       billing: .subscription)),
            StubSource(.claude, "enterprise", reading: SourceReading(entries: [entry(.claude, 3)], billing: .metered))
        ], settings: settings)
        #expect(store.total.cost == 3)
        #expect(store.countedAccounts.map(\.id) == [company])
        #expect(store.rows(by: .model).map(\.amount.cost) == [3])
        #expect(store.series.map(\.id) == [company])
        #expect(store.menuBarItems.map(\.text) == ["70%", "$3.00"])
        #expect(store.capStatuses.map(\.used) == [3, 0, 100])
        #expect(store.capStatuses.map(\.isUnmeasurable) == [false, true, false])
        store.tab = .tokens
        #expect(store.total.tokens == 200)
        #expect(store.countedAccounts.count == 2)
    }

    @Test func 払った額が無い画面ではコストを出さない() async {
        let settings = makeSettings()
        let store = await loadedStore([
            StubSource(.claude, reading: SourceReading(entries: [entry(.claude, 50)], billing: .subscription)),
            StubSource(.pi, reading: SourceReading(entries: [entry(.pi, daysAgo: 60, 1)]))
        ], settings: settings)
        #expect(store.tabs == [.limits, .tokens])
        #expect(store.currentTab == .limits)
        store.tab = .cost
        #expect(store.currentTab == .tokens)
        #expect(store.total.tokens == 100)
        settings.setBilling(.metered, for: store.accounts[0])
        #expect(store.tabs == [.limits, .cost, .tokens])
        #expect(store.currentTab == .cost)
        #expect(store.total.cost == 50)
    }

    @Test func 絞り込みは開き直しても続き相手がいなくなれば全部に戻る() async {
        let defaults = scratchDefaults()
        let sources = [StubSource(.claude), StubSource(.claude, "enterprise"), StubSource(.codex)]
        func open(_ sources: [StubSource]) -> UsageStore {
            UsageStore(settings: makeSettings(), defaults: defaults, sources: sources, now: { now })
        }
        let store = open(sources)
        store.tab = .limits
        store.toggleSelection(of: store.accounts[1])
        #expect(open(sources).filter.accounts == [company])
        #expect(open(sources).tab == .limits)
        #expect(!open([StubSource(.claude)]).isFiltered)
        store.toggleSelection(of: store.accounts[0])
        store.toggleSelection(of: store.accounts[2])
        #expect(!store.isFiltered)
    }

    @Test func 読み込み中に何度頼まれても重ねて走らせない() async {
        let loads = Counter()
        let store = UsageStore(settings: makeSettings(), defaults: scratchDefaults(), sources: [
            StubSource(.claude, reading: SourceReading(entries: [entry(.claude, 2)]), onLoad: { loads.increment() })
        ], now: { now })
        let tasks = (0..<5).map { _ in store.refresh() }
        for task in tasks { await task.value }
        #expect(loads.value == 1)
        #expect(store.hasLoaded)
    }

    @Test func 読み込み中に届いた変更は終わってから読み直す() async {
        let loads = Counter()
        let store = UsageStore(settings: makeSettings(), defaults: scratchDefaults(), sources: [
            StubSource(.claude, onLoad: { loads.increment(); Thread.sleep(forTimeInterval: 0.05) })
        ], now: { now })
        let first = store.refresh()
        while loads.value == 0 { await Task.yield() }
        store.refresh()
        store.refresh()
        await first.value
        #expect(loads.value == 2)
    }

    @Test func 二つのフォルダに写った同じ記録は先のアカウントだけに数える() async {
        let copied = SourceReading(entries: [entry(.claude, 5, key: "x")])
        let store = await loadedStore([StubSource(.claude, reading: copied),
                                       StubSource(.claude, "enterprise", reading: copied)])
        #expect(store.accounts.map { store.amount(of: $0).cost } == [5, 0])
    }

    @Test func 外したアカウントは読みに行かず見張りもしない() async {
        let settings = makeSettings()
        settings.setIncluded(false, for: UsageAccount(agent: .cursor))
        let wasRead = Flag()
        let store = await loadedStore([
            StubSource(.claude, reading: SourceReading(entries: [entry(.claude, 2)]), watchedPaths: ["/a"]),
            StubSource(.cursor, reading: SourceReading(entries: [entry(.cursor, 9)]), watchedPaths: ["/b"]) {
                wasRead.set()
            }
        ], settings: settings)
        #expect(store.total.cost == 2)
        #expect(!wasRead.value)
        #expect(store.watchedPaths == ["/a"])
        #expect(store.detectedAccounts.count == 2)
    }

    @Test func 失敗中はいつまでの分かを添える() async {
        let store = await loadedStore([
            StubSource(.cursor, reading: SourceReading(entries: [entry(.cursor, 2)], problem: .signedOut, lastSuccess: now)),
            StubSource(.claude),
            StubSource(.pi, reading: SourceReading(problem: .unreadable))
        ])
        let (cursor, claude, pi) = (store.accounts[0], store.accounts[1], store.accounts[2])
        #expect(store.total.cost == 2)
        #expect(store.problemDescription(of: cursor)?.contains("7月16日") == true)
        #expect(store.problemDescription(of: claude) == nil)
        #expect([cursor, claude, pi].map(store.isUnknown) == [false, false, true])
    }

    @Test func 並び順は設定に従い新しいものは後ろに付く() async {
        let settings = makeSettings()
        settings.accountOrder = ["codex", "claude"]
        let store = await loadedStore([StubSource(.claude), StubSource(.pi), StubSource(.codex)], settings: settings)
        #expect(store.accounts.map(\.id) == ["codex", "claude", "pi"])
    }

    @Test func しばらく使っていないアカウントは畳みまた使えば戻す() async {
        let store = await loadedStore([
            StubSource(.claude, reading: SourceReading(entries: [entry(.claude, 1)])),
            StubSource(.codex, reading: SourceReading(entries: [entry(.codex, daysAgo: 40, 1)])),
            StubSource(.pi, reading: SourceReading(problem: .unreadable)),
            StubSource(.grok, reading: SourceReading(limits: limits(10)))
        ])
        // 取れていないものや、残りが新しいものは「使っていない」とは言えない。
        #expect(store.idleAccounts.map(\.id) == ["codex"])
        #expect(store.menuBarItems.map(\.account.id) == ["claude", "pi", "grok"])
        store.range = .quarter
        #expect(store.activeAccounts.map(\.id) == ["claude", "codex", "pi", "grok"])
    }

    @Test func 利用の無いアカウントに絞ったことが分かる() async {
        let store = await loadedStore([StubSource(.claude, reading: SourceReading(entries: [entry(.claude, 1)])),
                                       StubSource(.codex, reading: SourceReading(limits: limits(10)))])
        #expect(store.hasUsage)
        store.showOnly(store.accounts[1])
        #expect(!store.hasUsage)
    }

    @Test func メニューバーは先に尽きる枠を出す() async {
        let settings = makeSettings()
        let store = await loadedStore([
            StubSource(.claude, reading: SourceReading(limits: limits(30, 85))),
            StubSource(.claude, "enterprise", reading: SourceReading(limits: limits(10))),
            StubSource(.codex, reading: SourceReading(limits: limits(99, resetsIn: -1)))
        ], settings: settings)
        #expect(store.menuBarItems.map(\.text) == ["15%", "90%", "100%"])
        #expect(store.menuBarItems.map(\.level) == [.warning, .ok, .ok])
        #expect(MenuBarImage.make(store).accessibilityDescription?.contains("Claude 15%（注意）") == true)
        // 同じ印が並ぶときだけ、見分けるための頭文字を付ける。
        #expect(store.menuBarItems.map(\.mark) == [nil, "E", nil])
        settings.showsRemaining = false
        #expect(store.menuBarItems.first?.text == "85%")
        settings.setInMenuBar(false, for: UsageAccount(agent: .claude))
        #expect(store.menuBarItems.map(\.account.id) == [company, "codex"])
        #expect(store.menuBarItems.map(\.mark) == [nil, nil])
        settings.menuBarValue = .none
        #expect(store.menuBarItems.isEmpty)
        #expect(MenuBarImage.make(store).isTemplate)
    }

    @Test func 今日の合計と刻みごとの内訳を出す() async {
        let store = await loadedStore([
            StubSource(.claude, reading: SourceReading(entries: [entry(.claude, 4), entry(.claude, daysAgo: 2, 10)],
                                                       billing: .metered)),
            StubSource(.cursor, reading: SourceReading(entries: [entry(.cursor, 6)], billing: .metered))
        ])
        store.tab = .cost
        #expect(store.total.cost == 20)
        #expect(store.todayTotal.cost == 10)
        let lastStep = store.steps.count - 1
        #expect(store.total(at: lastStep).cost == 10)
        #expect(store.accounts.map { store.amount(of: $0, at: lastStep).cost } == [4, 6])
        let twoDaysAgo = store.steps.count - 3
        #expect(store.total(at: twoDaysAgo).cost == 10)
        #expect(store.accounts.map { store.amount(of: $0, at: twoDaysAgo).cost } == [10, 0])
    }

    @Test func 残りが少ない上限は他タブでも警告用に拾う() async {
        let store = await loadedStore([
            StubSource(.claude, reading: SourceReading(limits: limits(30))),
            StubSource(.claude, "enterprise", reading: SourceReading(limits: limits(84))),
            StubSource(.codex, reading: SourceReading(limits: limits(97)))
        ])
        #expect(store.limitWarnings.map(\.account.id) == [company, "codex"])
        #expect(store.limitWarnings.map(\.level) == [.warning, .over])
        store.showOnly(store.accounts[1])
        #expect(store.limitWarnings.map(\.account.id) == [company])
    }

    @Test func 絞り込み候補は休眠中を隠し選択中は残す() async {
        let store = await loadedStore([
            StubSource(.claude, reading: SourceReading(entries: [entry(.claude, 1)])),
            StubSource(.claude, "enterprise", reading: SourceReading(entries: [entry(.claude, 2)])),
            StubSource(.opencode, reading: SourceReading(entries: [entry(.opencode, daysAgo: 50, 1)]))
        ])
        #expect(store.filterableAccounts.map(\.id) == ["claude", company])
        store.selectedAccounts = ["opencode"]
        #expect(store.filterableAccounts.map(\.id) == ["claude", company, "opencode"])
    }

    @Test func 切り口を切り替えるとグラフと一覧が連動する() async {
        let store = await loadedStore([
            StubSource(.claude, "enterprise", reading: SourceReading(entries: [
                entry(.claude, daysAgo: 1, 4, model: "m1"),
                entry(.claude, 6, model: "m2")
            ], billing: .metered))
        ])
        store.tab = .cost
        store.breakdownTab = .models
        #expect(store.chartSeries.map(\.id) == ["m2", "m1"])
        #expect(store.chartSeries.first?.cumulativeValues.last == 6)
        #expect(store.breakdownItems().map(\.title) == ["m2", "m1"])

        store.tab = .tokens
        store.breakdownTab = .tokenKinds
        #expect(store.breakdownTabs.contains(.tokenKinds))
        #expect(store.breakdownItems().map(\.id) == ["input"])
    }
}

@MainActor
struct UsageCapTests {
    private func store(_ caps: [UsageCap]) async -> UsageStore {
        let settings = makeSettings()
        settings.caps = caps
        return await loadedStore([
            StubSource(.claude, reading: SourceReading(entries: [entry(.claude, 5, model: "claude-opus-5-6")])),
            StubSource(.claude, "enterprise", reading: SourceReading(entries: [
                entry(.claude, 40, model: "claude-opus-5-6"), entry(.claude, 7, model: "claude-opus-4-8"),
                entry(.claude, 20, model: "claude-sonnet-5-6"), entry(.claude, daysAgo: 1, 3, model: "claude-opus-5-6")
            ]))
        ], settings: settings)
    }

    @Test func 指定したアカウントとモデルだけを数える() async {
        let store = await store([
            UsageCap(amount: 100), UsageCap(accounts: [company], amount: 100),
            UsageCap(models: ["claude-opus-5-6"], amount: 100),
            UsageCap(accounts: [company], models: ["claude-opus*"], amount: 50),
            UsageCap(accounts: [company], period: .day, metric: .tokens, amount: 1_000)
        ])
        #expect(store.capStatuses.map(\.used) == [75, 70, 48, 50, 300])
        #expect(store.capStatuses.map(\.level) == [.ok, .ok, .ok, .over, .ok])
        #expect(store.worstCapLevel == .over)
        store.showOnly(store.accounts[0])
        #expect(store.visibleCaps.map(\.used) == [75, 48])
    }

    @Test func 名前が無ければ対象から付ける() async {
        let store = await store([
            UsageCap(amount: 1), UsageCap(accounts: [company], models: ["claude-opus*"], period: .week, amount: 1),
            UsageCap(name: "会社", amount: 1)
        ])
        #expect(store.capStatuses.map(\.title) == ["すべて・1 か月", "Claude Enterprise / Opus 全般・1 週間", "会社"])
    }

    @Test func 系列の指定は似た名前を巻き込まない() {
        #expect(UsageCap.family(of: "claude-opus-5-6") == "claude-opus*")
        #expect(UsageCap.family(of: "gpt-5.6-sol") == nil)
    }

    @Test func 単価不明の利用があれば伝える() async {
        let settings = makeSettings()
        settings.caps = [UsageCap(amount: 10), UsageCap(metric: .tokens, amount: 10)]
        let store = await loadedStore([StubSource(.claude, reading: SourceReading(entries: [entry(.claude, nil)]))],
                                      settings: settings)
        #expect(store.capStatuses.map(\.hasUnpriced) == [true, false])
    }
}

private final class Counter: @unchecked Sendable {
    private let lock = NSLock()
    private var stored = 0
    var value: Int { lock.withLock { stored } }
    func increment() { lock.withLock { stored += 1 } }
}

private final class Flag: @unchecked Sendable {
    private let lock = NSLock()
    private var stored = false
    var value: Bool { lock.withLock { stored } }
    func set() { lock.withLock { stored = true } }
}

@MainActor
struct AppSettingsTests {
    @Test(arguments: [("claudeOnly", Agent.claude), ("cursorOnly", .cursor), ("codexOnly", .codex)])
    func 旧設定の単独表示を引き継ぐ(mode: String, agent: Agent) {
        let settings = makeSettings { $0.set(mode, forKey: "costSourceMode") }
        #expect(Agent.allCases.filter { settings.isIncluded(UsageAccount(agent: $0)) } == [agent])
    }

    @Test func 旧メニューバー設定を引き継ぐ() {
        #expect(makeSettings().menuBarValue == .limit)
        #expect(makeSettings { $0.set("iconOnly", forKey: "menuBarRepresentation") }.menuBarValue == .none)
    }

    @Test func 初回起動は一度だけ() {
        let defaults = scratchDefaults()
        #expect(AppSettings(defaults: defaults).isFirstLaunch)
        #expect(!AppSettings(defaults: defaults).isFirstLaunch)
    }

    /// 既定では送るが、以前に断った人の答えは変えない。
    @Test func 統計は既定で送り以前の拒否は守る() {
        #expect(makeSettings().analyticsConsent)
        #expect(makeSettings().needsAnalyticsNotice)
        let declined = makeSettings { $0.set(false, forKey: "analyticsConsent") }
        #expect(!declined.analyticsConsent)
        #expect(!declined.needsAnalyticsNotice)
    }

    @Test func 統計のお知らせは一度だけ出す() {
        let defaults = scratchDefaults()
        AppSettings(defaults: defaults).acknowledgeAnalyticsNotice()
        #expect(!AppSettings(defaults: defaults).needsAnalyticsNotice)
    }

    @Test func アカウントの設定を永続化する() {
        let defaults = scratchDefaults()
        let account = UsageAccount(agent: .claude, suffix: "enterprise")
        let settings = AppSettings(defaults: defaults)
        settings.setIncluded(false, for: account)
        settings.setInMenuBar(false, for: account)
        settings.setName(" 会社 ", for: account)
        settings.addFolder("/x/codex", agent: .codex)
        settings.caps = [UsageCap(name: "c", accounts: [account.id], models: ["claude-opus*"], amount: 5)]
        let restored = AppSettings(defaults: defaults)
        #expect(!restored.isIncluded(account))
        #expect(restored.isIncluded(UsageAccount(agent: .claude)))
        #expect(!restored.isInMenuBar(account))
        #expect(restored.name(of: account) == "会社")
        #expect(restored.extraFolders == ["/x/codex": .codex])
        #expect(restored.caps == settings.caps)
        restored.setName("", for: account)
        #expect(restored.name(of: account) == "Claude Enterprise")
    }

    @Test func 以前の上限と場所を引き継ぐ() {
        let settings = makeSettings {
            $0.set(20.0, forKey: "dailyBudgetLimit")
            $0.set(300.0, forKey: "budgetLimit")
            $0.set(90, forKey: "budgetWarnPercent")
            $0.set("/x/claude", forKey: "claudeDirectory")
        }
        #expect(settings.caps.map(\.period) == [.day, .month])
        #expect(settings.caps.map(\.amount) == [20, 300])
        #expect(settings.caps.map(\.warnPercent) == [90, 90])
        #expect(settings.extraFolders == ["/x/claude": .claude])
    }

    /// 円で決めた上限が、レートの更新だけで勝手に動かないこと。
    @Test func 円の上限はレート更新後も変わらない() {
        let defaults = scratchDefaults()
        defaults.set(150.0, forKey: Money.rateKey(for: .jpy))
        let settings = AppSettings(defaults: defaults)
        settings.caps = [UsageCap(amount: 30), UsageCap(metric: .tokens, amount: 30)]
        settings.displayCurrency = .jpy
        #expect(settings.caps.map(\.amount) == [4500, 30])
        defaults.set(151.2, forKey: Money.rateKey(for: .jpy))
        #expect(settings.caps[0].amount == 4500)
        #expect(settings.usd(4500) == 4500 / 151.2)
    }

    /// 換算できないまま通貨だけ変えると、30 ドルの上限が 30 円になり、すぐに超過と判定される。
    @Test func レートが届くまで上限は元の通貨のまま扱う() {
        let defaults = scratchDefaults()
        let settings = AppSettings(defaults: defaults)
        settings.caps = [UsageCap(amount: 30)]
        settings.displayCurrency = .eur
        #expect(settings.limitCurrency == .usd)
        #expect(settings.usd(30) == 30)

        defaults.set(0.9, forKey: Money.rateKey(for: .eur))
        settings.convertLimits()
        #expect(settings.limitCurrency == .eur)
        #expect(settings.caps[0].amount == 27)
    }

    @Test func ドルで保存された旧上限を一度だけ円に直す() {
        let defaults = scratchDefaults()
        defaults.set(DisplayCurrency.jpy.rawValue, forKey: Money.currencyKey)
        defaults.set(150.0, forKey: Money.rateKey(for: .jpy))
        defaults.set(10.0, forKey: "budgetLimit")
        #expect(AppSettings(defaults: defaults).caps.map(\.amount) == [1500])
        #expect(AppSettings(defaults: defaults).caps.map(\.amount) == [1500])
    }
}

struct CSVExportTests {
    @Test func 明細を1行ずつ書き出し数式を無害にする() {
        let day = LocalDay.date(from: "2026-07-16")!
        let csv = CSVExport.csv([
            .init(day: day, account: "claude", project: "/p/a,b", model: "m", amount: .init(cost: 1.5, tokens: 10)),
            .init(day: day, account: "codex", project: nil, model: "=cmd()", amount: .init(tokens: 2, hasUnpriced: true)),
            .init(day: day, account: "pro", project: nil, model: "m", amount: .init(cost: 9, tokens: 3))
        ], flat: ["pro"]) { $0.uppercased() }
        #expect(csv == """
        date,account,billing,project,model,cost_usd,tokens
        2026-07-16,CLAUDE,metered,"/p/a,b",m,1.500000,10
        2026-07-16,CODEX,metered,,'=cmd(),,2
        2026-07-16,PRO,subscription,,m,,3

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
        #expect(UsageText.percent(0.004) == "<1%")
        #expect(UsageText.percent(0) == "0%")
        #expect(UsageText.percent(0.256) == "26%")
    }

    @Test func 残り時間は大きい単位から二つまで() {
        #expect(UsageText.duration(20) == "1分")
        #expect(UsageText.duration(2 * 3_600 + 10 * 60) == "2時間10分")
        #expect(UsageText.duration(3 * 86_400 + 8 * 3_600 + 60) == "3日8時間")
        #expect(UsageText.duration(3_600) == "1時間")
    }

    @Test func どれくらい前かは大きい単位だけ() {
        #expect(UsageText.age(93 * 86_400 + 5 * 3_600) == "93日")
        #expect(UsageText.age(40 * 60) == "40分")
    }

    @Test func フィードバックの宛先に載せるのは版だけ() {
        let url = Feedback.url(version: "1.2.3", system: .init(majorVersion: 26, minorVersion: 1, patchVersion: 0))
        #expect(url?.query(percentEncoded: false) == "template=feedback.yml&environment=Tokfuel 1.2.3 / macOS 26.1.0")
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
