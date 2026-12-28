import Foundation
import Testing
@testable import TokfuelCore
@testable import TokfuelSettings
@testable import TokfuelStore
@testable import TokfuelSync
@testable import TokfuelUI

private let now = Calendar.current.date(from: DateComponents(year: 2026, month: 7, day: 16, hour: 15))!

private struct Source: UsageSource {
    let account: UsageAccount
    var reading = SourceReading()
    var isAvailable: Bool { true }
    var watchedPaths: [String] { [] }
    func load(isUserInitiated: Bool) async -> SourceReading { reading }
}

private func source(_ agent: Agent, _ suffix: String? = nil, _ reading: SourceReading) -> Source {
    Source(account: UsageAccount(agent: agent, suffix: suffix), reading: reading)
}

private func entry(cost: Double?, daysAgo: Int = 0, model: String = "no-such-model") -> UsageEntry {
    UsageEntry(timestamp: Calendar.current.date(byAdding: .day, value: -daysAgo, to: now)!, agent: .claude,
               project: "/Users/x/secret-project", model: model, tokens: TokenUsage(input: 100), reportedCost: cost)
}

@MainActor
private func snapshot(_ sources: [Source], _ prepare: (AppSettings) -> Void = { _ in }) async -> MacSnapshot {
    let settings = AppSettings(defaults: UserDefaults(suiteName: "tokfuel-tests-\(UUID())")!)
    prepare(settings)
    let store = UsageStore(settings: settings, defaults: UserDefaults(suiteName: "tokfuel-tests-\(UUID())")!,
                           sources: sources, now: { now })
    await store.refresh().value
    return store.snapshot(macID: "mac", macName: "MacBook")
}

@MainActor
struct SnapshotBuilderTests {
    @Test func excludedAndIdleAccountsAreLeftOut() async {
        let result = await snapshot([
            source(.claude, nil, SourceReading(entries: [entry(cost: 1)])),
            source(.claude, "old", SourceReading(entries: [entry(cost: 1, daysAgo: 90)])),
            source(.codex, nil, SourceReading(entries: [entry(cost: 1)]))
        ]) { $0.setIncluded(false, for: UsageAccount(agent: .codex)) }
        #expect(result.accounts.map(\.id) == ["claude"])
    }

    @Test func meteredAccountCarriesNameCostAndDay() async {
        let account = await snapshot([source(.claude, nil, SourceReading(entries: [entry(cost: 2)]))]) {
            $0.setName("会社", for: UsageAccount(agent: .claude))
        }.accounts[0]
        #expect(account.name == "会社")
        #expect(account.colorHex == "#D97757")
        #expect(account.today == .init(day: "2026-07-16", tokens: 100, costUSD: 2))
    }

    @Test func unpricedCostIsNil() async {
        let account = await snapshot([source(.claude, nil, SourceReading(entries: [entry(cost: nil)]))]).accounts[0]
        #expect(account.today.costUSD == nil)
        #expect(account.today.tokens == 100)
    }

    @Test func unknownAccountHasNilAmounts() async {
        let account = await snapshot([source(.cursor, nil, SourceReading(problem: .unreachable))]).accounts[0]
        #expect(account.today.tokens == nil)
        #expect(account.today.costUSD == nil)
    }

    @Test func subscriptionHasNoCost() async {
        let reading = SourceReading(entries: [entry(cost: 2)], billing: .subscription)
        let account = await snapshot([source(.claude, nil, reading)]).accounts[0]
        #expect(account.billing == .subscription)
        #expect(account.today.costUSD == nil)
    }

    @Test func payloadHasNoPaths() async throws {
        let data = try await snapshot([source(.claude, nil, SourceReading(entries: [entry(cost: 1)]))]).encoded()
        #expect(!String(decoding: data, as: UTF8.self).contains("secret-project"))
    }
}
