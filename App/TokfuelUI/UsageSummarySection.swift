import AppKit
import SwiftUI
import TokfuelCore
import TokfuelSettings
import TokfuelStore

struct UsageSummarySection: View {
    @ObservedObject var store: UsageStore
    @ObservedObject var settings: AppSettings
    let report: RetokReport

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 2) {
                // 取れなかったぶんだけで作った 0 円は誤情報なので、金額ではなく「—」を出す。
                Text(store.todayCostUnavailable ? "—" : PopoverView.money(store.periodTotalCost(for: report)))
                    .font(.system(size: 34, weight: .semibold))
                    .monospacedDigit()
                    .contentTransition(.numericText())
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                Text(caption)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            ForEach(store.providerRows(for: report)) { ProviderUsageRow(row: $0) }
            warnings
            budgets
        }
    }

    private var caption: String {
        var parts = ["API 換算の推定"]
        if settings.isEnabled(.claude), report.totals.prompts > 0 {
            parts.append("Claude \(report.totals.prompts) プロンプト")
        }
        return parts.joined(separator: " · ")
    }

    /// サインインし直せば直る劣化には、そのアプリを前面に出すボタンを添える。Tokfuel 自身は
    /// ログイン画面を持たないので、サインインは本家アプリにそのまま任せる。
    private var warnings: some View {
        ForEach(store.degradedSourceWarnings) { warning in
            VStack(alignment: .leading, spacing: 6) {
                Label("\(warning.name): \(warning.message)", systemImage: "exclamationmark.triangle")
                    .foregroundStyle(PopoverView.warningTint)
                    .fixedSize(horizontal: false, vertical: true)
                if let bundleID = warning.signInBundleID {
                    Button("\(warning.name) を開く") {
                        store.awaitingSignInRecheck = true
                        PopoverView.activateApp(bundleID: bundleID)
                    }
                    .controlSize(.small)
                }
            }
            .font(.caption)
        }
    }

    @ViewBuilder
    private var budgets: some View {
        if settings.dailyBudgetLimit > 0 {
            BudgetRow(title: "予算 (今日)", spend: store.todayCost, limit: settings.dailyBudgetLimitUSD,
                      level: store.dailyBudgetLevel ?? .ok,
                      warnPercent: settings.budgetWarnPercent)
        }
        if settings.budgetLimit > 0 {
            BudgetRow(title: "予算 (\(settings.budgetPeriod == .calendarMonth ? "今月" : "30日"))",
                      spend: store.budgetSpend, limit: settings.budgetLimitUSD,
                      level: store.budgetLevel ?? .ok,
                      warnPercent: settings.budgetWarnPercent)
        }
    }
}

private struct ProviderUsageRow: View {
    let row: UsageStore.ProviderRow

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 8) {
                ProviderDot(provider: row.provider)
                Text(row.provider.displayName)
                    .lineLimit(1)
                Spacer(minLength: 8)
                Text(amount)
                    .fontWeight(.medium)
                    .monospacedDigit()
            }
            .font(.system(size: 13))
            Text(detail)
                .font(.caption)
                .foregroundStyle(.secondary)
                .monospacedDigit()
        }
        .accessibilityElement(children: .combine)
    }

    private var hasCost: Bool { row.cost > 0 }

    private var amount: String {
        if hasCost { return PopoverView.money(row.cost) }
        // トークンだけ分かっていて 0 円なのは、無料なのではなく単価が無い。
        return row.isUnavailable || row.tokens != nil ? "—" : PopoverView.money(0)
    }

    private var detail: String {
        var parts: [String] = []
        if hasCost {
            parts.append("コストの \(UsageBreakdownSection.percent(row.share))")
        } else if row.isUnavailable {
            parts.append("取得できていません")
        } else if row.tokens != nil {
            parts.append("金額の記録なし")
        }
        if let tokens = row.tokens {
            parts.append("\(TokenUsage.format(tokens.total)) トークン")
        }
        return parts.joined(separator: " · ")
    }
}
