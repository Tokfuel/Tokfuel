import Foundation
import Testing
@testable import TokfuelCore
@testable import TokfuelSettings
@testable import TokfuelStore
@testable import TokfuelUI

@MainActor
private func makeSettings(_ prepare: (UserDefaults) -> Void = { _ in }) -> AppSettings {
    let defaults = UserDefaults(suiteName: "provider-selection-\(UUID())")!
    prepare(defaults)
    return AppSettings(defaults: defaults)
}

private struct StubDriver: CostDriver {
    let provider: UsageProvider
    var isAvailable = true
    var onRead: @Sendable () -> Void = {}

    func snapshot(from: String, to: String) async -> CostSnapshot {
        onRead()
        return CostSnapshot(daily: [to: 1])
    }
}

@MainActor
struct ProviderSettingsTests {
    @Test func 新規インストールは登録待ちで始まる() {
        let suite = "provider-fresh-\(UUID())"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        #expect(AppSettings(defaults: defaults).providerRegistration == .pending)
        // 答えずに再起動しても、既存ユーザー扱いで読み始めない。
        #expect(AppSettings(defaults: defaults).providerRegistration == .pending)
    }

    @Test func 既存ユーザーは集計を続けたまま確認だけ求める() {
        let settings = makeSettings { $0.set(true, forKey: "hasLaunchedBefore") }
        #expect(settings.providerRegistration == .review)
        #expect(settings.enabledProviders == UsageProvider.legacyDefaults)
        #expect(!settings.menuBarShowsSources)
    }

    @Test(arguments: [("claudeOnly", UsageProvider.claude), ("cursorOnly", .cursor), ("codexOnly", .codex)])
    func 旧ソース設定の単独表示を引き継ぐ(mode: String, provider: UsageProvider) {
        let settings = makeSettings { $0.set(mode, forKey: "costSourceMode") }
        #expect(settings.enabledProviders == [provider])
    }

    @Test func 旧並べて表示はメニューバーの内訳として引き継ぐ() {
        let settings = makeSettings { $0.set("sideBySide", forKey: "costSourceMode") }
        #expect(settings.menuBarShowsSources)
        #expect(settings.enabledProviders == UsageProvider.legacyDefaults)
    }

    @Test func 登録した選択を永続化する() {
        let suite = "provider-persist-\(UUID())"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        AppSettings(defaults: defaults).register([.pi, .opencode])

        let reloaded = AppSettings(defaults: defaults)
        #expect(reloaded.providerRegistration == .done)
        #expect(reloaded.enabledProviders == [.pi, .opencode])
    }

    @Test func 最後の1つは外せない() {
        let settings = makeSettings()
        settings.register([.claude, .codex])
        settings.setEnabled(false, for: .codex)
        settings.setEnabled(false, for: .claude)
        #expect(settings.enabledProviders == [.claude])
        settings.register([])
        #expect(settings.enabledProviders == [.claude])
    }
}

@MainActor
struct ProviderFilteringTests {
    private let today = UsageStore.dateString(Date())

    private func report(cost: Double, models: [String: RetokReport.ModelUsage] = [:],
                        periodDays: Int = 30, daily: [String: Double] = [:]) -> RetokReport {
        let costs = daily.merging([today: cost]) { $1 }
        return RetokReport(periodDays: periodDays, filesScanned: 0, totals: .init(cost: cost),
                           cacheHitRate: 0, perModel: models,
                           daily: costs.mapValues { RetokReport.DailyCost(cost: $0) }, topSessions: [])
    }

    private func store(_ providers: Set<UsageProvider>,
                       drivers: [any CostDriver] = [StubDriver(provider: .cursor),
                                                    StubDriver(provider: .codex)]) -> UsageStore {
        let settings = makeSettings()
        settings.register(providers)
        let store = UsageStore(settings: settings, costDrivers: drivers)
        store.report = report(cost: 4)
        store.driverDailyByID = ["cursor": [today: 2], "codex": [today: 1]]
        return store
    }

    @Test func 外したプロバイダは今日と期間と予算の合計から消える() {
        let all = store(UsageProvider.legacyDefaults)
        all.setBudgetSpend(bySource: ["claude": 40, "cursor": 20, "codex": 10])
        #expect(all.todayCost == 7)
        #expect(all.periodTotalCost(for: all.report!) == 7)
        #expect(all.budgetSpend == 70)

        let codex = store([.codex])
        codex.setBudgetSpend(bySource: ["claude": 40, "cursor": 20, "codex": 10])
        #expect(codex.todayCost == 1)
        #expect(codex.periodTotalCost(for: codex.report!) == 1)
        #expect(codex.budgetSpend == 10)
        #expect(codex.chartRows(for: codex.report!).map(\.provider) == [.codex])
    }

    @Test func 表示窓より前の日は数えない() {
        let yesterday = UsageStore.dateString(Calendar.current.date(byAdding: .day, value: -1, to: Date())!)
        let store = store([.claude, .cursor])
        store.report = report(cost: 4, periodDays: 1, daily: [yesterday: 1])
        store.driverDailyByID = ["cursor": [yesterday: 9, today: 2]]
        #expect(store.dayRows(for: store.report!).map(\.date) == [today])
        #expect(store.periodTotalCost(for: store.report!) == 6)
    }

    @Test func 外したプロバイダは読みに行かない() async {
        let reads = ReadLog()
        let drivers = [UsageProvider.cursor, .codex, .pi].map { provider in
            StubDriver(provider: provider, isAvailable: provider != .pi) { reads.append(provider) }
        }
        let store = store([.codex, .pi], drivers: drivers)
        let snapshots = await store.fetchDriverSnapshots(from: today, to: today)
        #expect(Set(snapshots.keys) == ["codex"])
        #expect(reads.values == [.codex])
    }

    @Test func 登録前は読み込みを始めない() {
        let store = UsageStore(settings: makeSettings(), costDrivers: [StubDriver(provider: .codex)])
        store.reload()
        store.reloadReport()
        #expect(!store.isLoading)
        #expect(!store.isReportLoading)
    }

    @Test func プロバイダ行はコスト順で割合とトークンを持つ() {
        let store = store(UsageProvider.legacyDefaults)
        store.report = report(cost: 4, models: ["claude-x": .init(cost: 4, input: 10, output: 5, cacheRead: 85)])
        let rows = store.providerRows(for: store.report!)
        #expect(rows.map(\.provider) == [.claude, .cursor, .codex])
        #expect(abs(rows[0].share - 4.0 / 7) < 0.0001)
        #expect(rows[0].tokens?.total == 100)
        #expect(rows[1].tokens == nil)
    }

    @Test func 単価不明のモデルは0円ではなく不明として並ぶ() {
        let store = store([.copilot], drivers: [StubDriver(provider: .copilot)])
        store.applyDriverSnapshots(["copilot": CostSnapshot(tokensByModel: ["gpt-x": TokenUsage(input: 9)])])
        let rows = store.modelRows(for: store.report!)
        #expect(rows.map(\.model) == ["gpt-x"])
        #expect(rows.first?.cost == nil)
        #expect(store.providerRows(for: store.report!).map(\.provider) == [.copilot])
        #expect(store.tokenTotals(for: store.report!).total == 9)
    }

    @Test func 同名モデルもプロバイダが違えば別の行にする() {
        let store = store([.claude, .cursor])
        store.report = report(cost: 4, models: ["same": .init(cost: 4)])
        store.driverModelByID = ["cursor": ["same": 2]]
        #expect(store.modelRows(for: store.report!).map(\.id) == ["claude|same", "cursor|same"])
    }

    @Test func 劣化警告は集計対象のソースだけ出す() {
        let degraded = ["cursor": CostSnapshot(health: .degraded(.remoteUnavailable)),
                        "codex": CostSnapshot(daily: [today: 1])]
        let codex = store([.codex])
        codex.applyDriverSnapshots(degraded)
        #expect(codex.degradedSourceWarnings.isEmpty)
        #expect(!codex.todayCostUnavailable)

        let cursor = store([.cursor])
        cursor.applyDriverSnapshots(degraded)
        #expect(cursor.degradedSourceWarnings.map(\.id) == ["cursor"])
        #expect(cursor.todayCostUnavailable)
    }

    @Test func 選択の要約は3つから件数にする() {
        #expect(PopoverView.providerSummary([.codex, .claude]) == "Claude、Codex")
        #expect(PopoverView.providerSummary([.codex, .claude, .pi]) == "3 プロバイダ")
    }
}

private final class ReadLog: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: [UsageProvider] = []
    var values: [UsageProvider] { lock.withLock { stored } }
    func append(_ provider: UsageProvider) { lock.withLock { stored.append(provider) } }
}

@Suite struct MenuBarSourceTests {
    private func title(representation: MenuBarRepresentation = .amount, shows: Bool = true,
                       unavailable: Bool = false, sources: [MenuBarSource]) -> String {
        MenuBarReadout.content(for: MenuBarInput(
            metric: .today, representation: representation, showsSources: shows,
            gauge: MenuBarGauge(todaySpend: 6, todayBasis: 20),
            sources: sources, isUnavailable: unavailable)).title
    }

    private let claude = MenuBarSource(name: "Claude", today: 4)

    @Test func 内訳は金額のあるソースだけ並べる() {
        let sources = [claude, MenuBarSource(name: "Codex", today: 2), MenuBarSource(name: "Pi")]
        #expect(title(sources: sources) == "Claude \(Money.format(4)) · Codex \(Money.format(2))")
        #expect(title(shows: false, sources: sources) == Money.format(6))
    }

    @Test func 取れていないソースは0円ではなく不明にする() {
        let cursor = MenuBarSource(name: "Cursor", isUnavailable: true)
        #expect(title(sources: [claude, cursor])
                == "Claude \(Money.format(4)) · Cursor \(MenuBarReadout.unavailableText)")
    }

    @Test func どのソースも取れていなければ金額も割合も不明() {
        #expect(title(unavailable: true, sources: []) == MenuBarReadout.unavailableText)
        #expect(title(representation: .percent, unavailable: true, sources: [])
                == MenuBarReadout.unavailableText)
    }

    @Test func まだ使っていない日は合計だけを出す() {
        #expect(title(sources: [MenuBarSource(name: "Claude")]) == Money.format(6))
    }
}

@Suite struct TokenUsageFormatTests {
    @Test func 単位の境目で1000を出さない() {
        #expect(TokenUsage.format(999) == "999")
        #expect(TokenUsage.format(1_500) == "1.5K")
        #expect(TokenUsage.format(999_960) == "1.0M")
        #expect(TokenUsage.format(2_300_000_000) == "2.3B")
    }
}
