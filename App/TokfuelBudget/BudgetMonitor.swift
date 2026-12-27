import Foundation
import TokfuelCore
import TokfuelSettings
import TokfuelStore
import UserNotifications

@MainActor
public enum BudgetMonitor {
    public struct Delivery: Equatable, Sendable {
        public var notification: Bool
        public var alertWindow: Bool
        public var isEmpty: Bool { !notification && !alertWindow }

        public init(notification: Bool, alertWindow: Bool) {
            self.notification = notification
            self.alertWindow = alertWindow
        }
    }

    public static func delivery(for style: BudgetAlertStyle,
                                notificationsAvailable: Bool = Self.notificationsAvailable) -> Delivery {
        Delivery(notification: style.usesNotification && notificationsAvailable,
                 alertWindow: style.usesAlertWindow)
    }

    public static func headline(for status: CapStatus) -> String {
        status.level == .over
            ? "「\(status.title)」のキャップを超えました" : "「\(status.title)」がキャップに近づいています"
    }

    nonisolated static func percent(_ status: CapStatus) -> Int { Int(status.fraction * 100) }

    /// 知らせ済みの段階をキャップと期間ごとに覚え、同じ段階では繰り返さない。
    static func deliveryIfNeeded(for status: CapStatus, style: BudgetAlertStyle,
                                 notificationsAvailable: Bool = Self.notificationsAvailable,
                                 defaults: UserDefaults = .standard) -> Delivery? {
        let period = LocalDay.string(from: status.interval.start)
        var records = defaults.dictionary(forKey: recordKey) as? [String: String] ?? [:]
        let id = status.id.uuidString
        let known = records[id]?.split(separator: "|").map(String.init) ?? []
        let notified = known.first == period
            ? known.last.flatMap(Int.init).flatMap(BudgetLevel.init(rawValue:)) ?? .ok : .ok
        guard status.level == .ok || status.level > notified else { return nil }
        records[id] = "\(period)|\(status.level.rawValue)"
        defaults.set(records, forKey: recordKey)
        return status.level == .ok
            ? nil : delivery(for: style, notificationsAvailable: notificationsAvailable)
    }

    private static let recordKey = "notifiedCaps"

    /// 最前面のウインドウで知らせるべきときだけ true。
    public static func notifyIfNeeded(_ status: CapStatus, style: BudgetAlertStyle, playsSound: Bool) -> Bool {
        guard let delivery = deliveryIfNeeded(for: status, style: style) else { return false }
        if delivery.notification { post(status, playsSound: playsSound) }
        return delivery.alertWindow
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

    private static func post(_ status: CapStatus, playsSound: Bool) {
        guard notificationsAvailable else { return }
        let content = UNMutableNotificationContent()
        content.title = headline(for: status)
        content.body = "\(status.usedText) / \(status.limitText)（\(percent(status))%）"
        content.sound = playsSound ? .default : nil
        let request = UNNotificationRequest(identifier: "cap-\(status.id)-\(status.level.rawValue)",
                                            content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request) { @Sendable error in
            guard error == nil else { return }
            // キャップの名前には取引先名などが入りうるので、記録にも統計にも載せない。
            UsageEventLog.shared.log(.notificationShown, meta: ["kind": "cap"])
        }
    }
}
