import Foundation
import TokfuelCore

public enum SnapshotError: Error, Equatable {
    case newerVersion
}

public struct MacSnapshot: Codable, Sendable, Equatable {
    public static let currentVersion = 1

    public struct Today: Codable, Sendable, Equatable {
        public let day: String
        public let tokens: Int?
        public let costUSD: Double?

        public init(day: String, tokens: Int?, costUSD: Double?) {
            self.day = day
            self.tokens = tokens
            self.costUSD = costUSD
        }
    }

    public struct Account: Codable, Sendable, Equatable, Identifiable {
        public let id: String
        public let name: String
        public let agent: Agent
        public let colorHex: String
        public let plan: String?
        public let billing: Billing
        public let limits: LimitStatus?
        public let today: Today

        public init(id: String, name: String, agent: Agent, colorHex: String, plan: String?, billing: Billing,
                    limits: LimitStatus?, today: Today) {
            self.id = id
            self.name = name
            self.agent = agent
            self.colorHex = colorHex
            self.plan = plan
            self.billing = billing
            self.limits = limits
            self.today = today
        }
    }

    public let version: Int
    public let macID: String
    public let macName: String
    public let writtenAt: Date
    public let accounts: [Account]

    public init(version: Int = currentVersion, macID: String, macName: String, writtenAt: Date, accounts: [Account]) {
        self.version = version
        self.macID = macID
        self.macName = macName
        self.writtenAt = writtenAt
        self.accounts = accounts
    }

    public func encoded() throws -> Data { try JSONEncoder().encode(self) }

    public static func decoded(_ data: Data) throws -> MacSnapshot {
        // 新しい形式は中身の形も違いうるので、版だけを先に読む。
        struct Header: Decodable { let version: Int }
        guard try JSONDecoder().decode(Header.self, from: data).version <= currentVersion else {
            throw SnapshotError.newerVersion
        }
        return try JSONDecoder().decode(MacSnapshot.self, from: data)
    }

    public func hasSameContent(as other: MacSnapshot) -> Bool { content == other.content }

    private var content: [String] {
        [macID, macName] + accounts.map { account in
            "\(account.id)|\(account.name)|\(account.agent)|\(account.colorHex)|\(account.plan ?? "")|\(account.billing)|"
                + "\(String(describing: account.limits?.windows))|\(account.today)"
        }
    }
}
