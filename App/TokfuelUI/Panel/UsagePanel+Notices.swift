import SwiftUI

extension UsagePanel {
    var analyticsNotice: some View {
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

    func updateNotice(_ update: UpdateChecker.AvailableUpdate) -> some View {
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
