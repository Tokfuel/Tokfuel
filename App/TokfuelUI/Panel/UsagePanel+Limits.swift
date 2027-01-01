import SwiftUI
import TokfuelCore
import TokfuelStore

extension UsagePanel {
    @ViewBuilder
    var limitsView: some View {
        let now = store.now()
        let windows = store.activeAccounts.flatMap { store.limits(of: $0)?.windows ?? [] }
        VStack(alignment: .leading, spacing: 6) {
            LimitColumnHeader(showsRemaining: settings.showsRemaining, hasWindows: !windows.isEmpty,
                              hasPace: windows.contains { $0.timeLeft(at: now) != nil },
                              hasReset: windows.contains { $0.resetsAt != nil })
                .padding(.horizontal, 12)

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
}
