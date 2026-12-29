import Combine
import Foundation
import TokfuelCore
import TokfuelSettings

@MainActor
public final class UsageStore: ObservableObject {
    @Published public private(set) var ledger = UsageLedger.empty
    @Published private var readings: [String: SourceReading] = [:]
    @Published public private(set) var lastRefresh: Date?
    @Published public private(set) var isRefreshing = false

    @Published public var range: UsageRange { didSet { defaults.set(range.rawValue, forKey: Self.rangeKey) } }
    @Published public var tab: PanelTab { didSet { defaults.set(tab.rawValue, forKey: Self.tabKey) } }
    @Published public var chartMode: UsageChartMode {
        didSet { defaults.set(chartMode.rawValue, forKey: Self.chartModeKey) }
    }
    @Published public var breakdownTab: UsageBreakdownTab {
        didSet { defaults.set(breakdownTab.rawValue, forKey: Self.breakdownKey) }
    }
    /// 画面に出すアカウント。空ならすべて。会社の分だけを見続ける人がいるので、閉じても覚えておく。
    @Published public var selectedAccounts: Set<String> {
        didSet { defaults.set(selectedAccounts.sorted(), forKey: Self.selectionKey) }
    }

    public let settings: AppSettings
    private let defaults: UserDefaults
    private var sources: [any UsageSource]
    /// 画面を 1 回描く間に何十回も聞かれるので、更新のたびに 1 回だけ調べて覚える。
    private var availableIDs: Set<String>
    private var sourceGeneration = 0
    private var currentRefresh: Task<Void, Never>?
    private var isRefreshQueued = false
    private var isUserWaiting = false
    public let now: () -> Date

    private static let rangeKey = "usageRange"
    private static let tabKey = "usageTab"
    private static let chartModeKey = "usageChartMode"
    private static let breakdownKey = "usageBreakdown"
    private static let selectionKey = "usageAccounts"

    public init(settings: AppSettings = .shared, defaults: UserDefaults = .standard,
                sources: [any UsageSource], now: @escaping () -> Date = Date.init) {
        self.settings = settings
        self.defaults = defaults
        self.sources = sources
        availableIDs = Self.available(sources)
        self.now = now
        range = UsageRange(rawValue: defaults.string(forKey: Self.rangeKey) ?? "") ?? .week
        // メニューバーの既定が「上限の残り」なので、開いた直後も同じ切り口から見せる。
        tab = PanelTab(rawValue: defaults.string(forKey: Self.tabKey) ?? "") ?? .limits
        chartMode = UsageChartMode(rawValue: defaults.string(forKey: Self.chartModeKey) ?? "") ?? .trend
        breakdownTab = UsageBreakdownTab(rawValue: defaults.string(forKey: Self.breakdownKey) ?? "") ?? .accounts
        selectedAccounts = Set(defaults.stringArray(forKey: Self.selectionKey) ?? [])
    }

    public func replaceSources(_ sources: [any UsageSource]) {
        self.sources = sources
        sourceGeneration += 1
        availableIDs = Self.available(sources)
        refresh()
    }

    private static func available(_ sources: [any UsageSource]) -> Set<String> {
        Set(sources.filter(\.isAvailable).map(\.account.id))
    }

    /// 一度も読み終えていない間だけ「読み込み中」を出し、以後の更新は静かに差し替える。
    public var hasLoaded: Bool { lastRefresh != nil }

    private var includedSources: [any UsageSource] {
        sources.filter { settings.isIncluded($0.account) && availableIDs.contains($0.account.id) }
    }

    /// まだ入っていないエージェントの場所も見張り、入れた直後の利用から数える。
    public var watchedPaths: [String] {
        sources.filter { settings.isIncluded($0.account) }.flatMap(\.watchedPaths)
    }

    /// この Mac で見つかったもの。数から外したものも、設定で戻せるように含める。
    public var detectedAccounts: [UsageAccount] { ordered(sources.map(\.account).filter { availableIDs.contains($0.id) }) }
    public var accounts: [UsageAccount] { ordered(includedSources.map(\.account)) }

    private func ordered(_ accounts: [UsageAccount]) -> [UsageAccount] {
        let ranks = Dictionary(settings.accountOrder.enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
        return accounts.enumerated().sorted {
            (ranks[$0.element.id] ?? .max, $0.offset) < (ranks[$1.element.id] ?? .max, $1.offset)
        }.map(\.element)
    }

    private static let idleDays = 30

    /// しばらく使っていないアカウント。昔の「残り 100%」が、今使っているものと同じ大きさで並ぶのを防ぐ。
    /// サインイン切れなどで取れていないものは、直せるように残す。
    public func isIdle(_ account: UsageAccount) -> Bool {
        guard hasLoaded, problem(of: account) == nil else { return false }
        let since = now().addingTimeInterval(-Double(Self.idleDays) * 86_400)
        return max(ledger.lastUse(of: account.id) ?? .distantPast,
                   limits(of: account)?.checkedAt ?? .distantPast) < since
    }

    /// カードで見せるもの。使っていなくても、見ている期間に利用があれば含める。
    public var activeAccounts: [UsageAccount] {
        accounts.filter { isSelected($0) && (!isIdle($0) || amount(of: $0).tokens > 0) }
    }

    /// 今の画面で数えているもの。
    public var countedAccounts: [UsageAccount] {
        activeAccounts.filter { countedFilter.accounts?.contains($0.id) ?? true }
    }

    public var idleAccounts: [UsageAccount] {
        let active = Set(activeAccounts)
        return accounts.filter { isSelected($0) && !active.contains($0) }
    }

    public var filterableAccounts: [UsageAccount] {
        accounts.filter { !isIdle($0) || amount(of: $0).tokens > 0 || (isFiltered && isSelected($0)) }
    }

    public func location(of account: UsageAccount) -> String? {
        sources.first { $0.account.id == account.id }?.location
    }

    /// 読み込み中に重ねて頼まれたら、終わってからもう 1 回だけ読む。同時に走らせると、履歴が多いほど
    /// 前の分が終わらないうちに次が積み重なり、CPU を使い切る。返す Task は、頼んだ分が反映されると終わる。
    @discardableResult
    public func refresh(isUserInitiated: Bool = false) -> Task<Void, Never> {
        if isUserInitiated {
            isRefreshing = true
            isUserWaiting = true
        }
        if let currentRefresh {
            isRefreshQueued = true
            return currentRefresh
        }
        // 急がない更新は、電力の少ないコアに任せる。
        let task = Task(priority: isUserInitiated ? .userInitiated : .utility) {
            repeat {
                isRefreshQueued = false
                let isUserInitiated = isUserWaiting
                isUserWaiting = false
                await load(isUserInitiated: isUserInitiated)
            } while isRefreshQueued
            currentRefresh = nil
            isRefreshing = false
        }
        currentRefresh = task
        return task
    }

    private func load(isUserInitiated: Bool) async {
        let generation = sourceGeneration
        availableIDs = Self.available(sources)
        let sources = includedSources
        let readings = await withTaskGroup(of: (String, SourceReading).self) { group in
            for source in sources {
                group.addTask { (source.account.id, await source.load(isUserInitiated: isUserInitiated)) }
            }
            var byAccount: [String: SourceReading] = [:]
            for await (id, reading) in group { byAccount[id] = reading }
            return byAccount
        }
        let order = sources.map(\.account.id)
        let ledger = await Task.detached(priority: isUserInitiated ? .userInitiated : .utility) {
            // 同じ記録が 2 つのフォルダにあるとき、どちらの分にするかが更新のたびに変わらないよう順を守る。
            let entries = order.flatMap { id in
                (readings[id]?.entries ?? []).map { entry in
                    var entry = entry
                    entry.account = id
                    return entry
                }
            }
            let rates = readings.values.reduce(into: [:]) { $0.merge($1.rates) { first, _ in first } }
            return UsageLedger(entries: entries, extraRates: rates)
        }.value
        guard generation == sourceGeneration else { return }
        self.ledger = ledger
        self.readings = readings.mapValues { reading in
            var reading = reading
            reading.entries = []
            return reading
        }
        lastRefresh = now()
    }

    public func limits(of account: UsageAccount) -> LimitStatus? { readings[account.id]?.limits }
    public func plan(of account: UsageAccount) -> String? { readings[account.id]?.plan }
    public func problem(of account: UsageAccount) -> SourceProblem? { readings[account.id]?.problem }

    /// 失敗している間も前回までの金額は出し続けるので、それがいつの数字かを添える。
    public func problemDescription(of account: UsageAccount) -> String? {
        guard let problem = problem(of: account) else { return nil }
        guard let date = readings[account.id]?.lastSuccess else { return "\(problem.message)。" }
        let format = Date.FormatStyle(locale: Locale(identifier: "ja_JP")).month().day().hour().minute()
        return "\(problem.message)。\(date.formatted(format)) までの分を表示しています。"
    }

    /// まだ一度も取れていないものを 0 と書くと「使っていない」に読める。
    public func isUnknown(_ account: UsageAccount) -> Bool {
        guard let reading = readings[account.id] else { return true }
        return reading.problem != nil && reading.lastSuccess == nil
    }

    // 日付が変わると「今日」が動くので、値を覚えずそのつど今の時刻から求める。

    public var interval: DateInterval { range.interval(now: now()) }
    public var metric: UsageMetric { currentTab.metric }

    public func detectedBilling(of account: UsageAccount) -> Billing {
        readings[account.id]?.billing ?? (account.agent == .copilot ? .subscription : .metered)
    }

    public func billing(of account: UsageAccount) -> Billing {
        settings.accountBilling[account.id] ?? detectedBilling(of: account)
    }

    private var meteredIDs: Set<String> { Set(accounts.filter { billing(of: $0) == .metered }.map(\.id)) }

    /// 定額だけの人や、定額のアカウントに絞った画面に、いつも空のコストは見せない。
    public var tabs: [PanelTab] {
        let hasCost = !hasLoaded || accounts.contains {
            isSelected($0) && billing(of: $0) == .metered && !isIdle($0)
        }
        return PanelTab.allCases.filter { $0 != .cost || hasCost }
    }

    public var currentTab: PanelTab { tabs.contains(tab) ? tab : .tokens }

    /// 選んだアカウントが 1 つも無くなったら、何も出ない画面にせず全部に戻す。
    public var isFiltered: Bool { filter.accounts != nil }
    public var filter: UsageFilter {
        let selected = selectedAccounts.intersection(accounts.map(\.id))
        return UsageFilter(accounts: selected.isEmpty ? nil : selected)
    }

    /// 今の画面で数えるもの。コストでは、定額のアカウントを外す。
    private var countedFilter: UsageFilter {
        metric == .cost ? UsageFilter(accounts: filter.accounts?.intersection(meteredIDs) ?? meteredIDs) : filter
    }

    public func isSelected(_ account: UsageAccount) -> Bool { filter.accounts?.contains(account.id) ?? true }

    public func toggleSelection(of account: UsageAccount) {
        var selection = filter.accounts ?? []
        if selection.remove(account.id) == nil { selection.insert(account.id) }
        selectedAccounts = selection.count == accounts.count ? [] : selection
    }

    public func showOnly(_ account: UsageAccount) {
        selectedAccounts = filter.accounts == [account.id] ? [] : [account.id]
    }

    public var total: UsageLedger.Amount { ledger.total(in: interval, countedFilter) }

    public var todayTotal: UsageLedger.Amount {
        ledger.total(in: UsageCap.Period.day.interval(containing: now()), countedFilter)
    }

    public func stepInterval(at index: Int) -> DateInterval? {
        let steps = self.steps
        guard steps.indices.contains(index) else { return nil }
        let end = index + 1 < steps.count ? steps[index + 1] : interval.end
        return DateInterval(start: steps[index], end: max(end, steps[index]))
    }

    public func total(at stepIndex: Int?) -> UsageLedger.Amount {
        guard let stepIndex, let slice = stepInterval(at: stepIndex) else { return total }
        return ledger.total(in: slice, countedFilter)
    }

    public var hasUsage: Bool {
        let shown = total
        return shown.tokens > 0 || shown.cost > 0
    }

    public func amount(of account: UsageAccount) -> UsageLedger.Amount {
        ledger.total(in: interval, UsageFilter(accounts: [account.id]))
    }

    public func amount(of account: UsageAccount, at stepIndex: Int?) -> UsageLedger.Amount {
        guard let stepIndex, let slice = stepInterval(at: stepIndex) else { return amount(of: account) }
        return ledger.total(in: slice, UsageFilter(accounts: [account.id]))
    }

    public func today(of account: UsageAccount) -> UsageLedger.Amount {
        ledger.total(in: UsageCap.Period.day.interval(containing: now()), UsageFilter(accounts: [account.id]))
    }

    public func rows(by grouping: UsageLedger.Grouping) -> [UsageLedger.Row] {
        ledger.rows(in: interval, by: grouping, metric: metric, countedFilter)
    }

    public struct Series: Identifiable {
        public let account: UsageAccount
        public let values: [Double]
        public var id: String { account.id }
    }

    public var steps: [Date] { range.steps(now: now()) }

    public var series: [Series] {
        let values = ledger.series(steps: steps, end: interval.end, metric: metric, countedFilter)
        return accounts.compactMap { account in values[account.id].map { Series(account: account, values: $0) } }
    }

    public var breakdownTabs: [UsageBreakdownTab] {
        var tabs: [UsageBreakdownTab] = [.accounts]
        if settings.isShown(.models) { tabs.append(.models) }
        if settings.isShown(.projects) { tabs.append(.projects) }
        if currentTab == .tokens { tabs.append(.tokenKinds) }
        return tabs
    }

    public var currentBreakdown: UsageBreakdownTab {
        breakdownTabs.contains(breakdownTab) ? breakdownTab : .accounts
    }

    public struct ChartSeries: Identifiable, Equatable, Sendable {
        public let id: String
        public let label: String
        public let colorKey: String
        public let values: [Double]

        public var cumulativeValues: [Double] {
            var sum = 0.0
            return values.map { value in
                sum += value
                return sum
            }
        }
    }

    public struct BreakdownItem: Identifiable, Equatable, Sendable {
        public let id: String
        public let title: String
        public let note: String?
        public let colorKey: String
        public let amount: UsageLedger.Amount
        public let share: Double
        public let isUnknown: Bool
        public let account: UsageAccount?
    }

    private static let topDimensionLimit = 4
    private static let otherBucketID = "__other__"

    private static let tokenKindSpecs: [(id: String, title: String, colorKey: String)] = [
        ("cached", "キャッシュ読込", "palette:0"),
        ("write", "キャッシュ書込", "palette:1"),
        ("input", "新規入力", "palette:2"),
        ("output", "出力", "palette:3")
    ]

    public var chartSeries: [ChartSeries] {
        let currentSteps = steps
        switch currentBreakdown {
        case .accounts:
            return series.map { item in
                ChartSeries(id: item.id, label: settings.name(of: item.account),
                            colorKey: "account:\(item.id)", values: item.values)
            }
        case .models, .projects:
            let grouping: UsageLedger.Grouping = currentBreakdown == .models ? .model : .project
            let periodRows = rows(by: grouping)
            let top = Array(periodRows.prefix(Self.topDimensionLimit))
            let values = ledger.groupedSeries(
                steps: currentSteps, end: interval.end, by: grouping, topKeys: top.map(\.id),
                otherKey: Self.otherBucketID, metric: metric, countedFilter)
            var result = top.enumerated().compactMap { index, row -> ChartSeries? in
                guard let stepValues = values[row.id] else { return nil }
                return ChartSeries(id: row.id, label: row.title, colorKey: "palette:\(index)", values: stepValues)
            }
            if let otherValues = values[Self.otherBucketID] {
                result.append(ChartSeries(id: Self.otherBucketID, label: "その他",
                                          colorKey: "palette:\(Self.topDimensionLimit)", values: otherValues))
            }
            return result
        case .tokenKinds:
            let values = ledger.tokenKindSeries(steps: currentSteps, end: interval.end, countedFilter)
            return Self.tokenKindSpecs.compactMap { spec in
                values[spec.id].map { ChartSeries(id: spec.id, label: spec.title,
                                                  colorKey: spec.colorKey, values: $0) }
            }
        }
    }

    public func breakdownItems(at stepIndex: Int? = nil) -> [BreakdownItem] {
        let slice = stepIndex.flatMap(stepInterval) ?? interval
        let sliceTotal = total(at: stepIndex)
        let denom = sliceTotal.value(metric)
        switch currentBreakdown {
        case .accounts:
            return countedAccounts.compactMap { account in
                let periodAmount = amount(of: account)
                let hasPeriodActivity = currentTab == .cost
                    ? (periodAmount.cost > 0 || periodAmount.isCostUnknown) : periodAmount.tokens > 0
                let problemText = stepIndex == nil ? problemDescription(of: account) : nil
                guard hasPeriodActivity || self.problem(of: account) != nil else { return nil }
                let itemAmount = amount(of: account, at: stepIndex)
                let unknown = isUnknown(account)
                let share = !unknown && denom > 0 ? itemAmount.value(metric) / denom : 0
                return BreakdownItem(
                    id: account.id, title: settings.name(of: account), note: problemText,
                    colorKey: "account:\(account.id)", amount: itemAmount, share: share,
                    isUnknown: unknown, account: account)
            }
        case .models, .projects:
            let grouping: UsageLedger.Grouping = currentBreakdown == .models ? .model : .project
            let periodRows = rows(by: grouping)
            let colorByID = Dictionary(uniqueKeysWithValues: periodRows.enumerated().map { index, row in
                (row.id, "palette:\(min(index, Self.topDimensionLimit))")
            })
            let sliceRows = stepIndex == nil ? periodRows
                : ledger.rows(in: slice, by: grouping, metric: metric, countedFilter)
            return sliceRows.map { row in
                BreakdownItem(
                    id: row.id, title: row.title, note: nil,
                    colorKey: colorByID[row.id] ?? "palette:\(Self.topDimensionLimit)",
                    amount: row.amount, share: row.share, isUnknown: row.amount.isCostUnknown && metric == .cost,
                    account: nil)
            }
        case .tokenKinds:
            let parts = sliceTotal.breakdown
            let allInput = parts.cachedInput + parts.cacheWrite + parts.input
            let counts: [String: Int] = [
                "cached": parts.cachedInput,
                "write": parts.cacheWrite,
                "input": parts.input,
                "output": parts.output
            ]
            return Self.tokenKindSpecs.compactMap { spec in
                let count = counts[spec.id] ?? 0
                guard count > 0 || sliceTotal.tokens == 0 else { return nil }
                let note = spec.id == "cached" && allInput > 0
                    ? "入力の \( Int((Double(count) / Double(allInput) * 100).rounded()) )%" : nil
                let share = denom > 0 ? Double(count) / denom : 0
                return BreakdownItem(
                    id: spec.id, title: spec.title, note: note, colorKey: spec.colorKey,
                    amount: UsageLedger.Amount(tokens: count), share: share, isUnknown: false, account: nil)
            }
        }
    }

    public var heatmapMatrix: [[Double]] {
        ledger.heatmap(in: interval, metric: metric, countedFilter)
    }

    /// 絞り込んでいる間は、ほかのアカウントだけを見張るキャップを出さない。
    public struct LimitWarning: Identifiable, Equatable {
        public let account: UsageAccount
        public let window: LimitStatus.Window
        public let level: BudgetLevel
        public var id: String { "\(account.id)|\(window.id)" }
    }

    public var limitWarnings: [LimitWarning] {
        let time = now()
        return activeAccounts.flatMap { account in
            (limits(of: account)?.windows ?? []).compactMap { window in
                let level = Self.level(of: window, at: time)
                return level == .ok ? nil : LimitWarning(account: account, window: window, level: level)
            }
        }
    }

    public var visibleCaps: [CapStatus] {
        guard let shown = filter.accounts else { return capStatuses }
        return capStatuses.filter { $0.cap.accounts.isEmpty || !$0.cap.accounts.isDisjoint(with: shown) }
    }

    public var capStatuses: [CapStatus] { settings.caps.filter { $0.amount > 0 }.map(status) }

    private func status(of cap: UsageCap) -> CapStatus {
        let interval = cap.period.interval(containing: now())
        let used = amount(for: cap)
        return CapStatus(cap: cap, title: title(of: cap), used: used.value(cap.metric),
                         limit: cap.metric == .cost ? settings.usd(cap.amount) : cap.amount,
                         hasUnpriced: cap.metric == .cost && used.hasUnpriced,
                         isUnmeasurable: filter(for: cap).accounts?.isEmpty ?? false, interval: interval)
    }

    private func filter(for cap: UsageCap) -> UsageFilter {
        guard cap.metric == .cost else { return cap.filter }
        return UsageFilter(accounts: cap.filter.accounts?.intersection(meteredIDs) ?? meteredIDs, models: cap.models)
    }

    public func amount(for cap: UsageCap) -> UsageLedger.Amount {
        ledger.total(in: cap.period.interval(containing: now()), filter(for: cap))
    }

    /// 名前を付けなくても、何を見張っているかが読めるようにする。
    public func title(of cap: UsageCap) -> String {
        guard cap.name.isEmpty else { return cap.name }
        let names = Dictionary(detectedAccounts.map { ($0.id, settings.name(of: $0)) }, uniquingKeysWith: { $1 })
        let accounts = cap.accounts.map { names[$0] ?? $0 }.sorted()
        let models = cap.models.map(Self.modelTitle).sorted()
        let targets = (accounts.isEmpty ? [] : [accounts.joined(separator: "、")])
            + (models.isEmpty ? [] : [models.joined(separator: "、")])
        return "\(targets.isEmpty ? "すべて" : targets.joined(separator: " / "))・\(cap.period.label)"
    }

    /// `claude-opus*` → `Opus 全般`。
    public nonisolated static func modelTitle(_ model: String) -> String {
        guard model.hasSuffix("*") else { return model }
        let name = model.dropLast().split(separator: "-").last.map(String.init) ?? model
        return "\(name.prefix(1).uppercased() + name.dropFirst()) 全般"
    }

    public struct MenuBarItem: Equatable {
        public let account: UsageAccount
        /// 同じエージェントのアカウントが並ぶときに見分ける頭文字。
        public var mark: String?
        public let text: String
        /// 残り（または使用済み）の割合。上限の無いものは nil。
        public let gauge: Double?
        public let level: BudgetLevel
    }

    public var menuBarItems: [MenuBarItem] {
        guard settings.menuBarValue != .none else { return [] }
        let shown = accounts.filter { settings.isInMenuBar($0) && !isIdle($0) }
        return shown.map { account in
            var item = menuBarItem(for: account)
            if shown.filter({ $0.agent == account.agent }).count > 1 { item.mark = mark(of: account) }
            return item
        }
    }

    /// 「Claude Enterprise」なら E。エージェント名は印で分かるので飛ばす。
    private func mark(of account: UsageAccount) -> String? {
        var name = settings.name(of: account)
        if name.hasPrefix(account.agent.shortName) { name = String(name.dropFirst(account.agent.shortName.count)) }
        return name.trimmingCharacters(in: .whitespaces).first.map { $0.uppercased() }
    }

    private func menuBarItem(for account: UsageAccount) -> MenuBarItem {
        let isFlat = billing(of: account) == .subscription
        // 定額にはかかった額が無いので、コストを選んでいても残りを出す。% と通貨記号で見分けられる。
        if settings.menuBarValue == .limit || (settings.menuBarValue == .cost && isFlat), let window = limits(of: account)?.tightest(at: now()) {
            let shown = settings.showsRemaining ? window.remaining(at: now()) : window.used(at: now())
            return MenuBarItem(account: account, text: "\(Int(shown.rounded()))%", gauge: shown / 100,
                               level: Self.level(of: window, at: now()))
        }
        let amount = today(of: account)
        let text = isUnknown(account) ? "—"
            : settings.menuBarValue == .tokens || isFlat ? TokenUsage.format(amount.tokens)
            : amount.isCostUnknown ? "—" : Money.format(amount.cost)
        return MenuBarItem(account: account, text: text, gauge: nil, level: .ok)
    }

    public nonisolated static func level(of window: LimitStatus.Window, at now: Date) -> BudgetLevel {
        let remaining = window.remaining(at: now)
        return remaining <= 5 ? .over : remaining <= 20 ? .warning : .ok
    }

    public var worstCapLevel: BudgetLevel { capStatuses.map(\.level).max() ?? .ok }
}
