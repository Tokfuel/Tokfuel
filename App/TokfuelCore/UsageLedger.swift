import Foundation

/// 全履歴を 1 時間単位に畳んだ台帳。期間や切り口を変えても読み直さず、ここへの問い合わせだけで答える。
public struct UsageLedger: Sendable {
    public struct Slot: Sendable, Hashable {
        public let hour: Date
        public let agent: Agent
        public let project: String?
        public let model: String
    }

    struct Amount: Sendable {
        var cost = 0.0
        var tokens = 0
        var hasUnpriced = false
    }

    private let slots: [(slot: Slot, amount: Amount)]
    private let calendar: Calendar

    public static let empty = UsageLedger(entries: [])

    public init(entries: [UsageEntry], calendar: Calendar = .current) {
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
            let slot = Slot(hour: hour, agent: entry.agent, project: entry.project, model: entry.model)
            let cost = entry.cost
            amounts[slot, default: Amount()].cost += cost ?? 0
            amounts[slot, default: Amount()].tokens += entry.tokens.total
            if cost == nil { amounts[slot]?.hasUnpriced = true }
        }
        slots = amounts.map { ($0.key, $0.value) }.sorted { $0.slot.hour < $1.slot.hour }
    }

    public var isEmpty: Bool { slots.isEmpty }
    public var firstDate: Date? { slots.first?.slot.hour }

    private func slots(in interval: DateInterval) -> some Sequence<(slot: Slot, amount: Amount)> {
        slots.lazy.filter { $0.slot.hour >= interval.start && $0.slot.hour < interval.end }
    }

    public func cost(in interval: DateInterval) -> Double {
        slots(in: interval).reduce(0) { $0 + $1.amount.cost }
    }

    public func hasUnpriced(in interval: DateInterval) -> Bool {
        slots(in: interval).contains { $0.amount.hasUnpriced }
    }

    public enum Grouping: String, CaseIterable, Identifiable, Sendable {
        case project, model, agent

        public var id: String { rawValue }

        public var label: String {
            switch self {
            case .project: return "プロジェクト"
            case .model: return "モデル"
            case .agent: return "エージェント"
            }
        }

        func key(of slot: Slot) -> String {
            switch self {
            case .project: return slot.project ?? ""
            case .model: return slot.model
            case .agent: return slot.agent.rawValue
            }
        }
    }

    public struct Row: Identifiable, Sendable, Equatable {
        public let id: String
        public let title: String
        public let cost: Double
        public let share: Double
        public let tokens: Int
        public let hasUnpriced: Bool

        /// 金額がまったく分からない行。0 円と書くと「無料」に読める。
        public var isCostUnknown: Bool { hasUnpriced && cost == 0 }
    }

    public func rows(in interval: DateInterval, by grouping: Grouping) -> [Row] {
        var amounts: [String: Amount] = [:]
        for (slot, amount) in slots(in: interval) {
            let key = grouping.key(of: slot)
            amounts[key, default: Amount()].cost += amount.cost
            amounts[key, default: Amount()].tokens += amount.tokens
            if amount.hasUnpriced { amounts[key]?.hasUnpriced = true }
        }
        let total = amounts.values.reduce(0) { $0 + $1.cost }
        let titles = Self.titles(for: Array(amounts.keys), by: grouping)
        return amounts.map { key, amount in
            Row(id: key, title: titles[key] ?? key, cost: amount.cost,
                share: total > 0 ? amount.cost / total : 0,
                tokens: amount.tokens, hasUnpriced: amount.hasUnpriced)
        }
        .sorted { $0.cost == $1.cost ? $0.title < $1.title : $0.cost > $1.cost }
    }

    static func titles(for keys: [String], by grouping: Grouping) -> [String: String] {
        switch grouping {
        case .model:
            return [:]
        case .agent:
            return Dictionary(uniqueKeysWithValues: keys.map { ($0, Agent(rawValue: $0)?.displayName ?? $0) })
        case .project:
            let names = Dictionary(grouping: keys) { ($0 as NSString).lastPathComponent }
            return Dictionary(uniqueKeysWithValues: keys.map { key in
                guard !key.isEmpty else { return (key, "プロジェクト不明") }
                let name = (key as NSString).lastPathComponent
                guard (names[name]?.count ?? 0) > 1 else { return (key, name) }
                let parent = ((key as NSString).deletingLastPathComponent as NSString).lastPathComponent
                return (key, "\(parent)/\(name)")
            })
        }
    }

    public struct Detail: Sendable, Equatable {
        public let day: Date
        public let agent: Agent
        public let project: String?
        public let model: String
        public let cost: Double?
        public let tokens: Int
    }

    /// 書き出し用の明細。1 時間ごとでは細かすぎるので 1 日に畳む。
    public func details(in interval: DateInterval) -> [Detail] {
        var amounts: [Slot: Amount] = [:]
        for (slot, amount) in slots(in: interval) {
            let day = Slot(hour: calendar.startOfDay(for: slot.hour), agent: slot.agent,
                           project: slot.project, model: slot.model)
            amounts[day, default: Amount()].cost += amount.cost
            amounts[day, default: Amount()].tokens += amount.tokens
            if amount.hasUnpriced { amounts[day]?.hasUnpriced = true }
        }
        return amounts.map { slot, amount in
            Detail(day: slot.hour, agent: slot.agent, project: slot.project, model: slot.model,
                   cost: amount.hasUnpriced && amount.cost == 0 ? nil : amount.cost, tokens: amount.tokens)
        }
        .sorted {
            ($0.day, $0.agent.rawValue, $0.project ?? "", $0.model)
                < ($1.day, $1.agent.rawValue, $1.project ?? "", $1.model)
        }
    }

    public struct Bar: Identifiable, Sendable, Equatable {
        public let interval: DateInterval
        public let cost: Double
        /// 表で選んだ行が占めるぶん。選んでいなければ `cost` と同じ。
        public let selectedCost: Double
        public var id: Date { interval.start }
    }

    public func bars(for period: UsagePeriod, selecting key: String?, by grouping: Grouping) -> [Bar] {
        let intervals = period.bars
        var costs = [Double](repeating: 0, count: intervals.count)
        var selected = costs
        var index = 0
        for (slot, amount) in slots(in: period.interval) {
            while index < intervals.count - 1, slot.hour >= intervals[index].end { index += 1 }
            costs[index] += amount.cost
            if key == nil || grouping.key(of: slot) == key { selected[index] += amount.cost }
        }
        return intervals.indices.map {
            Bar(interval: intervals[$0], cost: costs[$0], selectedCost: selected[$0])
        }
    }

    /// 使った日だけの平均で、その日の同じ時刻まで。丸 1 日の平均と比べると、朝はいつも「少ない」になる。
    /// 記録が 5 日に満たないうちは「いつも」と呼べないので nil。
    public func typicalCost(until now: Date) -> Double? {
        let today = calendar.startOfDay(for: now)
        let elapsed = now.timeIntervalSince(today)
        guard let start = calendar.date(byAdding: .day, value: -28, to: today) else { return nil }
        var untilNow: [Date: Double] = [:]
        for (slot, amount) in slots(in: DateInterval(start: start, end: today)) where amount.cost > 0 {
            let day = calendar.startOfDay(for: slot.hour)
            let offset = slot.hour.timeIntervalSince(day)
            let portion = min(max((elapsed - offset) / 3600, 0), 1)
            untilNow[day, default: 0] += amount.cost * portion
        }
        guard untilNow.count >= 5 else { return nil }
        return untilNow.values.reduce(0, +) / Double(untilNow.count)
    }

    /// 途中の期間は、前の期間も同じだけ進んだところまでで比べる。
    public func previousCost(for period: UsagePeriod, now: Date) -> Double? {
        let previous = period.moved(by: -1).interval
        let elapsed = min(now.timeIntervalSince(period.interval.start), previous.duration)
        let end = now < period.interval.end ? previous.start.addingTimeInterval(max(elapsed, 0)) : previous.end
        guard let firstDate, firstDate < end else { return nil }
        let cost = cost(in: DateInterval(start: previous.start, end: end))
        return cost > 0 ? cost : nil
    }
}
