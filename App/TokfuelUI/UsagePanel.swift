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
    @State private var hover: ChartHover?

    public init(store: UsageStore, updater: UpdateChecker, actions: PanelActions, maxHeight: CGFloat = 760) {
        self.store = store
        settings = store.settings
        self.updater = updater
        self.actions = actions
        self.maxHeight = maxHeight
    }

    private var hoveredStep: Int? {
        if case .step(let index) = hover, store.steps.indices.contains(index) { return index }
        return nil
    }

    public var body: some View {
        VStack(spacing: 0) {
            topBar
                .padding(.horizontal, 14)
                .padding(.vertical, 9)
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if let update = updater.available { updateNotice(update) }
                    if settings.needsAnalyticsNotice, settings.analyticsConsent { analyticsNotice }
                    if !store.hasLoaded {
                        ProgressView("履歴を読み込んでいます…")
                            .frame(maxWidth: .infinity, minHeight: 180)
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
        .frame(width: 420)
        .frame(maxHeight: maxHeight)
        .fixedSize(horizontal: false, vertical: true)
        .onChange(of: store.range) { hover = nil }
        .onChange(of: store.currentTab) { hover = nil }
        .onChange(of: store.chartMode) { hover = nil }
        .onChange(of: store.selectedAccounts) { hover = nil }
    }

    private var topBar: some View {
        HStack(spacing: 6) {
            if !store.hasLoaded || !store.accounts.isEmpty {
                Picker("表示する項目", selection: Binding(get: { store.currentTab }, set: { store.tab = $0 })) {
                    ForEach(store.tabs) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
                .accessibilityLabel("表示する項目")
            } else {
                Text("Tokfuel")
                    .font(.headline)
                    .accessibilityAddTraits(.isHeader)
            }
            Spacer(minLength: 6)
            if store.filterableAccounts.count >= 2 {
                accountScopeMenu
            }
            if store.isRefreshing {
                ProgressView()
                    .controlSize(.small)
                    .frame(width: 24, height: 24)
                    .accessibilityLabel("更新中")
            }
            settingsButton
            moreMenu
        }
        .background {
            // メニューを開かなくても ⌘R で即座に更新できるようにする。
            Button("") { store.refresh(isUserInitiated: true) }
                .keyboardShortcut("r", modifiers: .command)
                .opacity(0)
                .frame(width: 0, height: 0)
                .accessibilityHidden(true)
        }
    }

    private var accountScopeMenu: some View {
        let selected = store.accounts.filter { store.isFiltered && store.isSelected($0) }
        let labelText: String = {
            guard !selected.isEmpty else { return "すべて" }
            if selected.count == 1, let only = selected.first { return settings.name(of: only) }
            return "\(selected.count)件のアカウント"
        }()
        return HStack(spacing: 2) {
            Menu {
                Button {
                    store.selectedAccounts = []
                } label: {
                    if store.isFiltered {
                        Text("すべてのアカウント")
                    } else {
                        Label("すべてのアカウント", systemImage: "checkmark")
                    }
                }
                Divider()
                ForEach(store.filterableAccounts) { account in
                    let isChosen = store.isFiltered && store.isSelected(account)
                    Button {
                        if NSEvent.modifierFlags.intersection([.command, .shift]).isEmpty {
                            store.showOnly(account)
                        } else {
                            store.toggleSelection(of: account)
                        }
                    } label: {
                        if isChosen {
                            Label(settings.name(of: account), systemImage: "checkmark")
                        } else {
                            Text(settings.name(of: account))
                        }
                    }
                }
            } label: {
                HStack(spacing: 4) {
                    if selected.count == 1, let only = selected.first {
                        Circle()
                            .fill(store.color(of: only))
                            .frame(width: 6, height: 6)
                    }
                    Text(labelText)
                        .font(.caption.weight(store.isFiltered ? .semibold : .regular))
                        .foregroundStyle(store.isFiltered ? .primary : .secondary)
                        .lineLimit(1)
                        .frame(maxWidth: 112)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 8, weight: .bold))
                        .foregroundStyle(.tertiary)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .frame(minHeight: 24)
                .contentShape(.rect)
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("表示するアカウントを切り替えます。⌘キーを押しながら選ぶと複数表示できます。")
            .accessibilityLabel("表示するアカウント、現在: \(labelText)")

            if store.isFiltered {
                Button {
                    store.selectedAccounts = []
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .frame(width: 20, height: 24)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .help("絞り込みを解除")
                .accessibilityLabel("アカウントの絞り込みを解除")
            }
        }
        .background(
            store.isFiltered ? Color.primary.opacity(0.08) : Color.clear,
            in: .capsule
        )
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
            Button("フィードバックを送る…") { Feedback.open() }
            Button("Tokfuel について", action: actions.showAbout)
            if let date = store.lastRefresh {
                Divider()
                Text("\(date.formatted(date: .omitted, time: .shortened)) に更新")
            }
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
            limitsView
        } else {
            analyticsView
        }
    }

    @ViewBuilder
    private var limitsView: some View {
        let now = store.now()
        let hasPace = store.activeAccounts.contains { account in
            store.limits(of: account)?.windows.contains { $0.timeLeft(at: now) != nil } == true
        }
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text(settings.showsRemaining ? "残り枠" : "使用済み")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                if hasPace {
                    Text("｜ 均等ペース")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
            }
            .padding(.horizontal, 2)

            VStack(spacing: 0) {
                ForEach(Array(store.activeAccounts.enumerated()), id: \.element.id) { index, account in
                    if index > 0 {
                        Divider().padding(.leading, 12)
                    }
                    LimitAccountSection(store: store, account: account)
                }
            }
            .groupedSurface()

            ForEach(store.idleAccounts) { IdleAccountRow(store: store, account: $0) }
        }
        caps
    }

    @ViewBuilder
    private var analyticsView: some View {
        // メニューバーの警告色を見て開いたときに、別タブにいてもすぐ気づけるよう最上段に 1 行で出す。
        if let urgent = store.limitWarnings.max(by: { $0.level < $1.level }) {
            LimitWarningStrip(store: store, warning: urgent)
        } else if let capAlert = store.visibleCaps.filter({ $0.level != .ok }).max(by: { $0.level < $1.level }) {
            CapRow(status: capAlert)
                .padding(10)
                .groupedSurface()
        }

        VStack(alignment: .leading, spacing: 12) {
            heroHeader
            if store.hasUsage, settings.isShown(.chart) {
                UsageChart(store: store, hover: $hover)
            }
        }

        Divider()

        BreakdownSection(store: store, stepIndex: hoveredStep)
    }

    private var heroHeader: some View {
        let total = store.total
        let today = store.todayTotal
        let (headlineValue, subtitleText) = heroNumbers(total: total, today: today)
        return HStack(alignment: .top, spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text(headlineValue)
                    .font(.system(size: 30, weight: .semibold))
                    .tracking(-0.5)
                Text(subtitleText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .help(store.currentTab == .cost
                          ? "公開されている API の単価か、エージェント自身の記録による額です。契約ごとの割引は反映しません。" : "")
            }
            .monospacedDigit()
            .lineLimit(1)
            .accessibilityElement(children: .combine)

            Spacer(minLength: 6)

            VStack(alignment: .trailing, spacing: 6) {
                Picker("集計期間", selection: $store.range) {
                    ForEach(UsageRange.allCases) { Text($0.shortLabel).tag($0) }
                }
                .pickerStyle(.segmented)
                .controlSize(.small)
                .labelsHidden()
                .fixedSize()
                .accessibilityLabel("集計期間")

                if store.hasUsage, settings.isShown(.chart) {
                    ChartModePicker(selection: $store.chartMode)
                }
            }
        }
    }

    private func heroNumbers(total: UsageLedger.Amount, today: UsageLedger.Amount) -> (String, String) {
        let formatDouble: (Double) -> String = { value in
            store.metric == .cost ? Money.format(value) : TokenUsage.format(Int(value.rounded()))
        }
        switch hover {
        case .step(let index) where store.steps.indices.contains(index):
            let dateText = UsageChart.detail(store.steps[index], range: store.range)
            if store.chartMode == .cumulative {
                let cumulativeValue = store.chartSeries.reduce(0.0) { acc, series in
                    let values = series.cumulativeValues
                    return acc + (values.indices.contains(index) ? values[index] : 0)
                }
                return (formatDouble(cumulativeValue), "\(dateText)までの累積")
            }
            let sliceAmount = store.total(at: index)
            return (UsageText.amount(sliceAmount, store.metric),
                    "\(dateText) · 合計 \(UsageText.amount(total, store.metric))")
        case .cell(let day, let hour):
            let matrix = store.heatmapMatrix
            let value = (0..<7).contains(day) && (0..<24).contains(hour) ? matrix[day][hour] : 0
            let denom = total.value(store.metric)
            let shareText = denom > 0 && value > 0 ? " · 全体の \(UsageText.percent(value / denom))" : ""
            return (formatDouble(value), "\(UsageChart.weekdayLabels[day])曜 \(hour)時台\(shareText)")
        default:
            let main = UsageText.amount(total, store.metric)
            if store.range == .day {
                return (main, "0時から \(UsageText.amount(today, store.metric))")
            }
            var parts = ["今日 \(UsageText.amount(today, store.metric))"]
            if store.hasUsage, store.metric == .tokens || !total.isCostUnknown {
                let avg = store.metric == .cost
                    ? Money.format(total.cost / Double(store.range.days))
                    : TokenUsage.format(Int((Double(total.tokens) / Double(store.range.days)).rounded()))
                parts.append("平均 \(avg)/日")
            }
            return (main, parts.joined(separator: " · "))
        }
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
                Label("キャップを追加…", systemImage: "gauge.with.dots.needle.33percent")
                    .font(.caption)
            }
            .buttonStyle(.link)
            .padding(.horizontal, 2)
            .help("アカウントやモデルを選んで上限を決めると、近づいたときに知らせます。")
        } else {
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline) {
                    Text("キャップ")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                        .accessibilityAddTraits(.isHeader)
                    Spacer()
                    Button("編集…") { actions.openSettings(.caps) }
                        .buttonStyle(.link)
                        .font(.caption)
                        .accessibilityLabel("キャップを追加または編集")
                }
                .padding(.horizontal, 2)

                VStack(spacing: 0) {
                    ForEach(Array(statuses.enumerated()), id: \.element.id) { index, status in
                        if index > 0 { Divider().padding(.leading, 12) }
                        CapRow(status: status)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 9)
                    }
                }
                .groupedSurface()
            }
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
        .padding(.vertical, 36)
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
        .font(.caption)
        .padding(10)
        .groupedSurface()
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
        .font(.caption)
        .padding(10)
        .groupedSurface()
    }
}

private struct ChartModePicker: View {
    @Binding var selection: UsageChartMode

    var body: some View {
        HStack(spacing: 2) {
            ForEach(UsageChartMode.allCases) { mode in
                let isSelected = selection == mode
                Button {
                    selection = mode
                } label: {
                    Text(mode.label)
                        .font(.caption2.weight(isSelected ? .semibold : .regular))
                        .foregroundStyle(isSelected ? .primary : .secondary)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(
                            isSelected ? Color.primary.opacity(0.1) : Color.clear,
                            in: .capsule
                        )
                        .contentShape(.capsule)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("グラフ表示: \(mode.label)")
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("グラフの種類")
    }
}

private struct BreakdownSection: View {
    @ObservedObject var store: UsageStore
    let stepIndex: Int?
    @State private var showsAll = false

    private static let rowLimit = 5

    var body: some View {
        let items = store.breakdownItems(at: stepIndex)
        let flat = store.activeAccounts
            .filter { store.billing(of: $0) == .subscription }.map(store.settings.name)
        VStack(alignment: .leading, spacing: 9) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                HStack(spacing: 12) {
                    ForEach(store.breakdownTabs) { tab in
                        let isSelected = store.currentBreakdown == tab
                        Button {
                            store.breakdownTab = tab
                            showsAll = false
                        } label: {
                            VStack(spacing: 3) {
                                Text(tab.label)
                                    .font(.caption.weight(isSelected ? .semibold : .regular))
                                    .foregroundStyle(isSelected ? .primary : .secondary)
                                Capsule()
                                    .fill(isSelected ? Color.primary : Color.clear)
                                    .frame(height: 1.5)
                            }
                            .fixedSize()
                            .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("\(tab.label)別の内訳")
                        .accessibilityAddTraits(isSelected ? .isSelected : [])
                    }
                }
                Spacer(minLength: 8)
                if store.currentTab == .cost, store.currentBreakdown == .accounts, !flat.isEmpty {
                    Button("定額 \(flat.count)件を除く") {
                        store.tab = .tokens
                    }
                    .buttonStyle(.plain)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .help("定額の \(flat.joined(separator: "、")) はコストに含みません。押すとトークンを表示します。")
                }
            }

            if items.isEmpty {
                Text("この期間の利用はありません")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 6)
            } else {
                CompositionBar(store: store, items: items)
                VStack(spacing: 5) {
                    ForEach(showsAll ? items : Array(items.prefix(Self.rowLimit))) { item in
                        BreakdownItemRow(store: store, item: item)
                    }
                }
                if items.count > Self.rowLimit {
                    Button(showsAll ? "上位のみ表示" : "ほか \(items.count - Self.rowLimit) 件を表示") {
                        showsAll.toggle()
                    }
                    .buttonStyle(.link)
                    .font(.caption)
                }
            }
        }
    }
}

private struct CompositionBar: View {
    @ObservedObject var store: UsageStore
    let items: [UsageStore.BreakdownItem]

    var body: some View {
        let active = items.filter { $0.share > 0 }
        GeometryReader { geometry in
            let gaps = CGFloat(max(active.count - 1, 0)) * 1.5
            let usable = max(geometry.size.width - gaps, 0)
            if active.isEmpty {
                Capsule().fill(Color.primary.opacity(0.06))
            } else {
                HStack(spacing: 1.5) {
                    ForEach(active) { item in
                        Rectangle()
                            .fill(store.seriesColor(for: item.colorKey))
                            .frame(width: max(usable * item.share, 2))
                    }
                }
                .clipShape(.capsule)
            }
        }
        .frame(height: 5)
        .accessibilityHidden(true)
    }
}

private struct BreakdownItemRow: View {
    @ObservedObject var store: UsageStore
    let item: UsageStore.BreakdownItem
    @State private var isHovered = false

    var body: some View {
        let valueText = item.isUnknown ? "—" : UsageText.amount(item.amount, store.metric)
        let shareText = item.isUnknown ? "" : UsageText.percent(item.share)
        let rowBody = VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .firstTextBaseline, spacing: 7) {
                Circle()
                    .fill(store.seriesColor(for: item.colorKey))
                    .frame(width: 7, height: 7)
                    .offset(y: -1)
                    .accessibilityHidden(true)
                Text(item.title)
                    .font(.subheadline)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .help(item.id)
                if let note = item.note, item.account == nil {
                    Text(note)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
                Text(valueText)
                    .font(.subheadline.weight(.medium))
                if !shareText.isEmpty {
                    Text(shareText)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .frame(width: 36, alignment: .trailing)
                }
            }
            .monospacedDigit()
            if let note = item.note, item.account != nil {
                ProblemLabel(text: note)
                    .padding(.leading, 14)
            }
        }

        if let account = item.account {
            let isSoleSelected = store.filter.accounts == [account.id]
            Button {
                store.showOnly(account)
            } label: {
                rowBody
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3)
                    .background(isHovered ? Color.primary.opacity(0.05) : .clear, in: .rect(cornerRadius: 5))
                    .padding(.horizontal, -6)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .onHover { isHovered = $0 }
            .help(isSoleSelected ? "押すとすべてに戻ります。" : "押すとこのアカウントだけに絞り込みます。")
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(item.title)
            .accessibilityValue([valueText, shareText, item.note].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: "、"))
            .accessibilityHint(isSoleSelected ? "すべてのアカウント表示に戻します" : "このアカウントだけに絞り込みます")
            .accessibilityAddTraits(isSoleSelected ? [.isButton, .isSelected] : .isButton)
        } else {
            rowBody
                .padding(.vertical, 2)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(item.title)
                .accessibilityValue([valueText, shareText, item.note].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: "、"))
        }
    }
}
