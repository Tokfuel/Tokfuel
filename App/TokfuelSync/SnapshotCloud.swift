import CloudKit
import Foundation
#if os(macOS)
import Security
#endif

public protocol SnapshotCloud: Sendable {
    func save(_ snapshot: MacSnapshot) async throws
    func delete(macID: String) async throws
    func fetchAll() async throws -> [Data]
}

/// 利用者自身のプライベート DB に、Mac ごとのレコードを 1 件ずつ置く。
public struct CloudKitSnapshotCloud: SnapshotCloud {
    public static let containerID = "iCloud.com.akidon0000.tokfuel"
    private static let recordType = "MacSnapshot"
    private static let payloadKey = "payload"
    private static let zone = CKRecordZone(zoneName: "Usage")

    private let database: CKDatabase

    /// 権限の無い署名で呼ぶと落ちる。先に `isEntitled` を確かめる。
    public init() {
        database = CKContainer(identifier: Self.containerID).privateCloudDatabase
    }

    public static var isEntitled: Bool {
        #if os(macOS)
        guard let task = SecTaskCreateFromSelf(nil) else { return false }
        return SecTaskCopyValueForEntitlement(task, "com.apple.developer.icloud-services" as CFString, nil) != nil
        #else
        return true
        #endif
    }

    private func id(_ macID: String) -> CKRecord.ID {
        CKRecord.ID(recordName: macID, zoneID: Self.zone.zoneID)
    }

    public func save(_ snapshot: MacSnapshot) async throws {
        _ = try await database.modifyRecordZones(saving: [Self.zone], deleting: [])
        let record = CKRecord(recordType: Self.recordType, recordID: id(snapshot.macID))
        record.encryptedValues[Self.payloadKey] = try snapshot.encoded()
        let results = try await database.modifyRecords(saving: [record], deleting: [], savePolicy: .allKeys)
        _ = try results.saveResults[record.recordID]?.get()
    }

    public func delete(macID: String) async throws {
        do {
            _ = try await database.deleteRecord(withID: id(macID))
        } catch let error as CKError where error.code == .unknownItem || error.code == .zoneNotFound {
        }
    }

    public func fetchAll() async throws -> [Data] {
        do {
            var payloads: [Data] = []
            var token: CKServerChangeToken?
            var isMoreComing = true
            while isMoreComing {
                let changes = try await database.recordZoneChanges(inZoneWith: Self.zone.zoneID, since: token)
                payloads += changes.modificationResultsByID.values.compactMap {
                    (try? $0.get())?.record.encryptedValues[Self.payloadKey] as? Data
                }
                token = changes.changeToken
                isMoreComing = changes.moreComing
            }
            return payloads
        } catch let error as CKError where error.code == .zoneNotFound || error.code == .userDeletedZone {
            return []
        }
    }
}
