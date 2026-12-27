import SwiftUI
import TokfuelCore
import TokfuelStore

struct AccountCard: View {
    @ObservedObject var store: UsageStore
    let account: UsageAccount

    private var isFocused: Bool { store.focusedAccount == account.id }
    private var color: Color { store.color(of: account) }

    var body: some View {
        Button {
            store.focusedAccount = isFocused ? nil : account.id
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                header
                if let limits = store.limits(of: account) { meters(limits) }
                if let problem = store.problemDescription(of: account) {
                    Label(problem, systemImage: "exclamationmark.triangle")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.quinary, in: .rect(cornerRadius: 10))
            .overlay {
                RoundedRectangle(cornerRadius: 10)
                    .strokeBorder(isFocused ? color : .clear, lineWidth: 2)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isFocused ? .isSelected : [])
        .accessibilityHint(isFocused ? "絞り込みを解除します" : "下のグラフと内訳を、このアカウントだけにします")
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline, spacing: 7) {
            Image(systemName: account.agent.symbolName)
                .font(.callout.weight(.bold))
                .foregroundStyle(color)
                .frame(width: 16)
                .accessibilityHidden(true)
            Text(store.settings.name(of: account))
                .font(.headline)
                .lineLimit(1)
            if let plan = store.plan(of: account) {
                Text(plan)
                    .font(.caption.weight(.medium))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 1)
                    .background(.quaternary, in: .capsule)
            }
            Spacer(minLength: 8)
            amounts
        }
    }

    private var amounts: some View {
        let amount = store.amount(of: account)
        let isUnknown = store.isUnknown(account)
        return HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(isUnknown ? "" : "\(TokenUsage.format(amount.tokens)) トークン")
                .font(.callout)
                .foregroundStyle(.secondary)
            Text(isUnknown ? "—" : UsageText.amount(amount, .cost))
                .font(.headline)
                .help(amount.hasUnpriced ? "単価の分からないモデルの分は含まれていません。" : "")
        }
        .monospacedDigit()
        .lineLimit(1)
    }

    private func meters(_ limits: LimitStatus) -> some View {
        let now = store.now()
        let age = now.timeIntervalSince(limits.checkedAt)
        return VStack(alignment: .leading, spacing: 4) {
            ForEach(limits.windows) { window in
                LimitRow(window: window, showsRemaining: store.settings.showsRemaining, color: color, now: now)
            }
            // 残りはエージェントが動いている間しか更新されない。古い値を今の値のように見せない。
            if age > 30 * 60 {
                Text("上限は \(UsageText.age(age))前の値です。\(account.agent.shortName) を使うと更新されます。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }
}

struct IdleAccountRow: View {
    @ObservedObject var store: UsageStore
    let account: UsageAccount

    private var text: String {
        guard let date = store.ledger.lastUse(of: account.id) else { return "まだ使っていません" }
        return "\(UsageText.age(store.now().timeIntervalSince(date)))使っていません"
    }

    var body: some View {
        HStack(spacing: 7) {
            Image(systemName: account.agent.symbolName)
                .frame(width: 16)
                .accessibilityHidden(true)
            Text(store.settings.name(of: account))
            Spacer()
            Text(text)
        }
        .font(.callout)
        .foregroundStyle(.secondary)
        .padding(.horizontal, 12)
        .accessibilityElement(children: .combine)
    }
}

struct CapRow: View {
    let status: CapStatus

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline) {
                if let color = status.level.color {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(color)
                        .imageScale(.small)
                        .accessibilityLabel(status.level == .over ? "超過" : "注意")
                }
                Text(status.title)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer()
                Text("\(status.usedText) / \(status.limitText)")
                    .monospacedDigit()
                Text(UsageText.percent(status.fraction))
                    .fontWeight(.semibold)
                    .monospacedDigit()
                    .frame(minWidth: 40, alignment: .trailing)
            }
            .font(.callout)
            LimitMeter(fraction: status.fraction, color: status.level.color ?? .accentColor)
            if status.hasUnpriced {
                Text("単価の分からないモデルの分は含まれていません。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }
}
