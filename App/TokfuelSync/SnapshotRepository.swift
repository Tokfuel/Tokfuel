import Foundation

public struct SnapshotRepository: Sendable {
    public struct Result: Sendable {
        public let macs: [MacSnapshot]
        public let needsUpdate: Bool
        public let failed: Bool
    }

    private let cloud: any SnapshotCloud
    private let cacheURL: URL

    public init(cloud: any SnapshotCloud, cacheURL: URL) {
        self.cloud = cloud
        self.cacheURL = cacheURL
    }

    public func cached() -> [MacSnapshot] {
        let payloads = (try? JSONDecoder().decode([Data].self, from: Data(contentsOf: cacheURL))) ?? []
        return Self.decode(payloads).macs
    }

    public func refresh() async -> Result {
        do {
            let payloads = try await cloud.fetchAll()
            // Mac でオフにしたぶんを端末に残さないよう、空でも上書きする。
            try? JSONEncoder().encode(payloads).write(to: cacheURL, options: .atomic)
            let decoded = Self.decode(payloads)
            return Result(macs: decoded.macs, needsUpdate: decoded.needsUpdate, failed: false)
        } catch {
            return Result(macs: cached(), needsUpdate: false, failed: true)
        }
    }

    private static func decode(_ payloads: [Data]) -> (macs: [MacSnapshot], needsUpdate: Bool) {
        var macs: [MacSnapshot] = []
        var needsUpdate = false
        for payload in payloads {
            do {
                macs.append(try MacSnapshot.decoded(payload))
            } catch SnapshotError.newerVersion {
                needsUpdate = true
            } catch {
            }
        }
        return (macs.sorted { ($0.macName, $0.macID) < ($1.macName, $1.macID) }, needsUpdate)
    }
}
