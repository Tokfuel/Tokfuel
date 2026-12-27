import Foundation

public struct RetokReport: Codable, Sendable {
    public struct Totals: Codable, Sendable {
        public var cost: Double = 0
        public var input: Int = 0
        public var output: Int = 0
        public var cacheRead: Int = 0
        public var cacheWrite: Int = 0
        public var prompts: Int = 0
        public var requests: Int = 0

        public init(cost: Double = 0, input: Int = 0, output: Int = 0,
                    cacheRead: Int = 0, cacheWrite: Int = 0, prompts: Int = 0, requests: Int = 0) {
            self.cost = cost
            self.input = input
            self.output = output
            self.cacheRead = cacheRead
            self.cacheWrite = cacheWrite
            self.prompts = prompts
            self.requests = requests
        }

        enum CodingKeys: String, CodingKey {
            case cost, input, output, prompts, requests
            case cacheRead = "cache_read"
            case cacheWrite = "cache_write"
        }
    }

    public struct ModelUsage: Codable, Sendable {
        public var cost: Double = 0
        public var input: Int = 0
        public var output: Int = 0
        public var cacheRead: Int = 0
        public var cacheWrite: Int = 0
        public var requests: Int = 0

        public init(cost: Double = 0, input: Int = 0, output: Int = 0,
                    cacheRead: Int = 0, cacheWrite: Int = 0, requests: Int = 0) {
            self.cost = cost
            self.input = input
            self.output = output
            self.cacheRead = cacheRead
            self.cacheWrite = cacheWrite
            self.requests = requests
        }

        /// キャッシュ列を持たない旧バージョンの保存レポートも読めるように、欠けた列は 0 とみなす。
        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            cost = try c.decode(Double.self, forKey: .cost)
            input = try c.decode(Int.self, forKey: .input)
            output = try c.decode(Int.self, forKey: .output)
            cacheRead = try c.decodeIfPresent(Int.self, forKey: .cacheRead) ?? 0
            cacheWrite = try c.decodeIfPresent(Int.self, forKey: .cacheWrite) ?? 0
            requests = try c.decode(Int.self, forKey: .requests)
        }

        enum CodingKeys: String, CodingKey {
            case cost, input, output, requests
            case cacheRead = "cache_read"
            case cacheWrite = "cache_write"
        }

        public var tokens: TokenUsage {
            TokenUsage(input: input, cacheRead: cacheRead, cacheWrite: cacheWrite, output: output)
        }
    }

    public struct DailyCost: Codable, Sendable {
        public var cost: Double = 0
        public var output: Int = 0

        public init(cost: Double = 0, output: Int = 0) {
            self.cost = cost
            self.output = output
        }
    }

    public struct TopSession: Codable, Identifiable, Sendable {
        public let session: String
        public let project: String
        public let cost: Double
        public let prompts: Int
        public let maxContext: Int
        public var id: String { session }

        public init(session: String, project: String, cost: Double, prompts: Int, maxContext: Int) {
            self.session = session
            self.project = project
            self.cost = cost
            self.prompts = prompts
            self.maxContext = maxContext
        }

        enum CodingKeys: String, CodingKey {
            case session, project, cost, prompts
            case maxContext = "max_context"
        }
    }

    public let periodDays: Int
    public let filesScanned: Int
    public let totals: Totals
    public let cacheHitRate: Double
    public let perModel: [String: ModelUsage]
    public let daily: [String: DailyCost]
    public let topSessions: [TopSession]

    public init(periodDays: Int, filesScanned: Int, totals: Totals, cacheHitRate: Double,
                perModel: [String: ModelUsage], daily: [String: DailyCost],
                topSessions: [TopSession]) {
        self.periodDays = periodDays
        self.filesScanned = filesScanned
        self.totals = totals
        self.cacheHitRate = cacheHitRate
        self.perModel = perModel
        self.daily = daily
        self.topSessions = topSessions
    }

    enum CodingKeys: String, CodingKey {
        case totals, daily
        case periodDays = "period_days"
        case filesScanned = "files_scanned"
        case cacheHitRate = "cache_hit_rate"
        case perModel = "per_model"
        case topSessions = "top_sessions"
    }

    public static func empty(periodDays: Int) -> RetokReport {
        RetokReport(periodDays: periodDays, filesScanned: 0, totals: Totals(), cacheHitRate: 0,
                    perModel: [:], daily: [:], topSessions: [])
    }

    public var dailySorted: [(date: String, cost: Double)] {
        daily.map { (date: $0.key, cost: $0.value.cost) }.sorted { $0.date < $1.date }
    }

    public var modelsSorted: [(model: String, usage: ModelUsage)] {
        perModel.map { (model: $0.key, usage: $0.value) }.sorted { $0.usage.cost > $1.usage.cost }
    }

    public func cost(on date: String) -> Double? { daily[date]?.cost }

    public func merging(daily other: [String: DailyCost]) -> RetokReport {
        var merged = daily
        for (date, value) in other { merged[date] = value }
        return RetokReport(periodDays: periodDays, filesScanned: filesScanned, totals: totals,
                           cacheHitRate: cacheHitRate, perModel: perModel, daily: merged,
                           topSessions: topSessions)
    }
}
