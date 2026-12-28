import CloudKit
import Foundation
import Testing
@testable import TokfuelCore
@testable import TokfuelSync

private actor FakeCloud: SnapshotCloud {
    var saved: [MacSnapshot] = []
    var deleted: [String] = []
    var failure: (any Error)?

    func fail(with error: (any Error)?) { failure = error }
    func save(_ snapshot: MacSnapshot) async throws {
        if let failure { throw failure }
        saved.append(snapshot)
    }
    func delete(macID: String) async throws {
        if let failure { throw failure }
        deleted.append(macID)
    }
    func fetchAll() async throws -> [Data] { [] }
}

private final class Clock: @unchecked Sendable { var time = Date(timeIntervalSince1970: 1_000_000) }

private func snapshot(tokens: Int) -> MacSnapshot {
    MacSnapshot(macID: "mac", macName: "MacBook", writtenAt: Date(), accounts: [
        .init(id: "claude", name: "Claude", agent: .claude, colorHex: "#D97757", plan: nil, billing: .metered,
              limits: nil, today: .init(day: "2026-07-16", tokens: tokens, costUSD: 1))])
}

@MainActor
struct SnapshotPublisherTests {
    private let cloud = FakeCloud()
    private let clock = Clock()
    private let defaults = UserDefaults(suiteName: "tokfuel-tests-\(UUID())")!

    private func publisher() -> SnapshotPublisher {
        SnapshotPublisher(cloud: cloud, defaults: defaults, now: { [clock] in clock.time })
    }

    @Test func disabledNeverSavesOrDeletes() async {
        await publisher().update(snapshot(tokens: 1), isEnabled: false)
        #expect(await cloud.saved.isEmpty)
        #expect(await cloud.deleted.isEmpty)
    }

    @Test func unchangedContentIsNotSaved() async {
        let publisher = publisher()
        await publisher.update(snapshot(tokens: 1), isEnabled: true)
        clock.time += 301
        await publisher.update(snapshot(tokens: 1), isEnabled: true)
        #expect(await cloud.saved.count == 1)
    }

    @Test func changeWithinFiveMinutesWaits() async {
        let publisher = publisher()
        await publisher.update(snapshot(tokens: 1), isEnabled: true)
        clock.time += 299
        await publisher.update(snapshot(tokens: 2), isEnabled: true)
        #expect(await cloud.saved.count == 1)
        clock.time += 2
        await publisher.update(snapshot(tokens: 2), isEnabled: true)
        #expect(await cloud.saved.count == 2)
    }

    /// 値が変わらなくても、古いままに見えないよう時刻を送り直す。
    @Test func unchangedContentIsResentAfterAnHour() async {
        let publisher = publisher()
        await publisher.update(snapshot(tokens: 1), isEnabled: true)
        clock.time += 3_601
        await publisher.update(snapshot(tokens: 1), isEnabled: true)
        #expect(await cloud.saved.count == 2)
    }

    @Test func failedSaveWaitsBeforeRetrying() async {
        await cloud.fail(with: CKError(.networkUnavailable))
        let publisher = publisher()
        await publisher.update(snapshot(tokens: 1), isEnabled: true)
        await cloud.fail(with: nil)
        clock.time += 299
        await publisher.update(snapshot(tokens: 1), isEnabled: true)
        #expect(await cloud.saved.isEmpty)
        clock.time += 2
        await publisher.update(snapshot(tokens: 1), isEnabled: true)
        #expect(await cloud.saved.count == 1)
    }

    @Test func turningOffDeletesOnce() async {
        let publisher = publisher()
        await publisher.update(snapshot(tokens: 1), isEnabled: true)
        await publisher.update(snapshot(tokens: 1), isEnabled: false)
        await publisher.update(snapshot(tokens: 1), isEnabled: false)
        #expect(await cloud.deleted == [publisher.macID])
    }

    @Test func failedDeleteIsRetriedAfterRelaunch() async {
        let first = publisher()
        await first.update(snapshot(tokens: 1), isEnabled: true)
        await cloud.fail(with: CKError(.networkUnavailable))
        await first.update(snapshot(tokens: 1), isEnabled: false)
        await cloud.fail(with: nil)
        await publisher().update(snapshot(tokens: 1), isEnabled: false)
        #expect(await cloud.deleted == [first.macID])
    }

    @Test func signedOutSetsProblem() async {
        await cloud.fail(with: CKError(.notAuthenticated))
        let publisher = publisher()
        await publisher.update(snapshot(tokens: 1), isEnabled: true)
        #expect(publisher.problem == "iCloud にサインインしてください")
        await cloud.fail(with: CKError(.networkUnavailable))
        clock.time += 301
        await publisher.update(snapshot(tokens: 1), isEnabled: true)
        #expect(publisher.problem == "iCloud に送れませんでした")
    }
}
