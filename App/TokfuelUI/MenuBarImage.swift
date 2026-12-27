import AppKit
import TokfuelCore
import TokfuelStore

public enum MenuBarImage {
    private static let height: CGFloat = 18
    private static let glyphSide: CGFloat = 12
    private static let warningSide: CGFloat = 9
    private static let gap: CGFloat = 3
    private static let spacing: CGFloat = 9

    @MainActor
    public static func make(_ store: UsageStore) -> NSImage {
        make(items: store.menuBarItems, capLevel: store.worstCapLevel) { store.settings.name(of: $0) }
    }

    static func make(items: [UsageStore.MenuBarItem], capLevel: BudgetLevel,
                     name: (UsageAccount) -> String) -> NSImage {
        let isPlain = capLevel == .ok && items.allSatisfy { $0.level == .ok }
        // 色を使わない間はテンプレートにして、メニューバーの明暗や選択中の反転をシステムに任せる。
        let ink = isPlain ? NSColor.black : .labelColor
        var parts = items.map { part($0, ink: ink) }
        if capLevel != .ok {
            parts.insert(symbol("exclamationmark.triangle.fill", color: color(capLevel, ink)), at: 0)
        } else if parts.isEmpty {
            parts = [symbol("fuelpump.fill", side: 16, color: ink)]
        }
        let width = parts.map(\.width).reduce(0, +) + spacing * CGFloat(parts.count - 1)
        let image = NSImage(size: NSSize(width: ceil(width), height: height), flipped: false) { _ in
            var x: CGFloat = 0
            for part in parts {
                part.draw(x)
                x += part.width + spacing
            }
            return true
        }
        image.isTemplate = isPlain
        let values = items.map { item in
            let state = item.level == .over ? "（残りわずか）" : item.level == .warning ? "（注意）" : ""
            return "\(name(item.account)) \(item.text)\(state)"
        }
        let warning = capLevel == .over ? ["キャップを超えています"] : capLevel == .warning ? ["キャップに近づいています"] : []
        image.accessibilityDescription = (["Tokfuel"] + warning + values).joined(separator: "、")
        return image
    }

    private struct Part {
        let width: CGFloat
        let draw: (_ x: CGFloat) -> Void
    }

    private static func color(_ level: BudgetLevel, _ ink: NSColor) -> NSColor {
        level == .over ? .systemRed : level == .warning ? .systemOrange : ink
    }

    private static func symbol(_ name: String, side: CGFloat = glyphSide, color: NSColor) -> Part {
        let glyph = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: side, weight: .semibold)
                .applying(.init(paletteColors: [color])))
        let size = glyph?.size ?? .zero
        let scale = min(side / max(size.width, 1), side / max(size.height, 1), 1)
        let fitted = NSSize(width: size.width * scale, height: size.height * scale)
        return Part(width: side) { x in
            glyph?.draw(in: NSRect(x: x + (side - fitted.width) / 2, y: (height - fitted.height) / 2,
                                   width: fitted.width, height: fitted.height))
        }
    }

    private static func part(_ item: UsageStore.MenuBarItem, ink: NSColor) -> Part {
        let glyph = symbol(item.account.agent.symbolName, color: ink)
        let mark = item.mark.map {
            NSAttributedString(string: $0, attributes: [
                .font: NSFont.systemFont(ofSize: 9, weight: .bold), .foregroundColor: ink])
        }
        let head = glyph.width + (mark.map { ceil($0.size().width) + 1 } ?? 0) + gap
        let tint = color(item.level, ink)
        let font = NSFont.monospacedDigitSystemFont(ofSize: item.gauge == nil ? 12 : 10.5, weight: .semibold)
        let text = NSAttributedString(string: item.text, attributes: [.font: font, .foregroundColor: tint])
        let size = text.size()
        // 色だけに頼らず警告を見分けられるよう、残りが少ない項目には小さな三角印も添える。
        let alertBadge = item.level == .ok ? nil : NSImage(systemSymbolName: "exclamationmark.triangle.fill",
                                                           accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: warningSide, weight: .bold)
                .applying(.init(paletteColors: [tint])))
        let badgeLead = alertBadge == nil ? 0 : warningSide + 2
        // 桁が変わっても隣のアイコンが動かないよう、割合の幅は 3 桁ぶんで固定する。
        let baseWidth = item.gauge == nil ? size.width
            : ceil(("100%" as NSString).size(withAttributes: [.font: font]).width)
        let slotWidth = max(baseWidth, badgeLead + ceil(size.width))
        return Part(width: head + slotWidth) { x in
            glyph.draw(x)
            mark?.draw(at: NSPoint(x: x + glyph.width + 1, y: 3))
            let left = x + head
            guard let gauge = item.gauge else {
                text.draw(at: NSPoint(x: left, y: (height - size.height) / 2))
                return
            }
            let textY = height - size.height + 1
            if let alertBadge {
                let badgeSize = alertBadge.size
                let scale = min(warningSide / max(badgeSize.width, 1), warningSide / max(badgeSize.height, 1), 1)
                let fitted = NSSize(width: badgeSize.width * scale, height: badgeSize.height * scale)
                alertBadge.draw(in: NSRect(x: left, y: textY + (size.height - fitted.height) / 2 - 0.5,
                                           width: fitted.width, height: fitted.height))
            }
            text.draw(at: NSPoint(x: left + badgeLead, y: textY))
            let track = NSRect(x: left, y: 1, width: slotWidth, height: 3)
            tint.withAlphaComponent(0.3).setFill()
            NSBezierPath(roundedRect: track, xRadius: 1.5, yRadius: 1.5).fill()
            tint.setFill()
            var fill = track
            fill.size.width = gauge <= 0 ? 0 : max(track.width * min(gauge, 1), 3)
            NSBezierPath(roundedRect: fill, xRadius: 1.5, yRadius: 1.5).fill()
        }
    }
}
