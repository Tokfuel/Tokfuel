import SwiftUI
import TokfuelCore
import TokfuelStore

struct LimitMeter: View {
    let fraction: Double
    var pace: Double?
    let color: Color
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(contrast == .increased ? AnyShapeStyle(.tertiary) : AnyShapeStyle(.quaternary))
                    .frame(height: 8)
                Capsule().fill(color)
                    .frame(width: fraction <= 0 ? 0 : max(width * min(fraction, 1), 8), height: 8)
                if let pace {
                    // 塗りの上を横切っても埋もれないよう、背景色の縁取りを敷く。
                    ZStack {
                        RoundedRectangle(cornerRadius: 1.5)
                            .fill(.background)
                            .frame(width: 4, height: 16)
                        RoundedRectangle(cornerRadius: 1)
                            .fill(.primary)
                            .frame(width: 2, height: 14)
                    }
                    .offset(x: min(max(width * pace - 2, 0), max(width - 4, 0)))
                }
            }
            .frame(height: 16)
        }
        .frame(height: 16)
        .accessibilityHidden(true)
    }
}

struct LimitRow: View {
    let window: LimitStatus.Window
    let showsRemaining: Bool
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

    private var accessibilitySummary: String {
        var parts: [String] = []
        if level == .over {
            parts.append("残りわずか")
        } else if level == .warning {
            parts.append("注意")
        }
        parts.append("\(showsRemaining ? "残り" : "使用") \(Int(percent.rounded()))%")
        if !resetText.isEmpty { parts.append(resetText) }
        if isAheadOfPace { parts.append("均等なペースより速く使っています") }
        return parts.joined(separator: "、")
    }

    var body: some View {
        // 列の幅を固定して、カードをまたいでも棒の長さを見比べられるようにする。
        // オレンジと赤は警告だけに使い、通常時はキャップと同じアクセント色にそろえる。
        HStack(spacing: 8) {
            Text(window.label)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.82)
                .frame(width: 74, alignment: .leading)
            LimitMeter(fraction: percent / 100, pace: pace, color: level.color ?? .accentColor)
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
            .frame(width: 76, alignment: .trailing)
            Text(resetText)
                .foregroundStyle(.secondary)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.9)
                .frame(width: 112, alignment: .trailing)
        }
        .font(.callout)
        .help(isAheadOfPace
              ? "目印より速いペースで使っています。このまま続けると、回復する前に尽きます。"
              : "縦の目印は、均等に使った場合の位置です。")
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(window.label)
        .accessibilityValue(accessibilitySummary)
    }
}
