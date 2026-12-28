import Foundation
import Testing
@testable import TokfuelSync

private actor FakeCloud: SnapshotCloud {
    var payloads: [Data] = []
    var isFailing = false
    func set(_ payloads: [Data], failing: Bool = false) { self.payloads = payloads; isFailing = failing }
    func save(_ snapshot: MacSnapshot) async throws {}
    func delete(macID: String) async throws {}
    func fetchAll() async throws -> [Data] {
        if isFailing { throw URLError(.notConnectedToInternet) }
        return payloads
    }
}

private func payload(_ id: String, version: Int = 1) throws -> Data {
    try MacSnapshot(version: version, macID: id, macName: id, writtenAt: Date(timeIntervalSince1970: 0),
                    accounts: []).encoded()
}

struct SnapshotRepositoryTests {
    private let cloud = FakeCloud()
    private let cache = FileManager.default.temporaryDirectory.appending(path: "tokfuel-tests-\(UUID()).json")
    private var repository: SnapshotRepository { SnapshotRepository(cloud: cloud, cacheURL: cache) }

    @Test func failureFallsBackToCache() async throws {
        await cloud.set([try payload("a")])
        _ = await repository.refresh()
        await cloud.set([], failing: true)
        let result = await repository.refresh()
        #expect(result.failed)
        #expect(result.macs.map(\.macID) == ["a"])
    }

    @Test func newerRecordSetsNeedsUpdate() async throws {
        await cloud.set([try payload("a"), try payload("b", version: 2)])
        let result = await repository.refresh()
        #expect(result.needsUpdate)
        #expect(result.macs.map(\.macID) == ["a"])
    }

    @Test func emptyCloudClearsCache() async throws {
        await cloud.set([try payload("a")])
        _ = await repository.refresh()
        await cloud.set([])
        _ = await repository.refresh()
        #expect(repository.cached().isEmpty)
    }
}
