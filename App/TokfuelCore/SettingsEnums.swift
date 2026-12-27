import Foundation

public enum MenuBarValue: String, CaseIterable, Identifiable, Sendable {
    case none, today, month

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .none: return "なし"
        case .today: return "今日のコスト"
        case .month: return "今月のコスト"
        }
    }
}

public enum BudgetAlertStyle: String, CaseIterable, Identifiable, Sendable {
    case none, notification, alert, both

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .none: return "知らせない"
        case .notification: return "通知"
        case .alert: return "最前面のウインドウ"
        case .both: return "通知と最前面のウインドウ"
        }
    }

    public var usesNotification: Bool { self == .notification || self == .both }
    public var usesAlertWindow: Bool { self == .alert || self == .both }
}
