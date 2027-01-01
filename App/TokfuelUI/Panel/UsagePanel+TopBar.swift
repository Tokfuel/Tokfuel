import AppKit
import SwiftUI
import TokfuelCore
import TokfuelStore

extension UsagePanel {
    var topBar: some View {
        HStack(spacing: 6) {
            if !store.hasLoaded || !store.accounts.isEmpty {
                Picker("表示する項目", selection: Binding(get: { store.currentTab }, set: { store.tab = $0 })) {
                    ForEach(store.tabs) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
                .accessibilityLabel("表示する項目")
            } else {
                Text("Tokfuel")
                    .font(.headline)
                    .accessibilityAddTraits(.isHeader)
            }
            Spacer(minLength: 6)
            if store.filterableAccounts.count >= 2 {
                accountScopeMenu
            }
            if store.isRefreshing {
                ProgressView()
                    .controlSize(.small)
                    .frame(width: 24, height: 24)
                    .accessibilityLabel("更新中")
            }
            settingsButton
            moreMenu
        }
        .background {
            // メニューを開かなくても ⌘R で即座に更新できるようにする。
            Button("") { store.refresh(isUserInitiated: true) }
                .keyboardShortcut("r", modifiers: .command)
                .opacity(0)
                .frame(width: 0, height: 0)
                .accessibilityHidden(true)
        }
    }

    private var accountScopeMenu: some View {
        let selected = store.accounts.filter { store.isFiltered && store.isSelected($0) }
        let labelText: String = {
            guard !selected.isEmpty else { return "すべて" }
            if selected.count == 1, let only = selected.first { return settings.name(of: only) }
            return "\(selected.count)件のアカウント"
        }()
        return HStack(spacing: 2) {
            Menu {
                Button {
                    store.selectedAccounts = []
                } label: {
                    if store.isFiltered {
                        Text("すべてのアカウント")
                    } else {
                        Label("すべてのアカウント", systemImage: "checkmark")
                    }
                }
                Divider()
                ForEach(store.filterableAccounts) { account in
                    let isChosen = store.isFiltered && store.isSelected(account)
                    Button {
                        if NSEvent.modifierFlags.intersection([.command, .shift]).isEmpty {
                            store.showOnly(account)
                        } else {
                            store.toggleSelection(of: account)
                        }
                    } label: {
                        if isChosen {
                            Label(settings.name(of: account), systemImage: "checkmark")
                        } else {
                            Text(settings.name(of: account))
                        }
                    }
                }
            } label: {
                HStack(spacing: 4) {
                    if selected.count == 1, let only = selected.first {
                        Circle()
                            .fill(store.color(of: only))
                            .frame(width: 6, height: 6)
                    }
                    Text(labelText)
                        .font(.caption.weight(store.isFiltered ? .semibold : .regular))
                        .foregroundStyle(store.isFiltered ? .primary : .secondary)
                        .lineLimit(1)
                        .frame(maxWidth: 112)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 8, weight: .bold))
                        .foregroundStyle(.tertiary)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .frame(minHeight: 24)
                .contentShape(.rect)
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("表示するアカウントを切り替えます。⌘キーを押しながら選ぶと複数表示できます。")
            .accessibilityLabel("表示するアカウント、現在: \(labelText)")

            if store.isFiltered {
                Button {
                    store.selectedAccounts = []
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .frame(width: 20, height: 24)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .help("絞り込みを解除")
                .accessibilityLabel("アカウントの絞り込みを解除")
            }
        }
        .background(
            store.isFiltered ? Color.primary.opacity(0.08) : Color.clear,
            in: .capsule
        )
    }

    private var settingsButton: some View {
        Button {
            actions.openSettings(nil)
        } label: {
            Image(systemName: "gearshape")
                .frame(width: 26, height: 26)
                .contentShape(.rect)
        }
        .buttonStyle(.borderless)
        .keyboardShortcut(",", modifiers: .command)
        .help("設定…（⌘,）")
        .accessibilityLabel("設定を開く")
    }

    private var moreMenu: some View {
        let exportable = store.ledger.total(in: store.interval, store.filter)
        return Menu {
            Button("今すぐ更新") { store.refresh(isUserInitiated: true) }
            Button("CSV として書き出す…", action: actions.exportCSV)
                .disabled(exportable.tokens == 0 && exportable.cost == 0)
            Divider()
            Button("フィードバックを送る…") { Feedback.open() }
            Button("Tokfuel について", action: actions.showAbout)
            if let date = store.lastRefresh {
                Divider()
                Text("\(date.formatted(date: .omitted, time: .shortened)) に更新")
            }
            Divider()
            Button("Tokfuel を終了") { NSApp.terminate(nil) }
        } label: {
            Image(systemName: "ellipsis.circle")
                .frame(width: 26, height: 26)
                .contentShape(.rect)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("その他の操作")
        .accessibilityLabel("その他の操作")
    }
}
