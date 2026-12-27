import Foundation
import TokfuelCore
import TokfuelStore

enum UsageText {
    static func amount(_ amount: UsageLedger.Amount, _ metric: UsageMetric) -> String {
        guard metric == .cost else { return TokenUsage.format(amount.tokens) }
        return amount.isCostUnknown ? "—" : Money.format(amount.cost)
    }

    static func percent(_ share: Double) -> String {
        share > 0 && share < 0.01 ? "<1%" : "\(Int((share * 100).rounded()))%"
    }

    /// 大きいほうから 2 つの単位まで。「2日」だけでは 1 日ぶんの差が見えず、分まで書くと長い。
    static func duration(_ seconds: TimeInterval) -> String {
        let minutes = max(Int((seconds / 60).rounded(.up)), 1)
        let (days, hours, rest) = (minutes / 1_440, minutes % 1_440 / 60, minutes % 60)
        if days > 0 { return hours > 0 ? "\(days)日\(hours)時間" : "\(days)日" }
        if hours > 0 { return rest > 0 ? "\(hours)時間\(rest)分" : "\(hours)時間" }
        return "\(rest)分"
    }

    /// 「どれくらい前か」は桁が分かれば足りる。
    static func age(_ seconds: TimeInterval) -> String {
        let minutes = max(Int(seconds / 60), 1)
        return minutes >= 1_440 ? "\(minutes / 1_440)日" : minutes >= 60 ? "\(minutes / 60)時間" : "\(minutes)分"
    }

    static func axis(_ amount: Double, metric: UsageMetric, currency: DisplayCurrency, rate: Double) -> String {
        guard metric == .cost else { return TokenUsage.format(Int(amount)) }
        let shown = rate > 0 ? currency : .usd
        if shown != .jpy, amount != amount.rounded() { return shown.symbol + String(format: "%.2f", amount) }
        return Money.formatAxis(amount, currency: currency, rate: rate)
    }
}
