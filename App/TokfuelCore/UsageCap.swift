import Foundation

public enum UsageMetric: String, CaseIterable, Identifiable, Sendable, Codable {
    case cost, tokens

    public var id: String { rawValue }
    public var label: String { self == .cost ? "コスト" : "トークン" }
}

/// 自分で決める上限。対象のアカウントやモデルを絞れるので、会社の Enterprise だけ、Opus だけ、のように見張れる。
public struct UsageCap: Identifiable, Equatable, Sendable, Codable {
    public enum Period: String, CaseIterable, Identifiable, Sendable, Codable {
        case day, week, month

        public var id: String { rawValue }

        public var label: String {
            switch self {
            case .day: return "1 日"
            case .week: return "1 週間"
            case .month: return "1 か月"
            }
        }

        public func interval(containing date: Date, calendar: Calendar = .current) -> DateInterval {
            let component: Calendar.Component = self == .day ? .day : self == .week ? .weekOfYear : .month
            return calendar.dateInterval(of: component, for: date) ?? DateInterval(start: date, duration: 0)
        }
    }

    public var id: UUID
    public var name: String
    /// 空なら全アカウント。
    public var accounts: Set<String>
    /// 空なら全モデル。`claude-opus*` のように末尾が `*` なら、その系列すべて。
    public var models: Set<String>
    public var period: Period
    public var metric: UsageMetric
    /// コストなら表示通貨の額、トークンなら個数。
    public var amount: Double
    public var warnPercent: Int

    public init(id: UUID = UUID(), name: String = "", accounts: Set<String> = [], models: Set<String> = [],
                period: Period = .month, metric: UsageMetric = .cost, amount: Double = 0, warnPercent: Int = 80) {
        self.id = id
        self.name = name
        self.accounts = accounts
        self.models = models
        self.period = period
        self.metric = metric
        self.amount = amount
        self.warnPercent = warnPercent
    }

    public var filter: UsageFilter { UsageFilter(accounts: accounts.isEmpty ? nil : accounts, models: models) }

    /// `claude-opus-5-6` → `claude-opus*`。新しい版が出ても、キャップを作り直さずに済む。
    public static func family(of model: String) -> String? {
        let name = ModelPricing.canonicalName(model)
        guard let match = name.firstMatch(of: /^claude-[a-z]+/) else { return nil }
        return String(match.0) + "*"
    }
}

public struct UsageFilter: Equatable, Sendable {
    /// nil はすべて。空の集合は「該当なし」で、意味が逆になる。
    public var accounts: Set<String>?
    public var models: Set<String>

    public init(accounts: Set<String>? = nil, models: Set<String> = []) {
        self.accounts = accounts
        self.models = models
    }

    public static let all = UsageFilter()

    func includes(_ slot: UsageLedger.Slot) -> Bool {
        (accounts?.contains(slot.account) ?? true) && (models.isEmpty || matches(slot.model))
    }

    private func matches(_ model: String) -> Bool {
        models.contains(model) || models.contains {
            $0.hasSuffix("*") && ModelPricing.canonicalName(model).hasPrefix($0.dropLast() + "-")
        }
    }
}
