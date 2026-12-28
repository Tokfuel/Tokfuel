import Foundation
import SwiftUI
import TokfuelCore
import TokfuelSync

enum Sync {
    static var repository: SnapshotRepository {
        let folder = FileManager.default
            .containerURL(forSecurityApplicationGroupIdentifier: "group.com.akidon0000.tokfuel")
            ?? URL.cachesDirectory
        return SnapshotRepository(cloud: CloudKitSnapshotCloud(), cacheURL: folder.appending(path: "snapshots.json"))
    }
}

/// 画面とウィジェットで 1 行に出すもの。古い値の読み替えはここで済ませる。
struct AccountLine: Identifiable {
    let id: String
    let macName: String
    let account: MacSnapshot.Account
    let writtenAt: Date

    static func all(_ macs: [MacSnapshot]) -> [AccountLine] {
        macs.flatMap { mac in
            mac.accounts.map {
                AccountLine(id: "\(mac.macID)/\($0.id)", macName: mac.macName, account: $0, writtenAt: mac.writtenAt)
            }
        }
    }

    func window(at now: Date) -> LimitStatus.Window? { SnapshotReading.tightest(account, now: now) }

    func todayText(at now: Date) -> String {
        guard let today = SnapshotReading.today(account, now: now, calendar: .current) else { return "—" }
        if account.billing == .metered, let cost = today.costUSD {
            return cost.formatted(.currency(code: "USD"))
        }
        return today.tokens.map { "\(TokenUsage.format($0)) トークン" } ?? "—"
    }

    var asOf: Date { SnapshotReading.asOf(account, writtenAt: writtenAt) }

    func ageText(at now: Date) -> String { SnapshotReading.ageText(since: asOf, now: now) + "の値" }
}

func percentText(_ window: LimitStatus.Window, at now: Date) -> String {
    "\(Int(window.remaining(at: now).rounded()))%"
}

/// Mac のメニューバーと同じ境目（残り 20% と 5%）。
func warningColor(_ remaining: Double) -> Color? {
    remaining <= 5 ? .red : remaining <= 20 ? .orange : nil
}

extension Color {
    init(hex: String) {
        let value = Int(hex.dropFirst(), radix: 16) ?? 0x8A8F98
        self.init(.sRGB, red: Double(value >> 16 & 0xFF) / 255, green: Double(value >> 8 & 0xFF) / 255,
                  blue: Double(value & 0xFF) / 255)
    }
}

struct AccountName: View {
    let account: MacSnapshot.Account

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: account.agent.symbolName).foregroundStyle(Color(hex: account.colorHex))
            Text(account.name).lineLimit(1)
        }
    }
}
