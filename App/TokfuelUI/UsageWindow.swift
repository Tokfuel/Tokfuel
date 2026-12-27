import AppKit
import SwiftUI
import TokfuelStore

@MainActor
public enum UsageWindow {
    public static func make(store: UsageStore) -> NSWindow {
        let hosting = NSHostingController(rootView: UsageView(store: store))
        // SwiftUI の navigationTitle が届くまでの一瞬、「Untitled」と出るのを防ぐ。
        hosting.title = "使用状況"
        hosting.sceneBridgingOptions = [.toolbars, .title]
        let window = NSWindow(contentViewController: hosting)
        window.styleMask = [.titled, .closable, .miniaturizable, .resizable]
        window.toolbarStyle = .unified
        window.isReleasedWhenClosed = false
        window.setContentSize(NSSize(width: 720, height: 640))
        window.center()
        window.setFrameAutosaveName("Usage")
        return window
    }
}
