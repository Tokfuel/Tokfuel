import Combine
import Foundation
import TokfuelCore
import TokfuelSettings

@MainActor
public final class UsageStore: ObservableObject {
    @Published public private(set) var ledger = UsageLedger.empty
    @Published private(set) var readings: [String: SourceReading] = [:]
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
    private(set) var sources: [any UsageSource]
    /// 画面を 1 回描く間に何十回も聞かれるので、更新のたびに 1 回だけ調べて覚える。
    private(set) var availableIDs: Set<String>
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

    var includedSources: [any UsageSource] {
        sources.filter { settings.isIncluded($0.account) && availableIDs.contains($0.account.id) }
    }

    /// まだ入っていないエージェントの場所も見張り、入れた直後の利用から数える。
    public var watchedPaths: [String] {
        sources.filter { settings.isIncluded($0.account) }.flatMap(\.watchedPaths)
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
}
