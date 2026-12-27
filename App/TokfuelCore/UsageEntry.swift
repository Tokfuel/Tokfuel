import Foundation

/// 台帳の 1 行。エージェントへの 1 リクエスト（または 1 請求イベント）に対応する。
public struct UsageEntry: Sendable, Equatable, Codable {
    public var timestamp: Date
    public var agent: Agent
    /// どのアカウント（設定フォルダ）の利用か。読み取り元が付けるので、保存はしない。
    public var account = ""
    /// 作業ディレクトリの絶対パス。記録しないエージェントもある。
    public var project: String?
    public var model: String
    public var tokens: TokenUsage
    public var isFast: Bool
    /// エージェント自身が記録した金額。計算した金額は保存しない——単価表を直したとき過去分にも効かせるため。
    public var reportedCost: Double?
    /// 分岐や再開で同じ記録が別ファイルへ写されるので、横断で 1 回だけ数えるのに使う。
    public var key: String?

    public init(timestamp: Date, agent: Agent, project: String? = nil, model: String,
                tokens: TokenUsage = TokenUsage(), isFast: Bool = false,
                reportedCost: Double? = nil, key: String? = nil) {
        self.timestamp = timestamp
        self.agent = agent
        self.project = project
        self.model = model
        self.tokens = tokens
        self.isFast = isFast
        self.reportedCost = reportedCost
        self.key = key
    }

    enum CodingKeys: String, CodingKey {
        case timestamp = "t", agent = "a", project = "p", model = "m", tokens = "u"
        case isFast = "f", reportedCost = "c", key = "k"
    }

    /// nil は「単価が分からない」。0 円とは区別する。
    public func cost(extraRates: [String: ModelRate] = [:]) -> Double? {
        reportedCost
            ?? ModelPricing.cost(model: model, tokens: tokens, isFast: isFast, extraRates: extraRates)
    }
}

public protocol UsageSource: Sendable {
    var account: UsageAccount { get }
    var isAvailable: Bool { get }
    var location: String? { get }
    /// 変化を監視するパス。空ならファイルの変化では更新できない（通信で取るソース）。
    var watchedPaths: [String] { get }
    func load(isUserInitiated: Bool) async -> SourceReading
}

public extension UsageSource {
    var location: String? { nil }
}

public struct SourceReading: Sendable {
    public var entries: [UsageEntry]
    public var problem: SourceProblem?
    /// 取得に失敗しているとき、`entries` がいつの時点のものか。
    public var lastSuccess: Date?
    public var limits: LimitStatus?
    /// 契約の種類（Pro、Enterprise など）。
    public var plan: String?
    /// 読み取り元が見分けられたときだけ入る。
    public var billing: Billing?
    /// 単価表にまだ無いモデルのために、エージェント自身が持っている単価。
    public var rates: [String: ModelRate] = [:]

    public init(entries: [UsageEntry] = [], problem: SourceProblem? = nil, lastSuccess: Date? = nil,
                limits: LimitStatus? = nil, plan: String? = nil, billing: Billing? = nil,
                rates: [String: ModelRate] = [:]) {
        self.entries = entries
        self.problem = problem
        self.lastSuccess = lastSuccess
        self.limits = limits
        self.plan = plan
        self.billing = billing
        self.rates = rates
    }
}

/// 「使っていない」と「取れていない」を UI が書き分けるための状態。
public enum SourceProblem: Sendable, Equatable {
    case signedOut
    /// ディスクのトークンは期限が先でも失効しうるので、サインインし直す以外に回復手段が無い。
    case credentialsRejected
    case unreachable
    case unreadable

    public var message: String {
        switch self {
        case .signedOut: return "サインインすると使用状況を取得できます"
        // アプリ側はまだ有効だと思っているので、単に開き直すだけでは直らない。
        case .credentialsRejected: return "サインインの期限切れです。サインアウトして、もう一度サインインしてください"
        case .unreachable: return "使用状況を取得できません。ネットワーク接続を確認してください"
        case .unreadable: return "履歴を読み込めません"
        }
    }

    public var isResolvedBySigningIn: Bool { self == .signedOut || self == .credentialsRejected }
}
