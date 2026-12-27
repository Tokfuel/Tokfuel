import AppKit
import TokfuelCore
import TokfuelStore

/// 予算を決めると給油機がタンクになり、残りのぶんだけ満ちて見える。
public enum MenuBarImage {
    public static let side: CGFloat = 16

    public static func statusItem(for budget: BudgetStatus?) -> NSImage {
        let description = budget.map { "Tokfuel、\($0.title)は\($0.summary)" } ?? "Tokfuel"
        let image: NSImage
        switch budget?.level {
        case .over:
            // 空のタンクは薄い輪郭だけになり、いちばん伝えたい状態がいちばん目立たなくなる。
            image = tank(fraction: 1, color: .systemRed)
        case .warning:
            image = tank(fraction: budget?.remainingFraction ?? 1, color: .systemOrange)
        case .ok, nil:
            // 黒の濃淡だけで描けば、メニューバーの明暗と選択中の反転はシステムが面倒を見る。
            image = tank(fraction: budget?.remainingFraction ?? 1, color: .black)
            image.isTemplate = true
        }
        image.accessibilityDescription = description
        return image
    }

    private static func tank(fraction: Double, color: NSColor) -> NSImage {
        let glyph = NSImage(systemSymbolName: "fuelpump.fill", accessibilityDescription: nil)
        glyph?.size = NSSize(width: side, height: side)
        return NSImage(size: NSSize(width: side, height: side), flipped: false) { rect in
            glyph?.draw(in: rect)
            // sourceIn は掛け算なので、一度薄くした上を濃く塗り直しても戻らない。下と上を 1 回ずつ塗り分ける。
            let split = rect.height * min(max(fraction, 0), 1)
            let (full, empty) = rect.divided(atDistance: split, from: .minYEdge)
            color.set()
            full.fill(using: .sourceIn)
            color.withAlphaComponent(0.35).set()
            empty.fill(using: .sourceIn)
            return true
        }
    }
}
