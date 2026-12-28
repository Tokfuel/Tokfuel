import SwiftUI
import TokfuelCore
import TokfuelSync

struct UsageListView: View {
    @StateObject private var model = UsageModel()
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        NavigationStack {
            TimelineView(.periodic(from: .now, by: 60)) { context in
                content(now: context.date)
            }
            .navigationTitle("使用状況")
        }
        .task(id: scenePhase) {
            if scenePhase == .active { await model.refresh() }
        }
    }

    private func content(now: Date) -> some View {
        List {
            if model.needsUpdate {
                Label("新しい Mac 版の値があります。このアプリを更新してください。", systemImage: "arrow.down.circle")
            }
            if model.failed {
                Label("取得できませんでした。前回の値を表示しています。", systemImage: "exclamationmark.triangle")
            }
            ForEach(model.macs, id: \.macID) { mac in
                Section {
                    ForEach(AccountLine.all([mac])) { AccountRow(line: $0, now: now) }
                } header: {
                    if model.macs.count > 1 { Text(mac.macName) }
                } footer: {
                    Text("\(SnapshotReading.ageText(since: mac.writtenAt, now: now))の値")
                }
            }
        }
        .refreshable { await model.refresh() }
        .overlay {
            if model.macs.isEmpty, model.hasLoaded, !model.failed {
                ContentUnavailableView {
                    Label("まだ値がありません", systemImage: "fuelpump")
                } description: {
                    Text("Mac の Tokfuel で、設定 → プライバシー → 「iPhone に残量を表示する」をオンにしてください。同じ Apple ID の iCloud が必要です。")
                }
            }
        }
    }
}

private struct AccountRow: View {
    let line: AccountLine
    let now: Date

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                AccountName(account: line.account).font(.headline)
                Spacer()
                Text("今日 \(line.todayText(at: now))").font(.subheadline).foregroundStyle(.secondary)
            }
            ForEach(line.account.limits?.windows ?? []) { window in
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(window.label).foregroundStyle(.secondary)
                        Spacer()
                        if warningColor(window.remaining(at: now)) != nil {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .foregroundStyle(warningColor(window.remaining(at: now)) ?? .primary)
                        }
                        Text("残り \(percentText(window, at: now))").bold().monospacedDigit()
                    }
                    ProgressView(value: window.remaining(at: now), total: 100)
                        .tint(warningColor(window.remaining(at: now)))
                    if let resetsAt = window.resetsAt, resetsAt > now {
                        Text("\(resetsAt, format: .relative(presentation: .named))に回復")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                .font(.subheadline)
                .environment(\.locale, Locale(identifier: "ja_JP"))
                .accessibilityElement(children: .combine)
            }
            if line.asOf != line.writtenAt {
                Text("上限は\(line.ageText(at: now))です").font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 4)
    }
}
