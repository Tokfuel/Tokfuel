import AppKit
import SwiftUI
import TokfuelCore
import TokfuelSettings
import TokfuelStore

public struct PanelActions {
    public var openSettings: @MainActor (SettingsWindowController.Pane?) -> Void
    public var exportCSV: @MainActor () -> Void
    public var showAbout: @MainActor () -> Void

    public init(openSettings: @escaping @MainActor (SettingsWindowController.Pane?) -> Void = { _ in },
                exportCSV: @escaping @MainActor () -> Void = {}, showAbout: @escaping @MainActor () -> Void = {}) {
        self.openSettings = openSettings
        self.exportCSV = exportCSV
        self.showAbout = showAbout
    }
}

public struct UsagePanel: View {
    @ObservedObject var store: UsageStore
    @ObservedObject var settings: AppSettings
    @ObservedObject var updater: UpdateChecker
    let actions: PanelActions
    let maxHeight: CGFloat
    @State var hover: ChartHover?

    public init(store: UsageStore, updater: UpdateChecker, actions: PanelActions, maxHeight: CGFloat = 760) {
        self.store = store
        settings = store.settings
        self.updater = updater
        self.actions = actions
        self.maxHeight = maxHeight
    }

    var hoveredStep: Int? {
        if case .step(let index) = hover, store.steps.indices.contains(index) { return index }
        return nil
    }

    public var body: some View {
        VStack(spacing: 0) {
            topBar
                .padding(.horizontal, 14)
                .padding(.vertical, 9)
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if let update = updater.available { updateNotice(update) }
                    if settings.needsAnalyticsNotice, settings.analyticsConsent { analyticsNotice }
                    if !store.hasLoaded {
                        ProgressView("履歴を読み込んでいます…")
                            .frame(maxWidth: .infinity, minHeight: 180)
                    } else if store.accounts.isEmpty {
                        empty
                    } else {
                        content
                    }
                }
                .padding(14)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .frame(width: 420)
        .frame(maxHeight: maxHeight)
        .fixedSize(horizontal: false, vertical: true)
        .onChange(of: store.range) { hover = nil }
        .onChange(of: store.currentTab) { hover = nil }
        .onChange(of: store.chartMode) { hover = nil }
        .onChange(of: store.selectedAccounts) { hover = nil }
    }

    @ViewBuilder
    private var content: some View {
        if store.currentTab == .limits {
            limitsView
        } else {
            analyticsView
        }
    }

    private var empty: some View {
        VStack(spacing: 10) {
            Text("使用履歴が見つかりません")
                .font(.headline)
            Text("Claude Code や Codex、Cursor などを使うと、ここに残りの上限とコストが出ます。フォルダを変えている場合は、設定で追加してください。")
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            Button("アカウントの設定を開く") { actions.openSettings(.accounts) }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 36)
    }
}
