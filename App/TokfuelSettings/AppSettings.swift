import Foundation
import Combine
import ServiceManagement
import TokfuelCore

@MainActor
public final class AppSettings: ObservableObject {
    public static let shared = AppSettings()

    public var onAnalyticsConsentChange: ((Bool) -> Void)?

    private let defaults: UserDefaults

    @Published public var launchAtLogin: Bool {
        didSet {
            persist(launchAtLogin, forKey: Keys.launchAtLogin)
            applyLaunchAtLogin()
        }
    }

    @Published public var menuBarValue: MenuBarValue {
        didSet { persist(menuBarValue.rawValue, forKey: Keys.menuBarValue) }
    }

    /// 有効ではなく「外したもの」を持つ。あとから入れたエージェントが、設定を開かなくても数に入るように。
    @Published public private(set) var excludedAgents: Set<Agent> {
        didSet { persist(excludedAgents.map(\.rawValue).sorted(), forKey: Keys.excludedAgents) }
    }

    public func isIncluded(_ agent: Agent) -> Bool { !excludedAgents.contains(agent) }

    public func setIncluded(_ included: Bool, for agent: Agent) {
        if included { excludedAgents.remove(agent) } else { excludedAgents.insert(agent) }
    }

    /// レート未取得（`rate <= 0`）のときは変換すると誤った値を確定保存しかねないため、
    /// 何もせず据え置く（次に切り替えたときにレートが揃っていれば変換される）。
    @Published public var displayCurrency: DisplayCurrency {
        didSet {
            persist(displayCurrency.rawValue, forKey: Money.currencyKey)
            guard oldValue != displayCurrency else { return }
            let rate = Money.currentRate(in: defaults)
            guard rate > 0 else { return }
            budgetLimit = Money.convert(budgetLimit, from: oldValue, to: displayCurrency, rate: rate)
            dailyBudgetLimit = Money.convert(dailyBudgetLimit, from: oldValue, to: displayCurrency, rate: rate)
        }
    }

    @Published public var claudeDirectory: String {
        didSet { persist(claudeDirectory, forKey: Keys.claudeDirectory) }
    }

    @Published public var budgetLimit: Double {
        didSet { persist(budgetLimit, forKey: Keys.budgetLimit) }
    }
    @Published public var dailyBudgetLimit: Double {
        didSet { persist(dailyBudgetLimit, forKey: Keys.dailyBudgetLimit) }
    }
    @Published public var budgetWarnPercent: Int {
        didSet { persist(budgetWarnPercent, forKey: Keys.budgetWarnPercent) }
    }
    @Published public var budgetAlertStyle: BudgetAlertStyle {
        didSet { persist(budgetAlertStyle.rawValue, forKey: Keys.budgetAlertStyle) }
    }

    /// OFF にした事実は意図的に記録しない（オプトアウト後は 1 バイトも書かない）。
    /// 先に defaults へ書くため、続く logChange は enabled=false を読んで自然に落ちる。
    @Published public var eventLogEnabled: Bool {
        didSet { persist(eventLogEnabled, forKey: UsageEventLog.enabledKey) }
    }

    /// 配布ビルド以外ではトグル値に関わらず送信しない（`RemoteDiagnosticsPolicy`）。
    @Published public var analyticsConsent: Bool {
        didSet {
            defaults.set(analyticsConsent, forKey: Keys.analyticsConsent)
            onAnalyticsConsentChange?(analyticsConsent)
            if analyticsConsent { logChange(Keys.analyticsConsent) }
        }
    }

    /// 初回だけウインドウを開くための印。メニューバーのアイコンは隠れることがあり、
    /// 開かないと「起動したのに何も起きない」と見える。
    public private(set) var isFirstLaunch: Bool

    private enum Keys {
        static let launchAtLogin = "launchAtLogin"
        static let hasLaunchedBefore = "hasLaunchedBefore"
        static let menuBarValue = "menuBarValue"
        static let excludedAgents = "excludedAgents"
        static let claudeDirectory = "claudeDirectory"
        static let budgetLimit = "budgetLimit"
        static let dailyBudgetLimit = "dailyBudgetLimit"
        static let budgetLimitCurrencyMigrated = "budgetLimitCurrencyMigrated"
        static let budgetWarnPercent = "budgetWarnPercent"
        static let budgetAlertStyle = "budgetAlertStyle"
        static let analyticsConsent = "analyticsConsent"
        /// 旧バージョンの設定。移行のために読むだけで、もう書かない。
        static let legacyMetric = "menuBarMetric"
        static let legacyRepresentation = "menuBarRepresentation"
        static let legacyDisplay = "menuBarDisplay"
        static let legacySourceMode = "costSourceMode"
    }

    public static var defaultClaudeDirectory: String {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude").path
    }
    public var claudeDirectoryURL: URL {
        URL(fileURLWithPath: (claudeDirectory as NSString).expandingTildeInPath)
    }

    public var budgetLimitUSD: Double {
        Money.convert(budgetLimit, from: displayCurrency, to: .usd, rate: Money.currentRate(in: defaults))
    }
    public var dailyBudgetLimitUSD: Double {
        Money.convert(dailyBudgetLimit, from: displayCurrency, to: .usd, rate: Money.currentRate(in: defaults))
    }

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        // 初回起動時は「入れるだけで常駐」を実現するため、ログイン起動を既定 ON にする。
        isFirstLaunch = !defaults.bool(forKey: Keys.hasLaunchedBefore)
        if isFirstLaunch {
            defaults.set(true, forKey: Keys.hasLaunchedBefore)
            defaults.set(true, forKey: Keys.launchAtLogin)
        }
        launchAtLogin = defaults.bool(forKey: Keys.launchAtLogin)
        menuBarValue = MenuBarValue(rawValue: defaults.string(forKey: Keys.menuBarValue) ?? "")
            ?? Self.migratedMenuBarValue(defaults)
        if let stored = defaults.stringArray(forKey: Keys.excludedAgents) {
            excludedAgents = Set(stored.compactMap(Agent.init(rawValue:)))
        } else {
            excludedAgents = Self.migratedExclusions(mode: defaults.string(forKey: Keys.legacySourceMode))
        }
        displayCurrency = DisplayCurrency(rawValue: defaults.string(forKey: Money.currencyKey) ?? "") ?? .usd
        claudeDirectory = defaults.string(forKey: Keys.claudeDirectory) ?? Self.defaultClaudeDirectory
        (budgetLimit, dailyBudgetLimit) = Self.migratedLimits(defaults)
        let warn = defaults.integer(forKey: Keys.budgetWarnPercent)
        budgetWarnPercent = (50...99).contains(warn) ? warn : 80
        budgetAlertStyle = BudgetAlertStyle(
            rawValue: defaults.string(forKey: Keys.budgetAlertStyle) ?? "") ?? .notification
        eventLogEnabled = UsageEventLog.isEnabled(in: defaults)
        analyticsConsent = defaults.bool(forKey: Keys.analyticsConsent)
    }

    private static func migratedMenuBarValue(_ defaults: UserDefaults) -> MenuBarValue {
        if defaults.string(forKey: Keys.legacyRepresentation) == "iconOnly"
            || defaults.string(forKey: Keys.legacyDisplay) == "iconOnly" { return .none }
        if defaults.string(forKey: Keys.legacyMetric) == "month"
            || defaults.string(forKey: Keys.legacyDisplay) == "monthlyCost" { return .month }
        return .today
    }

    private static func migratedExclusions(mode: String?) -> Set<Agent> {
        let only: Agent
        switch mode {
        case "claudeOnly": only = .claude
        case "cursorOnly": only = .cursor
        case "codexOnly": only = .codex
        default: return []
        }
        return Set(Agent.allCases).subtracting([only])
    }

    /// 旧バージョンは上限を常に USD で保存していた。USD 以外の表示通貨のユーザーだけ、
    /// 一度だけ表示通貨の単位へ変換する。
    private static func migratedLimits(_ defaults: UserDefaults) -> (monthly: Double, daily: Double) {
        let monthly = defaults.double(forKey: Keys.budgetLimit)
        let daily = defaults.double(forKey: Keys.dailyBudgetLimit)
        guard !defaults.bool(forKey: Keys.budgetLimitCurrencyMigrated) else { return (monthly, daily) }
        let currency = DisplayCurrency(rawValue: defaults.string(forKey: Money.currencyKey) ?? "") ?? .usd
        guard currency != .usd, monthly > 0 || daily > 0 else {
            defaults.set(true, forKey: Keys.budgetLimitCurrencyMigrated)
            return (monthly, daily)
        }
        let rate = Money.currentRate(in: defaults)
        guard rate > 0 else { return (monthly, daily) }
        let converted = (Money.convert(monthly, from: .usd, to: currency, rate: rate),
                         Money.convert(daily, from: .usd, to: currency, rate: rate))
        defaults.set(converted.0, forKey: Keys.budgetLimit)
        defaults.set(converted.1, forKey: Keys.dailyBudgetLimit)
        defaults.set(true, forKey: Keys.budgetLimitCurrencyMigrated)
        return converted
    }

    private func persist(_ value: Any?, forKey key: String) {
        defaults.set(value, forKey: key)
        logChange(key)
    }

    private func logChange(_ key: String) {
        UsageEventLog.shared.log(.settingChange, meta: ["key": key])
    }

    public func syncLoginItem() { applyLaunchAtLogin() }

    private func applyLaunchAtLogin() {
        guard Bundle.main.bundlePath.hasSuffix(".app") else { return }
        do {
            if launchAtLogin {
                if SMAppService.mainApp.status != .enabled { try SMAppService.mainApp.register() }
            } else if SMAppService.mainApp.status == .enabled {
                try SMAppService.mainApp.unregister()
            }
        } catch {
        }
    }
}
