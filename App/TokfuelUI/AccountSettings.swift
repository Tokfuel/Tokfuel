import AppKit
import SwiftUI
import TokfuelCore
import TokfuelSettings
import TokfuelStore

struct AccountSettings: View {
    @ObservedObject var store: UsageStore
    @ObservedObject var settings: AppSettings

    var body: some View {
        let detected = store.detectedAccounts
        VStack(alignment: .leading, spacing: 12) {
            List {
                ForEach(Array(detected.enumerated()), id: \.element.id) { index, account in
                    AccountSettingsRow(
                        store: store,
                        settings: settings,
                        account: account,
                        canMoveUp: index > 0,
                        canMoveDown: index < detected.count - 1,
                        onMove: { offset in move(from: index, to: index + offset) }
                    )
                }
                .onMove { source, destination in
                    var ids = store.detectedAccounts.map(\.id)
                    ids.move(fromOffsets: source, toOffset: destination)
                    settings.accountOrder = ids
                }
            }
            .listStyle(.bordered(alternatesRowBackgrounds: false))
            .frame(height: 258)
            .overlay {
                if detected.isEmpty {
                    Text("使用履歴が見つかりません").foregroundStyle(.secondary)
                }
            }
            SettingsNote("名前は書き換えられ、ドラッグやコンテキストメニューで並べ替えられます。定額のアカウントはコストに含めません。チェックを外したアカウントは読み込みません。30日以上使っていないものは、また使うまでメニューバーに出しません。~/.claude-work や ~/.codex-work のように分けたフォルダは、自動で別のアカウントになります。")
            ForEach(settings.extraFolders.keys.sorted(), id: \.self) { path in
                let displayPath = (path as NSString).abbreviatingWithTildeInPath
                HStack {
                    Image(systemName: "folder")
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                    Text(displayPath)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Spacer()
                    Button("外す") { settings.removeFolder(path) }
                        .accessibilityLabel("\(displayPath) を外す")
                }
            }
            Menu("フォルダを追加") {
                Button("Claude Code のフォルダ…") { addFolder(.claude) }
                Button("Codex のフォルダ…") { addFolder(.codex) }
            }
            .fixedSize()
        }
    }

    private func move(from index: Int, to target: Int) {
        var ids = store.detectedAccounts.map(\.id)
        guard ids.indices.contains(index), ids.indices.contains(target) else { return }
        ids.swapAt(index, target)
        settings.accountOrder = ids
    }

    private func addFolder(_ agent: Agent) {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.showsHiddenFiles = true
        panel.directoryURL = FileManager.default.homeDirectoryForCurrentUser
        panel.message = agent == .claude
            ? "CLAUDE_CONFIG_DIR に指定しているフォルダを選んでください。"
            : "CODEX_HOME に指定しているフォルダを選んでください。"
        panel.prompt = "追加"
        if panel.runModal() == .OK, let url = panel.url { settings.addFolder(url.path, agent: agent) }
    }
}

private struct AccountSettingsRow: View {
    @ObservedObject var store: UsageStore
    @ObservedObject var settings: AppSettings
    let account: UsageAccount
    let canMoveUp: Bool
    let canMoveDown: Bool
    let onMove: (Int) -> Void
    @State private var name = ""
    @FocusState private var isEditing: Bool

    private var subtitle: String {
        var parts = [account.agent.shortName]
        if let plan = store.plan(of: account) { parts.append(plan) }
        // フォルダを分けられるエージェントだけ場所を添え、複数の設定フォルダを見分けられるようにする。
        if (account.agent == .claude || account.agent == .codex), let location = store.location(of: account) {
            parts.append(location)
        }
        if store.isIdle(account) { parts.append("30日以上使っていません") }
        return parts.joined(separator: "・")
    }

    var body: some View {
        let isIdle = store.isIdle(account)
        let labelName = settings.name(of: account)
        HStack(spacing: 9) {
            Image(systemName: "line.3.horizontal")
                .font(.caption)
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            Toggle("使用量に含める", isOn: Binding(get: { settings.isIncluded(account) },
                                                    set: { settings.setIncluded($0, for: account) }))
                .labelsHidden()
                .help("使用量に含める")
                .accessibilityLabel("\(labelName) を使用量に含める")
            ColorPicker("色", selection: Binding(get: { store.color(of: account) },
                                                 set: { settings.setColor(NSColor($0).hex, for: account) }),
                        supportsOpacity: false)
                .labelsHidden()
                .accessibilityLabel("\(labelName) の色")
            VStack(alignment: .leading, spacing: 2) {
                TextField("名前", text: $name, prompt: Text(account.defaultName))
                    .textFieldStyle(.roundedBorder)
                    .controlSize(.small)
                    .frame(width: 170)
                    .focused($isEditing)
                    .onSubmit(commit)
                    .onChange(of: isEditing) { _, isEditing in if !isEditing { commit() } }
                    .accessibilityLabel("\(labelName) の表示名")
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .help(subtitle)
            Picker("支払い", selection: Binding(get: { settings.accountBilling[account.id] },
                                               set: { settings.setBilling($0, for: account) })) {
                Text("自動（\(store.detectedBilling(of: account).label)）").tag(Billing?.none)
                ForEach(Billing.allCases) { Text($0.label).tag(Billing?.some($0)) }
            }
            .labelsHidden()
            .fixedSize()
            .help("定額のアカウントは、コストに含めません。")
            .accessibilityLabel("\(labelName) の支払い方式")
            Toggle("メニューバー", isOn: Binding(get: { settings.isInMenuBar(account) },
                                                 set: { settings.setInMenuBar($0, for: account) }))
                .disabled(!settings.isIncluded(account))
                .opacity(isIdle ? 0.65 : 1)
                .help(isIdle ? "30日以上使っていないため、次に使うまでメニューバーには表示されません。" : "メニューバーに表示する")
                .accessibilityLabel("\(labelName) をメニューバーに表示")
                .accessibilityHint(isIdle ? "30日以上使っていないため、次に使うまでメニューバーには表示されません" : "")
        }
        .padding(.vertical, 3)
        .onAppear { name = settings.name(of: account) }
        // ドラッグ操作ができない環境（キーボードや VoiceOver）でも並び順を変えられるようにする。
        .contextMenu {
            Button("上へ移動") { onMove(-1) }.disabled(!canMoveUp)
            Button("下へ移動") { onMove(1) }.disabled(!canMoveDown)
        }
        .accessibilityAction(named: "上へ移動") { if canMoveUp { onMove(-1) } }
        .accessibilityAction(named: "下へ移動") { if canMoveDown { onMove(1) } }
    }

    private func commit() {
        settings.setName(name, for: account)
        name = settings.name(of: account)
    }
}
