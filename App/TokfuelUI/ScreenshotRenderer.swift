#if DEBUG
import AppKit
import SwiftUI
import TokfuelCore
import TokfuelSettings
import TokfuelStore

/// README とプルリクエストのプレビューに載せる絵を、本物の UI から撮る。手描きの見本は作らない。
@MainActor
public enum ScreenshotRenderer {
    private static let flags = ["--screenshot", "--ui-preview"]

    public static var isRequested: Bool { flags.contains(where: CommandLine.arguments.contains) }

    public nonisolated static func output(for flag: String, in arguments: [String]) -> String? {
        guard let index = arguments.firstIndex(of: flag), index + 1 < arguments.count,
              !arguments[index + 1].hasPrefix("-") else { return nil }
        return arguments[index + 1]
    }

    public static func runAndExit(arguments: [String] = CommandLine.arguments) -> Never {
        do {
            NSApp.setActivationPolicy(.accessory)
            if let path = output(for: "--screenshot", in: arguments) {
                let store = fixtureStore()
                store.settings.setShown(false, for: .projects)
                try panel(store).write(to: URL(fileURLWithPath: path))
            } else if let path = output(for: "--ui-preview", in: arguments) {
                let directory = URL(fileURLWithPath: path)
                try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
                for (name, render) in screens {
                    try render().write(to: directory.appendingPathComponent("\(name).png"))
                    print("wrote \(name)")
                }
            } else {
                throw CocoaError(.fileNoSuchFile)
            }
            exit(0)
        } catch {
            FileHandle.standardError.write(Data("撮影に失敗しました: \(error)\n".utf8))
            exit(1)
        }
    }

    public static let screens: [(name: String, render: () throws -> Data)] = [
        ("menubar", { try capture(menuBar()) }),
        ("panel-cost", {
            let store = fixtureStore()
            store.tab = .cost
            return try panel(store)
        }),
        ("panel-cost-dark", {
            let store = fixtureStore()
            store.tab = .cost
            return try panel(store, dark: true)
        }),
        ("panel-tokens", {
            let store = fixtureStore()
            store.tab = .tokens
            store.range = .day
            store.breakdownTab = .tokenKinds
            return try panel(store)
        }),
        ("panel-cumulative", {
            let store = fixtureStore()
            store.tab = .cost
            store.range = .month
            store.chartMode = .cumulative
            store.breakdownTab = .models
            return try panel(store)
        }),
        ("panel-heatmap", {
            let store = fixtureStore()
            store.tab = .tokens
            store.range = .month
            store.chartMode = .heatmap
            store.breakdownTab = .projects
            return try panel(store)
        }),
        ("panel-limits", { try panel(fixtureStore()) }),
        ("panel-filtered", {
            let store = fixtureStore()
            store.tab = .cost
            store.selectedAccounts = [company.id]
            return try panel(store)
        }),
        ("panel-signin", {
            let store = fixtureStore(problem: .credentialsRejected)
            store.tab = .cost
            return try panel(store)
        }),
        ("panel-notice", { try panel(fixtureStore(showsNotice: true)) }),
        ("panel-empty", { try panel(fixtureStore(isEmpty: true)) }),
        ("settings-general", { try settingsPane(.general) }),
        ("settings-accounts", { try settingsPane(.accounts) }),
        ("settings-caps", { try settingsPane(.caps) }),
        ("settings-privacy", { try settingsPane(.privacy) }),
        ("cap-editor", {
            let store = fixtureStore()
            return try capture(window(CapEditor(store: store, cap: store.settings.caps[0], isNew: false) { _ in }))
        }),
        ("cap-alert", {
            let store = fixtureStore()
            store.settings.caps[0].amount = 160
            return try capture(window(BudgetAlertView(status: store.capStatuses[0])))
        })
    ]

    // 撮影のたびに絵が変わらないよう、時刻も利用も固定する。
    static let now = Calendar.current.date(from: DateComponents(year: 2026, month: 7, day: 16, hour: 15, minute: 20))!

    private static let personal = UsageAccount(agent: .claude)
    private static let company = UsageAccount(agent: .claude, suffix: "enterprise")

    private static func entries() -> [String: [UsageEntry]] {
        let mix: [(account: UsageAccount, project: String, model: String, share: Double)] = [
            (personal, "/Users/me/Developer/tokfuel", "claude-opus-5-6", 1.0),
            (personal, "/Users/me/Developer/website", "claude-sonnet-5-6", 0.55),
            (company, "/Users/me/Work/api-server", "claude-opus-5-6", 1.3),
            (company, "/Users/me/Work/mobile-app", "claude-haiku-5-5", 0.2),
            (UsageAccount(agent: .codex), "/Users/me/Developer/tokfuel", "gpt-5.6-sol", 0.7),
            (UsageAccount(agent: .cursor), "/Users/me/Work/mobile-app", "composer-3", 0.3)
        ]
        let hours = [9, 10, 11, 13, 14, 15, 16, 17, 20]
        let calendar = Calendar.current
        var entries: [String: [UsageEntry]] = [:]
        for daysAgo in 0..<92 {
            let day = calendar.date(byAdding: .day, value: -daysAgo, to: calendar.startOfDay(for: now))!
            let isWeekend = calendar.isDateInWeekend(day)
            for (index, hour) in hours.enumerated() {
                let time = calendar.date(byAdding: .hour, value: hour, to: day)!
                guard time < now else { continue }
                for (order, part) in mix.enumerated() {
                    let wave = 0.6 + 0.4 * sin(Double(daysAgo * 5 + index * 3 + order * 7))
                    let cost = (isWeekend ? 0.3 : 1.6) * part.share * wave
                    entries[part.account.id, default: []].append(UsageEntry(
                        timestamp: time, agent: part.account.agent, project: part.project, model: part.model,
                        tokens: TokenUsage(input: Int(cost * 9_000), cacheRead: Int(cost * 420_000),
                                           cacheWrite: Int(cost * 24_000), output: Int(cost * 7_000)),
                        reportedCost: cost))
                }
            }
        }
        return entries
    }

    private struct FixtureSource: UsageSource {
        let account: UsageAccount
        var reading = SourceReading()
        var location: String?
        let isAvailable = true
        let watchedPaths: [String] = []
        func load(isUserInitiated: Bool) async -> SourceReading { reading }
    }

    private static func limits(_ windows: [(label: String, used: Double, resetsIn: Double, days: Double)],
                               age: TimeInterval = 120) -> LimitStatus {
        LimitStatus(windows: windows.map {
            LimitStatus.Window(id: $0.label, label: $0.label, usedPercent: $0.used,
                               resetsAt: now.addingTimeInterval($0.resetsIn * 3_600), duration: $0.days * 86_400)
        }, checkedAt: now.addingTimeInterval(-age))
    }

    static func fixtureStore(problem: SourceProblem? = nil, isEmpty: Bool = false,
                             showsNotice: Bool = false) -> UsageStore {
        let suite = "tokfuel-preview"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        defaults.set(false, forKey: UsageEventLog.enabledKey)
        let settings = AppSettings(defaults: defaults)
        if !showsNotice { settings.acknowledgeAnalyticsNotice() }
        settings.caps = [
            UsageCap(name: "会社の Opus", accounts: [company.id], models: ["claude-opus*"], amount: 250),
            UsageCap(accounts: [personal.id], period: .day, metric: .tokens, amount: 7_000_000)
        ]
        let entries = isEmpty ? [:] : entries()
        var sources = isEmpty ? [] : [
            FixtureSource(account: personal, reading: SourceReading(
                entries: entries[personal.id] ?? [],
                limits: limits([("5時間", 53, 2.2, 5.0 / 24), ("週", 24, 80, 7)]), plan: "Max", billing: .subscription),
                location: "~/.claude"),
            FixtureSource(account: company, reading: SourceReading(
                entries: entries[company.id] ?? [], limits: limits([("利用額", 84, 370, 31)]), plan: "Enterprise", billing: .metered),
                location: "~/.claude-enterprise"),
            FixtureSource(account: UsageAccount(agent: .codex), reading: SourceReading(
                entries: entries["codex"] ?? [],
                limits: limits([("5時間", 12, 3.5, 5.0 / 24), ("週", 38, 60, 7)], age: 3 * 3_600), plan: "Plus", billing: .subscription),
                location: "~/.codex")
        ]
        if !isEmpty {
            sources.append(FixtureSource(account: UsageAccount(agent: .cursor), reading: SourceReading(
                entries: problem == nil ? entries["cursor"] ?? [] : [], problem: problem,
                lastSuccess: problem == nil ? now : nil,
                limits: problem == nil ? limits([("月", 41, 400, 31)]) : nil)))
            sources.append(FixtureSource(account: UsageAccount(agent: .opencode), reading: SourceReading(entries: [
                UsageEntry(timestamp: now.addingTimeInterval(-93 * 86_400), agent: .opencode, model: "gpt-5.6-sol",
                           reportedCost: 1)]), location: "~/.local/share/opencode"))
        }
        let store = UsageStore(settings: settings, defaults: defaults, sources: sources, now: { now })
        store.refresh()
        while !store.hasLoaded { RunLoop.current.run(until: Date().addingTimeInterval(0.01)) }
        return store
    }

    /// メニューバーに出す値の選び方ごとに、明暗の両方を並べる。
    private static func menuBar() -> NSWindow {
        let images = MenuBarValue.allCases.map { value -> (String, NSImage) in
            let store = fixtureStore()
            if value == .none { store.settings.caps = [] }
            store.settings.menuBarValue = value
            return (value.label, MenuBarImage.make(store))
        }
        return window(VStack(spacing: 0) {
            ForEach([ColorScheme.light, .dark], id: \.self) { scheme in
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(images, id: \.0) { label, image in
                        HStack {
                            Text(label).font(.caption).frame(width: 110, alignment: .leading)
                            MenuBarImageView(image: image, isDark: scheme == .dark)
                        }
                    }
                }
                .padding(14)
                .frame(width: 520, alignment: .leading)
                .background(scheme == .light ? Color(white: 0.93) : Color(white: 0.16))
                .environment(\.colorScheme, scheme)
            }
        })
    }

    /// 色を使う間の絵は、ウインドウではなくメニューバーの明暗に合わせて描かれる。その条件をここで作る。
    private struct MenuBarImageView: NSViewRepresentable {
        let image: NSImage
        let isDark: Bool

        func makeNSView(context: Context) -> NSImageView {
            let view = NSImageView(image: image)
            view.appearance = NSAppearance(named: isDark ? .darkAqua : .aqua)
            view.contentTintColor = .labelColor
            return view
        }

        func updateNSView(_ view: NSImageView, context: Context) {}
    }

    private static func panel(_ store: UsageStore, dark: Bool = false) throws -> Data {
        try capture(window(UsagePanel(store: store, updater: .shared, actions: PanelActions(),
                                      maxHeight: 1_400)), dark: dark)
    }

    private static func settingsPane(_ pane: SettingsWindowController.Pane) throws -> Data {
        let controller = SettingsWindowController(store: fixtureStore(), onDeleteHistory: {})
        controller.show(pane)
        return try capture(controller.window!)
    }

    private static func window(_ view: some View) -> NSWindow {
        let window = NSWindow(contentViewController: NSHostingController(rootView: view))
        window.styleMask = [.titled, .closable]
        window.title = ""
        return window
    }

    private static func capture(_ window: NSWindow, dark: Bool = false) throws -> Data {
        window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        window.setFrameOrigin(NSPoint(x: 100, y: 100))
        window.orderFrontRegardless()
        // SwiftUI とツールバーの更新はランループ越しに走るので、落ち着くまで回してから取り込む。
        RunLoop.current.run(until: Date().addingTimeInterval(1))
        defer { window.orderOut(nil) }
        return try snapshot(window)
    }

    private static func snapshot(_ window: NSWindow) throws -> Data {
        guard let view = window.contentView?.superview ?? window.contentView else {
            throw CocoaError(.fileWriteUnknown)
        }
        window.displayIfNeeded()
        let size = view.bounds.size
        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: Int(size.width * 2), pixelsHigh: Int(size.height * 2),
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else {
            throw CocoaError(.fileWriteUnknown)
        }
        rep.size = size
        view.cacheDisplay(in: view.bounds, to: rep)
        guard let png = rep.representation(using: .png, properties: [:]) else {
            throw CocoaError(.fileWriteUnknown)
        }
        return png
    }
}
#endif
