import Combine
import Foundation
import TokfuelCore
import TokfuelSettings

@MainActor
public final class UsageStore: ObservableObject {
    @Published public private(set) var ledger = UsageLedger.empty
    @Published public private(set) var problems: [Agent: SourceProblem] = [:]
    @Published private var lastSuccesses: [Agent: Date] = [:]
    /// 一度も読み終えていない間だけ「読み込み中」を出し、以後の更新は静かに差し替える。
    @Published public private(set) var hasLoaded = false

    @Published public var period: UsagePeriod { didSet { if period != oldValue { selection = nil } } }
    @Published public var grouping: UsageLedger.Grouping {
        didSet {
            guard grouping != oldValue else { return }
            selection = nil
            defaults.set(grouping.rawValue, forKey: Self.groupingKey)
        }
    }
    @Published public var selection: UsageLedger.Row.ID?

    public let settings: AppSettings
    private let defaults: UserDefaults
    private var sources: [any UsageSource]
    private var generation = 0
    private let now: () -> Date

    private static let groupingKey = "usageGrouping"

    public init(settings: AppSettings = .shared, defaults: UserDefaults = .standard,
                sources: [any UsageSource], now: @escaping () -> Date = Date.init) {
        self.settings = settings
        self.defaults = defaults
        self.sources = sources
        self.now = now
        period = UsagePeriod(.week, containing: now())
        grouping = UsageLedger.Grouping(rawValue: defaults.string(forKey: Self.groupingKey) ?? "") ?? .project
    }

    public func replaceSources(_ sources: [any UsageSource]) {
        self.sources = sources
        refresh()
    }

    private var includedSources: [any UsageSource] {
        sources.filter { settings.isIncluded($0.agent) && $0.isAvailable }
    }

    /// まだ入っていないエージェントの場所も見張り、入れた直後の利用から数える。
    public var watchedPaths: [String] {
        sources.filter { settings.isIncluded($0.agent) }.flatMap(\.watchedPaths)
    }

    public func isDetected(_ agent: Agent) -> Bool {
        sources.contains { $0.agent == agent && $0.isAvailable }
    }

    public var hasDetectedAgents: Bool { !includedSources.isEmpty }

    @discardableResult
    public func refresh(isUserInitiated: Bool = false) -> Task<Void, Never> {
        generation += 1
        let generation = generation
        let sources = includedSources
        // 前回の読み込みは止めない。読み取った続きの位置は次に引き継がれるので、捨てると二度手間になる。
        return Task {
            let readings = await withTaskGroup(of: (Agent, SourceReading).self) { group in
                for source in sources {
                    group.addTask { (source.agent, await source.load(isUserInitiated: isUserInitiated)) }
                }
                var byAgent: [Agent: SourceReading] = [:]
                for await (agent, reading) in group { byAgent[agent] = reading }
                return byAgent
            }
            let entries = readings.values.flatMap(\.entries)
            let ledger = await Task.detached(priority: .userInitiated) {
                UsageLedger(entries: entries)
            }.value
            guard generation == self.generation else { return }
            self.ledger = ledger
            self.problems = readings.compactMapValues(\.problem)
            self.lastSuccesses = readings.compactMapValues(\.lastSuccess)
            self.hasLoaded = true
        }
    }

    /// 失敗している間も前回までの金額は出し続けるので、それがいつの数字かを添える。
    public func problemDescription(for agent: Agent) -> String? {
        guard let problem = problems[agent] else { return nil }
        guard let date = lastSuccesses[agent] else { return "\(problem.message)。" }
        let format = Date.FormatStyle(locale: Locale(identifier: "ja_JP")).month().day().hour().minute()
        return "\(problem.message)。\(date.formatted(format)) までの分を表示しています。"
    }

    // 日付が変わると「今日」が動くので、値を覚えずそのつど今の時刻から求める。

    private var today: UsagePeriod { UsagePeriod(.day, containing: now()) }
    private var thisMonth: UsagePeriod { UsagePeriod(.month, containing: now()) }

    public var todayCost: Double { ledger.cost(in: today.interval) }
    public var monthCost: Double { ledger.cost(in: thisMonth.interval) }

    /// 数えている中に 1 つでも取れているものがあれば、その合計は意味を持つ。全滅なら 0 円は誤情報になる。
    public var isCostUnknown: Bool {
        let agents = includedSources.map(\.agent)
        return !hasLoaded || (!agents.isEmpty && agents.allSatisfy { problems[$0] != nil } && ledger.isEmpty)
    }

    public func topProjectsToday(limit: Int) -> [UsageLedger.Row] {
        Array(ledger.rows(in: today.interval, by: .project).filter { $0.cost > 0 }.prefix(limit))
    }

    public var periodCost: Double { ledger.cost(in: period.interval) }
    public var rows: [UsageLedger.Row] { ledger.rows(in: period.interval, by: grouping) }
    public var bars: [UsageLedger.Bar] { ledger.bars(for: period, selecting: selection, by: grouping) }
    public var isCurrentPeriod: Bool { period.contains(now()) }
    public var periodTitle: String { period.title(now: now()) }

    public var canGoBack: Bool {
        guard let first = ledger.firstDate else { return false }
        return first < period.interval.start
    }

    /// 「今日」を開いたまま日をまたいだら、新しい今日へ進める。過去を見ている人の画面は動かさない。
    public func followDayChange() {
        let justBefore = Calendar.current.startOfDay(for: now()).addingTimeInterval(-1)
        if period.contains(justBefore) { goToCurrent() }
    }

    public func go(by value: Int) { period = period.moved(by: value) }
    public func goToCurrent() { period = UsagePeriod(period.unit, containing: now()) }

    /// 過去を見ていても、その期間の頭を保ったまま単位だけを変える。今を含むなら今のままにする。
    public func show(_ unit: UsagePeriod.Unit) {
        period = UsagePeriod(unit, containing: isCurrentPeriod ? now() : period.interval.start)
    }

    public func open(_ bar: DateInterval) {
        guard let finer = period.unit.finer, bar.start <= now() else { return }
        period = UsagePeriod(finer, containing: bar.start)
    }

    public func showToday(project: UsageLedger.Row.ID?) {
        period = today
        guard let project else { return }
        grouping = .project
        selection = project
    }

    public struct Comparison: Equatable {
        public let difference: Double
        public let baseline: String
        /// 1 割に満たない差を「多い」「少ない」と言うと、毎日どちらかに揺れて意味を失う。
        public let isSimilar: Bool

        init(cost: Double, reference: Double, baseline: String) {
            difference = cost - reference
            self.baseline = baseline
            isSimilar = abs(difference) < reference * 0.1
        }
    }

    public var todayComparison: Comparison? {
        ledger.typicalCost(until: now()).map {
            Comparison(cost: todayCost, reference: $0, baseline: "いつものこの時刻")
        }
    }

    public var periodComparison: Comparison? {
        if period.unit == .day, isCurrentPeriod { return todayComparison }
        return ledger.previousCost(for: period, now: now()).map {
            Comparison(cost: periodCost, reference: $0, baseline: previousName)
        }
    }

    private var previousName: String {
        let name: String
        switch period.unit {
        case .day: return "前の日"
        case .week: name = isCurrentPeriod ? "先週" : "前の週"
        case .month: name = isCurrentPeriod ? "先月" : "前の月"
        case .year: name = isCurrentPeriod ? "去年" : "前の年"
        }
        return isCurrentPeriod ? "\(name)の同じ時点" : name
    }
}
