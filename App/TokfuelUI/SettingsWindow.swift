import AppKit
import SwiftUI
import TokfuelCore
import TokfuelSettings
import TokfuelStore

/// Mac の設定ウインドウの慣習に合わせる: ツールバーのタブ、閉じるボタンだけ、Esc で閉じる、変更は即時反映。
@MainActor
public final class SettingsWindowController: NSWindowController {
    public enum Pane: String, CaseIterable {
        case general, budget, agents, privacy

        var title: String {
            switch self {
            case .general: return "一般"
            case .budget: return "予算"
            case .agents: return "エージェント"
            case .privacy: return "プライバシー"
            }
        }

        var symbol: String {
            switch self {
            case .general: return "gearshape"
            case .budget: return "fuelpump"
            case .agents: return "terminal"
            case .privacy: return "hand.raised"
            }
        }
    }

    private static let lastPaneKey = "settingsPane"
    private let tabs = SettingsTabViewController()

    public init(store: UsageStore, onDeleteHistory: @escaping () -> Void) {
        super.init(window: nil)
        tabs.tabStyle = .toolbar
        for pane in Pane.allCases {
            let controller = NSHostingController(
                rootView: SettingsPaneView(pane: pane, store: store, onDeleteHistory: onDeleteHistory))
            controller.sizingOptions = [.preferredContentSize]
            controller.title = pane.title
            let item = NSTabViewItem(viewController: controller)
            item.identifier = pane.rawValue
            item.label = pane.title
            item.image = NSImage(systemSymbolName: pane.symbol, accessibilityDescription: nil)
            tabs.addTabViewItem(item)
        }
        select(UserDefaults.standard.string(forKey: Self.lastPaneKey).flatMap(Pane.init) ?? .general)
        tabs.onSelect = { UserDefaults.standard.set($0, forKey: Self.lastPaneKey) }

        let window = SettingsWindow(contentViewController: tabs)
        window.styleMask = [.titled, .closable]
        window.toolbarStyle = .preference
        window.isReleasedWhenClosed = false
        window.center()
        self.window = window
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) は使わない") }

    public func show(_ pane: Pane? = nil) {
        if let pane { select(pane) }
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
    }

    private func select(_ pane: Pane) {
        tabs.selectedTabViewItemIndex = Pane.allCases.firstIndex(of: pane) ?? 0
    }
}

private final class SettingsWindow: NSWindow {
    override func cancelOperation(_ sender: Any?) { performClose(sender) }
}

private final class SettingsTabViewController: NSTabViewController {
    var onSelect: (String) -> Void = { _ in }

    override func tabView(_ tabView: NSTabView, didSelect tabViewItem: NSTabViewItem?) {
        super.tabView(tabView, didSelect: tabViewItem)
        view.window?.title = tabViewItem?.label ?? ""
        (tabViewItem?.identifier as? String).map(onSelect)
    }

    override func viewWillAppear() {
        super.viewWillAppear()
        view.window?.title = tabViewItems[selectedTabViewItemIndex].label
    }
}

struct SettingsPaneView: View {
    let pane: SettingsWindowController.Pane
    @ObservedObject var store: UsageStore
    @ObservedObject var settings: AppSettings
    let onDeleteHistory: () -> Void
    @State private var confirmsDeletion = false

    init(pane: SettingsWindowController.Pane, store: UsageStore, onDeleteHistory: @escaping () -> Void = {}) {
        self.pane = pane
        self.store = store
        settings = store.settings
        self.onDeleteHistory = onDeleteHistory
    }

    var body: some View {
        Form {
            switch pane {
            case .general: general
            case .budget: budget
            case .agents: agents
            case .privacy: privacy
            }
        }
        .formStyle(.columns)
        .padding(.horizontal, 40)
        .padding(.vertical, 20)
        .frame(width: 520)
        .fixedSize()
    }

    private func note(_ text: String) -> some View {
        Text(text)
            .font(.subheadline)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder
    private var general: some View {
        LabeledContent("起動:") {
            Toggle("ログイン時に開く", isOn: $settings.launchAtLogin)
        }
        Picker("アイコンの横に表示:", selection: $settings.menuBarValue) {
            ForEach(MenuBarValue.allCases) { Text($0.label).tag($0) }
        }
        .fixedSize()
        .padding(.top, 8)
        Picker("通貨:", selection: $settings.displayCurrency) {
            ForEach(DisplayCurrency.allCases) { Text($0.label).tag($0) }
        }
        .fixedSize()
        .padding(.top, 8)
        LabeledContent("") {
            note("米ドル以外は、1 日 1 回取得する為替レートで換算します。")
        }
    }

    @ViewBuilder
    private var budget: some View {
        limitField("1 日の上限:", value: $settings.dailyBudgetLimit)
        limitField("1 か月の上限:", value: $settings.budgetLimit)
        LabeledContent("") {
            note("上限を決めると、メニューバーの給油機が残りの予算を示します。0 にすると予算なしになります。")
        }
        Group {
            Picker("知らせる目安:", selection: $settings.budgetWarnPercent) {
                ForEach([70, 80, 90], id: \.self) { Text("上限の \($0)%").tag($0) }
            }
            .fixedSize()
            .padding(.top, 8)
            Picker("知らせ方:", selection: $settings.budgetAlertStyle) {
                ForEach(BudgetAlertStyle.allCases) { Text($0.label).tag($0) }
            }
            .fixedSize()
            LabeledContent("") {
                Toggle("通知の音を鳴らす", isOn: $settings.playsBudgetSound)
                    .disabled(!settings.budgetAlertStyle.usesNotification)
            }
            LabeledContent("") {
                note("目安に達したときと、上限を超えたときに 1 回ずつ知らせます。")
            }
        }
        .disabled(settings.budgetLimit <= 0 && settings.dailyBudgetLimit <= 0)
    }

    private func limitField(_ title: String, value: Binding<Double>) -> some View {
        LabeledContent(title) {
            HStack(spacing: 4) {
                Text(settings.limitCurrency.symbol)
                TextField(title, value: value, format: .number)
                    .labelsHidden()
                    .multilineTextAlignment(.trailing)
                    .frame(width: 80)
            }
        }
    }

    @ViewBuilder
    private var agents: some View {
        LabeledContent("コストに含める:") {
            VStack(alignment: .leading, spacing: 6) {
                ForEach(Agent.allCases) { agent in
                    Toggle(isOn: Binding(get: { settings.isIncluded(agent) },
                                         set: { settings.setIncluded($0, for: agent) })) {
                        Text(agent.displayName)
                            + Text(store.isDetected(agent) ? "" : "（未使用）").foregroundStyle(.secondary)
                    }
                }
            }
        }
        LabeledContent("") {
            note("外したエージェントのデータは読み込みません。Cursor は、Cursor のサインイン情報を使って使用状況を取得します。")
        }
        LabeledContent("Claude のフォルダ:") {
            HStack {
                Text((settings.claudeDirectory as NSString).abbreviatingWithTildeInPath)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Button("変更…") { chooseClaudeDirectory() }
            }
        }
        .padding(.top, 8)
    }

    @ViewBuilder
    private var privacy: some View {
        LabeledContent("Tokfuel の改善:") {
            VStack(alignment: .leading, spacing: 6) {
                Toggle("使用状況の統計を匿名で送信", isOn: $settings.analyticsConsent)
                note("送るのは、メニューを開いたことや設定を変えたことなどの操作だけです。プロンプト、コスト、ファイルの場所は送りません。クラッシュレポートは配布版で自動的に送信します。")
            }
        }
        LabeledContent("この Mac の記録:") {
            VStack(alignment: .leading, spacing: 6) {
                Toggle("Tokfuel の操作ログを残す", isOn: $settings.eventLogEnabled)
                Button("保存した使用履歴を削除…") { confirmsDeletion = true }
                note("Tokfuel は、エージェントが履歴を消したあとも集計できるよう、時刻、モデル、トークン数、作業フォルダの場所を保存します。会話の内容は保存しません。")
            }
        }
        .padding(.top, 8)
        .confirmationDialog("保存した使用履歴を削除しますか？", isPresented: $confirmsDeletion) {
            Button("削除", role: .destructive, action: onDeleteHistory)
            Button("キャンセル", role: .cancel) {}
        } message: {
            Text("エージェント側にまだ残っている履歴は、もう一度読み込まれます。すでに消えている履歴は元に戻せません。")
        }
    }

    private func chooseClaudeDirectory() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.showsHiddenFiles = true
        panel.directoryURL = settings.claudeDirectoryURL
        panel.prompt = "選択"
        if panel.runModal() == .OK, let url = panel.url { settings.claudeDirectory = url.path }
    }
}
