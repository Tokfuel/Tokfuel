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

    @Published public var showsRemaining: Bool {
        didSet { persist(showsRemaining, forKey: Keys.showsRemaining) }
    }

    /// 有効ではなく「外したもの」を持つ。あとから入れたエージェントが、設定を開かなくても数に入るように。
    @Published public private(set) var excludedAccounts: Set<String> {
        didSet { persist(excludedAccounts.sorted(), forKey: Keys.excludedAccounts) }
    }

    public func isIncluded(_ account: UsageAccount) -> Bool { !excludedAccounts.contains(account.id) }

    public func setIncluded(_ included: Bool, for account: UsageAccount) {
        if included { excludedAccounts.remove(account.id) } else { excludedAccounts.insert(account.id) }
    }

    /// 数には入れるが、メニューバーには出さないもの。
    @Published public private(set) var accountsHiddenFromMenuBar: Set<String> {
        didSet { persist(accountsHiddenFromMenuBar.sorted(), forKey: Keys.hiddenFromMenuBar) }
    }

    public func isInMenuBar(_ account: UsageAccount) -> Bool { !accountsHiddenFromMenuBar.contains(account.id) }

    public func setInMenuBar(_ shown: Bool, for account: UsageAccount) {
        if shown { accountsHiddenFromMenuBar.remove(account.id) } else { accountsHiddenFromMenuBar.insert(account.id) }
    }

    @Published public var accountOrder: [String] {
        didSet { persist(accountOrder, forKey: Keys.accountOrder) }
    }

    @Published public private(set) var accountNames: [String: String] {
        didSet { persist(accountNames, forKey: Keys.accountNames) }
    }

    /// `#d97757` の形。選んでいなければ画面側が決める。
    @Published public private(set) var accountColors: [String: String] {
        didSet { persist(accountColors, forKey: Keys.accountColors) }
    }

    /// 自動の見分けが違うときだけ入る。
    @Published public private(set) var accountBilling: [String: Billing] {
        didSet { persist(accountBilling.mapValues(\.rawValue), forKey: Keys.accountBilling) }
    }

    public func setBilling(_ billing: Billing?, for account: UsageAccount) { accountBilling[account.id] = billing }

    public func name(of account: UsageAccount) -> String { accountNames[account.id] ?? account.defaultName }

    public func setName(_ name: String, for account: UsageAccount) {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        accountNames[account.id] = name.isEmpty || name == account.defaultName ? nil : name
    }

    public func setColor(_ hex: String?, for account: UsageAccount) { accountColors[account.id] = hex }

    /// 自動では見つからない場所にある設定フォルダ（パス → エージェント）。
    @Published public private(set) var extraFolders: [String: Agent] {
        didSet { persist(extraFolders.mapValues(\.rawValue), forKey: Keys.extraFolders) }
    }

    public func addFolder(_ path: String, agent: Agent) { extraFolders[path] = agent }
    public func removeFolder(_ path: String) { extraFolders[path] = nil }

    @Published public private(set) var hiddenSections: Set<PanelSection> {
        didSet { persist(hiddenSections.map(\.rawValue).sorted(), forKey: Keys.hiddenSections) }
    }

    public func isShown(_ section: PanelSection) -> Bool { !hiddenSections.contains(section) }

    public func setShown(_ shown: Bool, for section: PanelSection) {
        if shown { hiddenSections.remove(section) } else { hiddenSections.insert(section) }
    }

    @Published public var caps: [UsageCap] {
        didSet { persist(try? JSONEncoder().encode(caps), forKey: Keys.caps) }
    }

    @Published public var displayCurrency: DisplayCurrency {
        didSet {
            persist(displayCurrency.rawValue, forKey: Money.currencyKey)
            convertLimits()
        }
    }

    /// 上限の額がどの通貨で書かれているか。切り替えた直後はレートが無く換算できないことがあり、
    /// 届くまでは元の通貨のまま扱う（500 ドルの上限を 500 円と読むと、すぐに超過の通知が出る）。
    @Published public private(set) var limitCurrency: DisplayCurrency {
        didSet { defaults.set(limitCurrency.rawValue, forKey: Keys.limitCurrency) }
    }

    /// 通貨を変えたときと、レートが届いたときに呼ぶ。
    public func convertLimits() {
        guard limitCurrency != displayCurrency,
              Money.convert(1, from: limitCurrency, to: displayCurrency, in: defaults) != nil else { return }
        let old = limitCurrency
        limitCurrency = displayCurrency
        guard caps.contains(where: { $0.metric == .cost }) else { return }
        caps = caps.map { cap in
            guard cap.metric == .cost,
                  let amount = Money.convert(cap.amount, from: old, to: displayCurrency, in: defaults)
            else { return cap }
            var cap = cap
            cap.amount = amount
            return cap
        }
    }

    @Published public var budgetAlertStyle: BudgetAlertStyle {
        didSet { persist(budgetAlertStyle.rawValue, forKey: Keys.budgetAlertStyle) }
    }

    @Published public var playsBudgetSound: Bool {
        didSet { persist(playsBudgetSound, forKey: Keys.playsBudgetSound) }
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

    @Published public var showsOnIPhone: Bool {
        didSet { persist(showsOnIPhone, forKey: Keys.showsOnIPhone) }
    }

    /// 既定で送るので、送っていることと止め方を一度は画面で伝える。
    @Published public private(set) var needsAnalyticsNotice: Bool

    public func acknowledgeAnalyticsNotice() {
        needsAnalyticsNotice = false
        defaults.set(true, forKey: Keys.analyticsNoticeSeen)
    }

    /// 初回だけ画面を開くための印。メニューバーのアイコンは隠れることがあり、
    /// 開かないと「起動したのに何も起きない」と見える。
    public private(set) var isFirstLaunch: Bool

    private enum Keys {
        static let launchAtLogin = "launchAtLogin"
        static let hasLaunchedBefore = "hasLaunchedBefore"
        static let menuBarValue = "menuBarValue"
        static let showsRemaining = "showsRemaining"
        static let excludedAccounts = "excludedAgents"
        static let hiddenFromMenuBar = "accountsHiddenFromMenuBar"
        static let accountOrder = "accountOrder"
        static let accountNames = "accountNames"
        static let accountColors = "accountColors"
        static let accountBilling = "accountBilling"
        static let extraFolders = "extraFolders"
        static let hiddenSections = "hiddenSections"
        static let caps = "caps"
        static let limitCurrency = "budgetLimitCurrency"
        static let playsBudgetSound = "playsBudgetSound"
        static let budgetAlertStyle = "budgetAlertStyle"
        static let analyticsConsent = "analyticsConsent"
        static let showsOnIPhone = "showsOnIPhone"
        static let analyticsNoticeSeen = "analyticsNoticeSeen"
        /// 旧バージョンの設定。移行のために読むだけで、もう書かない。
        static let legacyClaudeDirectory = "claudeDirectory"
        static let legacyMonthlyLimit = "budgetLimit"
        static let legacyDailyLimit = "dailyBudgetLimit"
        static let legacyWarnPercent = "budgetWarnPercent"
        static let legacyRepresentation = "menuBarRepresentation"
        static let legacyDisplay = "menuBarDisplay"
        static let legacySourceMode = "costSourceMode"
        static let legacyLimitMigrated = "budgetLimitCurrencyMigrated"
    }

    /// 上限の額を、集計と同じ米ドルに直す。
    public func usd(_ amount: Double) -> Double {
        let rate = Money.rate(for: limitCurrency, in: defaults)
        return rate > 0 ? amount / rate : amount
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
        showsRemaining = defaults.object(forKey: Keys.showsRemaining) as? Bool ?? true
        excludedAccounts = Set(defaults.stringArray(forKey: Keys.excludedAccounts)
            ?? Self.migratedExclusions(mode: defaults.string(forKey: Keys.legacySourceMode)))
        accountsHiddenFromMenuBar = Set(defaults.stringArray(forKey: Keys.hiddenFromMenuBar) ?? [])
        accountOrder = defaults.stringArray(forKey: Keys.accountOrder) ?? []
        accountNames = defaults.dictionary(forKey: Keys.accountNames) as? [String: String] ?? [:]
        accountColors = defaults.dictionary(forKey: Keys.accountColors) as? [String: String] ?? [:]
        accountBilling = (defaults.dictionary(forKey: Keys.accountBilling) as? [String: String] ?? [:])
            .compactMapValues(Billing.init(rawValue:))
        extraFolders = (defaults.dictionary(forKey: Keys.extraFolders) as? [String: String])?
            .compactMapValues(Agent.init(rawValue:)) ?? Self.migratedFolders(defaults)
        hiddenSections = Set((defaults.stringArray(forKey: Keys.hiddenSections) ?? [])
            .compactMap(PanelSection.init(rawValue:)))
        caps = defaults.data(forKey: Keys.caps).flatMap { try? JSONDecoder().decode([UsageCap].self, from: $0) }
            ?? Self.migratedCaps(defaults)
        let currency = Money.currentCurrency(in: defaults)
        displayCurrency = currency
        // 旧バージョンは上限を米ドルで保存し、換算を済ませた印だけを残していた。
        limitCurrency = DisplayCurrency(rawValue: defaults.string(forKey: Keys.limitCurrency) ?? "")
            ?? (defaults.bool(forKey: Keys.legacyLimitMigrated) ? currency : .usd)
        budgetAlertStyle = BudgetAlertStyle(
            rawValue: defaults.string(forKey: Keys.budgetAlertStyle) ?? "") ?? .notification
        playsBudgetSound = defaults.object(forKey: Keys.playsBudgetSound) == nil
            ? true : defaults.bool(forKey: Keys.playsBudgetSound)
        eventLogEnabled = UsageEventLog.isEnabled(in: defaults)
        showsOnIPhone = defaults.bool(forKey: Keys.showsOnIPhone)
        // 以前のバージョンで断った人の答えは保存されているので、既定が変わっても送らない。
        analyticsConsent = defaults.object(forKey: Keys.analyticsConsent) as? Bool ?? true
        needsAnalyticsNotice = defaults.object(forKey: Keys.analyticsConsent) == nil
            && !defaults.bool(forKey: Keys.analyticsNoticeSeen)
        convertLimits()
    }

    private static func migratedMenuBarValue(_ defaults: UserDefaults) -> MenuBarValue {
        if defaults.string(forKey: Keys.legacyRepresentation) == "iconOnly"
            || defaults.string(forKey: Keys.legacyDisplay) == "iconOnly" { return .none }
        return .limit
    }

    private static func migratedExclusions(mode: String?) -> [String] {
        let only: Agent
        switch mode {
        case "claudeOnly": only = .claude
        case "cursorOnly": only = .cursor
        case "codexOnly": only = .codex
        default: return []
        }
        return Agent.allCases.filter { $0 != only }.map(\.rawValue)
    }

    private static func migratedFolders(_ defaults: UserDefaults) -> [String: Agent] {
        guard let path = defaults.string(forKey: Keys.legacyClaudeDirectory), !path.isEmpty else { return [:] }
        return [(path as NSString).expandingTildeInPath: .claude]
    }

    /// 1 日と 1 か月の上限を、対象を絞らないキャップとして引き継ぐ。
    private static func migratedCaps(_ defaults: UserDefaults) -> [UsageCap] {
        let warn = defaults.integer(forKey: Keys.legacyWarnPercent)
        let limits: [(String, UsageCap.Period)] = [(Keys.legacyDailyLimit, .day), (Keys.legacyMonthlyLimit, .month)]
        return limits.compactMap { key, period in
            let amount = defaults.double(forKey: key)
            guard amount > 0 else { return nil }
            return UsageCap(period: period, amount: amount, warnPercent: (50...99).contains(warn) ? warn : 80)
        }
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
