import SwiftUI
import TokfuelCore
import TokfuelSettings
import TokfuelStore

struct CapSettings: View {
    @ObservedObject var store: UsageStore
    @ObservedObject var settings: AppSettings
    @State private var editing: UsageCap?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            List {
                ForEach(store.capStatuses) { status in
                    HStack(spacing: 10) {
                        CapRow(status: status)
                        Button("編集…") { editing = status.cap }
                            .accessibilityLabel("\(status.title) を編集")
                        Button {
                            settings.caps.removeAll { $0.id == status.id }
                        } label: {
                            Image(systemName: "trash")
                                .frame(width: 26, height: 26)
                                .contentShape(.rect)
                        }
                        .buttonStyle(.borderless)
                        .help("\(status.title) を削除")
                        .accessibilityLabel("\(status.title) を削除")
                    }
                    .padding(.vertical, 4)
                }
            }
            .listStyle(.bordered(alternatesRowBackgrounds: false))
            .frame(height: 200)
            .overlay {
                if store.capStatuses.isEmpty {
                    Text("会社のアカウントだけ、Opus だけ、のように対象を絞って上限を決められます。")
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(40)
                }
            }
            Button("キャップを追加…") {
                editing = UsageCap(metric: store.tabs.contains(.cost) ? .cost : .tokens)
            }
            Form {
                Picker("知らせ方:", selection: $settings.budgetAlertStyle) {
                    ForEach(BudgetAlertStyle.allCases) { Text($0.label).tag($0) }
                }
                .fixedSize()
                LabeledContent("") {
                    Toggle("通知の音を鳴らす", isOn: $settings.playsBudgetSound)
                        .disabled(!settings.budgetAlertStyle.usesNotification)
                }
                LabeledContent("") {
                    SettingsNote("目安に達したときと、超えたときに 1 回ずつ知らせます。エージェントの利用は止めません。")
                }
            }
        }
        .sheet(item: $editing) { cap in
            CapEditor(store: store, cap: cap, isNew: !settings.caps.contains { $0.id == cap.id }) { saved in
                if let index = settings.caps.firstIndex(where: { $0.id == saved.id }) {
                    settings.caps[index] = saved
                } else {
                    settings.caps.append(saved)
                }
            }
        }
    }
}

struct CapEditor: View {
    @ObservedObject var store: UsageStore
    @State var cap: UsageCap
    let isNew: Bool
    let onSave: (UsageCap) -> Void
    @Environment(\.dismiss) private var dismiss

    private struct Choice: Identifiable {
        let id: String
        let title: String
        var isDisabled = false
        var isImplied = false
    }

    private var accounts: [Choice] {
        let known = store.detectedAccounts.map { Choice(
            id: $0.id, title: store.settings.name(of: $0),
            isDisabled: cap.metric == .cost && store.billing(of: $0) == .subscription) }
        // 今は見つからないアカウントやモデルも、対象から外せるように出しておく。
        return known + cap.accounts.subtracting(known.map(\.id)).sorted().map { Choice(id: $0, title: $0) }
    }

    private var models: [Choice] {
        let used = store.ledger.models
        let families = Set(used.compactMap(UsageCap.family)).sorted()
        let known = families + used
        let ids = known + cap.models.subtracting(known).sorted()
        return ids.map { id in
            let isImplied = !id.hasSuffix("*") && UsageCap.family(of: id).map(cap.models.contains) == true
            return Choice(id: id, title: UsageStore.modelTitle(id), isImplied: isImplied)
        }
    }

    var body: some View {
        VStack(spacing: 16) {
            Form {
                TextField("名前:", text: $cap.name, prompt: Text(store.title(of: unnamed)))
                Picker("期間:", selection: $cap.period) {
                    ForEach(UsageCap.Period.allCases) { Text($0.label).tag($0) }
                }
                .fixedSize()
                Picker("測るもの:", selection: $cap.metric) {
                    ForEach(UsageMetric.allCases) { Text($0.label).tag($0) }
                }
                .fixedSize()
                LabeledContent("上限:") {
                    HStack(spacing: 4) {
                        if cap.metric == .cost {
                            Text(store.settings.limitCurrency.symbol)
                                .accessibilityHidden(true)
                        }
                        TextField("上限", value: Binding(get: { cap.amount > 0 ? cap.amount : nil },
                                                       set: { cap.amount = $0 ?? 0 }),
                                  format: .number, prompt: Text(cap.metric == .cost ? "100" : "10,000,000"))
                            .labelsHidden()
                            .multilineTextAlignment(.trailing)
                            .frame(width: 120)
                            .accessibilityLabel(cap.metric == .cost
                                                ? "上限額（\(store.settings.limitCurrency.label)）"
                                                : "上限トークン数")
                        if cap.metric == .tokens {
                            Text("トークン")
                                .accessibilityHidden(true)
                        }
                    }
                }
                Picker("知らせる目安:", selection: $cap.warnPercent) {
                    ForEach(Set([50, 70, 80, 90, cap.warnPercent]).sorted(), id: \.self) { Text("上限の \($0)%").tag($0) }
                }
                .fixedSize()
            }
            HStack(alignment: .top, spacing: 14) {
                choices("アカウント", all: cap.metric == .cost ? "すべて（定額を除く）" : "すべてのアカウント",
                        accounts, selection: $cap.accounts)
                choices("モデル", all: "すべてのモデル", models, selection: $cap.models) { changed, isOn in
                    guard isOn, changed.hasSuffix("*") else { return }
                    // 系列全体を選んだら、同じ系列の個別指定は畳んで二重に残さない。
                    cap.models = cap.models.filter { $0 == changed || UsageCap.family(of: $0) != changed }
                }
            }
            Text("この期間に \(current)")
                .foregroundStyle(.secondary)
                .monospacedDigit()
                .frame(maxWidth: .infinity, alignment: .leading)
            HStack {
                Spacer()
                Button("キャンセル", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button(isNew ? "追加" : "保存") {
                    onSave(cap)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(cap.amount <= 0)
            }
        }
        .padding(20)
        .frame(width: 500)
        .onChange(of: cap.metric) { _, metric in
            if metric == .cost {
                let flat = Set(store.detectedAccounts.filter { store.billing(of: $0) == .subscription }.map(\.id))
                cap.accounts.subtract(flat)
            }
            if isNew { cap.amount = 0 }
        }
    }

    private var unnamed: UsageCap {
        var cap = cap
        cap.name = ""
        return cap
    }

    private var current: String {
        let used = store.amount(for: cap)
        return UsageText.amount(used, cap.metric) + (cap.metric == .tokens ? " トークン使っています。" : " 使っています。")
    }

    private func choices(_ title: String, all: String, _ items: [Choice],
                         selection: Binding<Set<String>>,
                         onToggle: @escaping (String, Bool) -> Void = { _, _ in }) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
            ScrollView {
                VStack(alignment: .leading, spacing: 5) {
                    Toggle(all, isOn: Binding(get: { selection.wrappedValue.isEmpty },
                                              set: { if $0 { selection.wrappedValue = [] } }))
                    Divider()
                    ForEach(items) { item in
                        Toggle(isOn: Binding(
                            get: { item.isImplied || selection.wrappedValue.contains(item.id) },
                            set: { isOn in
                                if isOn { selection.wrappedValue.insert(item.id) } else { selection.wrappedValue.remove(item.id) }
                                onToggle(item.id, isOn)
                            }
                        )) {
                            Text(item.title + (item.isDisabled ? "（定額）" : ""))
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }
                        .disabled(item.isImplied || (item.isDisabled && !selection.wrappedValue.contains(item.id)))
                        .accessibilityHint(item.isImplied ? "選択中の系列に含まれます" : "")
                    }
                }
                .padding(8)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(height: 156)
            .background(.background)
            .overlay { RoundedRectangle(cornerRadius: 5).strokeBorder(.separator) }
        }
    }
}
