import SwiftUI
import TokfuelCore
import TokfuelStore

struct BreakdownSection: View {
    @ObservedObject var store: UsageStore
    let stepIndex: Int?
    @State private var showsAll = false

    private static let rowLimit = 5

    var body: some View {
        let items = store.breakdownItems(at: stepIndex)
        let flat = store.activeAccounts
            .filter { store.billing(of: $0) == .subscription }.map(store.settings.name)
        VStack(alignment: .leading, spacing: 9) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                HStack(spacing: 12) {
                    ForEach(store.breakdownTabs) { tab in
                        let isSelected = store.currentBreakdown == tab
                        Button {
                            store.breakdownTab = tab
                            showsAll = false
                        } label: {
                            VStack(spacing: 3) {
                                Text(tab.label)
                                    .font(.caption.weight(isSelected ? .semibold : .regular))
                                    .foregroundStyle(isSelected ? .primary : .secondary)
                                Capsule()
                                    .fill(isSelected ? Color.primary : Color.clear)
                                    .frame(height: 1.5)
                            }
                            .fixedSize()
                            .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("\(tab.label)別の内訳")
                        .accessibilityAddTraits(isSelected ? .isSelected : [])
                    }
                }
                Spacer(minLength: 8)
                if store.currentTab == .cost, store.currentBreakdown == .accounts, !flat.isEmpty {
                    Button("定額 \(flat.count)件を除く") {
                        store.tab = .tokens
                    }
                    .buttonStyle(.plain)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .help("定額の \(flat.joined(separator: "、")) はコストに含みません。押すとトークンを表示します。")
                }
            }

            if items.isEmpty {
                Text("この期間の利用はありません")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 6)
            } else {
                CompositionBar(store: store, items: items)
                VStack(spacing: 5) {
                    ForEach(showsAll ? items : Array(items.prefix(Self.rowLimit))) { item in
                        BreakdownItemRow(store: store, item: item)
                    }
                }
                if items.count > Self.rowLimit {
                    Button(showsAll ? "上位のみ表示" : "ほか \(items.count - Self.rowLimit) 件を表示") {
                        showsAll.toggle()
                    }
                    .buttonStyle(.link)
                    .font(.caption)
                }
            }
        }
    }
}

private struct CompositionBar: View {
    @ObservedObject var store: UsageStore
    let items: [UsageStore.BreakdownItem]

    var body: some View {
        let active = items.filter { $0.share > 0 }
        GeometryReader { geometry in
            let gaps = CGFloat(max(active.count - 1, 0)) * 1.5
            let usable = max(geometry.size.width - gaps, 0)
            if active.isEmpty {
                Capsule().fill(Color.primary.opacity(0.06))
            } else {
                HStack(spacing: 1.5) {
                    ForEach(active) { item in
                        Rectangle()
                            .fill(store.seriesColor(for: item.colorKey))
                            .frame(width: max(usable * item.share, 2))
                    }
                }
                .clipShape(.capsule)
            }
        }
        .frame(height: 5)
        .accessibilityHidden(true)
    }
}

private struct BreakdownItemRow: View {
    @ObservedObject var store: UsageStore
    let item: UsageStore.BreakdownItem
    @State private var isHovered = false

    var body: some View {
        let valueText = item.isUnknown ? "—" : UsageText.amount(item.amount, store.metric)
        let shareText = item.isUnknown ? "" : UsageText.percent(item.share)
        let rowBody = VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .firstTextBaseline, spacing: 7) {
                Circle()
                    .fill(store.seriesColor(for: item.colorKey))
                    .frame(width: 7, height: 7)
                    .offset(y: -1)
                    .accessibilityHidden(true)
                Text(item.title)
                    .font(.subheadline)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .help(item.id)
                if let note = item.note, item.account == nil {
                    Text(note)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
                Text(valueText)
                    .font(.subheadline.weight(.medium))
                if !shareText.isEmpty {
                    Text(shareText)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .frame(width: 36, alignment: .trailing)
                }
            }
            .monospacedDigit()
            if let note = item.note, item.account != nil {
                ProblemLabel(text: note)
                    .padding(.leading, 14)
            }
        }

        if let account = item.account {
            let isSoleSelected = store.filter.accounts == [account.id]
            Button {
                store.showOnly(account)
            } label: {
                rowBody
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3)
                    .background(isHovered ? Color.primary.opacity(0.05) : .clear, in: .rect(cornerRadius: 5))
                    .padding(.horizontal, -6)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .onHover { isHovered = $0 }
            .help(isSoleSelected ? "押すとすべてに戻ります。" : "押すとこのアカウントだけに絞り込みます。")
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(item.title)
            .accessibilityValue([valueText, shareText, item.note].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: "、"))
            .accessibilityHint(isSoleSelected ? "すべてのアカウント表示に戻します" : "このアカウントだけに絞り込みます")
            .accessibilityAddTraits(isSoleSelected ? [.isButton, .isSelected] : .isButton)
        } else {
            rowBody
                .padding(.vertical, 2)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(item.title)
                .accessibilityValue([valueText, shareText, item.note].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: "、"))
        }
    }
}
