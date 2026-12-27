import Foundation
import TokfuelCore
import TokfuelSettings
import UserNotifications

@MainActor
public enum BudgetMonitor {

    /// 月が替わったら知らせ直すための目印（`2026-07`）。
    public static func monthlyPeriodKey(now: Date = Date()) -> String {
        String(LocalDay.string(from: now).prefix(7))
    }

    public enum Kind: String, Sendable {
        case monthly, daily
        public var scopeLabel: String { self == .daily ? "今日の" : "" }
        public var periodLabel: String { self == .daily ? "今日" : "今月" }
    }

    public struct Delivery: Equatable, Sendable {
        public var notification: Bool
        public var alertWindow: Bool
        public var isEmpty: Bool { !notification && !alertWindow }

        public init(notification: Bool, alertWindow: Bool) {
            self.notification = notification
            self.alertWindow = alertWindow
        }
    }

    public struct Message: Equatable, Sendable {
        public var title: String
        public var body: String

        public init(title: String, body: String) {
            self.title = title
            self.body = body
        }
    }

    public static func delivery(for style: BudgetAlertStyle,
                                notificationsAvailable: Bool = Self.notificationsAvailable) -> Delivery {
        Delivery(notification: style.usesNotification && notificationsAvailable,
                 alertWindow: style.usesAlertWindow)
    }

    nonisolated public static func percent(spend: Double, limit: Double) -> Int {
        guard limit > 0 else { return 0 }
        return Int(spend / limit * 100)
    }

    public static func message(kind: Kind, level: BudgetLevel, spend: Double, limit: Double) -> Message? {
        let spendStr = Money.format(spend)
        let limitStr = Money.format(limit)
        switch level {
        case .warning:
            return Message(title: "\(kind.scopeLabel)利用額が上限に近づいています",
                           body: "現在 \(spendStr) / 上限 \(limitStr)（\(percent(spend: spend, limit: limit))%）")
        case .over:
            return Message(title: "\(kind.scopeLabel)利用額が上限を超えました",
                           body: "現在 \(spendStr) / 上限 \(limitStr)")
        case .ok:
            return nil
        }
    }

    public static func dailyPeriodKey(now: Date = Date()) -> String {
        LocalDay.string(from: now)
    }

    public static func deliveryIfNeeded(kind: Kind = .monthly, level: BudgetLevel, periodKey: String,
                                        style: BudgetAlertStyle,
                                        notificationsAvailable: Bool = Self.notificationsAvailable,
                                        defaults: UserDefaults = .standard) -> Delivery? {
        let levelKey = kind == .monthly ? "budgetNotifiedLevel" : "budgetNotifiedLevel-daily"
        let periodStoreKey = kind == .monthly ? "budgetNotifiedPeriod" : "budgetNotifiedPeriod-daily"
        let storedPeriod = defaults.string(forKey: periodStoreKey)
        var storedLevel = BudgetLevel(rawValue: defaults.integer(forKey: levelKey)) ?? .ok
        if storedPeriod != periodKey {
            storedLevel = .ok
        }

        if level == .ok {
            defaults.set(BudgetLevel.ok.rawValue, forKey: levelKey)
            defaults.set(periodKey, forKey: periodStoreKey)
            return nil
        }
        guard level > storedLevel else { return nil }

        defaults.set(level.rawValue, forKey: levelKey)
        defaults.set(periodKey, forKey: periodStoreKey)
        return delivery(for: style, notificationsAvailable: notificationsAvailable)
    }

    @discardableResult
    public static func notifyIfNeeded(kind: Kind = .monthly, level: BudgetLevel,
                                      spend: Double, limit: Double, periodKey: String,
                                      style: BudgetAlertStyle, playsSound: Bool) -> BudgetAlertContent? {
        guard let delivery = deliveryIfNeeded(kind: kind, level: level,
                                              periodKey: periodKey, style: style),
              !delivery.isEmpty,
              let message = message(kind: kind, level: level, spend: spend, limit: limit)
        else { return nil }

        if delivery.notification {
            post(kind: kind, level: level, message: message, playsSound: playsSound)
        }
        if delivery.alertWindow {
            return BudgetAlertContent(kind: kind, level: level, spend: spend,
                                      limit: limit, message: message)
        }
        return nil
    }

    public static var notificationsAvailable: Bool {
        Bundle.main.bundleIdentifier != nil
            && Bundle.main.bundlePath.hasSuffix(".app")
            && !Bundle.main.bundlePath.contains("/AppTranslocation/")
    }

    public static func requestAuthorizationIfNeeded() {
        guard notificationsAvailable else { return }
        UNUserNotificationCenter.current()
            .requestAuthorization(options: [.alert, .sound]) { @Sendable _, _ in }
    }

    private static func post(kind: Kind, level: BudgetLevel, message: Message, playsSound: Bool) {
        guard notificationsAvailable else { return }
        let content = UNMutableNotificationContent()
        content.title = message.title
        content.body = message.body
        content.sound = playsSound ? .default : nil
        let request = UNNotificationRequest(identifier: "budget-\(kind.rawValue)-\(level.rawValue)",
                                            content: content, trigger: nil)
        let kindKey = "budget-\(kind.rawValue)"
        UNUserNotificationCenter.current().add(request) { @Sendable error in
            guard error == nil else { return }
            UsageEventLog.shared.log(.notificationShown, meta: ["kind": kindKey])
        }
    }
}
