import AppKit
import SwiftUI
import TokfuelCore
import TokfuelSettings
import TokfuelStore

struct AccountSettings: View {
    @ObservedObject var store: UsageStore
    @ObservedObject var settings: AppSettings

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            List {
                ForEach(store.detectedAccounts) { AccountSettingsRow(store: store, settings: settings, account: $0) }
                    .onMove { source, destination in
                        var ids = store.detectedAccounts.map(\.id)
                        ids.move(fromOffsets: source, toOffset: destination)
                        settings.accountOrder = ids
                    }
            }
            .listStyle(.bordered(alternatesRowBackgrounds: false))
            .frame(height: 230)
            .overlay {
                if store.detectedAccounts.isEmpty {
                    Text("使用履歴が見つかりません").foregroundStyle(.secondary)
                }
            }
            SettingsNote("定額のアカウントは、コストに含めません。ドラッグで並べ替えられます。チェックを外したアカウントは読み込みません。30日以上使っていないものは、また使うまでメニューバーに出しません。~/.claude-work や ~/.codex-work のように分けたフォルダは、自動で別のアカウントになります。")
            ForEach(settings.extraFolders.keys.sorted(), id: \.self) { path in
                HStack {
                    Image(systemName: "folder").foregroundStyle(.secondary)
                    Text((path as NSString).abbreviatingWithTildeInPath)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Spacer()
                    Button("外す") { settings.removeFolder(path) }
                }
            }
            Menu("フォルダを追加") {
                Button("Claude Code のフォルダ…") { addFolder(.claude) }
                Button("Codex のフォルダ…") { addFolder(.codex) }
            }
            .fixedSize()
        }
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
    @State private var name = ""
    @FocusState private var isEditing: Bool

    var body: some View {
        HStack(spacing: 10) {
            Toggle("使用量に含める", isOn: Binding(get: { settings.isIncluded(account) },
                                                    set: { settings.setIncluded($0, for: account) }))
                .labelsHidden()
                .help("使用量に含める")
            ColorPicker("色", selection: Binding(get: { store.color(of: account) },
                                                 set: { settings.setColor(NSColor($0).hex, for: account) }),
                        supportsOpacity: false)
                .labelsHidden()
            VStack(alignment: .leading, spacing: 1) {
                TextField("名前", text: $name, prompt: Text(account.defaultName))
                    .textFieldStyle(.plain)
                    .focused($isEditing)
                    .onSubmit(commit)
                    .onChange(of: isEditing) { _, isEditing in if !isEditing { commit() } }
                Text(account.agent.displayName + (store.plan(of: account).map { "・\($0)" } ?? "")
                    + (store.isIdle(account) ? "・30日以上使っていません" : ""))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Picker("支払い", selection: Binding(get: { settings.accountBilling[account.id] },
                                               set: { settings.setBilling($0, for: account) })) {
                Text("自動（\(store.detectedBilling(of: account).label)）").tag(Billing?.none)
                ForEach(Billing.allCases) { Text($0.label).tag(Billing?.some($0)) }
            }
            .labelsHidden()
            .fixedSize()
            .help("定額のアカウントは、コストに含めません。")
            Toggle("メニューバー", isOn: Binding(get: { settings.isInMenuBar(account) },
                                                 set: { settings.setInMenuBar($0, for: account) }))
                .disabled(!settings.isIncluded(account))
        }
        .padding(.vertical, 3)
        .onAppear { name = settings.name(of: account) }
    }

    private func commit() {
        settings.setName(name, for: account)
        name = settings.name(of: account)
    }
}
