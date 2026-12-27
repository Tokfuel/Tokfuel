import Foundation
import TokfuelCore
import TokfuelSettings

/// 使用量画面が描く行の組み立て。Claude（retok のレポート）と二次ソースの差はここで吸収し、UI には出さない。
extension UsageStore {
    public struct ChartRow: Identifiable, Equatable {
        public let date: String
        public let provider: UsageProvider
        public let cost: Double
        public var id: String { "\(date)|\(provider.id)" }

        public init(date: String, provider: UsageProvider, cost: Double) {
            self.date = date
            self.provider = provider
            self.cost = cost
        }
    }

    public struct ProviderRow: Identifiable, Equatable {
        public let provider: UsageProvider
        public let cost: Double
        public let share: Double
        /// nil は「トークン数を持たないソース」。0 トークンとは別の情報。
        public let tokens: TokenUsage?
        public let isUnavailable: Bool
        public var id: String { provider.id }
    }

    public struct ModelRow: Identifiable, Equatable {
        public let provider: UsageProvider
        public let model: String
        /// nil は「単価が分からない」。
        public let cost: Double?
        public let share: Double
        public let tokens: TokenUsage?
        public var id: String { "\(provider.id)|\(model)" }
    }

    public struct DayRow: Identifiable, Equatable {
        public let date: String
        public let costs: [UsageProvider: Double]
        public var total: Double { costs.values.reduce(0, +) }
        public var id: String { date }
    }

    private func dailyCosts(of provider: UsageProvider, in report: RetokReport) -> [String: Double] {
        let from = Self.reportWindowStart(days: report.periodDays)
        let daily = provider == .claude
            ? report.daily.mapValues(\.cost) : driverDailyByID[provider.id] ?? [:]
        // 予算窓の集計が表示窓より前の日も書き足すので、窓の外はここで落とす。
        return daily.filter { $0.key >= from }
    }

    private var displayedProviders: [UsageProvider] {
        UsageProvider.allCases.filter(settings.isEnabled)
    }

    /// コストが 0 の行は積まない（棒グラフに幅 0 の区切りが入るのを避ける）。
    public func chartRows(for report: RetokReport) -> [ChartRow] {
        displayedProviders.flatMap { provider in
            dailyCosts(of: provider, in: report)
                .filter { $0.value > 0 }
                .map { ChartRow(date: $0.key, provider: provider, cost: $0.value) }
        }
        .sorted { $0.date < $1.date }
    }

    public func periodTotalCost(for report: RetokReport) -> Double {
        chartRows(for: report).reduce(0) { $0 + $1.cost }
    }

    public func modelRows(for report: RetokReport) -> [ModelRow] {
        let raw = displayedProviders.flatMap { provider -> [(UsageProvider, String, Double?, TokenUsage?)] in
            if provider == .claude {
                return report.perModel.map { (provider, $0.key, $0.value.cost, $0.value.tokens) }
            }
            let costs = driverModelByID[provider.id] ?? [:]
            let tokens = driverTokensByID[provider.id] ?? [:]
            return Set(costs.keys).union(tokens.keys).map { (provider, $0, costs[$0], tokens[$0]) }
        }
        .filter { ($0.2 ?? 0) > 0 || ($0.3?.total ?? 0) > 0 }
        let total = raw.reduce(0) { $0 + ($1.2 ?? 0) }
        return raw.map { provider, model, cost, tokens in
            ModelRow(provider: provider, model: model, cost: cost,
                     share: total > 0 ? (cost ?? 0) / total : 0, tokens: tokens)
        }
        .sorted { lhs, rhs in
            let (l, r) = (lhs.cost ?? 0, rhs.cost ?? 0)
            if l != r { return l > r }
            let (lt, rt) = (lhs.tokens?.total ?? 0, rhs.tokens?.total ?? 0)
            return lt == rt ? lhs.id < rhs.id : lt > rt
        }
    }

    public func providerRows(for report: RetokReport) -> [ProviderRow] {
        let total = periodTotalCost(for: report)
        let tokens = Dictionary(grouping: modelRows(for: report), by: \.provider)
            .mapValues { $0.compactMap(\.tokens) }
        return displayedProviders.compactMap { provider in
            let cost = dailyCosts(of: provider, in: report).values.reduce(0, +)
            let known = tokens[provider] ?? []
            let unavailable = isDegraded(provider.id)
            guard cost > 0 || !known.isEmpty || unavailable else { return nil }
            return ProviderRow(
                provider: provider, cost: cost, share: total > 0 ? cost / total : 0,
                tokens: known.isEmpty ? nil : known.reduce(TokenUsage(), +),
                isUnavailable: unavailable)
        }
        .sorted { $0.cost > $1.cost }
    }

    public func tokenTotals(for report: RetokReport) -> TokenUsage {
        modelRows(for: report).compactMap(\.tokens).reduce(TokenUsage(), +)
    }

    public func dayRows(for report: RetokReport) -> [DayRow] {
        Dictionary(grouping: chartRows(for: report), by: \.date)
            .map { date, rows in
                DayRow(date: date, costs: Dictionary(uniqueKeysWithValues: rows.map { ($0.provider, $0.cost) }))
            }
            .sorted { $0.date > $1.date }
    }

    public struct CumulativePoint: Identifiable {
        public let date: String
        public let total: Double
        public var id: String { date }
    }

    /// 表示窓の全日付（古い順）。コストの無い日を落とすと日付が詰まって傾き＝ペースが歪むので、全日を点にする。
    public nonisolated static func windowDates(days: Int, endingOn end: Date = Date()) -> [String] {
        let cal = Calendar.current
        return (0..<days).reversed().compactMap { offset in
            cal.date(byAdding: .day, value: -offset, to: end).map(dateString)
        }
    }

    public nonisolated static func cumulativeRows(from rows: [ChartRow],
                                                  over dates: [String]) -> [CumulativePoint] {
        var byDate: [String: Double] = [:]
        for row in rows { byDate[row.date, default: 0] += row.cost }
        var running = 0.0
        return dates.map { date in
            running += byDate[date] ?? 0
            return CumulativePoint(date: date, total: running)
        }
    }

    public nonisolated static func monthEndProjection(
        spend: Double, now: Date = Date(), calendar: Calendar = .current
    ) -> Double? {
        guard spend > 0,
              let daysInMonth = calendar.range(of: .day, in: .month, for: now)?.count
        else { return nil }
        return spend / Double(calendar.component(.day, from: now)) * Double(daysInMonth)
    }

    public enum BudgetChartAnnotation {
        /// 予算窓と表示窓が一致している — 上限の参照線が引ける。
        case referenceLine(limit: Double)
        /// 暦月予算 — 窓はローリング表示と一致しないが、月末着地の予測なら窓に依存しない。
        case monthEndProjection(amount: Double)
    }

    public var cumulativeBudgetAnnotation: BudgetChartAnnotation? {
        guard settings.budgetLimit > 0 else { return nil }
        switch settings.budgetPeriod {
        case .rolling30:
            // チャート側にローリング 30 日窓は無いので、上限の参照線は出さない。
            return nil
        case .calendarMonth:
            if reportPeriod == .thisMonth {
                return .referenceLine(limit: settings.budgetLimitUSD)
            }
            return Self.monthEndProjection(spend: budgetSpend)
                .map { .monthEndProjection(amount: $0) }
        }
    }

    public struct TopSessionRow: Identifiable {
        public let id: String
        public let provider: UsageProvider
        public let title: String
        public let cost: Double
        public let isEstimated: Bool
    }

    public static let topSessionLimit = 10

    public func topSessionRows(for report: RetokReport, limit: Int = topSessionLimit) -> [TopSessionRow] {
        let rows = displayedProviders.flatMap { provider -> [TopSessionRow] in
            if provider == .claude {
                return report.topSessions.map {
                    TopSessionRow(id: "\(provider.id)|\($0.session)", provider: provider,
                                  title: $0.project, cost: $0.cost, isEstimated: false)
                }
            }
            return (driverSessionsByID[provider.id] ?? []).map {
                TopSessionRow(id: "\(provider.id)|\($0.id)", provider: provider,
                              title: $0.title, cost: $0.cost, isEstimated: true)
            }
        }
        .filter { $0.cost > 0 }
        .sorted { $0.cost == $1.cost ? $0.id < $1.id : $0.cost > $1.cost }
        return Array(rows.prefix(limit))
    }
}
