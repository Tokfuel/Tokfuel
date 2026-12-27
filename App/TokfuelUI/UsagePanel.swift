import AppKit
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
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 4) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text("使用状況")
                        .font(.headline)
                        .accessibilityAddTraits(.isHeader)
                    if let date = store.lastRefresh {
                        Text("\(date.formatted(date: .omitted, time: .shortened)) 更新")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                }
                Spacer()
                refreshButton
                settingsButton
                moreMenu
            }
            if !store.hasLoaded || !store.accounts.isEmpty {
                Picker("表示する項目", selection: Binding(get: { store.currentTab }, set: { store.tab = $0 })) {
                    ForEach(store.tabs) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .accessibilityLabel("表示する項目")
                // 上限は「今どれだけ残っているか」なので、期間を選んでも変わらない。
                if store.currentTab != .limits {
                    Picker("集計期間", selection: $store.range) {
                        ForEach(UsageRange.allCases) { Text($0.label).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .accessibilityLabel("集計期間")
                }
                if store.filterableAccounts.count >= 2 {
                    AccountFilterBar(store: store)
                }
            }
        }
        .onChange(of: store.range) { hovered = nil }
        .onChange(of: store.currentTab) { hovered = nil }
        .onChange(of: store.selectedAccounts) { hovered = nil }
    }

    private var refreshButton: some View {
        Group {
            if store.isRefreshing {
                ProgressView()
                    .controlSize(.small)
                    .frame(width: 26, height: 26)
                    .accessibilityLabel("更新中")
            } else {
                Button {
                    store.refresh(isUserInitiated: true)
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .frame(width: 26, height: 26)
                        .contentShape(.rect)
                }
                .buttonStyle(.borderless)
                .keyboardShortcut("r", modifiers: .command)
                .help("今すぐ更新（⌘R）")
                .accessibilityLabel("今すぐ更新")
            }
        }
    }

    private var settingsButton: some View {
        Button {
            actions.openSettings(nil)
        } label: {
            Image(systemName: "gearshape")
                .frame(width: 26, height: 26)
                .contentShape(.rect)
        }
        .buttonStyle(.borderless)
        .keyboardShortcut(",", modifiers: .command)
        .help("設定…（⌘,）")
        .accessibilityLabel("設定を開く")
    }

    private var moreMenu: some View {
        let exportable = store.ledger.total(in: store.interval, store.filter)
        return Menu {
            Button("今すぐ更新") { store.refresh(isUserInitiated: true) }
            Button("CSV として書き出す…", action: actions.exportCSV)
                .disabled(exportable.tokens == 0 && exportable.cost == 0)
            Divider()
            Button("設定…") { actions.openSettings(nil) }
            Button("フィードバックを送る…") { Feedback.open() }
            Button("Tokfuel について", action: actions.showAbout)
            Divider()
            Button("Tokfuel を終了") { NSApp.terminate(nil) }
        } label: {
            Image(systemName: "ellipsis.circle")
                .frame(width: 26, height: 26)
                .contentShape(.rect)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("その他の操作")
        .accessibilityLabel("その他の操作")
    }

    @ViewBuilder
    private var content: some View {
        if store.currentTab == .limits {
            let now = store.now()
            let hasPace = store.activeAccounts.contains { account in
                store.limits(of: account)?.windows.contains { $0.timeLeft(at: now) != nil } == true
            }
            VStack(spacing: 8) {
                ForEach(store.activeAccounts) { LimitCard(store: store, account: $0) }
                if hasPace {
                    Text("縦線（｜）は、回復まで均等に使った場合の目安です。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 4)
                }
                ForEach(store.idleAccounts) { IdleAccountRow(store: store, account: $0) }
            }
            caps
        } else {
            // 上限の画面を開かないと気づけないのでは、メニューバーの警告色とつながらない。
            ForEach(store.limitWarnings) { LimitWarningRow(store: store, warning: $0) }
            ForEach(store.visibleCaps.filter { $0.level != .ok }) { CapRow(status: $0) }
            usage
        }
    }

    @ViewBuilder
    private var usage: some View {
        let step = hovered.flatMap { store.steps.indices.contains($0) ? $0 : nil }
        let rows = store.countedAccounts.filter { account in
            let amount = store.amount(of: account)
            let hasActivity = store.currentTab == .cost
                ? (amount.cost > 0 || amount.isCostUnknown) : amount.tokens > 0
            return hasActivity || store.problem(of: account) != nil
        }
        let flat = store.activeAccounts
            .filter { store.billing(of: $0) == .subscription }.map(settings.name)
        VStack(alignment: .leading, spacing: 12) {
            summary(step: step)
            if store.hasUsage, settings.isShown(.chart) { UsageChart(store: store, hovered: $hovered) }
            if rows.isEmpty {
                Text("この期間の利用はありません。").foregroundStyle(.secondary)
            }
            ForEach(rows) { AccountUsageRow(store: store, account: $0, stepIndex: step) }
            if store.currentTab == .cost, !flat.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text("定額の \(flat.joined(separator: "、")) は含みません。")
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 12) {
                        Button("トークンを見る") { store.tab = .tokens }
                        Button("上限を見る") { store.tab = .limits }
                    }
                    .buttonStyle(.link)
                }
                .font(.callout)
            }
        }
        .panelCard()
        if store.hasUsage {
            if store.currentTab == .tokens { section("トークンの内訳") { TokenBreakdown(amount: store.total) } }
            if settings.isShown(.models) { breakdown(.model) }
            if settings.isShown(.projects) { breakdown(.project) }
        }
    }

    private func summary(step: Int?) -> some View {
        let total = store.total
        let shown = store.total(at: step)
        let periodLabel = store.range == .day ? "24時間" : "\(store.range.days)日間"
        let isFlatFallback = store.tab == .cost && store.currentTab == .tokens
        let caption = step.map { UsageChart.detail(store.steps[$0], range: store.range) }
            ?? (store.currentTab == .cost ? "\(periodLabel)の従量課金"
                : isFlatFallback ? "\(periodLabel)の入出力合計（定額）" : "\(periodLabel)の入出力合計")
        let today = store.todayTotal
        return HStack(alignment: .bottom, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(UsageText.amount(shown, store.metric))
                    .font(.system(size: 28, weight: .semibold))
                Text(caption)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .help(store.currentTab == .cost
                          ? "公開されている API の単価か、エージェント自身の記録による額です。契約ごとの割引は反映しません。" : "")
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 2) {
                if step != nil {
                    Text("\(store.range.label)合計 \(UsageText.amount(total, store.metric))")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                } else {
                    Text("今日 \(UsageText.amount(today, store.metric))")
                        .font(.callout.weight(.medium))
                    if store.range == .day {
                        Text("0時からの合計")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else if store.hasUsage, store.metric == .tokens || !total.isCostUnknown {
                        let average = store.metric == .cost
                            ? Money.format(total.cost / Double(store.range.days))
                            : TokenUsage.format(Int((Double(total.tokens) / Double(store.range.days)).rounded()))
                        Text("1日平均 \(average)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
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
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline) {
                    Text("キャップ")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .accessibilityAddTraits(.isHeader)
                    Spacer()
                    Button("追加・編集…") { actions.openSettings(.caps) }
                        .buttonStyle(.link)
                        .font(.caption)
                        .accessibilityLabel("キャップを追加または編集")
                }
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

private struct AccountFilterBar: View {
    @ObservedObject var store: UsageStore

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                FilterPill(isSelected: !store.isFiltered, action: { store.selectedAccounts = [] }) {
                    Text("すべて")
                }
                .accessibilityLabel("すべてのアカウント")
                ForEach(store.filterableAccounts) { account in
                    let isSelected = store.isFiltered && store.isSelected(account)
                    let name = store.settings.name(of: account)
                    FilterPill(isSelected: isSelected, action: {
                        if NSEvent.modifierFlags.intersection([.command, .shift]).isEmpty {
                            store.showOnly(account)
                        } else {
                            store.toggleSelection(of: account)
                        }
                    }) {
                        HStack(spacing: 4) {
                            Image(systemName: account.agent.symbolName)
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(store.color(of: account))
                                .accessibilityHidden(true)
                            Text(name)
                        }
                    }
                    .help(isSelected
                          ? "押すとすべてに戻ります。⌘キーを押しながらほかのアカウントを選ぶと複数表示できます。"
                          : "押すとこのアカウントだけに絞り込みます。⌘キーを押しながら選ぶと複数表示できます。")
                    .accessibilityLabel(name)
                    .accessibilityHint(isSelected ? "すべてのアカウント表示に戻します" : "このアカウントだけに絞り込みます")
                }
            }
            .padding(.vertical, 1)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("表示するアカウント")
    }
}

private struct FilterPill<Label: View>: View {
    let isSelected: Bool
    let action: () -> Void
    @ViewBuilder let label: () -> Label
    @State private var isHovered = false
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        let isHighContrast = contrast == .increased
        let borderOpacity = isSelected ? (isHighContrast ? 0.8 : 0.42) : (isHighContrast ? 0.35 : 0.14)
        let fillOpacity = isSelected ? (isHighContrast ? 0.2 : 0.14) : (isHovered ? 0.08 : 0.03)
        Button(action: action) {
            label()
                .font(.caption.weight(isSelected ? .semibold : .regular))
                .foregroundStyle(isSelected ? .primary : .secondary)
                .lineLimit(1)
                .padding(.horizontal, 9)
                .padding(.vertical, 5)
                .frame(minHeight: 24)
                .background(Color.primary.opacity(fillOpacity), in: .capsule)
                .overlay {
                    Capsule().strokeBorder(Color.primary.opacity(borderOpacity), lineWidth: isSelected ? 1.25 : 1)
                }
                .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .clipShape(.capsule)
        .onHover { isHovered = $0 }
        .accessibilityAddTraits(isSelected ? .isSelected : [])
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
                if !note.isEmpty {
                    Text(note).font(.callout).foregroundStyle(.secondary)
                }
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

    private func accessibilityValue(for row: UsageLedger.Row, order: [String], names: [String: String]) -> String {
        let base = "\(UsageText.amount(row.amount, store.metric))、\(UsageText.percent(row.share))"
        guard store.accounts.count >= 2 else { return base }
        let parts = row.orderedShares(by: order)
        guard !parts.isEmpty else { return base }
        if parts.count == 1, let only = parts.first {
            return "\(base)（\(names[only.account] ?? only.account)）"
        }
        let breakdown = parts.map { "\(names[$0.account] ?? $0.account) \(UsageText.percent($0.fraction))" }
            .joined(separator: "、")
        return "\(base)（\(breakdown)）"
    }

    var body: some View {
        let order = store.accounts.map(\.id)
        let names = Dictionary(store.detectedAccounts.map { ($0.id, store.settings.name(of: $0)) },
                               uniquingKeysWith: { $1 })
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
                        let barWidth = max(geometry.size.width * row.share, row.share > 0 ? 4 : 0)
                        ZStack(alignment: .leading) {
                            Capsule().fill(.quaternary)
                            HStack(spacing: 0) {
                                ForEach(row.orderedShares(by: order), id: \.account) { part in
                                    Rectangle()
                                        .fill(store.color(of: part.account))
                                        .frame(width: barWidth * part.fraction)
                                }
                            }
                            .frame(width: barWidth, alignment: .leading)
                            .clipShape(.capsule)
                        }
                    }
                    .frame(height: 4)
                    .accessibilityHidden(true)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(row.title)
                .accessibilityValue(accessibilityValue(for: row, order: order, names: names))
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
