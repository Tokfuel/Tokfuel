import Foundation
import TokfuelCore

/// 受け取った値は古いことがあるので、そのまま出さずにここを通す。
public enum SnapshotReading {
    public static func day(_ date: Date, calendar: Calendar) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    public static func today(_ account: MacSnapshot.Account, now: Date, calendar: Calendar) -> MacSnapshot.Today? {
        account.today.day == day(now, calendar: calendar) ? account.today : nil
    }

    public static func tightest(_ account: MacSnapshot.Account, now: Date) -> LimitStatus.Window? {
        account.limits?.tightest(at: now)
    }

    /// Codex のように上限が利用のときしか更新されないものは、Mac が送った時刻より古い。
    public static func asOf(_ account: MacSnapshot.Account, writtenAt: Date) -> Date {
        guard let checkedAt = account.limits?.checkedAt, writtenAt.timeIntervalSince(checkedAt) > 1_800 else {
            return writtenAt
        }
        return checkedAt
    }

    public static func ageText(since: Date, now: Date) -> String {
        let seconds = max(now.timeIntervalSince(since), 0)
        switch seconds {
        case ..<60: return "たった今"
        case ..<3_600: return "\(Int(seconds / 60))分前"
        case ..<86_400: return "\(Int(seconds / 3_600))時間前"
        default: return "\(Int(seconds / 86_400))日前"
        }
    }
}
