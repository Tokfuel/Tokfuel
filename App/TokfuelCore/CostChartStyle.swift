import Foundation

public enum CostChartStyle: String, CaseIterable, Identifiable {
    case daily
    case cumulative

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .daily: return "日別"
        case .cumulative: return "累積"
        }
    }
}
