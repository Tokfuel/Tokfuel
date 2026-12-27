import AppKit
import Combine
import SwiftUI
import TokfuelAgents
import TokfuelAnalytics
import TokfuelBudget
import TokfuelCore
import TokfuelCursor
import TokfuelSettings
import TokfuelStore
import TokfuelUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private let settings: AppSettings
    private let store: UsageStore
    private let updater = UpdateChecker.shared
    private var statusItem: NSStatusItem!
    private var statusMenu: StatusMenu!
    private var usageWindow: NSWindow?
    private var settingsWindow: SettingsWindowController?
    private var watcher: PathWatcher?
    private var timer: Timer?
    private var cancellables = Set<AnyCancellable>()

    /// 通信で取るソース（Cursor）と「いつものこの時刻」の比較のためだけの間隔。履歴ファイルは変化を監視する。
    private static let refreshInterval: TimeInterval = 10 * 60

    override init() {
        settings = .shared
        store = UsageStore(settings: settings, sources: Self.makeSources(settings))
        super.init()
        UsageEventLog.analyticsTracker = { event, meta in
            Task { @MainActor in AnalyticsService.shared.track(event, meta: meta) }
        }
        settings.onAnalyticsConsentChange = { AnalyticsService.shared.applyAnalyticsConsent($0) }
    }

    private static func makeSources(_ settings: AppSettings) -> [any UsageSource] {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let storage = UsageHistoryStorage.directory
        return [
            TranscriptSource.claude(directory: settings.claudeDirectoryURL, storage: storage),
            TranscriptSource.codex(home: home, storage: storage),
            CursorSource(storage: storage),
            OpenCodeSource(home: home),
            TranscriptSource.copilot(home: home, storage: storage),
            TranscriptSource.grok(home: home, storage: storage),
            TranscriptSource.pi(home: home, storage: storage)
        ]
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        NSApp.mainMenu = MainMenu.make(target: self)
        settings.syncLoginItem()

        statusMenu = StatusMenu(
            store: store, updater: updater,
            onOpenUsage: { [weak self] in self?.showToday(project: $0) },
            onOpenSettings: { [weak self] in self?.showSettings(nil) })
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.button?.imagePosition = .imageLeading
        statusItem.menu = statusMenu.menu

        observeChanges()
        updateStatusItem()
        watch()
        store.refresh()
        timer = Timer.scheduledTimer(withTimeInterval: Self.refreshInterval, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.store.refresh()
                // 常駐したまま日をまたぐので、起動時だけでなくここでもその日のレートを取る。
                if await ExchangeRateService.refreshIfNeeded() { self?.store.objectWillChange.send() }
            }
        }
        timer?.tolerance = 60
        updater.startPeriodicChecks()
        AnalyticsService.shared.start()

        if settings.isFirstLaunch { showUsage(nil) }
        #if DEBUG
        if CommandLine.arguments.contains("--show-usage") { showUsage(nil) }
        #endif
    }

    /// メニューバーのアイコンは、場所が足りないとシステムに隠される。アプリを開き直せば必ず画面が出るようにする。
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        showUsage(nil)
        return false
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    private func observeChanges() {
        store.objectWillChange
            .receive(on: RunLoop.main)
            .sink { [weak self] in
                self?.updateStatusItem()
                self?.notifyBudget()
            }
            .store(in: &cancellables)
        settings.$excludedAgents.dropFirst()
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.watch()
                self?.store.refresh()
            }
            .store(in: &cancellables)
        settings.$claudeDirectory.dropFirst()
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.reloadSources() }
            .store(in: &cancellables)
        settings.$displayCurrency
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                Task { @MainActor in
                    await ExchangeRateService.refreshIfNeeded()
                    self?.settings.convertLimits()
                    self?.store.objectWillChange.send()
                }
            }
            .store(in: &cancellables)
        Publishers.Merge3(settings.$budgetLimit.dropFirst().map { _ in () },
                          settings.$dailyBudgetLimit.dropFirst().map { _ in () },
                          settings.$budgetWarnPercent.dropFirst().map { _ in () })
            .receive(on: RunLoop.main)
            .sink { [weak self] in
                guard let self else { return }
                if store.tightestBudget != nil { BudgetMonitor.requestAuthorizationIfNeeded() }
                store.objectWillChange.send()
            }
            .store(in: &cancellables)
        settings.$menuBarValue.dropFirst()
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.updateStatusItem() }
            .store(in: &cancellables)

        let center = NotificationCenter.default
        center.publisher(for: .NSCalendarDayChanged)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.store.followDayChange()
                self?.store.refresh()
            }
            .store(in: &cancellables)
        NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didWakeNotification)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.store.refresh() }
            .store(in: &cancellables)
    }

    private func watch() {
        watcher = PathWatcher(paths: store.watchedPaths) { [weak self] in
            Task { @MainActor in self?.store.refresh() }
        }
    }

    private func reloadSources() {
        store.replaceSources(Self.makeSources(settings))
        watch()
    }

    private func updateStatusItem() {
        guard let button = statusItem?.button else { return }
        button.image = MenuBarImage.statusItem(for: store.tightestBudget)
        let cost: Double?
        switch settings.menuBarValue {
        case .none: cost = nil
        case .today: cost = store.todayCost
        case .month: cost = store.monthCost
        }
        // 桁が変わらない限り幅を保ち、隣のアイコンを揺らさない。
        button.font = .monospacedDigitSystemFont(ofSize: 0, weight: .regular)
        button.title = cost.flatMap { store.isCostUnknown ? nil : Money.format($0) } ?? ""
        button.toolTip = button.image?.accessibilityDescription
    }

    private func notifyBudget() {
        guard store.hasLoaded else { return }
        let budgets: [(BudgetStatus?, BudgetMonitor.Kind, String)] = [
            (store.dailyBudget, .daily, BudgetMonitor.dailyPeriodKey()),
            (store.monthlyBudget, .monthly, BudgetMonitor.monthlyPeriodKey())
        ]
        for case let (budget?, kind, key) in budgets {
            if let content = BudgetMonitor.notifyIfNeeded(
                kind: kind, level: budget.level, spend: budget.spend, limit: budget.limit,
                periodKey: key, style: settings.budgetAlertStyle,
                playsSound: settings.playsBudgetSound) {
                BudgetAlertWindow.shared.show(content) { [weak self] in self?.open(.budget) }
            }
        }
    }

    private func present(_ window: NSWindow?) {
        // ウインドウがある間だけ普通のアプリとして振る舞い、メニューバーとキーボード操作を使えるようにする。
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) {
        let closing = notification.object as? NSWindow
        let remaining = [usageWindow, settingsWindow?.window].compactMap { $0 }
            .filter { $0 !== closing && ($0.isVisible || $0.isMiniaturized) }
        if remaining.isEmpty { NSApp.setActivationPolicy(.accessory) }
    }

    private func showToday(project: UsageLedger.Row.ID?) {
        if project != nil { store.showToday(project: project) }
        showUsage(nil)
    }

    private func open(_ pane: SettingsWindowController.Pane?) {
        if settingsWindow == nil {
            settingsWindow = SettingsWindowController(store: store) { [weak self] in self?.deleteHistory() }
            settingsWindow?.window?.delegate = self
        }
        settingsWindow?.show(pane)
        present(settingsWindow?.window)
        UsageEventLog.shared.log(.settingsOpen)
    }

    private func deleteHistory() {
        do {
            try UsageHistoryStorage.deleteAll()
            reloadSources()
        } catch {
            NSAlert(error: error).runModal()
        }
    }
}

extension AppDelegate: MainMenuActions, NSMenuItemValidation {
    @objc func showUsage(_ sender: Any?) {
        if usageWindow == nil {
            usageWindow = UsageWindow.make(store: store)
            usageWindow?.delegate = self
        }
        present(usageWindow)
        UsageEventLog.shared.log(.windowOpen)
    }

    @objc func showSettings(_ sender: Any?) { open(nil) }

    @objc func showAbout(_ sender: Any?) {
        NSApp.activate(ignoringOtherApps: true)
        NSApp.orderFrontStandardAboutPanel(options: [.credits: NSAttributedString(
            string: "為替レート: Frankfurter\nMIT License © Tokfuel",
            attributes: [.font: NSFont.systemFont(ofSize: NSFont.smallSystemFontSize),
                         .foregroundColor: NSColor.secondaryLabelColor])])
    }

    @objc func exportCSV(_ sender: Any?) { CSVExport.run(store: store, window: usageWindow) }
    @objc func reload(_ sender: Any?) { store.refresh(isUserInitiated: true) }
    @objc func goBack(_ sender: Any?) { store.go(by: -1) }
    @objc func goForward(_ sender: Any?) { store.go(by: 1) }
    @objc func goToCurrent(_ sender: Any?) { store.goToCurrent() }

    @objc func showUnit(_ sender: NSMenuItem) {
        guard UsagePeriod.Unit.allCases.indices.contains(sender.tag) else { return }
        store.show(UsagePeriod.Unit.allCases[sender.tag])
    }

    @objc func openHelp(_ sender: Any?) {
        URL(string: "https://tokfuel.github.io/Tokfuel/ja/docs/usage").map { _ = NSWorkspace.shared.open($0) }
    }

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        let isViewing = usageWindow?.isKeyWindow == true
        switch item.action {
        case #selector(exportCSV): return isViewing && !store.rows.isEmpty
        case #selector(goBack): return isViewing && store.canGoBack
        case #selector(goForward), #selector(goToCurrent): return isViewing && !store.isCurrentPeriod
        case #selector(showUnit):
            item.state = UsagePeriod.Unit.allCases.firstIndex(of: store.period.unit) == item.tag ? .on : .off
            return isViewing
        default: return true
        }
    }
}
