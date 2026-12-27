import AppKit
import SwiftUI
import TokfuelCore
import TokfuelSettings
import TokfuelStore

/// 画面構成は T3 Code（MIT, © T3 Tools Inc.）の使用量画面を下敷きにしている。
public struct PopoverView: View {
    public static let size = CGSize(width: 720, height: 600)

    @ObservedObject var store: UsageStore
    @ObservedObject private var settings: AppSettings
    // private ではない — ScreenshotRenderer がアップデートボタンをプレビュー
    // させるために、フィクスチャの UpdateChecker を渡せるようにする。
    @ObservedObject var updater: UpdateChecker
    private let detectedProviders: Set<UsageProvider>?
    private let initialBreakdown: UsageBreakdown
    public var onOpenSettings: () -> Void = {}
    public var onOpenAbout: () -> Void = {}

    public init(
        store: UsageStore,
        settings: AppSettings = .shared,
        updater: UpdateChecker = .shared,
        onOpenSettings: @escaping () -> Void = {},
        onOpenAbout: @escaping () -> Void = {}
    ) {
        self.init(store: store, settings: settings, updater: updater, detectedProviders: nil,
                  initialBreakdown: .model, onOpenSettings: onOpenSettings, onOpenAbout: onOpenAbout)
    }

    /// `detectedProviders` は撮影用。渡さなければこの Mac を調べる。
    init(
        store: UsageStore,
        settings: AppSettings = .shared,
        updater: UpdateChecker = .shared,
        detectedProviders: Set<UsageProvider>?,
        initialBreakdown: UsageBreakdown = .model,
        onOpenSettings: @escaping () -> Void = {},
        onOpenAbout: @escaping () -> Void = {}
    ) {
        self.store = store
        self.settings = settings
        self.updater = updater
        self.detectedProviders = detectedProviders
        self.initialBreakdown = initialBreakdown
        self.onOpenSettings = onOpenSettings
        self.onOpenAbout = onOpenAbout
    }

    private var needsRegistration: Bool { settings.providerRegistration != .done }

    public var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            if needsRegistration {
                ProviderRegistrationView(
                    detected: detectedProviders ?? store.detectedProviders,
                    suggested: detectedProviders ?? store.suggestedProviders,
                    onRegister: settings.register)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    content.padding(20)
                }
            }
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .onAppear {
            UsageEventLog.shared.log(.tabOpen, meta: ["tab": "cost"])
            if store.awaitingSignInRecheck {
                store.awaitingSignInRecheck = false
                store.reloadReport()
            }
        }
    }

    @ViewBuilder
    private var content: some View {
        VStack(alignment: .leading, spacing: 24) {
            if let error = store.retokError, settings.isEnabled(.claude) {
                Label(error, systemImage: "exclamationmark.triangle")
                    .font(.caption)
                    .foregroundStyle(.orange)
            }
            if let report = store.report {
                HStack(alignment: .top, spacing: 28) {
                    UsageSummarySection(store: store, settings: settings, report: report)
                        .frame(width: 232)
                    UsageChartSection(store: store, settings: settings, report: report)
                }
                UsageTotalsSection(store: store, report: report)
                UsageBreakdownSection(store: store, report: report, breakdown: initialBreakdown)
            } else if store.retokError == nil {
                ProgressView("解析中…")
                    .controlSize(.small)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 120)
            }
        }
    }

    private var header: some View {
        HStack(spacing: 8) {
            Text("使用量")
                .font(.system(size: 13, weight: .semibold))
                .accessibilityAddTraits(.isHeader)
            if !needsRegistration {
                Text("/").foregroundStyle(.tertiary)
                providerMenu
            }
            #if DEBUG
            Text(MenuBarReadout.debugMarker)
                .font(.system(size: 9, weight: .bold))
                .foregroundStyle(.white)
                .padding(.horizontal, 5)
                .padding(.vertical, 2)
                .background(.orange, in: Capsule())
                .help("開発用の debug 構成です（設定の一番下にデバッグ項目があります）")
            #endif
            Spacer()
            updateButton
            if !needsRegistration {
                if let date = store.lastUpdated {
                    Text("更新 \(date, style: .time)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Picker("期間", selection: reportPeriodSelection) {
                    ForEach(ReportPeriod.allCases) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented)
                .controlSize(.small)
                .labelsHidden()
                .fixedSize()
                refreshButton
            }
            moreMenu
        }
        .padding(.leading, 20)
        .padding(.trailing, 12)
        .frame(height: 44)
    }

    private var providerMenu: some View {
        Menu {
            ForEach(UsageProvider.allCases) { provider in
                Toggle(provider.displayName, isOn: settings.binding(for: provider))
                    .disabled(settings.enabledProviders == [provider])
            }
        } label: {
            Text(Self.providerSummary(settings.enabledProviders))
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .tint(.primary)
        .accessibilityLabel("集計するプロバイダ")
    }

    nonisolated static func providerSummary(_ enabled: Set<UsageProvider>) -> String {
        let names = UsageProvider.allCases.filter(enabled.contains).map(\.displayName)
        return names.count <= 2 ? names.joined(separator: "、") : "\(names.count) プロバイダ"
    }

    private var refreshButton: some View {
        Button {
            store.reload()
        } label: {
            // 大きさの違う 2 つを差し替えるとヘッダーが揺れるので、同じ枠に収める。
            ZStack {
                if store.isLoading || store.isReportLoading {
                    ProgressView().controlSize(.mini)
                } else {
                    Image(systemName: "arrow.clockwise")
                }
            }
            .frame(width: 20, height: 20)
        }
        .buttonStyle(.borderless)
        .tint(.secondary)
        .disabled(store.isLoading)
        .help("再読み込み")
        .accessibilityLabel("再読み込み")
    }

    private var moreMenu: some View {
        Menu {
            // CSV は retok のレポートだけから作るので、Claude を外している間は書き出す中身が無い。
            Group {
                Button("Claude の CSV を書き出す（日別）") { exportCSV(.daily) }
                Button("Claude の CSV を書き出す（月別）") { exportCSV(.monthly) }
            }
            .disabled(store.report == nil || needsRegistration || !settings.isEnabled(.claude))
            Divider()
            Button("設定") { onOpenSettings() }
            Button("Tokfuel について") { onOpenAbout() }
            Divider()
            Button("Tokfuel を終了") { NSApplication.shared.terminate(nil) }
        } label: {
            Image(systemName: "ellipsis.circle")
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .tint(.secondary)
        .accessibilityLabel("その他")
    }

    private func exportCSV(_ granularity: CSVExportService.Granularity) {
        guard let report = store.report else { return }
        CSVExportService.presentSavePanel(
            report: report, periodLabel: store.reportPeriod.label, granularity: granularity)
    }

    @ViewBuilder
    private var updateButton: some View {
        if let update = updater.available {
            let skipHint = "（右クリックでこのバージョンをスキップ）"
            Group {
                switch updater.phase {
                case .working:
                    ProgressView()
                        .controlSize(.mini)
                        .help("更新中…" + skipHint)
                case .failed(let message):
                    Button {
                        updater.installOffered()
                    } label: {
                        Label("再試行", systemImage: "exclamationmark.triangle.fill")
                    }
                    .buttonStyle(.borderless)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.orange)
                    .help(message + skipHint)
                case .idle:
                    Button {
                        updater.installOffered()
                    } label: {
                        Text(updater.installsInPlace ? "アップデート" : "リリースページを開く")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 2)
                            .background(.blue, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .help("v\(update.version) が利用可能です" + skipHint)
                }
            }
            .contextMenu {
                Button("このバージョンをスキップ") { updater.skipOffered() }
            }
        }
    }

    /// period_change として誤記録しないよう、ピッカー操作のときだけ記録する。
    private var reportPeriodSelection: Binding<ReportPeriod> {
        Binding(get: { store.reportPeriod },
                set: { period in
                    store.reportPeriod = period
                    UsageEventLog.shared.log(.periodChange,
                                             meta: ["picker": "cost", "period": period.rawValue])
                })
    }

    /// 金額の下でオレンジは予算ゲージの警告色と紛れるので、「取れていない」ことを言い切る赤にする。
    /// 外観に合わせて振るのは、暗い側で映える明度がそのままライト側ではコントラスト不足になるため。
    static let warningTint = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(srgbRed: 1.00, green: 0.30, blue: 0.24, alpha: 1)
            : NSColor(srgbRed: 0.82, green: 0.10, blue: 0.06, alpha: 1)
    })

    /// サインインの完了は監視しない——10 分ごとの定期更新か、次にポップオーバーを開いた
    /// ときの再取得が新しいトークンを拾う。
    static func activateApp(bundleID: String) {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID)
        else { return }
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
    }

    public nonisolated static func money(_ value: Double) -> String {
        Money.format(value)
    }
}

extension AppSettings {
    func binding(for provider: UsageProvider) -> Binding<Bool> {
        Binding(get: { self.isEnabled(provider) }, set: { self.setEnabled($0, for: provider) })
    }
}
