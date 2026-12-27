import SwiftUI
import TokfuelCore
import TokfuelStore

private struct AccountTitle: View {
    @ObservedObject var store: UsageStore
    let account: UsageAccount

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 7) {
            Image(systemName: account.agent.symbolName)
                .font(.callout.weight(.bold))
                .foregroundStyle(store.color(of: account))
                .frame(width: 16)
                .accessibilityHidden(true)
            Text(store.settings.name(of: account))
                .font(.headline)
            if let plan = store.plan(of: account) {
                Text(plan)
                    .font(.caption.weight(.medium))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 1)
                    .background(.quaternary, in: .capsule)
            }
        }
        .lineLimit(1)
    }
}

private struct ProblemLabel: View {
    let text: String

    var body: some View {
        Label(text, systemImage: "exclamationmark.triangle")
            .font(.callout)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// コストとトークンの画面の 1 行。押すと、そのアカウントだけの表示に切り替わる。
struct AccountUsageRow: View {
    @ObservedObject var store: UsageStore
    let account: UsageAccount

    var body: some View {
        let amount = store.amount(of: account)
        let isUnknown = store.isUnknown(account)
        let total = store.total.value(store.metric)
        Button { store.showOnly(account) } label: {
            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline) {
                    AccountTitle(store: store, account: account)
                    Spacer(minLength: 8)
                    Text(isUnknown ? "—" : UsageText.amount(amount, store.metric))
                        .font(.headline)
                }
                HStack {
                    Text(total > 0 ? UsageText.percent(amount.value(store.metric) / total) : "")
                        .padding(.leading, 23)
                    Spacer()
                    Text(isUnknown || store.metric == .tokens ? "" : UsageText.amount(amount, .tokens) + " トークン")
                }
                .font(.callout)
                .foregroundStyle(.secondary)
                if let problem = store.problemDescription(of: account) { ProblemLabel(text: problem) }
            }
            .monospacedDigit()
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .help(store.isFiltered ? "押すと、すべてのアカウントに戻ります。" : "押すと、このアカウントだけを表示します。")
    }
}

struct LimitCard: View {
    @ObservedObject var store: UsageStore
    let account: UsageAccount

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            AccountTitle(store: store, account: account)
            if let limits = store.limits(of: account) {
                meters(limits)
            } else if store.problem(of: account) == nil {
                Text("上限の情報がありません。")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            if let problem = store.problemDescription(of: account) { ProblemLabel(text: problem) }
        }
        .panelCard()
    }

    private func meters(_ limits: LimitStatus) -> some View {
        let now = store.now()
        let age = now.timeIntervalSince(limits.checkedAt)
        return VStack(alignment: .leading, spacing: 4) {
            ForEach(limits.windows) { window in
                LimitRow(window: window, showsRemaining: store.settings.showsRemaining, color: store.color(of: account), now: now)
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
            if status.isUnmeasurable {
                Text("対象が定額のアカウントだけなので、コストでは測れません。トークンに変えてください。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if status.hasUnpriced {
                Text("単価の分からないモデルの分は含まれていません。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

extension View {
    func panelCard() -> some View {
        padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.quinary, in: .rect(cornerRadius: 10))
    }
}
