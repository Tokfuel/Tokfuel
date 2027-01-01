import Foundation
import TokfuelCore
import TokfuelSettings

extension UsageStore {
    /// 絞り込んでいる間は、ほかのアカウントだけを見張るキャップを出さない。
    public struct LimitWarning: Identifiable, Equatable {
        public let account: UsageAccount
        public let window: LimitStatus.Window
        public let level: BudgetLevel
        public var id: String { "\(account.id)|\(window.id)" }
    }

    public var limitWarnings: [LimitWarning] {
        let time = now()
        return activeAccounts.flatMap { account in
            (limits(of: account)?.windows ?? []).compactMap { window in
                let level = Self.level(of: window, at: time)
                return level == .ok ? nil : LimitWarning(account: account, window: window, level: level)
            }
        }
    }

    public var visibleCaps: [CapStatus] {
        guard let shown = filter.accounts else { return capStatuses }
        return capStatuses.filter { $0.cap.accounts.isEmpty || !$0.cap.accounts.isDisjoint(with: shown) }
    }

    public var capStatuses: [CapStatus] { settings.caps.filter { $0.amount > 0 }.map(status) }

    private func status(of cap: UsageCap) -> CapStatus {
        let interval = cap.period.interval(containing: now())
        let used = amount(for: cap)
        return CapStatus(cap: cap, title: title(of: cap), used: used.value(cap.metric),
                         limit: cap.metric == .cost ? settings.usd(cap.amount) : cap.amount,
                         hasUnpriced: cap.metric == .cost && used.hasUnpriced,
                         isUnmeasurable: filter(for: cap).accounts?.isEmpty ?? false, interval: interval)
    }

    private func filter(for cap: UsageCap) -> UsageFilter {
        guard cap.metric == .cost else { return cap.filter }
        return UsageFilter(accounts: cap.filter.accounts?.intersection(meteredIDs) ?? meteredIDs, models: cap.models)
    }

    public func amount(for cap: UsageCap) -> UsageLedger.Amount {
        ledger.total(in: cap.period.interval(containing: now()), filter(for: cap))
    }

    /// 名前を付けなくても、何を見張っているかが読めるようにする。
    public func title(of cap: UsageCap) -> String {
        guard cap.name.isEmpty else { return cap.name }
        let names = Dictionary(detectedAccounts.map { ($0.id, settings.name(of: $0)) }, uniquingKeysWith: { $1 })
        let accounts = cap.accounts.map { names[$0] ?? $0 }.sorted()
        let models = cap.models.map(Self.modelTitle).sorted()
        let targets = (accounts.isEmpty ? [] : [accounts.joined(separator: "、")])
            + (models.isEmpty ? [] : [models.joined(separator: "、")])
        return "\(targets.isEmpty ? "すべて" : targets.joined(separator: " / "))・\(cap.period.label)"
    }

    /// `claude-opus*` → `Opus 全般`。
    public nonisolated static func modelTitle(_ model: String) -> String {
        guard model.hasSuffix("*") else { return model }
        let name = model.dropLast().split(separator: "-").last.map(String.init) ?? model
        return "\(name.prefix(1).uppercased() + name.dropFirst()) 全般"
    }

    public nonisolated static func level(of window: LimitStatus.Window, at now: Date) -> BudgetLevel {
        let remaining = window.remaining(at: now)
        return remaining <= 5 ? .over : remaining <= 20 ? .warning : .ok
    }

    public var worstCapLevel: BudgetLevel { capStatuses.map(\.level).max() ?? .ok }
}
