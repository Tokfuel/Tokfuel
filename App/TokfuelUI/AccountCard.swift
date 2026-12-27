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

struct AccountUsageRow: View {
    @ObservedObject var store: UsageStore
    let account: UsageAccount
    var stepIndex: Int?
    @State private var isHovered = false

    var body: some View {
        let amount = store.amount(of: account, at: stepIndex)
        let isUnknown = store.isUnknown(account)
        let total = store.total(at: stepIndex).value(store.metric)
        let isSoleSelected = store.filter.accounts == [account.id]
        let isInactiveAtStep = stepIndex != nil && !isUnknown && amount.value(store.metric) == 0
        let shareText = total > 0 ? UsageText.percent(amount.value(store.metric) / total) : "0%"
        let problem = stepIndex == nil ? store.problemDescription(of: account) : nil
        let titleLabel = [store.settings.name(of: account), store.plan(of: account)].compactMap { $0 }.joined(separator: "、")
        let valueLabel: String = {
            if isUnknown {
                return ["未取得", problem].compactMap { $0 }.joined(separator: "、")
            }
            var parts = [UsageText.amount(amount, store.metric), shareText]
            if store.metric != .tokens {
                parts.append("\(UsageText.amount(amount, .tokens)) トークン")
            }
            if let problem { parts.append(problem) }
            return parts.joined(separator: "、")
        }()
        Button { store.showOnly(account) } label: {
            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline) {
                    AccountTitle(store: store, account: account)
                    Spacer(minLength: 8)
                    Text(isUnknown ? "—" : UsageText.amount(amount, store.metric))
                        .font(.headline)
                }
                if !isUnknown {
                    HStack {
                        Text(shareText)
                            .padding(.leading, 23)
                        Spacer()
                        Text(store.metric == .tokens ? "" : UsageText.amount(amount, .tokens) + " トークン")
                    }
                    .font(.callout)
                    .foregroundStyle(.secondary)
                }
                if let problem { ProblemLabel(text: problem) }
            }
            .monospacedDigit()
            .opacity(isInactiveAtStep ? 0.5 : 1)
            .padding(.horizontal, 6)
            .padding(.vertical, 4)
            .background(isHovered ? Color.primary.opacity(0.06) : .clear, in: .rect(cornerRadius: 6))
            .padding(.horizontal, -6)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .help(isSoleSelected ? "押すと、すべてのアカウントに戻ります。" : "押すと、このアカウントだけを表示します。")
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(titleLabel)
        .accessibilityValue(valueLabel)
        .accessibilityHint(isSoleSelected ? "すべてのアカウント表示に戻します" : "このアカウントだけに絞り込みます")
        .accessibilityAddTraits(isSoleSelected ? [.isButton, .isSelected] : .isButton)
    }
}

struct LimitCard: View {
    @ObservedObject var store: UsageStore
    let account: UsageAccount

    private var isSubscription: Bool { store.billing(of: account) == .subscription }

    private var todayText: String? {
        guard !store.isUnknown(account) else { return nil }
        let today = store.today(of: account)
        if isSubscription {
            return today.tokens > 0 ? "今日 \(TokenUsage.format(today.tokens)) トークン" : "今日 利用なし"
        }
        if today.isCostUnknown { return "今日 —" }
        return today.cost > 0 || today.tokens > 0 ? "今日 \(Money.format(today.cost))" : "今日 利用なし"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                AccountTitle(store: store, account: account)
                    .accessibilityElement(children: .combine)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 8)
                if let todayText {
                    Button {
                        store.tab = isSubscription ? .tokens : .cost
                    } label: {
                        Text(todayText)
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                            .frame(minHeight: 24)
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .help(isSubscription ? "トークンの推移を見る" : "コストの推移を見る")
                    .accessibilityLabel("\(store.settings.name(of: account))、\(todayText)")
                    .accessibilityHint(isSubscription ? "トークンの画面を開きます" : "コストの画面を開きます")
                }
            }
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
        return VStack(alignment: .leading, spacing: 5) {
            ForEach(limits.windows) { window in
                LimitRow(window: window, showsRemaining: store.settings.showsRemaining, now: now)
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

struct LimitWarningRow: View {
    @ObservedObject var store: UsageStore
    let warning: UsageStore.LimitWarning

    var body: some View {
        let now = store.now()
        let showsRemaining = store.settings.showsRemaining
        let percent = showsRemaining ? warning.window.remaining(at: now) : warning.window.used(at: now)
        let reset: String = {
            guard let date = warning.window.resetsAt, date > now else { return "" }
            return "（\(UsageText.duration(date.timeIntervalSince(now)))後に回復）"
        }()
        let statusText = warning.level == .over ? "残りわずか" : "注意"
        let titleText = "\(store.settings.name(of: warning.account))・\(warning.window.label)"
        let valueText = "\(showsRemaining ? "残り" : "使用") \(Int(percent.rounded()))%\(reset)"
        Button { store.tab = .limits } label: {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(warning.level.color ?? .orange)
                    .imageScale(.small)
                    .accessibilityHidden(true)
                Text(titleText)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer(minLength: 8)
                Text(valueText)
                    .fontWeight(.semibold)
                    .monospacedDigit()
            }
            .font(.callout)
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(.quinary, in: .rect(cornerRadius: 8))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .help("押すと「上限」を開きます。")
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(statusText)、\(titleText)")
        .accessibilityValue(valueText)
        .accessibilityHint("上限の画面を開きます")
        .accessibilityAddTraits(.isButton)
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
