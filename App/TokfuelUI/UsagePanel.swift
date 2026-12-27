import SwiftUI
import TokfuelCore
import TokfuelSettings
import TokfuelStore

public struct PanelActions {
    public var openSettings: @MainActor (SettingsWindowController.Pane?) -> Void
    public var exportCSV: @MainActor () -> Void
    public var showAbout: @MainActor () -> Void

    public init(openSettings: @escaping @MainActor (SettingsWindowController.Pane?) -> Void = { _ in },
                exportCSV: @escaping @MainActor () -> Void = {}, showAbout: @escaping @MainActor () -> Void = {}) {
        self.openSettings = openSettings
        self.exportCSV = exportCSV
        self.showAbout = showAbout
    }
}

/// メニューバーから開く画面。コスト、トークン、上限を切り替え、どれも選んだアカウントだけに絞れる。
public struct UsagePanel: View {
    @ObservedObject var store: UsageStore
    @ObservedObject var settings: AppSettings
    @ObservedObject var updater: UpdateChecker
    let actions: PanelActions
    let maxHeight: CGFloat
    @State private var hovered: Int?

    public init(store: UsageStore, updater: UpdateChecker, actions: PanelActions, maxHeight: CGFloat = 760) {
        self.store = store
        settings = store.settings
        self.updater = updater
        self.actions = actions
        self.maxHeight = maxHeight
    }

    public var body: some View {
        VStack(spacing: 0) {
            controls
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if let update = updater.available { updateNotice(update) }
                    if settings.needsAnalyticsNotice, settings.analyticsConsent { analyticsNotice }
                    if !store.hasLoaded {
                        ProgressView("履歴を読み込んでいます…")
                            .frame(maxWidth: .infinity, minHeight: 200)
                    } else if store.accounts.isEmpty {
                        empty
                    } else {
                        content
                    }
                    if let date = store.lastRefresh {
                        Text("\(date.formatted(date: .omitted, time: .shortened)) に更新")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .trailing)
                    }
                }
                .padding(14)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .frame(width: 440)
        .frame(maxHeight: maxHeight)
        .fixedSize(horizontal: false, vertical: true)
    }

    private var controls: some View {
        VStack(spacing: 8) {
            HStack(spacing: 10) {
                Text("使用状況").font(.headline)
                Spacer()
                filterMenu
                moreMenu
            }
            Picker("表示", selection: Binding(get: { store.currentTab }, set: { store.tab = $0 })) {
                ForEach(store.tabs) { Text($0.label).tag($0) }
            }
            // 上限は「今どれだけ残っているか」なので、期間を選んでも変わらない。
            if store.currentTab != .limits {
                Picker("期間", selection: $store.range) {
                    ForEach(UsageRange.allCases) { Text($0.label).tag($0) }
                }
            }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .onChange(of: store.range) { hovered = nil }
    }

    private var filterMenu: some View {
        Menu {
            Button {
                store.selectedAccounts = []
            } label: {
                if store.isFiltered { Text("すべてのアカウント") } else { Label("すべてのアカウント", systemImage: "checkmark") }
            }
            Divider()
            ForEach(store.accounts) { account in
                Toggle(settings.name(of: account), isOn: Binding(
                    get: { store.isFiltered && store.isSelected(account) },
                    set: { _ in store.toggleSelection(of: account) }))
            }
        } label: {
            Image(systemName: store.isFiltered
                  ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle")
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .disabled(store.accounts.count < 2)
        .help("表示するアカウントを選ぶ")
        .accessibilityLabel("表示するアカウント")
    }

    private var moreMenu: some View {
        Menu {
            Button("今すぐ更新") { store.refresh(isUserInitiated: true) }
            Button("CSV として書き出す…", action: actions.exportCSV)
            Divider()
            Button("設定…") { actions.openSettings(nil) }
            Button("フィードバックを送る…") { Feedback.open() }
            Button("Tokfuel について", action: actions.showAbout)
            Divider()
            Button("Tokfuel を終了") { NSApp.terminate(nil) }
        } label: {
            Image(systemName: "ellipsis.circle")
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .accessibilityLabel("その他")
    }

    @ViewBuilder
    private var content: some View {
        if store.isFiltered { filterNotice }
        if store.currentTab == .limits {
            VStack(spacing: 8) {
                ForEach(store.activeAccounts) { LimitCard(store: store, account: $0) }
                ForEach(store.idleAccounts) { IdleAccountRow(store: store, account: $0) }
            }
            caps
        } else {
            // 上限の画面を開かないと気づけないのでは、知らせる意味が薄れる。
            ForEach(store.visibleCaps.filter { $0.level != .ok }) { CapRow(status: $0) }
            usage
        }
    }

    private var filterNotice: some View {
        let names = store.accounts.filter(store.isSelected).map(settings.name)
        return HStack {
            Text("\(names.joined(separator: "、")) だけを表示中")
                .lineLimit(1)
                .truncationMode(.middle)
            Spacer()
            Button("すべて表示") { store.selectedAccounts = [] }
                .buttonStyle(.link)
        }
        .font(.callout)
    }

    @ViewBuilder
    private var usage: some View {
        let rows = store.countedAccounts.filter { store.amount(of: $0).tokens > 0 || store.problem(of: $0) != nil }
        let flat = store.activeAccounts
            .filter { store.billing(of: $0) == .subscription }.map(settings.name)
        VStack(alignment: .leading, spacing: 12) {
            summary
            if store.hasUsage, settings.isShown(.chart) { UsageChart(store: store, hovered: $hovered) }
            if rows.isEmpty {
                Text("この期間の利用はありません。").foregroundStyle(.secondary)
            }
            ForEach(rows) { AccountUsageRow(store: store, account: $0) }
            if store.currentTab == .cost, !flat.isEmpty {
                Text("定額の \(flat.joined(separator: "、")) は含みません。使った量は「トークン」、残りは「上限」で見られます。")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .panelCard()
        if store.hasUsage {
            if store.currentTab == .tokens { section("トークンの内訳") { TokenBreakdown(amount: store.total) } }
            if settings.isShown(.models) { breakdown(.model) }
            if settings.isShown(.projects) { breakdown(.project) }
        }
    }

    private var summary: some View {
        let step = hovered.flatMap { store.steps.indices.contains($0) ? $0 : nil }
        let total = store.total
        let value = step.map { index in store.series.reduce(0) { $0 + $1.values[index] } }
        let caption = step.map { UsageChart.detail(store.steps[$0], range: store.range) }
            ?? (store.currentTab == .cost ? "従量課金の合計" : "入力と出力の合計")
        return VStack(alignment: .leading, spacing: 2) {
            Text(value.map { store.currentTab == .cost ? Money.format($0) : TokenUsage.format(Int($0)) }
                 ?? UsageText.amount(total, store.metric))
                .font(.system(size: 28, weight: .semibold))
            Text(caption)
                .font(.callout)
                .foregroundStyle(.secondary)
                .help(store.currentTab == .cost
                      ? "公開されている API の単価か、エージェント自身の記録による額です。契約ごとの割引は反映しません。" : "")
        }
        .monospacedDigit()
        .lineLimit(1)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private var caps: some View {
        let statuses = store.visibleCaps
        if !settings.isShown(.caps) || (statuses.isEmpty && !store.capStatuses.isEmpty) {
            EmptyView()
        } else if statuses.isEmpty {
            Button {
                actions.openSettings(.caps)
            } label: {
                Label("キャップを決める…", systemImage: "gauge.with.dots.needle.33percent")
            }
            .buttonStyle(.link)
            .help("アカウントやモデルを選んで上限を決めると、近づいたときに知らせます。")
        } else {
            section("キャップ") {
                VStack(spacing: 8) { ForEach(statuses) { CapRow(status: $0) } }
            }
        }
    }

    private func section(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)
                .accessibilityAddTraits(.isHeader)
            content()
        }
    }

    private func breakdown(_ grouping: UsageLedger.Grouping) -> some View {
        section(grouping.label + "別") {
            BreakdownRows(store: store, rows: store.rows(by: grouping))
        }
    }

    private var empty: some View {
        VStack(spacing: 10) {
            Text("使用履歴が見つかりません")
                .font(.headline)
            Text("Claude Code や Codex、Cursor などを使うと、ここに残りの上限とコストが出ます。フォルダを変えている場合は、設定で追加してください。")
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            Button("アカウントの設定を開く") { actions.openSettings(.accounts) }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 40)
    }

    private var analyticsNotice: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("改善のため、メニューを開いたことや設定を変えたことを匿名で送信します。コスト、プロンプト、ファイルの場所は送りません。")
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                Spacer()
                Button("送信しない") {
                    settings.analyticsConsent = false
                    settings.acknowledgeAnalyticsNotice()
                }
                Button("OK") { settings.acknowledgeAnalyticsNotice() }
            }
        }
        .font(.callout)
        .padding(10)
        .background(.quinary, in: .rect(cornerRadius: 10))
    }

    private func updateNotice(_ update: UpdateChecker.AvailableUpdate) -> some View {
        HStack {
            switch updater.phase {
            case .idle:
                Label("バージョン \(update.version) があります", systemImage: "arrow.down.circle")
                Spacer()
                Button("あとで") { updater.skipOffered() }
                Button("アップデート") { updater.installOffered() }
            case .working:
                ProgressView().controlSize(.small)
                Text("アップデート中…")
                Spacer()
            case .failed(let reason):
                Label(reason, systemImage: "exclamationmark.triangle")
                    .fixedSize(horizontal: false, vertical: true)
                Spacer()
                Button("やり直す") { updater.installOffered() }
            }
        }
        .font(.callout)
        .padding(10)
        .background(.quinary, in: .rect(cornerRadius: 10))
    }
}

private struct TokenBreakdown: View {
    let amount: UsageLedger.Amount

    var body: some View {
        let parts = amount.breakdown
        let input = parts.input + parts.cachedInput + parts.cacheWrite
        Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 10) {
            GridRow {
                cell("キャッシュから読んだ入力", parts.cachedInput,
                     input > 0 ? "入力の \(UsageText.percent(Double(parts.cachedInput) / Double(input)))" : "")
                cell("新しい入力", parts.input, "")
            }
            GridRow {
                cell("キャッシュに書いた入力", parts.cacheWrite, "")
                cell("出力", parts.output, "")
            }
        }
        .panelCard()
    }

    private func cell(_ title: String, _ count: Int, _ note: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(title).font(.callout).foregroundStyle(.secondary)
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(TokenUsage.format(count)).font(.title3.weight(.medium))
                Text(note).font(.callout).foregroundStyle(.secondary)
            }
            .monospacedDigit()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

private struct BreakdownRows: View {
    @ObservedObject var store: UsageStore
    let rows: [UsageLedger.Row]
    @State private var showsAll = false

    private static let limit = 5

    var body: some View {
        VStack(spacing: 6) {
            ForEach(showsAll ? rows : Array(rows.prefix(Self.limit))) { row in
                VStack(spacing: 3) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(row.title)
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .help(row.id)
                        Spacer(minLength: 12)
                        Text(UsageText.amount(row.amount, store.metric))
                        Text(UsageText.percent(row.share))
                            .foregroundStyle(.secondary)
                            .frame(width: 40, alignment: .trailing)
                    }
                    .font(.callout)
                    .monospacedDigit()
                    GeometryReader { geometry in
                        Capsule().fill(.quaternary)
                        Capsule().fill(store.color(of: row.account))
                            .frame(width: max(geometry.size.width * row.share, row.share > 0 ? 3 : 0))
                    }
                    .frame(height: 3)
                    .accessibilityHidden(true)
                }
                .accessibilityElement(children: .combine)
            }
            if rows.count > Self.limit {
                Button(showsAll ? "上位だけを表示" : "ほか \(rows.count - Self.limit) 件を表示") { showsAll.toggle() }
                    .buttonStyle(.link)
                    .font(.callout)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
}
