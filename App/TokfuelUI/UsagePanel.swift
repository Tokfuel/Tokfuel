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

/// メニューバーから開く画面。上から順に、合計、アカウントごとの残りと利用、推移、内訳。
public struct UsagePanel: View {
    @ObservedObject var store: UsageStore
    @ObservedObject var settings: AppSettings
    @ObservedObject var updater: UpdateChecker
    let actions: PanelActions
    let maxHeight: CGFloat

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
        HStack(spacing: 10) {
            Picker("期間", selection: $store.range) {
                ForEach(UsageRange.allCases) { Text($0.label).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()
            Spacer(minLength: 0)
            Picker("並べ方", selection: $store.metric) {
                ForEach(UsageMetric.allCases) { Text($0.label).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()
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
    }

    @ViewBuilder
    private var content: some View {
        summary
        VStack(spacing: 8) {
            ForEach(store.activeAccounts) { AccountCard(store: store, account: $0) }
            ForEach(store.idleAccounts) { IdleAccountRow(store: store, account: $0) }
        }
        if settings.isShown(.caps) { caps }
        if store.hasUsage {
            if settings.isShown(.chart) {
                section("推移") { UsageChart(store: store) }
            }
            if settings.isShown(.models) { breakdown(.model) }
            if settings.isShown(.projects) { breakdown(.project) }
        } else {
            Text(focusedName.map { "この期間に \($0) の利用はありません。" } ?? "この期間の利用はありません。")
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
        }
    }

    private var summary: some View {
        let total = store.total
        let other: UsageMetric = store.metric == .cost ? .tokens : .cost
        return HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(UsageText.amount(total, store.metric))
                .font(.system(size: 30, weight: .semibold))
                .monospacedDigit()
            Text(store.metric == .cost
                 ? "\(UsageText.amount(total, other)) トークン" : "トークン・\(UsageText.amount(total, other))")
                .foregroundStyle(.secondary)
                .monospacedDigit()
            Spacer()
            Text("API 料金に換算")
                .font(.caption)
                .foregroundStyle(.secondary)
                .help("定額プランで支払う額ではなく、同じ量を API で使った場合の額です。")
        }
        .lineLimit(1)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private var caps: some View {
        let statuses = store.capStatuses
        if statuses.isEmpty {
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

    private var focusedName: String? {
        store.focusedAccount.flatMap { id in store.accounts.first { $0.id == id } }.map(settings.name)
    }

    private func breakdown(_ grouping: UsageLedger.Grouping) -> some View {
        section(grouping.label + "別" + (focusedName.map { "（\($0)）" } ?? "")) {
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
