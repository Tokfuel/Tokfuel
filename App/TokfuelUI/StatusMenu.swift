import AppKit
import SwiftUI
import TokfuelCore
import TokfuelSettings
import TokfuelStore

/// メニューバーのアイコンから開くメニュー。バッテリーのメニューと同じく「今の状態 → 主な原因 → 詳しく見る」の順に置く。
@MainActor
public final class StatusMenu: NSObject, NSMenuDelegate {
    public let menu = NSMenu()
    private let store: UsageStore
    private let updater: UpdateChecker
    private let onOpenUsage: (UsageLedger.Row.ID?) -> Void
    private let onOpenSettings: () -> Void

    static let width: CGFloat = 280
    private static let projectLimit = 3

    public init(store: UsageStore, updater: UpdateChecker,
                onOpenUsage: @escaping (UsageLedger.Row.ID?) -> Void,
                onOpenSettings: @escaping () -> Void) {
        self.store = store
        self.updater = updater
        self.onOpenUsage = onOpenUsage
        self.onOpenSettings = onOpenSettings
        super.init()
        menu.delegate = self
        menu.autoenablesItems = false
    }

    public func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        menu.addItem(summaryItem())
        addProblems()
        addProjects()
        menu.addItem(.separator())
        menu.addItem(item("使用状況を表示", #selector(openUsage(_:))))
        menu.addItem(item("設定…", #selector(openSettings)))
        menu.addItem(.separator())
        addUpdate()
        menu.addItem(item("Tokfuel を終了", #selector(quit)))
    }

    public func menuWillOpen(_ menu: NSMenu) { UsageEventLog.shared.log(.menuOpen) }

    private func summaryItem() -> NSMenuItem {
        let view = NSHostingView(rootView: TodaySummary(store: store))
        view.frame.size = view.fittingSize
        // ほかの項目が長くてメニューが広がったとき、金額が右端から離れないように一緒に伸びる。
        view.autoresizingMask = .width
        let item = NSMenuItem()
        item.view = view
        return item
    }

    private func addProblems() {
        let problems = Agent.allCases.compactMap { agent in store.problems[agent].map { (agent, $0) } }
        guard !problems.isEmpty else { return }
        menu.addItem(.separator())
        for (agent, problem) in problems {
            let title = problem.isResolvedBySigningIn
                ? "\(agent.displayName) にサインイン…" : "\(agent.displayName) を取得できません"
            let item = item(title, #selector(resolveProblem))
            item.image = NSImage(systemSymbolName: "exclamationmark.triangle", accessibilityDescription: "注意")
            item.toolTip = store.problemDescription(for: agent)
            item.isEnabled = problem.isResolvedBySigningIn
            menu.addItem(item)
        }
    }

    private func addProjects() {
        let rows = store.topProjectsToday(limit: Self.projectLimit)
        guard !rows.isEmpty else { return }
        menu.addItem(.separator())
        menu.addItem(.sectionHeader(title: "今日コストの大きいプロジェクト"))
        for row in rows {
            let item = item(row.title, #selector(openUsage(_:)))
            item.attributedTitle = Self.title(row.title, amount: Money.formatAligned(row.cost))
            item.representedObject = row.id
            item.toolTip = row.id
            menu.addItem(item)
        }
    }

    private func addUpdate() {
        guard let update = updater.available else { return }
        switch updater.phase {
        case .working:
            let item = item("アップデート中…", #selector(installUpdate))
            item.isEnabled = false
            menu.addItem(item)
        case .failed(let message):
            let item = item("アップデートをやり直す", #selector(installUpdate))
            item.toolTip = message
            menu.addItem(item)
        case .idle:
            menu.addItem(item("バージョン \(update.version) にアップデート", #selector(installUpdate)))
        }
    }

    /// 金額の桁を縦にそろえて比べられるよう、右端のタブに等幅の数字で置く。
    static func title(_ name: String, amount: String) -> NSAttributedString {
        let font = NSFont.menuFont(ofSize: 0)
        let digits = NSFont.monospacedDigitSystemFont(ofSize: font.pointSize, weight: .regular)
        let style = NSMutableParagraphStyle()
        style.tabStops = [NSTextTab(textAlignment: .right, location: width - 28)]
        style.lineBreakMode = .byTruncatingMiddle
        let nameWidth = width - 28 - ceil((amount as NSString).size(withAttributes: [.font: digits]).width) - 12
        let result = NSMutableAttributedString(
            string: truncated(name, to: nameWidth, font: font) + "\t", attributes: [.font: font])
        result.append(NSAttributedString(string: amount, attributes: [.font: digits]))
        result.addAttribute(.paragraphStyle, value: style, range: NSRange(location: 0, length: result.length))
        return result
    }

    /// 長い名前がタブの位置を越えると、金額が次の行へ落ちてしまう。
    private static func truncated(_ text: String, to width: CGFloat, font: NSFont) -> String {
        func fits(_ text: String) -> Bool { (text as NSString).size(withAttributes: [.font: font]).width <= width }
        guard !fits(text) else { return text }
        var kept = text
        while !kept.isEmpty, !fits(kept + "…") { kept.removeLast() }
        return kept + "…"
    }

    private func item(_ title: String, _ action: Selector) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        return item
    }

    @objc private func openUsage(_ sender: NSMenuItem) { onOpenUsage(sender.representedObject as? String) }
    @objc private func openSettings() { onOpenSettings() }
    @objc private func installUpdate() { updater.installOffered() }
    @objc private func resolveProblem() { CursorApp.open() }
    @objc private func quit() { NSApp.terminate(nil) }
}

/// サインインは Cursor 自身の画面に任せる。Tokfuel は次の更新で新しいセッションを拾うだけ。
enum CursorApp {
    static func open() {
        guard let url = NSWorkspace.shared.urlForApplication(
            withBundleIdentifier: "com.todesktop.230313mzl4w4u92") else { return }
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
    }
}

struct TodaySummary: View {
    @ObservedObject var store: UsageStore

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline) {
                    Text("今日のコスト").font(.headline)
                    Spacer()
                    Text(store.isCostUnknown ? "—" : Money.format(store.todayCost))
                        .font(.title2.weight(.semibold))
                        .monospacedDigit()
                }
                Group {
                    if !store.hasLoaded {
                        Text("読み込み中…")
                    } else if !store.hasDetectedAgents {
                        Text("対応するエージェントが見つかりません")
                    } else if let comparison = store.todayComparison {
                        ComparisonText(comparison: comparison)
                    }
                }
                .font(.callout)
                .foregroundStyle(.secondary)
            }
            if let budget = store.dailyBudget { BudgetMeter(status: budget) }
            if let budget = store.monthlyBudget { BudgetMeter(status: budget) }
        }
        .padding(.leading, 14)
        // メニューはショートカットを書く列を右に空けるので、下に並ぶ金額と右端をそろえる。
        .padding(.trailing, 38)
        .padding(.vertical, 8)
        .frame(minWidth: StatusMenu.width, maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }
}
