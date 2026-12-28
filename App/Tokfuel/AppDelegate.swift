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
import TokfuelSync
import TokfuelUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private let settings: AppSettings
    private let store: UsageStore
    private let updater = UpdateChecker.shared
    private var folders: [AccountFolder]
    private var statusItem: NSStatusItem!
    private var panel: PanelController!
    private var settingsWindow: SettingsWindowController?
    private var watcher: PathWatcher?
    private var timer: Timer?
    private var cancellables = Set<AnyCancellable>()

    /// 通信で取るソース（Cursor）と、時間が経つと変わる残りの表示のための間隔。履歴ファイルは変化を監視する。
    private static let refreshInterval: TimeInterval = 10 * 60

    /// iCloud の権限が無い署名（手元のビルド、DMG 版）では作らない。
    private let iPhone = CloudKitSnapshotCloud.isEntitled
        ? SnapshotPublisher(cloud: CloudKitSnapshotCloud()) : nil

    override init() {
        settings = .shared
        folders = Self.discoverFolders(settings)
        store = UsageStore(settings: settings, sources: Self.makeSources(folders))
        super.init()
        UsageEventLog.analyticsTracker = { event, meta in
            Task { @MainActor in AnalyticsService.shared.track(event, meta: meta) }
        }
        settings.onAnalyticsConsentChange = { AnalyticsService.shared.applyAnalyticsConsent($0) }
    }

    private static func discoverFolders(_ settings: AppSettings) -> [AccountFolder] {
        AccountFolder.discover(home: UserHome.url, extra: settings.extraFolders)
    }

    private static func makeSources(_ folders: [AccountFolder]) -> [any UsageSource] {
        let home = UserHome.url
        let storage = UsageHistoryStorage.directory
        return folders.map { $0.source(storage: storage) } + [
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
        // 手元のビルドは何も送らないので、送ると伝えると嘘になる。
        if !RemoteDiagnosticsPolicy.isDistributionBuild { settings.acknowledgeAnalyticsNotice() }

        panel = PanelController(store: store, updater: updater, actions: PanelActions(
            openSettings: { [weak self] in self?.open($0) },
            exportCSV: { [weak self] in self?.exportCSV(nil) },
            showAbout: { [weak self] in self?.showAbout(nil) }))
        panel.onVisibilityChange = { [weak self] _ in self?.watch() }
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.button?.target = self
        statusItem.button?.action = #selector(handleStatusItemClick)
        statusItem.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])

        observeChanges()
        updateStatusItem()
        watch()
        store.refresh()
        timer = Timer.scheduledTimer(withTimeInterval: Self.refreshInterval, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.refreshAll()
                // 常駐したまま日をまたぐので、起動時だけでなくここでもその日のレートを取る。
                if await ExchangeRateService.refreshIfNeeded() { self?.store.objectWillChange.send() }
            }
        }
        timer?.tolerance = 60
        // TestFlight 版は TestFlight が更新する。sandbox の中では自分を差し替えられない。
        if !AppSandbox.isActive { updater.startPeriodicChecks() }
        AnalyticsService.shared.start()

        // 起動直後は項目の位置が決まっておらず、吹き出しが画面の隅に出てしまう。
        if settings.isFirstLaunch {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in self?.showUsage(nil) }
        }
    }

    /// メニューバーのアイコンは、場所が足りないとシステムに隠される。アプリを開き直せば必ず画面が出るようにする。
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        showUsage(nil)
        return false
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    private func observeChanges() {
        // どの設定もメニューバーの見た目かキャップの判定に効くので、まとめて受ける。変更前に届くため一拍置く。
        store.objectWillChange.merge(with: settings.objectWillChange)
            .debounce(for: .milliseconds(50), scheduler: RunLoop.main)
            .sink { [weak self] in
                self?.updateStatusItem()
                self?.notifyCaps()
                self?.publishSnapshot()
            }
            .store(in: &cancellables)
        settings.$excludedAccounts.dropFirst()
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.watch()
                self?.store.refresh()
            }
            .store(in: &cancellables)
        settings.$extraFolders.dropFirst()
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
        settings.$caps.dropFirst()
            .receive(on: RunLoop.main)
            .sink { if !$0.isEmpty { BudgetMonitor.requestAuthorizationIfNeeded() } }
            .store(in: &cancellables)

        NotificationCenter.default.publisher(for: .NSCalendarDayChanged)
            .merge(with: NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didWakeNotification))
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.refreshAll() }
            .store(in: &cancellables)
    }

    private func watch() {
        // エージェントは使っている間ずっと履歴を書く。メニューバーだけなら 1 分遅れで足り、開くときは必ず読み直す。
        let latency: TimeInterval = panel.isVisible ? 5 : 60
        watcher = PathWatcher(paths: store.watchedPaths, latency: latency) { [weak self] in
            Task { @MainActor in self?.store.refresh() }
        }
    }

    /// 使っている間に増えた設定フォルダも、開き直さずに拾う。
    private func refreshAll() {
        if Self.discoverFolders(settings) == folders { store.refresh() } else { reloadSources() }
    }

    private func reloadSources() {
        folders = Self.discoverFolders(settings)
        store.replaceSources(Self.makeSources(folders))
        watch()
    }

    private func updateStatusItem() {
        guard let button = statusItem?.button else { return }
        button.image = MenuBarImage.make(store)
        button.toolTip = button.image?.accessibilityDescription
    }

    private func publishSnapshot() {
        guard let iPhone, store.hasLoaded else { return }
        let snapshot = store.snapshot(macID: iPhone.macID, macName: Host.current().localizedName ?? "Mac")
        let isEnabled = settings.showsOnIPhone
        Task { await iPhone.update(snapshot, isEnabled: isEnabled) }
    }

    private func notifyCaps() {
        guard store.hasLoaded else { return }
        for status in store.capStatuses where BudgetMonitor.notifyIfNeeded(
            status, style: settings.budgetAlertStyle, playsSound: settings.playsBudgetSound) {
            BudgetAlertWindow.shared.show(status) { [weak self] in self?.open(.caps) }
        }
    }

    func windowWillClose(_ notification: Notification) { NSApp.setActivationPolicy(.accessory) }

    private func open(_ pane: SettingsWindowController.Pane?) {
        panel.close()
        if settingsWindow == nil {
            settingsWindow = SettingsWindowController(store: store, iPhone: iPhone) { [weak self] in self?.deleteHistory() }
            settingsWindow?.window?.delegate = self
        }
        // 設定を開いている間だけ普通のアプリとして振る舞い、メニューバーとキーボード操作を使えるようにする。
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow?.show(pane)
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

    @objc private func handleStatusItemClick() {
        let event = NSApp.currentEvent
        let isContextClick = event?.type == .rightMouseUp
            || (event?.type == .leftMouseUp && event?.modifierFlags.contains(.control) == true)
        if isContextClick {
            showStatusItemMenu()
        } else {
            togglePanel()
        }
    }

    private func showStatusItemMenu() {
        panel.close()
        let menu = NSMenu()
        func item(_ title: String, _ action: Selector, key: String = "") -> NSMenuItem {
            let menuItem = NSMenuItem(title: title, action: action, keyEquivalent: key)
            menuItem.target = self
            return menuItem
        }
        menu.addItem(item("使用状況を開く", #selector(showUsage)))
        menu.addItem(item("今すぐ更新", #selector(reload), key: "r"))
        menu.addItem(item("CSV として書き出す…", #selector(exportCSV)))
        menu.addItem(.separator())
        menu.addItem(item("設定…", #selector(showSettings), key: ","))
        menu.addItem(item("フィードバックを送る…", #selector(sendFeedback)))
        menu.addItem(item("Tokfuel について", #selector(showAbout)))
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Tokfuel を終了", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))

        // 右クリックのときだけ一時的にメニューを差し込み、普段の左クリックはポップオーバーのままにする。
        statusItem.menu = menu
        statusItem.button?.performClick(nil)
        statusItem.menu = nil
    }

    @objc private func togglePanel() {
        statusItem.button.map { panel.toggle(from: $0) }
    }
}

extension AppDelegate: MainMenuActions, NSMenuItemValidation {
    @objc func showUsage(_ sender: Any?) { panel.show(from: statusItem.button) }
    @objc func showSettings(_ sender: Any?) { open(nil) }

    @objc func showAbout(_ sender: Any?) {
        NSApp.activate(ignoringOtherApps: true)
        NSApp.orderFrontStandardAboutPanel(options: [.credits: NSAttributedString(
            string: "為替レート: Frankfurter\nMIT License © Tokfuel",
            attributes: [.font: NSFont.systemFont(ofSize: NSFont.smallSystemFontSize),
                         .foregroundColor: NSColor.secondaryLabelColor])])
    }

    @objc func exportCSV(_ sender: Any?) { CSVExport.run(store: store) }
    @objc func reload(_ sender: Any?) { store.refresh(isUserInitiated: true) }

    @objc func sendFeedback(_ sender: Any?) { Feedback.open() }

    @objc func openHelp(_ sender: Any?) {
        URL(string: "https://tokfuel.github.io/Tokfuel/ja/docs/usage").map { _ = NSWorkspace.shared.open($0) }
    }

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        guard item.action == #selector(exportCSV) else { return true }
        let exportable = store.ledger.total(in: store.interval, store.filter)
        return exportable.tokens > 0 || exportable.cost > 0
    }
}
