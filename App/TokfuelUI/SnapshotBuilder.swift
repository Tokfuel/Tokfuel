import Foundation
import TokfuelCore
import TokfuelStore
import TokfuelSync

extension UsageStore {
    public func snapshot(macID: String, macName: String) -> MacSnapshot {
        let day = SnapshotReading.day(now(), calendar: .current)
        let shown = accounts.filter { !isIdle($0) }.map { account in
            let amount = today(of: account)
            let isUnknown = isUnknown(account)
            let billing = billing(of: account)
            return MacSnapshot.Account(
                id: account.id, name: settings.name(of: account), agent: account.agent,
                colorHex: colorHex(of: account.id), plan: plan(of: account), billing: billing,
                limits: limits(of: account),
                today: .init(day: day, tokens: isUnknown ? nil : amount.tokens,
                             costUSD: isUnknown || billing == .subscription || amount.isCostUnknown
                                 ? nil : amount.cost))
        }
        return MacSnapshot(macID: macID, macName: macName, writtenAt: now(), accounts: shown)
    }
}
