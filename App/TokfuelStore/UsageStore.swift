import Foundation
import Combine
import TokfuelCore
import TokfuelSettings
import TokfuelClaude
import TokfuelCursor
import TokfuelCodex
import TokfuelBudget

@MainActor
public final class UsageStore: ObservableObject {
    @Published public var daily: [DailyUsage] = []
    @Published public var lastUpdated: Date?
    @Published public var isLoading = false

    @Published private var loadedReport: RetokReport?

    public var report: RetokReport? {
        get {
            #if DEBUG
            return DebugSettings.shared.simulatesMissingReport ? nil : loadedReport
            #else
            return loadedReport
            #endif
        }
        set { loadedReport = newValue }
    }
    @Published public var retokError: String?
    @Published public var isReportLoading = false
    /// 連打時に古い結果が新しい結果を上書きしないようにする世代カウンタ。
    private var reportGeneration = 0
    private var budgetGeneration = 0
    private var reportTask: Task<Void, Never>?
    /// 追従モードの軽い更新（reloadToday）。重い集計とは別に持ち、互いに打ち消し合わせない。
    private var todayTask: Task<Void, Never>?
    private var budgetTask: Task<Void, Never>?
    private var transcriptTask: Task<Void, Never>?
    @Published public var reportPeriod: ReportPeriod {
        didSet {
            if oldValue != reportPeriod {
                defaults.set(reportPeriod.rawValue, forKey: Keys.reportPeriod)
                reloadReport()
            }
        }
    }
    /// 推移チャートの描画形式（日別バー / 累積折れ線）。純粋な表示切替なので再解析はしない。
    @Published public var costChartStyle: CostChartStyle {
        didSet {
            if oldValue != costChartStyle {
                defaults.set(costChartStyle.rawValue, forKey: Keys.costChartStyle)
            }
        }
    }
    let settings: AppSettings
    private let defaults: UserDefaults
    let costDrivers: [any CostDriver]

    /// private にしていないのは、表示モデルのテストから直接注入できるようにするため。
    /// （extension は保持型プロパティを持てないので、この 2 つだけ本体に残る）。
    @Published public var driverDailyByID: [String: [String: Double]] = [:]

    @Published public var driverModelByID: [String: [String: Double]] = [:]

    @Published public var driverTokensByID: [String: [String: TokenUsage]] = [:]

    @Published public var driverHealthByID: [String: CostSnapshot.Health] = [:]

    /// 「劣化しているなら開くたび取り直す」にはしない——retok の再実行を伴うので、
    /// ユーザーが実際にサインインしに行った回だけに限る。
    @Published public var awaitingSignInRecheck = false

    @Published public var driverSessionsByID: [String: [CostSnapshot.Session]] = [:]

    public nonisolated static let costChartStyleKey = "costChartStyle"
    public nonisolated static let reportPeriodKey = "reportPeriod"
    /// 旧ローリング日数。新キー未設定時の移行読み取り専用。もう書かない。
    public nonisolated static let legacyReportDaysKey = "reportDays"

    private enum Keys {
        static let reportPeriod = UsageStore.reportPeriodKey
        static let legacyReportDays = UsageStore.legacyReportDaysKey
        static let costChartStyle = UsageStore.costChartStyleKey
    }

    public init(
        settings: AppSettings = .shared,
        defaults: UserDefaults = .standard,
        costDrivers: [any CostDriver] = []
    ) {
        self.settings = settings
        self.defaults = defaults
        self.costDrivers = costDrivers
        reportPeriod = Self.resolvedReportPeriod(in: defaults)
        costChartStyle = CostChartStyle(
            rawValue: defaults.string(forKey: Keys.costChartStyle) ?? "") ?? .daily
    }

    public nonisolated static func resolvedReportPeriod(in defaults: UserDefaults) -> ReportPeriod {
        if let raw = defaults.string(forKey: reportPeriodKey),
           let period = ReportPeriod(rawValue: raw) {
            return period
        }
        if defaults.object(forKey: legacyReportDaysKey) != nil {
            return ReportPeriod.migrated(
                fromLegacyDays: defaults.integer(forKey: legacyReportDaysKey))
        }
        return .thisMonth
    }

    @Published private var reportedBudgetSpendBySource: [String: Double] = [:]

    /// DEBUG では読み取りだけデバッグ上書きを通す。書き込みは常に実データ側へ入るので、
    /// 上書きを OFF にすればそのまま元の数字に戻る。
    public var budgetSpend: Double {
        get {
            #if DEBUG
            if DebugSettings.shared.simulatesMissingMonth { return 0 }
            if let override = DebugSettings.shared.month { return override }
            #endif
            return Self.displayedSpend(
                bySource: reportedBudgetSpendBySource,
                enabled: settings.enabledProviders)
        }
        set {
            setBudgetSpend(bySource: [UsageProvider.claude.id: newValue])
        }
    }

    public func budgetSpend(forSource id: String) -> Double { reportedBudgetSpendBySource[id] ?? 0 }

    public func setBudgetSpend(bySource: [String: Double]) {
        if reportedBudgetSpendBySource != bySource { reportedBudgetSpendBySource = bySource }
    }

    @Published private var reportedDailyAverage: Double = 0

    public var dailyAverage30: Double {
        get {
            #if DEBUG
            if DebugSettings.shared.simulatesMissingMonth { return 0 }
            return DebugSettings.shared.average ?? reportedDailyAverage
            #else
            return reportedDailyAverage
            #endif
        }
        set { if reportedDailyAverage != newValue { reportedDailyAverage = newValue } }
    }

    @Published private var reportedActiveDays = 0

    public var activeDaysInPeriod: Int {
        get {
            #if DEBUG
            if DebugSettings.shared.simulatesMissingMonth { return 0 }
            #endif
            return reportedActiveDays
        }
        set { if reportedActiveDays != newValue { reportedActiveDays = newValue } }
    }

    public static func dailyAverage(in daily: [String: RetokReport.DailyCost],
                             since start: String, before today: String) -> Double {
        let window = daily.filter { $0.key >= start && $0.key < today && $0.value.cost > 0 }
        guard !window.isEmpty else { return 0 }
        return window.values.reduce(0) { $0 + $1.cost } / Double(window.count)
    }

    public static func activeDays(in daily: [String: RetokReport.DailyCost], since start: String) -> Int {
        daily.filter { $0.key >= start && $0.value.cost > 0 }.count
    }

    public func menuBarInput(isFollowing: Bool = false) -> MenuBarInput {
        // レートの UserDefaults 読み取りを含む変換なので、明滅ループ（最大 12Hz）で
        // 呼ばれても 1 回の呼び出しにつき 1 回ずつで済むようここだけで評価する。
        let dailyLimitUSD = settings.dailyBudgetLimitUSD
        let monthlyLimitUSD = settings.budgetLimitUSD
        return MenuBarInput(
            metric: settings.menuBarMetric,
            representation: settings.menuBarRepresentation,
            basis: settings.menuBarPercentBasis,
            shape: settings.menuBarGaugeShape,
            showsRemaining: settings.menuBarShowsRemaining,
            showsIcon: settings.menuBarShowsIcon,
            showsSources: settings.menuBarShowsSources,
            prompts: today.prompts,
            gauge: MenuBarReadout.gauge(
                basis: settings.menuBarPercentBasis,
                todaySpend: todayCost, monthSpend: budgetSpend,
                dailyLimit: dailyLimitUSD, monthlyLimit: monthlyLimitUSD,
                dailyAverage: dailyAverage30, activeDays: activeDaysInPeriod),
            dailyLimit: dailyLimitUSD,
            monthlyLimit: monthlyLimitUSD,
            sources: menuBarSources,
            isUnavailable: todayCostUnavailable,
            todayLevel: dailyBudgetLevel,
            monthLevel: budgetLevel,
            isFollowing: isFollowing)
    }

    /// 表示モードで合成する前の生の値。表示から外しているソースが動いても追従モードには入る。
    /// 劣化中の 0 は「取れなかった」なのでキーごと落とす。復旧時の 0 → 実額を増加と読むと誤発火する。
    public var todayCostBySource: [String: Double] {
        let today = Self.dateString(Date())
        var byID = [UsageProvider.claude.id: report?.cost(on: today) ?? 0]
        for (id, byDate) in driverDailyByID {
            if case .degraded = driverHealthByID[id] { continue }
            byID[id] = byDate[today] ?? 0
        }
        return byID
    }

    public var budgetLevel: BudgetLevel? {
        guard settings.budgetLimit > 0 else { return nil }
        return BudgetMonitor.level(spend: budgetSpend, limit: settings.budgetLimitUSD,
                                   warnPercent: settings.budgetWarnPercent)
    }

    public var dailyBudgetLevel: BudgetLevel? {
        guard settings.dailyBudgetLimit > 0 else { return nil }
        return BudgetMonitor.level(spend: todayCost, limit: settings.dailyBudgetLimitUSD,
                                   warnPercent: settings.budgetWarnPercent)
    }

    public var combinedBudgetLevel: BudgetLevel? {
        switch (budgetLevel, dailyBudgetLevel) {
        case let (m?, d?): return max(m, d)
        case let (m?, nil): return m
        case let (nil, d?): return d
        case (nil, nil): return nil
        }
    }

    /// 新規ユーザーがプロバイダを登録するまでは、どのソースも読まない。
    private var isWaitingForRegistration: Bool { settings.providerRegistration == .pending }

    /// 進行中の読み込みは古い選択に基づくので、`reload()` と違って完了を待たずに始め直す。
    public func reloadForProviderChange() {
        isLoading = false
        reload()
    }

    public func reload() {
        guard !isLoading, !isWaitingForRegistration else { return }
        isLoading = true
        reloadReport()
        reloadBudget()
        // 間に合わなくてもよい — 取れれば次回以降の CursorPricing.cost() から新しい表を使う。
        if settings.isEnabled(.cursor) {
            Task { await CursorPricingService.refreshIfNeeded() }
        }
        rescanTranscripts()
    }

    /// 今日を含む短い窓だけを取り直し、32 日集計と表示窓の再解析は回さない。
    /// python3 のサブプロセスを走らせるので、走査日数は 1 日に絞る。
    public func reloadToday() {
        guard !isWaitingForRegistration else { return }
        let lang = settings.language.resolved
        let today = Self.dateString(Date())
        let generation = reportGeneration
        todayTask?.cancel()
        todayTask = Task {
            async let retokTask = self.fetchClaudeReport(days: 1, lang: lang)
            async let driverTask = self.fetchDriverSnapshots(from: today, to: today)

            let short = try? await retokTask
            guard !Task.isCancelled, generation == self.reportGeneration else { return }
            // 表示中のレポートがまだ無いうちは何もしない。1 日ぶんのレポートで埋めると、
            // 期間合計もモデル別も今日だけの値になって誤解を招く（長期集計が届けば埋まる）。
            if let short, let current = self.report {
                self.report = current.merging(daily: short.daily)
            }
            let snapshots = await driverTask
            guard !Task.isCancelled, generation == self.reportGeneration else { return }
            // 追従中に取得できなくなったら、その場で劣化へ倒して「—」と注意書きを出す。
            for (id, snapshot) in snapshots {
                var merged = self.driverDailyByID[id] ?? [:]
                for (date, cost) in snapshot.daily { merged[date] = cost }
                self.driverDailyByID[id] = merged
                self.driverHealthByID[id] = snapshot.health
            }
        }
        rescanTranscripts()
    }

    private func fetchClaudeReport(days: Int, lang: String) async throws -> RetokReport {
        guard settings.isEnabled(.claude) else { return .empty(periodDays: days) }
        let claudeDir = settings.claudeDirectoryURL
        let isDefault = claudeDir.standardizedFileURL.path
            == URL(fileURLWithPath: AppSettings.defaultClaudeDirectory).standardizedFileURL.path
        return try await RetokService.run(
            days: days, lang: lang,
            projectsDir: isDefault ? nil : claudeDir.appendingPathComponent("projects"),
            provider: "claude")
    }

    private func rescanTranscripts() {
        let projectsDir = settings.claudeDirectoryURL.appendingPathComponent("projects")
        transcriptTask?.cancel()
        let readsClaude = settings.isEnabled(.claude)
        transcriptTask = Task.detached(priority: .userInitiated) {
            let daily = readsClaude ? TranscriptScanner.scan(projectsDir: projectsDir) : []
            guard !Task.isCancelled else { return }
            await MainActor.run { [weak self] in
                guard let self else { return }
                self.daily = daily
                self.lastUpdated = Date()
                if self.isLoading { self.isLoading = false }
            }
        }
    }

    public func reloadReport() {
        guard !isWaitingForRegistration else { return }
        let period = reportPeriod
        let weekStart = settings.weekStart
        let window = Self.reportWindow(period: period, weekStart: weekStart)
        let days = window.days
        let lang = settings.language.resolved
        let readsClaude = settings.isEnabled(.claude)
        reportGeneration += 1
        let generation = reportGeneration
        reportTask?.cancel()
        isReportLoading = true
        let cacheKeyPath = settings.claudeDirectoryURL.standardizedFileURL.path
        if readsClaude, let cached = ReportCache.shared.load(
            period: period, weekStart: weekStart, days: days,
            lang: lang, projectsPath: cacheKeyPath
        ) {
            report = cached
        }
        let from = window.start
        let to = Self.dateString(Date())
        reportTask = Task {
            async let retokTask = self.fetchClaudeReport(days: days, lang: lang)
            async let driverTask = self.fetchDriverSnapshots(from: from, to: to)
            async let sessionTask = self.fetchDriverSessions(from: from, to: to)

            do {
                let r = try await retokTask
                guard !Task.isCancelled, generation == self.reportGeneration else { return }
                self.report = r
                if readsClaude {
                    ReportCache.shared.save(
                        r, period: period, weekStart: weekStart, days: days,
                        lang: lang, projectsPath: cacheKeyPath)
                }
                self.retokError = nil
            } catch is CancellationError {
                return
            } catch {
                guard !Task.isCancelled, generation == self.reportGeneration else { return }
                self.retokError = error.localizedDescription
                // report が nil のままだと Cursor / Codex のチャートまで丸ごと出ないので、空で埋めて他ソースを見せる。
                if self.report == nil { self.report = .empty(periodDays: days) }
            }
            self.isReportLoading = false

            let snapshots = await driverTask
            guard !Task.isCancelled, generation == self.reportGeneration else { return }
            // 残る状態を作らないため、空の内訳も含めて毎回置き換える。
            self.applyDriverSnapshots(snapshots)

            let sessions = await sessionTask
            guard !Task.isCancelled, generation == self.reportGeneration else { return }
            self.applyDriverSessions(sessions)
        }
    }

    public func reloadBudget() {
        // 集計が不要になった場合も含めて先に世代を進める。そうしないと、実行中の集計が
        // 後から旧状態を書き戻す。
        budgetGeneration += 1
        let generation = budgetGeneration
        budgetTask?.cancel()
        guard !isWaitingForRegistration else { return }
        guard settings.budgetLimit > 0
                || settings.menuBarMetric.showsMonthlyCost
                || settings.menuBarNeedsDailyAverage else {
            budgetSpend = 0
            dailyAverage30 = 0
            activeDaysInPeriod = 0
            return
        }
        let period = settings.effectiveBudgetPeriod
        let start = BudgetMonitor.periodStart(for: period)
        let today = Self.dateString(Date())
        budgetTask = Task {
            async let retokTask = self.fetchClaudeReport(days: 32, lang: "en")
            async let driverTask = self.fetchDriverSnapshots(from: start, to: today)

            // retok が失敗しても（python3 なし等）二次ソースの結果は捨てない（CLAUDE.md ルール 4）。
            let r = try? await retokTask
            // 設定を連続で変えると 32 日集計が並走しうる。古い結果で新しい結果を上書きしない。
            guard !Task.isCancelled, generation == self.budgetGeneration else { return }

            let claudeSpend = r?.daily
                .filter { $0.key >= start }
                .values.reduce(0) { $0 + $1.cost } ?? 0
            let driverSnapshots = await driverTask
            var spendBySource = [UsageProvider.claude.id: claudeSpend]
            for (id, snapshot) in driverSnapshots {
                spendBySource[id] = snapshot.daily.values.reduce(0, +)
            }
            self.setBudgetSpend(bySource: spendBySource)
            // reloadReport より予算窓の方が広いことがあるので、日別も予算側の結果で補完する。
            for (id, snapshot) in driverSnapshots {
                var merged = self.driverDailyByID[id] ?? [:]
                for (date, cost) in snapshot.daily { merged[date] = cost }
                self.driverDailyByID[id] = merged
                self.driverHealthByID[id] = snapshot.health
            }

            // 稼働日数・日次平均は retok 専用の指標。budgetSpend と違い二次ソースの分が無いので、
            // retok が取れなければ更新しない。
            guard let r else { return }
            self.activeDaysInPeriod = Self.activeDays(in: r.daily, since: start)
            let now = Date()
            // 平均は今日を含めないので、periodStart（今日を含む 30 日 = −29 日）とは 1 日ずれる。
            let averageStart = Calendar.current.date(byAdding: .day, value: -30, to: now) ?? now
            self.dailyAverage30 = Self.dailyAverage(in: r.daily,
                                                    since: Self.dateString(averageStart),
                                                    before: Self.dateString(now))
        }
    }


    public nonisolated static func dateString(_ date: Date) -> String {
        LocalDay.string(from: date)
    }

    public nonisolated static func reportWindowStart(days: Int, endingOn end: Date = Date()) -> String {
        let start = Calendar.current.date(byAdding: .day, value: -(days - 1), to: end) ?? end
        return dateString(start)
    }

    public struct ReportWindow: Equatable, Sendable {
        let start: String
        let days: Int
    }

    public nonisolated static func reportWindow(
        period: ReportPeriod,
        weekStart: WeekStart,
        endingOn end: Date = Date(),
        timeZone: TimeZone = .current
    ) -> ReportWindow {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = timeZone
        cal.firstWeekday = weekStart.weekday
        let endDay = cal.startOfDay(for: end)
        let startDay: Date
        switch period {
        case .today:
            startDay = endDay
        case .thisWeek:
            startDay = cal.dateInterval(of: .weekOfYear, for: endDay)?.start ?? endDay
        case .thisMonth:
            startDay = cal.dateInterval(of: .month, for: endDay)?.start ?? endDay
        case .thisYear:
            startDay = cal.dateInterval(of: .year, for: endDay)?.start ?? endDay
        }
        let days = max(1, (cal.dateComponents([.day], from: startDay, to: endDay).day ?? 0) + 1)
        return ReportWindow(start: LocalDay.string(from: startDay, calendar: cal), days: days)
    }

    public var today: DailyUsage {
        let key = Self.dateString(Date())
        return daily.first { $0.date == key } ?? DailyUsage(date: key)
    }

    public func todayCost(forSource id: String) -> Double { todayCostBySource[id] ?? 0 }

    public var todayCost: Double {
        #if DEBUG
        if let override = DebugSettings.shared.today { return override }
        #endif
        return Self.displayedSpend(bySource: todayCostBySource, enabled: settings.enabledProviders)
    }

    public nonisolated static func displayedSpend(
        bySource: [String: Double], enabled: Set<UsageProvider>
    ) -> Double {
        enabled.reduce(0) { $0 + (bySource[$1.id] ?? 0) }
    }

}

