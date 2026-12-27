import SwiftUI
import TokfuelCore
import TokfuelStore

struct LimitMeter: View {
    let fraction: Double
    var pace: Double?
    var level: BudgetLevel = .ok
    @Environment(\.colorSchemeContrast) private var contrast

    private var fillColor: Color {
        if let alertColor = level.color { return alertColor }
        // 正常なバーまで鮮やかな色で塗ると、本当に注意すべき警告色が埋もれる。
        return Color.primary.opacity(contrast == .increased ? 0.5 : 0.28)
    }

    var body: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Color.primary.opacity(contrast == .increased ? 0.18 : 0.08))
                    .frame(height: 6)
                Capsule()
                    .fill(fillColor)
                    .frame(width: fraction <= 0 ? 0 : max(width * min(fraction, 1), 6), height: 6)
                if let pace {
                    // 塗りの上を横切っても埋もれないよう、背景色の縁取りを敷く。
                    ZStack {
                        RoundedRectangle(cornerRadius: 1.5)
                            .fill(.background)
                            .frame(width: 4, height: 14)
                        RoundedRectangle(cornerRadius: 1)
                            .fill(.primary.opacity(0.75))
                            .frame(width: 1.5, height: 12)
                    }
                    .offset(x: min(max(width * pace - 2, 0), max(width - 4, 0)))
                }
            }
            .frame(height: 14)
        }
        .frame(height: 14)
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

    private var resetCompact: String {
        guard let date = window.resetsAt else { return "" }
        return date > now ? UsageText.duration(date.timeIntervalSince(now)) : "回復済"
    }

    private var resetFull: String {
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
        if !resetFull.isEmpty { parts.append(resetFull) }
        if isAheadOfPace { parts.append("均等なペースより速く使っています") }
        return parts.joined(separator: "、")
    }

    var body: some View {
        // 列の幅を固定して、アカウントをまたいでも棒の長さを見比べられるようにする。
        HStack(spacing: 8) {
            Text(window.label)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.82)
                .frame(width: 72, alignment: .leading)
            LimitMeter(fraction: percent / 100, pace: pace, level: level)
            HStack(spacing: 3) {
                if level != .ok {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(level.color ?? .primary)
                        .font(.caption2)
                }
                Text("\(Int(percent.rounded()))%")
                    .font(.subheadline.weight(level == .ok ? .medium : .semibold))
                    .foregroundStyle(level.color ?? .primary)
                    .monospacedDigit()
            }
            .frame(width: 54, alignment: .trailing)
            Text(resetCompact)
                .font(.caption)
                .foregroundStyle(.secondary)
                .monospacedDigit()
                .lineLimit(1)
                .frame(width: 74, alignment: .trailing)
        }
        .help(isAheadOfPace
              ? "目印より速いペースで使っています。このまま続けると、回復する前に尽きます。"
              : "縦の目印は、均等に使った場合の位置です。")
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(window.label)
        .accessibilityValue(accessibilitySummary)
    }
}
