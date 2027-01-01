import Foundation
import TokfuelCore
import TokfuelSettings

extension UsageStore {
    public var breakdownTabs: [UsageBreakdownTab] {
        var tabs: [UsageBreakdownTab] = [.accounts]
        if settings.isShown(.models) { tabs.append(.models) }
        if settings.isShown(.projects) { tabs.append(.projects) }
        if currentTab == .tokens { tabs.append(.tokenKinds) }
        return tabs
    }

    public var currentBreakdown: UsageBreakdownTab {
        breakdownTabs.contains(breakdownTab) ? breakdownTab : .accounts
    }

    public struct ChartSeries: Identifiable, Equatable, Sendable {
        public let id: String
        public let label: String
        public let colorKey: String
        public let values: [Double]

        public var cumulativeValues: [Double] {
            var sum = 0.0
            return values.map { value in
                sum += value
                return sum
            }
        }
    }

    public struct BreakdownItem: Identifiable, Equatable, Sendable {
        public let id: String
        public let title: String
        public let note: String?
        public let colorKey: String
        public let amount: UsageLedger.Amount
        public let share: Double
        public let isUnknown: Bool
        public let account: UsageAccount?
    }

    private static let topDimensionLimit = 4
    private static let otherBucketID = "__other__"

    private static let tokenKindSpecs: [(id: String, title: String, colorKey: String)] = [
        ("cached", "キャッシュ読込", "palette:0"),
        ("write", "キャッシュ書込", "palette:1"),
        ("input", "新規入力", "palette:2"),
        ("output", "出力", "palette:3")
    ]

    public var chartSeries: [ChartSeries] {
        let currentSteps = steps
        switch currentBreakdown {
        case .accounts:
            return series.map { item in
                ChartSeries(id: item.id, label: settings.name(of: item.account),
                            colorKey: "account:\(item.id)", values: item.values)
            }
        case .models, .projects:
            let grouping: UsageLedger.Grouping = currentBreakdown == .models ? .model : .project
            let periodRows = rows(by: grouping)
            let top = Array(periodRows.prefix(Self.topDimensionLimit))
            let values = ledger.groupedSeries(
                steps: currentSteps, end: interval.end, by: grouping, topKeys: top.map(\.id),
                otherKey: Self.otherBucketID, metric: metric, countedFilter)
            var result = top.enumerated().compactMap { index, row -> ChartSeries? in
                guard let stepValues = values[row.id] else { return nil }
                return ChartSeries(id: row.id, label: row.title, colorKey: "palette:\(index)", values: stepValues)
            }
            if let otherValues = values[Self.otherBucketID] {
                result.append(ChartSeries(id: Self.otherBucketID, label: "その他",
                                          colorKey: "palette:\(Self.topDimensionLimit)", values: otherValues))
            }
            return result
        case .tokenKinds:
            let values = ledger.tokenKindSeries(steps: currentSteps, end: interval.end, countedFilter)
            return Self.tokenKindSpecs.compactMap { spec in
                values[spec.id].map { ChartSeries(id: spec.id, label: spec.title,
                                                  colorKey: spec.colorKey, values: $0) }
            }
        }
    }

    public func breakdownItems(at stepIndex: Int? = nil) -> [BreakdownItem] {
        let slice = stepIndex.flatMap(stepInterval) ?? interval
        let sliceTotal = total(at: stepIndex)
        let denom = sliceTotal.value(metric)
        switch currentBreakdown {
        case .accounts:
            return countedAccounts.compactMap { account in
                let periodAmount = amount(of: account)
                let hasPeriodActivity = currentTab == .cost
                    ? (periodAmount.cost > 0 || periodAmount.isCostUnknown) : periodAmount.tokens > 0
                let problemText = stepIndex == nil ? problemDescription(of: account) : nil
                guard hasPeriodActivity || self.problem(of: account) != nil else { return nil }
                let itemAmount = amount(of: account, at: stepIndex)
                let unknown = isUnknown(account)
                let share = !unknown && denom > 0 ? itemAmount.value(metric) / denom : 0
                return BreakdownItem(
                    id: account.id, title: settings.name(of: account), note: problemText,
                    colorKey: "account:\(account.id)", amount: itemAmount, share: share,
                    isUnknown: unknown, account: account)
            }
        case .models, .projects:
            let grouping: UsageLedger.Grouping = currentBreakdown == .models ? .model : .project
            let periodRows = rows(by: grouping)
            let colorByID = Dictionary(uniqueKeysWithValues: periodRows.enumerated().map { index, row in
                (row.id, "palette:\(min(index, Self.topDimensionLimit))")
            })
            let sliceRows = stepIndex == nil ? periodRows
                : ledger.rows(in: slice, by: grouping, metric: metric, countedFilter)
            return sliceRows.map { row in
                BreakdownItem(
                    id: row.id, title: row.title, note: nil,
                    colorKey: colorByID[row.id] ?? "palette:\(Self.topDimensionLimit)",
                    amount: row.amount, share: row.share, isUnknown: row.amount.isCostUnknown && metric == .cost,
                    account: nil)
            }
        case .tokenKinds:
            let parts = sliceTotal.breakdown
            let allInput = parts.cachedInput + parts.cacheWrite + parts.input
            let counts: [String: Int] = [
                "cached": parts.cachedInput,
                "write": parts.cacheWrite,
                "input": parts.input,
                "output": parts.output
            ]
            return Self.tokenKindSpecs.compactMap { spec in
                let count = counts[spec.id] ?? 0
                guard count > 0 || sliceTotal.tokens == 0 else { return nil }
                let note = spec.id == "cached" && allInput > 0
                    ? "入力の \( Int((Double(count) / Double(allInput) * 100).rounded()) )%" : nil
                let share = denom > 0 ? Double(count) / denom : 0
                return BreakdownItem(
                    id: spec.id, title: spec.title, note: note, colorKey: spec.colorKey,
                    amount: UsageLedger.Amount(tokens: count), share: share, isUnknown: false, account: nil)
            }
        }
    }

    public var heatmapMatrix: [[Double]] {
        ledger.heatmap(in: interval, metric: metric, countedFilter)
    }
}
