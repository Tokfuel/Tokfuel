import Foundation

/// メニューバーに、アカウントごとに 1 つずつ出す値。
public enum MenuBarValue: String, CaseIterable, Identifiable, Sendable {
    case limit, cost, tokens, none

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .limit: return "上限の残り"
        case .cost: return "今日のコスト（従量課金）"
        case .tokens: return "今日のトークン"
        case .none: return "アイコンだけ"
        }
    }
}

/// 開いた画面の切り替え。
public enum PanelTab: String, CaseIterable, Identifiable, Sendable {
    case limits, cost, tokens

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .cost: return "コスト"
        case .tokens: return "トークン"
        case .limits: return "上限"
        }
    }

    public var metric: UsageMetric { self == .tokens ? .tokens : .cost }
}

public enum UsageChartMode: String, CaseIterable, Identifiable, Sendable {
    case trend, cumulative, heatmap

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .trend: return "推移"
        case .cumulative: return "累積"
        case .heatmap: return "時間帯"
        }
    }
}

public enum UsageBreakdownTab: String, CaseIterable, Identifiable, Sendable {
    case accounts, models, projects, tokenKinds

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .accounts: return "アカウント"
        case .models: return "モデル"
        case .projects: return "プロジェクト"
        case .tokenKinds: return "内訳"
        }
    }
}

/// 開いた画面に出す部分。使わないものは外せる。
public enum PanelSection: String, CaseIterable, Identifiable, Sendable {
    case chart, models, projects, caps

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .chart: return "推移のグラフ"
        case .models: return "モデル別"
        case .projects: return "プロジェクト別"
        case .caps: return "キャップ"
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
