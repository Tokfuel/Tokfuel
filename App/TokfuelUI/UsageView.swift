import SwiftUI
import TokfuelCore
import TokfuelSettings
import TokfuelStore

/// 上ほど粗く、下ほど細かい。合計 → 推移 → 明細の順に読めて、表で選んだものは上の推移にも映る。
public struct UsageView: View {
    @ObservedObject var store: UsageStore
    @ObservedObject var settings: AppSettings

    public init(store: UsageStore) {
        self.store = store
        settings = store.settings
    }

    public var body: some View {
        content
            .frame(minWidth: 560, idealWidth: 720, maxWidth: .infinity,
                   minHeight: 480, idealHeight: 640, maxHeight: .infinity)
            .navigationTitle("使用状況")
            .navigationSubtitle(store.periodTitle)
            .toolbar { toolbar }
    }

    @ViewBuilder
    private var content: some View {
        if !store.hasLoaded {
            ProgressView("履歴を読み込み中…")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if store.ledger.isEmpty, store.problems.isEmpty {
            ContentUnavailableView {
                Label("まだ使用状況がありません", systemImage: "fuelpump")
            } description: {
                Text("Claude Code や Codex などをこの Mac で使うと、ここにコストが表示されます。")
            }
        } else {
            VStack(spacing: 0) {
                problems
                VStack(alignment: .leading, spacing: 16) {
                    UsageHeadline(store: store)
                    UsageChart(store: store, currency: settings.displayCurrency)
                        .frame(minHeight: 150, idealHeight: 200, maxHeight: 280)
                }
                .padding(20)
                Divider()
                UsageBreakdown(store: store)
            }
        }
    }

    @ViewBuilder
    private var problems: some View {
        ForEach(Agent.allCases.filter { store.problems[$0] != nil }) { agent in
            if let problem = store.problems[agent] {
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle").accessibilityHidden(true)
                    Text("\(agent.displayName): \(store.problemDescription(for: agent) ?? "")")
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    if problem.isResolvedBySigningIn {
                        Button("\(agent.displayName) を開く") { CursorApp.open() }
                    }
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 8)
                .background(.quaternary.opacity(0.5))
                Divider()
            }
        }
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        // 矢印は、それで動く期間（タイトルの下の日付）のすぐ隣に置く。
        ToolbarItemGroup(placement: .navigation) {
            Button { store.go(by: -1) } label: { Label("前の期間", systemImage: "chevron.left") }
                .disabled(!store.canGoBack)
                .help("前の期間")
            Button { store.go(by: 1) } label: { Label("次の期間", systemImage: "chevron.right") }
                .disabled(store.isCurrentPeriod)
                .help("次の期間")
        }
        ToolbarItem(placement: .principal) {
            Picker("期間", selection: Binding(get: { store.period.unit }, set: { store.show($0) })) {
                ForEach(UsagePeriod.Unit.allCases) { Text($0.label).tag($0) }
            }
            .pickerStyle(.segmented)
            .help("表示する期間の長さ")
        }
        ToolbarItem { Spacer() }
        ToolbarItem(placement: .primaryAction) {
            Button(currentLabel) { store.goToCurrent() }
                .disabled(store.isCurrentPeriod)
                .help("現在の期間に戻る")
        }
    }

    private var currentLabel: String {
        switch store.period.unit {
        case .day: return "今日"
        case .week: return "今週"
        case .month: return "今月"
        case .year: return "今年"
        }
    }
}

struct UsageHeadline: View {
    @ObservedObject var store: UsageStore

    private var selected: UsageLedger.Row? {
        store.selection.flatMap { id in store.rows.first { $0.id == id } }
    }

    private var budget: BudgetStatus? {
        guard store.isCurrentPeriod else { return nil }
        switch store.period.unit {
        case .day: return store.dailyBudget
        case .month: return store.monthlyBudget
        case .week, .year: return nil
        }
    }

    var body: some View {
        HStack(alignment: .bottom, spacing: 32) {
            VStack(alignment: .leading, spacing: 2) {
                // 定額プランの人が請求額と取り違えないよう、何の金額かは隠さず書く。
                Text("API 料金に換算したコスト")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .help("API の公開単価で計算した目安です。定額プランの請求額とは異なります。")
                Text(store.isCostUnknown ? "—" : Money.format(store.periodCost))
                    .font(.largeTitle.weight(.semibold))
                    .monospacedDigit()
                    .contentTransition(.numericText())
                // 行が増減すると下のグラフが上下に跳ねるので、書くことが無くても 1 行ぶん空けておく。
                Group {
                    if let selected {
                        Text("うち \(selected.title) が \(CostText.text(selected))（\(CostText.percent(selected.share))）")
                    } else if let comparison = store.periodComparison {
                        ComparisonText(comparison: comparison)
                    } else {
                        Text(verbatim: " ")
                    }
                }
                .foregroundStyle(.secondary)
                .monospacedDigit()
                .lineLimit(1)
                .truncationMode(.middle)
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: 0)
            if let budget {
                BudgetMeter(status: budget).frame(width: 220)
            }
        }
    }
}

enum CostText {
    static func text(_ row: UsageLedger.Row) -> String {
        row.isCostUnknown ? "—" : Money.format(row.cost)
    }

    static func percent(_ share: Double) -> String {
        if share > 0, share < 0.01 { return "1% 未満" }
        return "\(Int((share * 100).rounded()))%"
    }
}
