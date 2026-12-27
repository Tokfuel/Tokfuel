import SwiftUI
import TokfuelCore
import TokfuelStore

/// 残り（または使用量）の棒。縦の目印は、期間の経過に合わせて均等に使った場合の位置。
struct LimitMeter: View {
    let fraction: Double
    var pace: Double?
    let color: Color

    var body: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            ZStack(alignment: .leading) {
                Capsule().fill(.quaternary).frame(height: 8)
                Capsule().fill(color)
                    .frame(width: fraction <= 0 ? 0 : max(width * min(fraction, 1), 8), height: 8)
                if let pace {
                    RoundedRectangle(cornerRadius: 1)
                        .fill(.primary)
                        .frame(width: 2, height: 14)
                        .offset(x: min(max(width * pace - 1, 0), width - 2))
                }
            }
            .frame(height: 14)
        }
        .frame(height: 14)
    }
}

struct LimitRow: View {
    let window: LimitStatus.Window
    let showsRemaining: Bool
    let color: Color
    let now: Date

    private var level: BudgetLevel { UsageStore.level(of: window, at: now) }
    private var remaining: Double { window.remaining(at: now) }
    private var percent: Double { showsRemaining ? remaining : window.used(at: now) }

    private var pace: Double? {
        window.timeLeft(at: now).map { showsRemaining ? $0 : 1 - $0 }
    }

    private var isAheadOfPace: Bool {
        window.timeLeft(at: now).map { remaining < $0 * 100 - 5 } ?? false
    }

    private var resetText: String {
        guard let date = window.resetsAt else { return "" }
        return date > now ? "\(UsageText.duration(date.timeIntervalSince(now)))後に回復" : "回復済み"
    }

    var body: some View {
        // 列の幅を固定して、カードをまたいでも棒の長さを見比べられるようにする。
        HStack(spacing: 10) {
            Text(window.label)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .frame(width: 58, alignment: .leading)
            LimitMeter(fraction: percent / 100, pace: pace, color: level.color ?? color)
            HStack(spacing: 3) {
                if level != .ok {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(level.color ?? .primary)
                        .imageScale(.small)
                }
                Text("\(showsRemaining ? "残り" : "使用") \(Int(percent.rounded()))%")
                    .fontWeight(.semibold)
                    .monospacedDigit()
            }
            .frame(width: 80, alignment: .trailing)
            Text(resetText)
                .foregroundStyle(.secondary)
                .monospacedDigit()
                .lineLimit(1)
                .frame(width: 112, alignment: .trailing)
        }
        .font(.callout)
        .help(isAheadOfPace
              ? "目印より速いペースで使っています。このまま続けると、回復する前に尽きます。"
              : "縦の目印は、均等に使った場合の位置です。")
        .accessibilityElement(children: .combine)
        .accessibilityValue(isAheadOfPace ? "均等なペースより速く使っています" : "")
    }
}
