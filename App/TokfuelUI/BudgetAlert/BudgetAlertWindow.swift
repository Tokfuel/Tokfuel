import AppKit
import SwiftUI
import TokfuelBudget
import TokfuelCore
import TokfuelSettings
import TokfuelStore

@MainActor
public final class BudgetAlertWindow {
    public static let shared = BudgetAlertWindow()

    public final class Model: ObservableObject {
        @Published var status: CapStatus
        var onClose: () -> Void = {}
        var onOpenSettings: () -> Void = {}
        init(status: CapStatus) { self.status = status }
    }

    private var window: NSWindow?
    private var model: Model?

    public func show(_ status: CapStatus, onOpenSettings: @escaping () -> Void = {}) {
        let model = model ?? Model(status: status)
        model.status = status
        model.onClose = { [weak self] in self?.close() }
        model.onOpenSettings = { [weak self] in
            self?.close()
            onOpenSettings()
        }
        self.model = model

        let window = window ?? makeWindow(model: model)
        self.window = window
        window.makeKeyAndOrderFront(nil)
        window.orderFrontRegardless()
        // Dock アイコンを持たないアクセサリアプリなので、実効は通知音と前面化になる。
        NSApp.requestUserAttention(.criticalRequest)
        // 非アクティブなパネルはフォーカスを奪わないため、VoiceOver には通知で読み上げを求める。
        NSAccessibility.post(
            element: window,
            notification: .announcementRequested,
            userInfo: [
                .announcement: BudgetMonitor.headline(for: status),
                .priority: NSAccessibilityPriorityLevel.high.rawValue
            ]
        )

        UsageEventLog.shared.log(.alertShown, meta: ["kind": "cap"])
    }

    public func close() {
        window?.orderOut(nil)
    }

    private func makeWindow(model: Model) -> NSWindow {
        let hosting = NSHostingController(rootView: Host(model: model))
        let panel = DismissiblePanel(contentViewController: hosting)
        panel.styleMask = [.titled, .closable, .fullSizeContentView, .nonactivatingPanel]
        panel.title = "Tokfuel キャップのお知らせ"
        panel.titlebarAppearsTransparent = true
        panel.titleVisibility = .hidden
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.center()
        return panel
    }

    private struct Host: View {
        @ObservedObject var model: Model

        var body: some View {
            BudgetAlertView(status: model.status,
                            onClose: { model.onClose() },
                            onOpenSettings: { model.onOpenSettings() })
        }
    }
}

private final class DismissiblePanel: NSPanel {
    override func cancelOperation(_ sender: Any?) { orderOut(sender) }
}
