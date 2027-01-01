import Foundation
import TokfuelCore
import TokfuelSettings

extension UsageStore {
    public struct MenuBarItem: Equatable {
        public let account: UsageAccount
        /// 同じエージェントのアカウントが並ぶときに見分ける頭文字。
        public var mark: String?
        public let text: String
        /// 残り（または使用済み）の割合。上限の無いものは nil。
        public let gauge: Double?
        public let level: BudgetLevel
    }

    public var menuBarItems: [MenuBarItem] {
        guard settings.menuBarValue != .none else { return [] }
        let shown = accounts.filter { settings.isInMenuBar($0) && !isIdle($0) }
        return shown.map { account in
            var item = menuBarItem(for: account)
            if shown.filter({ $0.agent == account.agent }).count > 1 { item.mark = mark(of: account) }
            return item
        }
    }

    /// 「Claude Enterprise」なら E。エージェント名は印で分かるので飛ばす。
    private func mark(of account: UsageAccount) -> String? {
        var name = settings.name(of: account)
        if name.hasPrefix(account.agent.shortName) { name = String(name.dropFirst(account.agent.shortName.count)) }
        return name.trimmingCharacters(in: .whitespaces).first.map { $0.uppercased() }
    }

    private func menuBarItem(for account: UsageAccount) -> MenuBarItem {
        let isFlat = billing(of: account) == .subscription
        // 定額にはかかった額が無いので、コストを選んでいても残りを出す。% と通貨記号で見分けられる。
        if settings.menuBarValue == .limit || (settings.menuBarValue == .cost && isFlat), let window = limits(of: account)?.tightest(at: now()) {
            let shown = settings.showsRemaining ? window.remaining(at: now()) : window.used(at: now())
            return MenuBarItem(account: account, text: "\(Int(shown.rounded()))%", gauge: shown / 100,
                               level: Self.level(of: window, at: now()))
        }
        let amount = today(of: account)
        let text = isUnknown(account) ? "—"
            : settings.menuBarValue == .tokens || isFlat ? TokenUsage.format(amount.tokens)
            : amount.isCostUnknown ? "—" : Money.format(amount.cost)
        return MenuBarItem(account: account, text: text, gauge: nil, level: .ok)
    }
}
