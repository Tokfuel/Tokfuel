import SwiftUI
import TokfuelCore
import TokfuelStore

private struct AccountTitle: View {
    @ObservedObject var store: UsageStore
    let account: UsageAccount
    var staleAge: TimeInterval?

    private var distinctPlan: String? {
        guard let plan = store.plan(of: account) else { return nil }
        let name = store.settings.name(of: account)
        // 「Claude Enterprise」の横に「Enterprise」と重ねて出さない。
        return name.localizedCaseInsensitiveContains(plan) ? nil : plan
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Image(systemName: account.agent.symbolName)
                .font(.caption.weight(.bold))
                .foregroundStyle(store.color(of: account))
                .frame(width: 14)
                .accessibilityHidden(true)
            Text(store.settings.name(of: account))
                .font(.subheadline.weight(.semibold))
            if let plan = distinctPlan {
                Text(plan)
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1)
                    .background(Color.primary.opacity(0.06), in: .capsule)
            }
            if let staleAge {
                Text("\(UsageText.age(staleAge))前")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .help("上限は \(UsageText.age(staleAge))前の値です。\(account.agent.shortName) を使うと更新されます。")
            }
        }
        .lineLimit(1)
    }
}

struct ProblemLabel: View {
    let text: String

    var body: some View {
        Label(text, systemImage: "exclamationmark.triangle")
            .font(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }
}

struct LimitAccountSection: View {
    @ObservedObject var store: UsageStore
    let account: UsageAccount

    private var isSubscription: Bool { store.billing(of: account) == .subscription }

    private var todayText: String? {
        guard !store.isUnknown(account) else { return nil }
        let today = store.today(of: account)
        if isSubscription {
            return today.tokens > 0 ? "今日 \(TokenUsage.format(today.tokens))" : nil
        }
        if today.isCostUnknown { return "今日 —" }
        return today.cost > 0 ? "今日 \(Money.format(today.cost))" : nil
    }

    private var staleAge: TimeInterval? {
        guard let checkedAt = store.limits(of: account)?.checkedAt else { return nil }
        let age = store.now().timeIntervalSince(checkedAt)
        return age > 30 * 60 ? age : nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                AccountTitle(store: store, account: account, staleAge: staleAge)
                    .accessibilityElement(children: .combine)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 8)
                if let todayText {
                    Button {
                        store.tab = isSubscription ? .tokens : .cost
                    } label: {
                        Text(todayText)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                            .frame(minHeight: 20)
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .help(isSubscription ? "トークンの推移を見る" : "コストの推移を見る")
                    .accessibilityLabel("\(store.settings.name(of: account))、\(todayText)")
                    .accessibilityHint(isSubscription ? "トークンの画面を開きます" : "コストの画面を開きます")
                }
            }
            if let limits = store.limits(of: account) {
                let now = store.now()
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(limits.windows) { window in
                        LimitRow(window: window, showsRemaining: store.settings.showsRemaining, now: now)
                    }
                }
            } else if store.problem(of: account) == nil {
                Text("上限情報なし")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
            if let problem = store.problemDescription(of: account) { ProblemLabel(text: problem) }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
    }
}

struct LimitWarningStrip: View {
    @ObservedObject var store: UsageStore
    let warning: UsageStore.LimitWarning

    var body: some View {
        let now = store.now()
        let showsRemaining = store.settings.showsRemaining
        let percent = showsRemaining ? warning.window.remaining(at: now) : warning.window.used(at: now)
        let statusText = warning.level == .over ? "残りわずか" : "注意"
        let titleText = "\(store.settings.name(of: warning.account))（\(warning.window.label)）"
        let valueText = "\(showsRemaining ? "残り" : "使用") \(Int(percent.rounded()))%"
        Button { store.tab = .limits } label: {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(warning.level.color ?? .orange)
                    .font(.caption)
                    .accessibilityHidden(true)
                Text(titleText)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer(minLength: 8)
                Text(valueText)
                    .fontWeight(.semibold)
                    .foregroundStyle(warning.level.color ?? .primary)
                    .monospacedDigit()
            }
            .font(.caption)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background((warning.level.color ?? .orange).opacity(0.08), in: .rect(cornerRadius: 7))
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
        guard let date = store.ledger.lastUse(of: account.id) else { return "未使用" }
        return "\(UsageText.age(store.now().timeIntervalSince(date)))未使用"
    }

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: account.agent.symbolName)
                .font(.caption2)
                .frame(width: 14)
                .accessibilityHidden(true)
            Text(store.settings.name(of: account))
            Spacer()
            Text(text)
        }
        .font(.caption)
        .foregroundStyle(.tertiary)
        .padding(.horizontal, 4)
        .accessibilityElement(children: .combine)
    }
}

struct CapRow: View {
    let status: CapStatus

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                if let color = status.level.color {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(color)
                        .font(.caption2)
                        .accessibilityLabel(status.level == .over ? "超過" : "注意")
                }
                Text(status.title)
                    .font(.subheadline)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer(minLength: 8)
                Text("\(status.usedText) / \(status.limitText)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                Text(UsageText.percent(status.fraction))
                    .font(.subheadline.weight(status.level == .ok ? .medium : .semibold))
                    .foregroundStyle(status.level.color ?? .primary)
                    .monospacedDigit()
                    .frame(minWidth: 38, alignment: .trailing)
            }
            LimitMeter(fraction: status.fraction, level: status.level)
            if status.isUnmeasurable {
                Text("対象が定額のみのためコストでは測れません。")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if status.hasUnpriced {
                Text("単価不明のモデルは含まれません。")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

extension View {
    func groupedSurface() -> some View {
        frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.primary.opacity(0.035), in: .rect(cornerRadius: 9))
            .overlay {
                RoundedRectangle(cornerRadius: 9)
                    .strokeBorder(Color.primary.opacity(0.07), lineWidth: 1)
            }
    }
}
