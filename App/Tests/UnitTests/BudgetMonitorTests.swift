import Foundation
import Testing
@testable import TokfuelCore
@testable import TokfuelSettings
@testable import TokfuelCursor
@testable import TokfuelBudget
@testable import TokfuelAnalytics
@testable import TokfuelStore
@testable import TokfuelUI
@testable import Tokfuel

@MainActor
struct BudgetLevelTests {
    @Test func 上限未設定なら常にOK() {
        #expect(BudgetLevel(spend: 999, limit: 0, warnPercent: 80) == .ok)
    }

    @Test func しきい値未満はOK() {
        #expect(BudgetLevel(spend: 79.99, limit: 100, warnPercent: 80) == .ok)
    }

    @Test func しきい値ちょうどで警告() {
        #expect(BudgetLevel(spend: 80, limit: 100, warnPercent: 80) == .warning)
    }

    @Test func 上限ちょうどで超過() {
        #expect(BudgetLevel(spend: 100, limit: 100, warnPercent: 80) == .over)
    }

    @Test func レベルは順序比較できる() {
        #expect(BudgetLevel.ok < .warning)
        #expect(BudgetLevel.warning < .over)
    }
}

/// 使い捨ての UserDefaults スイート。重複抑止の状態は UserDefaults に載るので、
/// テストごとに独立したドメインを使い、実ユーザーの設定には触らない。
private func withScratchDefaults(_ body: (UserDefaults) throws -> Void) rethrows {
    let name = "tokfuel.tests.\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: name)!
    defer { defaults.removePersistentDomain(forName: name) }
    try body(defaults)
}

@MainActor
struct BudgetDeliveryTests {
    @Test func 知らせないなら何も出さない() {
        #expect(BudgetMonitor.delivery(for: .none, notificationsAvailable: true).isEmpty)
    }

    @Test func 通知を選ぶと通知だけ() {
        #expect(BudgetMonitor.delivery(for: .notification, notificationsAvailable: true)
                == BudgetMonitor.Delivery(notification: true, alertWindow: false))
    }

    @Test func アラートを選ぶとウィンドウだけ() {
        #expect(BudgetMonitor.delivery(for: .alert, notificationsAvailable: true)
                == BudgetMonitor.Delivery(notification: false, alertWindow: true))
    }

    @Test func 両方を選ぶと両方() {
        #expect(BudgetMonitor.delivery(for: .both, notificationsAvailable: true)
                == BudgetMonitor.Delivery(notification: true, alertWindow: true))
    }

    @Test func 通知が使えない環境では通知を落とす() {
        // 通知しか選んでいない人の挙動は黙って変えない（ウィンドウで代替しない）。
        #expect(BudgetMonitor.delivery(for: .notification, notificationsAvailable: false).isEmpty)
    }

    @Test func 通知が使えなくてもアラートは出す() {
        #expect(BudgetMonitor.delivery(for: .alert, notificationsAvailable: false)
                == BudgetMonitor.Delivery(notification: false, alertWindow: true))
        #expect(BudgetMonitor.delivery(for: .both, notificationsAvailable: false)
                == BudgetMonitor.Delivery(notification: false, alertWindow: true))
    }
}

private let monthStart = LocalDay.date(from: "2026-07-01")!

private func status(_ used: Double, of limit: Double = 100, id: UUID = UUID(), from start: Date = monthStart) -> CapStatus {
    CapStatus(cap: UsageCap(id: id, amount: limit), title: "会社の Opus", used: used, limit: limit,
              interval: DateInterval(start: start, duration: 86_400))
}

@MainActor
struct BudgetDeliveryIfNeededTests {
    private let id = UUID()

    private func isDelivered(_ used: Double, id: UUID? = nil, from start: Date = monthStart,
                             in defaults: UserDefaults) -> Bool {
        BudgetMonitor.deliveryIfNeeded(for: status(used, id: id ?? self.id, from: start), style: .both,
                                       notificationsAvailable: true, defaults: defaults) != nil
    }

    @Test func 段階が上がったときだけ知らせる() {
        withScratchDefaults { defaults in
            #expect([10, 80, 90, 100, 120].map { isDelivered($0, in: defaults) } == [false, true, false, true, false])
        }
    }

    @Test func 期間が替わると再び知らせる() {
        withScratchDefaults { defaults in
            #expect(isDelivered(100, in: defaults))
            #expect(isDelivered(80, from: LocalDay.date(from: "2026-08-01")!, in: defaults))
        }
    }

    @Test func 収まってから越え直すと再び知らせる() {
        withScratchDefaults { defaults in
            #expect([100, 10, 80].map { isDelivered($0, in: defaults) } == [true, false, true])
        }
    }

    @Test func キャップごとに別々に知らせる() {
        withScratchDefaults { defaults in
            #expect(isDelivered(100, in: defaults))
            #expect(isDelivered(100, id: UUID(), in: defaults))
        }
    }

    @Test func 出せる手段が無くても抑止状態は進める() {
        withScratchDefaults { defaults in
            let deliveries = (0..<2).map { _ in
                BudgetMonitor.deliveryIfNeeded(for: status(80, id: id), style: .notification,
                                               notificationsAvailable: false, defaults: defaults)
            }
            #expect(deliveries[0]?.isEmpty == true)
            #expect(deliveries[1] == nil)
        }
    }

    @Test func 文面でどのキャップかが分かる() {
        #expect(BudgetMonitor.headline(for: status(80)).contains("会社の Opus"))
        #expect(BudgetMonitor.headline(for: status(100)).contains("超えました"))
        #expect(BudgetMonitor.percent(status(83.9)) == 83)
        #expect(BudgetMonitor.percent(status(10, of: 0)) == 0)
    }
}
