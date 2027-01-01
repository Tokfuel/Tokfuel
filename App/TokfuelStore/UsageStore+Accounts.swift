import Foundation
import TokfuelCore
import TokfuelSettings

extension UsageStore {
    /// この Mac で見つかったもの。数から外したものも、設定で戻せるように含める。
    public var detectedAccounts: [UsageAccount] { ordered(sources.map(\.account).filter { availableIDs.contains($0.id) }) }
    public var accounts: [UsageAccount] { ordered(includedSources.map(\.account)) }

    private func ordered(_ accounts: [UsageAccount]) -> [UsageAccount] {
        let ranks = Dictionary(settings.accountOrder.enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
        return accounts.enumerated().sorted {
            (ranks[$0.element.id] ?? .max, $0.offset) < (ranks[$1.element.id] ?? .max, $1.offset)
        }.map(\.element)
    }

    private static let idleDays = 30

    /// しばらく使っていないアカウント。昔の「残り 100%」が、今使っているものと同じ大きさで並ぶのを防ぐ。
    /// サインイン切れなどで取れていないものは、直せるように残す。
    public func isIdle(_ account: UsageAccount) -> Bool {
        guard hasLoaded, problem(of: account) == nil else { return false }
        let since = now().addingTimeInterval(-Double(Self.idleDays) * 86_400)
        return max(ledger.lastUse(of: account.id) ?? .distantPast,
                   limits(of: account)?.checkedAt ?? .distantPast) < since
    }

    /// カードで見せるもの。使っていなくても、見ている期間に利用があれば含める。
    public var activeAccounts: [UsageAccount] {
        accounts.filter { isSelected($0) && (!isIdle($0) || amount(of: $0).tokens > 0) }
    }

    /// 今の画面で数えているもの。
    public var countedAccounts: [UsageAccount] {
        activeAccounts.filter { countedFilter.accounts?.contains($0.id) ?? true }
    }

    public var idleAccounts: [UsageAccount] {
        let active = Set(activeAccounts)
        return accounts.filter { isSelected($0) && !active.contains($0) }
    }

    public var filterableAccounts: [UsageAccount] {
        accounts.filter { !isIdle($0) || amount(of: $0).tokens > 0 || (isFiltered && isSelected($0)) }
    }

    public func location(of account: UsageAccount) -> String? {
        sources.first { $0.account.id == account.id }?.location
    }

    public func limits(of account: UsageAccount) -> LimitStatus? { readings[account.id]?.limits }
    public func plan(of account: UsageAccount) -> String? { readings[account.id]?.plan }
    public func problem(of account: UsageAccount) -> SourceProblem? { readings[account.id]?.problem }

    /// 失敗している間も前回までの金額は出し続けるので、それがいつの数字かを添える。
    public func problemDescription(of account: UsageAccount) -> String? {
        guard let problem = problem(of: account) else { return nil }
        guard let date = readings[account.id]?.lastSuccess else { return "\(problem.message)。" }
        let format = Date.FormatStyle(locale: Locale(identifier: "ja_JP")).month().day().hour().minute()
        return "\(problem.message)。\(date.formatted(format)) までの分を表示しています。"
    }

    /// まだ一度も取れていないものを 0 と書くと「使っていない」に読める。
    public func isUnknown(_ account: UsageAccount) -> Bool {
        guard let reading = readings[account.id] else { return true }
        return reading.problem != nil && reading.lastSuccess == nil
    }
}
