import AppKit
import SwiftUI
import TokfuelCore
import TokfuelStore

/// メニューバーの項目から画面を開く。ドラッグして切り離せば、作業中に出したままにできる。
@MainActor
public final class PanelController: NSObject, NSPopoverDelegate {
    private let store: UsageStore
    private let updater: UpdateChecker
    private let actions: PanelActions
    private let popover = NSPopover()
    private var window: NSWindow?

    public init(store: UsageStore, updater: UpdateChecker, actions: PanelActions) {
        self.store = store
        self.updater = updater
        self.actions = actions
        super.init()
        popover.behavior = .transient
        popover.animates = false
        popover.delegate = self
    }

    public func toggle(from button: NSStatusBarButton) {
        if popover.isShown { close() } else { show(from: button) }
    }

    public func show(from button: NSStatusBarButton?) {
        store.refresh()
        // メニューバーに空きが無いと項目ごと隠される。そのときは吹き出しの出どころが無いので、ウインドウで開く。
        guard let button, let host = button.window, host.occlusionState.contains(.visible), let screen = host.screen
        else { return showWindow() }
        popover.contentViewController = makeContent(maxHeight: min(screen.visibleFrame.height - 40, 860))
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        NSApp.activate(ignoringOtherApps: true)
        popover.contentViewController?.view.window?.makeKey()
        UsageEventLog.shared.log(.menuOpen)
    }

    public func close() {
        popover.close()
        window?.close()
    }

    public func popoverShouldDetach(_ popover: NSPopover) -> Bool { true }

    private func makeContent(maxHeight: CGFloat) -> NSViewController {
        let controller = NSHostingController(
            rootView: UsagePanel(store: store, updater: updater, actions: actions, maxHeight: maxHeight))
        controller.sizingOptions = [.preferredContentSize]
        return controller
    }

    private func showWindow() {
        if window == nil {
            let height = (NSScreen.main?.visibleFrame.height ?? 800) - 80
            let window = NSWindow(contentViewController: makeContent(maxHeight: min(height, 860)))
            window.styleMask = [.titled, .closable]
            window.title = "Tokfuel"
            window.isReleasedWhenClosed = false
            window.center()
            self.window = window
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
        UsageEventLog.shared.log(.windowOpen)
    }
}
