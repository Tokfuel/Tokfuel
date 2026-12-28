import AppKit
import SwiftUI
import TokfuelCore
import TokfuelSettings
import TokfuelStore
import TokfuelSync

/// Mac の設定ウインドウの慣習に合わせる: ツールバーのタブ、閉じるボタンだけ、Esc で閉じる、変更は即時反映。
@MainActor
public final class SettingsWindowController: NSWindowController {
    public enum Pane: String, CaseIterable {
        case general, accounts, caps, privacy

        var title: String {
            switch self {
            case .general: return "一般"
            case .accounts: return "アカウント"
            case .caps: return "キャップ"
            case .privacy: return "プライバシー"
            }
        }

        var symbol: String {
            switch self {
            case .general: return "gearshape"
            case .accounts: return "person.2"
            case .caps: return "gauge.with.dots.needle.67percent"
            case .privacy: return "hand.raised"
            }
        }
    }

    private static let lastPaneKey = "settingsPane"
    private let tabs = SettingsTabViewController()

    public init(store: UsageStore, iPhone: SnapshotPublisher?, onDeleteHistory: @escaping () -> Void) {
        super.init(window: nil)
        tabs.tabStyle = .toolbar
        for pane in Pane.allCases {
            let controller = NSHostingController(
                rootView: SettingsPaneView(pane: pane, store: store, iPhone: iPhone,
                                           onDeleteHistory: onDeleteHistory))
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
    let iPhone: SnapshotPublisher?
    let onDeleteHistory: () -> Void
    @State private var confirmsDeletion = false

    init(pane: SettingsWindowController.Pane, store: UsageStore, iPhone: SnapshotPublisher? = nil,
         onDeleteHistory: @escaping () -> Void = {}) {
        self.iPhone = iPhone
        self.pane = pane
        self.store = store
        settings = store.settings
        self.onDeleteHistory = onDeleteHistory
    }

    var body: some View {
        Group {
            switch pane {
            case .general: Form { general }
            case .accounts: AccountSettings(store: store, settings: settings)
            case .caps: CapSettings(store: store, settings: settings)
            case .privacy: Form { privacy }
            }
        }
        .formStyle(.columns)
        .padding(.horizontal, pane == .general || pane == .privacy ? 40 : 20)
        .padding(.vertical, 20)
        .frame(width: 580)
        .fixedSize()
    }

    @ViewBuilder
    private var general: some View {
        LabeledContent("起動:") {
            Toggle("ログイン時に開く", isOn: $settings.launchAtLogin)
        }
        Picker("メニューバーに出す値:", selection: $settings.menuBarValue) {
            ForEach(MenuBarValue.allCases) { Text($0.label).tag($0) }
        }
        .fixedSize()
        .padding(.top, 8)
        .accessibilityHint("アカウントごとに 1 つずつ並べます。上限の無いものは今日のコストかトークン、定額のものはコストの代わりに上限の残りを出します。")
        LabeledContent("") {
            SettingsNote("アカウントごとに 1 つずつ並べます。上限の無いものは今日のコストかトークン、定額のものはコストの代わりに上限の残りを出します。")
        }
        Picker("上限の見せ方:", selection: $settings.showsRemaining) {
            Text("残り").tag(true)
            Text("使った量").tag(false)
        }
        .pickerStyle(.radioGroup)
        .padding(.top, 8)
        LabeledContent("開いた画面に出すもの:") {
            VStack(alignment: .leading, spacing: 6) {
                ForEach(PanelSection.allCases) { section in
                    Toggle(section.label, isOn: Binding(get: { settings.isShown(section) },
                                                        set: { settings.setShown($0, for: section) }))
                }
            }
        }
        .padding(.top, 8)
        Picker("通貨:", selection: $settings.displayCurrency) {
            ForEach(DisplayCurrency.allCases) { Text($0.label).tag($0) }
        }
        .fixedSize()
        .padding(.top, 8)
        .accessibilityHint("米ドル以外は、1 日 1 回取得する為替レートで換算します。")
        LabeledContent("") {
            SettingsNote("米ドル以外は、1 日 1 回取得する為替レートで換算します。")
        }
    }

    @ViewBuilder
    private var privacy: some View {
        LabeledContent("Tokfuel の改善:") {
            VStack(alignment: .leading, spacing: 6) {
                Toggle("使用状況の統計を匿名で送信", isOn: $settings.analyticsConsent)
                SettingsNote("送るのは、メニューを開いたことや設定を変えたことなどの操作だけです。プロンプト、コスト、ファイルの場所、アカウントやキャップの名前は送りません。クラッシュレポートは配布版で自動的に送信します。")
            }
        }
        if let iPhone {
            IPhoneSettings(settings: settings, publisher: iPhone)
                .padding(.top, 8)
        }
        LabeledContent("この Mac の記録:") {
            VStack(alignment: .leading, spacing: 6) {
                Toggle("Tokfuel の操作ログを残す", isOn: $settings.eventLogEnabled)
                Button("保存した使用履歴を削除…") { confirmsDeletion = true }
                SettingsNote("Tokfuel は、エージェントが履歴を消したあとも集計できるよう、時刻、モデル、トークン数、作業フォルダの場所を保存します。会話の内容は保存しません。")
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
}

private struct IPhoneSettings: View {
    @ObservedObject var settings: AppSettings
    @ObservedObject var publisher: SnapshotPublisher

    var body: some View {
        LabeledContent("iPhone:") {
            VStack(alignment: .leading, spacing: 6) {
                Toggle("iPhone に残量を表示する", isOn: $settings.showsOnIPhone)
                SettingsNote("アカウント名、上限の残り、今日のコストとトークン数を、あなたの iCloud に保存します。プロンプトやファイルの場所は送りません。")
                if let problem = publisher.problem {
                    Label(problem, systemImage: "exclamationmark.triangle").font(.subheadline)
                }
            }
        }
    }
}

struct SettingsNote: View {
    let text: String

    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text)
            .font(.subheadline)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }
}
