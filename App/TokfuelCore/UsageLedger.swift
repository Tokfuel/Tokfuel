import Foundation

/// 全履歴を 1 時間単位に畳んだ台帳。期間や切り口を変えても読み直さず、ここへの問い合わせだけで答える。
public struct UsageLedger: Sendable {
    public struct Slot: Sendable, Hashable {
        public let hour: Date
        public let account: String
        public let project: String?
        public let model: String
    }

    public struct Breakdown: Sendable, Equatable {
        public var input = 0
        public var cachedInput = 0
        public var cacheWrite = 0
        public var output = 0

        public init(input: Int = 0, cachedInput: Int = 0, cacheWrite: Int = 0, output: Int = 0) {
            self.input = input
            self.cachedInput = cachedInput
            self.cacheWrite = cacheWrite
            self.output = output
        }
    }

    public struct Amount: Sendable, Equatable {
        public var cost = 0.0
        public var tokens = 0
        public var breakdown = Breakdown()
        public var hasUnpriced = false

        public init(cost: Double = 0, tokens: Int = 0, breakdown: Breakdown = Breakdown(), hasUnpriced: Bool = false) {
            self.cost = cost
            self.tokens = tokens
            self.breakdown = breakdown
            self.hasUnpriced = hasUnpriced
        }

        /// 金額がまったく分からない。0 円と書くと「無料」に読める。
        public var isCostUnknown: Bool { hasUnpriced && cost == 0 }

        public func value(_ metric: UsageMetric) -> Double { metric == .cost ? cost : Double(tokens) }

        static func += (lhs: inout Amount, rhs: Amount) {
            lhs.cost += rhs.cost
            lhs.tokens += rhs.tokens
            lhs.breakdown.input += rhs.breakdown.input
            lhs.breakdown.cachedInput += rhs.breakdown.cachedInput
            lhs.breakdown.cacheWrite += rhs.breakdown.cacheWrite
            lhs.breakdown.output += rhs.breakdown.output
            lhs.hasUnpriced = lhs.hasUnpriced || rhs.hasUnpriced
        }
    }

    private let slots: [(slot: Slot, amount: Amount)]
    private let calendar: Calendar

    public static let empty = UsageLedger(entries: [])

    public init(entries: [UsageEntry], extraRates: [String: ModelRate] = [:], calendar: Calendar = .current) {
        self.calendar = calendar
        var seen = Set<String>()
        var amounts: [Slot: Amount] = [:]
        var hours: [Int: Date] = [:]
        for entry in entries {
            if let key = entry.key, !seen.insert("\(entry.agent.rawValue)|\(key)").inserted { continue }
            // 時差が 15 分刻みの地域があるので、15 分ごとに「どの 1 時間に入るか」を覚える。
            let quarter = Int((entry.timestamp.timeIntervalSince1970 / 900).rounded(.down))
            let hour = hours[quarter]
                ?? calendar.dateInterval(of: .hour, for: entry.timestamp)?.start ?? entry.timestamp
            hours[quarter] = hour
            let slot = Slot(hour: hour, account: entry.account, project: entry.project, model: entry.model)
            let cost = entry.cost(extraRates: extraRates)
            let tokens = entry.tokens
            amounts[slot, default: Amount()] += Amount(cost: cost ?? 0, tokens: tokens.total,
                                                       breakdown: Breakdown(
                                                        input: tokens.input, cachedInput: tokens.cacheRead,
                                                        cacheWrite: tokens.cacheWrite, output: tokens.output),
                                                       hasUnpriced: cost == nil)
        }
        slots = amounts.map { ($0.key, $0.value) }.sorted { $0.slot.hour < $1.slot.hour }
    }

    public var isEmpty: Bool { slots.isEmpty }

    public func lastUse(of account: String) -> Date? { slots.last { $0.slot.account == account }?.slot.hour }

    private func slots(
        in interval: DateInterval, _ filter: UsageFilter
    ) -> some Sequence<(slot: Slot, amount: Amount)> {
        slots.lazy.filter {
            $0.slot.hour >= interval.start && $0.slot.hour < interval.end && filter.includes($0.slot)
        }
    }

    public func total(in interval: DateInterval, _ filter: UsageFilter = .all) -> Amount {
        slots(in: interval, filter).reduce(into: Amount()) { $0 += $1.amount }
    }

    public var models: [String] { Set(slots.map(\.slot.model)).sorted() }

    public enum Grouping: String, CaseIterable, Identifiable, Sendable {
        case model, project

        public var id: String { rawValue }
        public var label: String { self == .model ? "モデル" : "プロジェクト" }
    }

    public struct Share: Sendable, Equatable {
        public let account: String
        public let fraction: Double

        public init(account: String, fraction: Double) {
            self.account = account
            self.fraction = fraction
        }
    }

    public struct Row: Identifiable, Sendable, Equatable {
        public let id: String
        public let title: String
        /// 最も使ったアカウント。色分けに使う。
        public let account: String
        public let shares: [Share]
        public let amount: Amount
        public let share: Double

        public func orderedShares(by accountOrder: [String]) -> [Share] {
            let ranks = Dictionary(accountOrder.enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
            return shares.sorted { (ranks[$0.account] ?? .max, $0.account) < (ranks[$1.account] ?? .max, $1.account) }
        }
    }

    public func rows(in interval: DateInterval, by grouping: Grouping, metric: UsageMetric,
                     _ filter: UsageFilter = .all) -> [Row] {
        var amounts: [String: Amount] = [:]
        var owners: [String: [String: Double]] = [:]
        for (slot, amount) in slots(in: interval, filter) {
            let key = grouping == .model ? slot.model : slot.project ?? ""
            amounts[key, default: Amount()] += amount
            owners[key, default: [:]][slot.account, default: 0] += amount.value(metric)
        }
        let total = amounts.values.reduce(0) { $0 + $1.value(metric) }
        let titles = grouping == .project ? Self.projectTitles(Array(amounts.keys)) : [:]
        return amounts.map { key, amount in
            let rowValue = amount.value(metric)
            let parts = (owners[key] ?? [:]).filter { $0.value > 0 }
            let shares = rowValue > 0
                ? parts.map { Share(account: $0.key, fraction: $0.value / rowValue) }
                    .sorted { ($0.fraction, $1.account) > ($1.fraction, $0.account) }
                : []
            return Row(id: key, title: titles[key] ?? key,
                       account: parts.max { ($0.value, $1.key) < ($1.value, $0.key) }?.key ?? "",
                       shares: shares, amount: amount, share: total > 0 ? rowValue / total : 0)
        }
        .sorted {
            let (left, right) = ($0.amount.value(metric), $1.amount.value(metric))
            if left != right { return left > right }
            return $0.amount.tokens == $1.amount.tokens ? $0.title < $1.title : $0.amount.tokens > $1.amount.tokens
        }
    }

    static func projectTitles(_ keys: [String]) -> [String: String] {
        let names = Dictionary(grouping: keys) { ($0 as NSString).lastPathComponent }
        return Dictionary(uniqueKeysWithValues: keys.map { key in
            guard !key.isEmpty else { return (key, "プロジェクト不明") }
            // ユーザー名のフォルダ名だけでは、そういうプロジェクトがあるように見える。
            guard key != NSHomeDirectory() else { return (key, "ホームフォルダ") }
            let name = (key as NSString).lastPathComponent
            guard (names[name]?.count ?? 0) > 1 else { return (key, name) }
            let parent = ((key as NSString).deletingLastPathComponent as NSString).lastPathComponent
            return (key, "\(parent)/\(name)")
        })
    }

    /// `steps` ごとの、アカウント別の値。使わなかった刻みも 0 で埋める（埋めないと線が隣とつながる）。
    public func series(steps: [Date], end: Date, metric: UsageMetric,
                       _ filter: UsageFilter = .all) -> [String: [Double]] {
        guard let first = steps.first else { return [:] }
        var result: [String: [Double]] = [:]
        var index = 0
        for (slot, amount) in slots(in: DateInterval(start: first, end: max(end, first)), filter) {
            while index < steps.count - 1, slot.hour >= steps[index + 1] { index += 1 }
            result[slot.account, default: Array(repeating: 0, count: steps.count)][index] += amount.value(metric)
        }
        return result.filter { $0.value.contains { $0 > 0 } }
    }

    public func groupedSeries(steps: [Date], end: Date, by grouping: Grouping, topKeys: [String],
                              otherKey: String, metric: UsageMetric,
                              _ filter: UsageFilter = .all) -> [String: [Double]] {
        guard let first = steps.first else { return [:] }
        let tracked = Set(topKeys)
        var result: [String: [Double]] = [:]
        var index = 0
        for (slot, amount) in slots(in: DateInterval(start: first, end: max(end, first)), filter) {
            while index < steps.count - 1, slot.hour >= steps[index + 1] { index += 1 }
            let raw = grouping == .model ? slot.model : slot.project ?? ""
            let bucket = tracked.contains(raw) ? raw : otherKey
            result[bucket, default: Array(repeating: 0, count: steps.count)][index] += amount.value(metric)
        }
        return result.filter { $0.value.contains { $0 > 0 } }
    }

    public func tokenKindSeries(steps: [Date], end: Date, _ filter: UsageFilter = .all) -> [String: [Double]] {
        guard let first = steps.first else { return [:] }
        var cached = Array(repeating: 0.0, count: steps.count)
        var written = Array(repeating: 0.0, count: steps.count)
        var fresh = Array(repeating: 0.0, count: steps.count)
        var output = Array(repeating: 0.0, count: steps.count)
        var index = 0
        for (slot, amount) in slots(in: DateInterval(start: first, end: max(end, first)), filter) {
            while index < steps.count - 1, slot.hour >= steps[index + 1] { index += 1 }
            cached[index] += Double(amount.breakdown.cachedInput)
            written[index] += Double(amount.breakdown.cacheWrite)
            fresh[index] += Double(amount.breakdown.input)
            output[index] += Double(amount.breakdown.output)
        }
        return [
            "cached": cached,
            "write": written,
            "input": fresh,
            "output": output
        ].filter { $0.value.contains { $0 > 0 } }
    }

    public func heatmap(in interval: DateInterval, metric: UsageMetric,
                        _ filter: UsageFilter = .all) -> [[Double]] {
        var grid = Array(repeating: Array(repeating: 0.0, count: 24), count: 7)
        for (slot, amount) in slots(in: interval, filter) {
            let parts = calendar.dateComponents([.weekday, .hour], from: slot.hour)
            let day = ((parts.weekday ?? 2) + 5) % 7
            let hour = min(max(parts.hour ?? 0, 0), 23)
            grid[day][hour] += amount.value(metric)
        }
        return grid
    }

    public struct Detail: Sendable, Equatable {
        public let day: Date
        public let account: String
        public let project: String?
        public let model: String
        public let amount: Amount
    }

    /// 書き出し用の明細。1 時間ごとでは細かすぎるので 1 日に畳む。
    public func details(in interval: DateInterval, _ filter: UsageFilter = .all) -> [Detail] {
        var amounts: [Slot: Amount] = [:]
        for (slot, amount) in slots(in: interval, filter) {
            amounts[Slot(hour: calendar.startOfDay(for: slot.hour), account: slot.account,
                         project: slot.project, model: slot.model), default: Amount()] += amount
        }
        return amounts.map { Detail(day: $0.hour, account: $0.account, project: $0.project, model: $0.model,
                                    amount: $1) }
            .sorted { ($0.day, $0.account, $0.project ?? "", $0.model) < ($1.day, $1.account, $1.project ?? "", $1.model) }
    }
}
