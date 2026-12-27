#if DEBUG
import AppKit
import SwiftUI
import TokfuelBudget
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
                try screen("usage-week")().write(to: URL(fileURLWithPath: path))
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

    private static func screen(_ name: String) throws -> () throws -> Data {
        guard let render = screens.first(where: { $0.name == name })?.render else {
            throw CocoaError(.fileNoSuchFile)
        }
        return render
    }

    public static let screens: [(name: String, render: () throws -> Data)] = [
        ("menu", { try menu(fixtureStore()) }),
        ("menu-signin", { try menu(fixtureStore(problem: .credentialsRejected)) }),
        ("usage-week", { try usage(fixtureStore()) }),
        ("usage-week-dark", { try usage(fixtureStore(), dark: true) }),
        ("usage-selected", {
            let store = fixtureStore()
            store.selection = store.rows.dropFirst().first?.id
            return try usage(store)
        }),
        ("usage-day", {
            let store = fixtureStore()
            store.show(.day)
            return try usage(store)
        }),
        ("usage-year", {
            let store = fixtureStore()
            store.show(.year)
            store.grouping = .model
            return try usage(store)
        }),
        ("usage-signin", { try usage(fixtureStore(problem: .credentialsRejected)) }),
        ("usage-empty", { try usage(fixtureStore(isEmpty: true)) }),
        ("settings-general", { try settingsPane(.general) }),
        ("settings-budget", { try settingsPane(.budget) }),
        ("settings-agents", { try settingsPane(.agents) }),
        ("settings-privacy", { try settingsPane(.privacy) }),
        ("budget-alert", { try capture(panel(BudgetAlertView(content: alertContent))) })
    ]

    // 撮影のたびに絵が変わらないよう、時刻も利用も固定する。
    static let now = Calendar.current.date(from: DateComponents(year: 2026, month: 7, day: 16, hour: 15, minute: 20))!

    static func entries() -> [UsageEntry] {
        let mix: [(project: String, agent: Agent, model: String, share: Double)] = [
            ("/Users/me/Developer/tokfuel", .claude, "claude-opus-5-6", 1.0),
            ("/Users/me/Developer/website", .claude, "claude-sonnet-5-6", 0.55),
            ("/Users/me/Developer/tokfuel", .codex, "gpt-5.6-sol", 0.4),
            ("/Users/me/Developer/api-server", .claude, "claude-opus-5-6", 0.3),
            ("/Users/me/Developer/dotfiles", .claude, "claude-haiku-5-5", 0.05)
        ]
        let hours = [9, 10, 11, 13, 14, 15, 16, 17, 20]
        let calendar = Calendar.current
        var entries: [UsageEntry] = []
        for daysAgo in 0..<190 {
            let day = calendar.date(byAdding: .day, value: -daysAgo, to: calendar.startOfDay(for: now))!
            let isWeekend = calendar.isDateInWeekend(day)
            for (index, hour) in hours.enumerated() {
                let time = calendar.date(byAdding: .hour, value: hour, to: day)!
                guard time < now else { continue }
                for (order, part) in mix.enumerated() {
                    let wave = 0.6 + 0.4 * sin(Double(daysAgo * 5 + index * 3 + order * 7))
                    let cost = (isWeekend ? 0.3 : 1.6) * part.share * wave
                    entries.append(UsageEntry(
                        timestamp: time, agent: part.agent, project: part.project, model: part.model,
                        tokens: TokenUsage(input: Int(cost * 9_000), cacheRead: Int(cost * 420_000),
                                           cacheWrite: Int(cost * 24_000), output: Int(cost * 7_000)),
                        reportedCost: cost))
                }
            }
        }
        return entries
    }

    private struct FixtureSource: UsageSource {
        let agent: Agent
        let reading: SourceReading
        let isAvailable = true
        let watchedPaths: [String] = []
        func load(isUserInitiated: Bool) async -> SourceReading { reading }
    }

    static func fixtureStore(problem: SourceProblem? = nil, isEmpty: Bool = false) -> UsageStore {
        let suite = "tokfuel-preview"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        defaults.set(false, forKey: UsageEventLog.enabledKey)
        let settings = AppSettings(defaults: defaults)
        settings.dailyBudgetLimit = 40
        settings.budgetLimit = 500
        let all = isEmpty ? [] : entries()
        var sources: [any UsageSource] = [Agent.claude, .codex].map { agent in
            FixtureSource(agent: agent, reading: SourceReading(entries: all.filter { $0.agent == agent }))
        }
        if let problem {
            sources.append(FixtureSource(agent: .cursor, reading: SourceReading(
                problem: problem, lastSuccess: now.addingTimeInterval(-86_400 * 2))))
        }
        let store = UsageStore(settings: settings, defaults: defaults, sources: sources, now: { now })
        store.refresh()
        while !store.hasLoaded { RunLoop.current.run(until: Date().addingTimeInterval(0.01)) }
        return store
    }

    static var alertContent: BudgetAlertContent {
        let (spend, limit) = (420.0, 500.0)
        return BudgetAlertContent(
            kind: .monthly, level: .warning, spend: spend, limit: limit,
            message: BudgetMonitor.message(kind: .monthly, level: .warning, spend: spend, limit: limit)!)
    }

    private static func usage(_ store: UsageStore, dark: Bool = false) throws -> Data {
        let window = UsageWindow.make(store: store)
        window.setFrameAutosaveName("")
        window.setContentSize(NSSize(width: 720, height: 640))
        return try capture(window, dark: dark)
    }

    private static func settingsPane(_ pane: SettingsWindowController.Pane) throws -> Data {
        let controller = SettingsWindowController(store: fixtureStore(), onDeleteHistory: {})
        controller.show(pane)
        return try capture(controller.window!)
    }

    private static func panel(_ view: some View) -> NSWindow {
        let window = NSWindow(contentViewController: NSHostingController(rootView: view))
        window.styleMask = [.titled, .closable]
        return window
    }

    /// メニューは開いている間しか存在しないので、追跡中に割り込んで撮り、自分で閉じる。
    private static func menu(_ store: UsageStore) throws -> Data {
        let owner = StatusMenu(store: store, updater: .shared, onOpenUsage: { _ in }, onOpenSettings: {})
        owner.menu.appearance = NSAppearance(named: .aqua)
        var result: Data?
        let timer = Timer(timeInterval: 0.6, repeats: false) { _ in
            MainActor.assumeIsolated {
                // 背景のガラスは別ウインドウで合成されるので、項目が載っているほうを選んで下地を塗る。
                let window = NSApp.windows.first {
                    $0.isVisible && $0.level == .popUpMenu && $0.className.contains("Menu")
                }
                result = window.flatMap { try? snapshot($0, background: .windowBackgroundColor) }
                owner.menu.cancelTrackingWithoutAnimation()
            }
        }
        RunLoop.current.add(timer, forMode: .eventTracking)
        owner.menu.popUp(positioning: nil, at: NSPoint(x: 200, y: 900), in: nil)
        guard let result else { throw CocoaError(.fileWriteUnknown) }
        return result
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

    private static func snapshot(_ window: NSWindow, background: NSColor? = nil) throws -> Data {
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
        if let background {
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
            window.effectiveAppearance.performAsCurrentDrawingAppearance {
                background.setFill()
                NSBezierPath(roundedRect: view.bounds, xRadius: 12, yRadius: 12).fill()
            }
            NSGraphicsContext.restoreGraphicsState()
        }
        view.cacheDisplay(in: view.bounds, to: rep)
        guard let png = rep.representation(using: .png, properties: [:]) else {
            throw CocoaError(.fileWriteUnknown)
        }
        return png
    }
}
#endif
