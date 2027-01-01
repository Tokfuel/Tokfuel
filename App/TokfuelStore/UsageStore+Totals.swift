import Foundation
import TokfuelCore
import TokfuelSettings

extension UsageStore {
    // 日付が変わると「今日」が動くので、値を覚えずそのつど今の時刻から求める。

    public var interval: DateInterval { range.interval(now: now()) }
    public var metric: UsageMetric { currentTab.metric }

    public func detectedBilling(of account: UsageAccount) -> Billing {
        readings[account.id]?.billing ?? (account.agent == .copilot ? .subscription : .metered)
    }

    public func billing(of account: UsageAccount) -> Billing {
        settings.accountBilling[account.id] ?? detectedBilling(of: account)
    }

    var meteredIDs: Set<String> { Set(accounts.filter { billing(of: $0) == .metered }.map(\.id)) }

    /// 定額だけの人や、定額のアカウントに絞った画面に、いつも空のコストは見せない。
    public var tabs: [PanelTab] {
        let hasCost = !hasLoaded || accounts.contains {
            isSelected($0) && billing(of: $0) == .metered && !isIdle($0)
        }
        return PanelTab.allCases.filter { $0 != .cost || hasCost }
    }

    public var currentTab: PanelTab { tabs.contains(tab) ? tab : .tokens }

    /// 選んだアカウントが 1 つも無くなったら、何も出ない画面にせず全部に戻す。
    public var isFiltered: Bool { filter.accounts != nil }
    public var filter: UsageFilter {
        let selected = selectedAccounts.intersection(accounts.map(\.id))
        return UsageFilter(accounts: selected.isEmpty ? nil : selected)
    }

    /// 今の画面で数えるもの。コストでは、定額のアカウントを外す。
    var countedFilter: UsageFilter {
        metric == .cost ? UsageFilter(accounts: filter.accounts?.intersection(meteredIDs) ?? meteredIDs) : filter
    }

    public func isSelected(_ account: UsageAccount) -> Bool { filter.accounts?.contains(account.id) ?? true }

    public func toggleSelection(of account: UsageAccount) {
        var selection = filter.accounts ?? []
        if selection.remove(account.id) == nil { selection.insert(account.id) }
        selectedAccounts = selection.count == accounts.count ? [] : selection
    }

    public func showOnly(_ account: UsageAccount) {
        selectedAccounts = filter.accounts == [account.id] ? [] : [account.id]
    }

    public var total: UsageLedger.Amount { ledger.total(in: interval, countedFilter) }

    public var todayTotal: UsageLedger.Amount {
        ledger.total(in: UsageCap.Period.day.interval(containing: now()), countedFilter)
    }

    public func stepInterval(at index: Int) -> DateInterval? {
        let steps = self.steps
        guard steps.indices.contains(index) else { return nil }
        let end = index + 1 < steps.count ? steps[index + 1] : interval.end
        return DateInterval(start: steps[index], end: max(end, steps[index]))
    }

    public func total(at stepIndex: Int?) -> UsageLedger.Amount {
        guard let stepIndex, let slice = stepInterval(at: stepIndex) else { return total }
        return ledger.total(in: slice, countedFilter)
    }

    public var hasUsage: Bool {
        let shown = total
        return shown.tokens > 0 || shown.cost > 0
    }

    public func amount(of account: UsageAccount) -> UsageLedger.Amount {
        ledger.total(in: interval, UsageFilter(accounts: [account.id]))
    }

    public func amount(of account: UsageAccount, at stepIndex: Int?) -> UsageLedger.Amount {
        guard let stepIndex, let slice = stepInterval(at: stepIndex) else { return amount(of: account) }
        return ledger.total(in: slice, UsageFilter(accounts: [account.id]))
    }

    public func today(of account: UsageAccount) -> UsageLedger.Amount {
        ledger.total(in: UsageCap.Period.day.interval(containing: now()), UsageFilter(accounts: [account.id]))
    }

    public func rows(by grouping: UsageLedger.Grouping) -> [UsageLedger.Row] {
        ledger.rows(in: interval, by: grouping, metric: metric, countedFilter)
    }

    public struct Series: Identifiable {
        public let account: UsageAccount
        public let values: [Double]
        public var id: String { account.id }
    }

    public var steps: [Date] { range.steps(now: now()) }

    public var series: [Series] {
        let values = ledger.series(steps: steps, end: interval.end, metric: metric, countedFilter)
        return accounts.compactMap { account in values[account.id].map { Series(account: account, values: $0) } }
    }
}
