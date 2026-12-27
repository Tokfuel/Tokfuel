import AppKit
import TokfuelCore

@objc @MainActor
public protocol MainMenuActions {
    func showUsage(_ sender: Any?)
    func showSettings(_ sender: Any?)
    func showAbout(_ sender: Any?)
    func exportCSV(_ sender: Any?)
    func reload(_ sender: Any?)
    func goBack(_ sender: Any?)
    func goForward(_ sender: Any?)
    func goToCurrent(_ sender: Any?)
    func showUnit(_ sender: NSMenuItem)
    func openHelp(_ sender: Any?)
}

/// ウインドウでできることは、すべてここからもできるようにする。
@MainActor
public enum MainMenu {
    public static func make(target: any MainMenuActions) -> NSMenu {
        let main = NSMenu()
        func add(_ title: String, _ items: [NSMenuItem]) -> NSMenu {
            let menu = NSMenu(title: title)
            menu.items = items
            let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            item.submenu = menu
            main.addItem(item)
            return menu
        }
        func own(_ title: String, _ action: Selector, _ key: String = "",
                 _ modifiers: NSEvent.ModifierFlags = .command) -> NSMenuItem {
            let item = system(title, action, key, modifiers)
            item.target = target
            return item
        }

        let services = NSMenuItem(title: "サービス", action: nil, keyEquivalent: "")
        services.submenu = NSMenu(title: "サービス")
        NSApp.servicesMenu = services.submenu
        _ = add("Tokfuel", [
            own("Tokfuel について", #selector(MainMenuActions.showAbout)),
            .separator(),
            own("設定…", #selector(MainMenuActions.showSettings), ","),
            .separator(),
            services,
            .separator(),
            system("Tokfuel を非表示", #selector(NSApplication.hide), "h"),
            system("ほかを非表示", #selector(NSApplication.hideOtherApplications), "h", [.command, .option]),
            system("すべてを表示", #selector(NSApplication.unhideAllApplications)),
            .separator(),
            system("Tokfuel を終了", #selector(NSApplication.terminate), "q")
        ])
        _ = add("ファイル", [
            system("閉じる", #selector(NSWindow.performClose), "w"),
            .separator(),
            own("CSV として書き出す…", #selector(MainMenuActions.exportCSV), "e", [.command, .shift])
        ])
        _ = add("編集", [
            system("取り消す", Selector(("undo:")), "z"),
            system("やり直す", Selector(("redo:")), "z", [.command, .shift]),
            .separator(),
            system("カット", #selector(NSText.cut), "x"),
            system("コピー", #selector(NSText.copy(_:)), "c"),
            system("ペースト", #selector(NSText.paste), "v"),
            system("すべてを選択", #selector(NSText.selectAll), "a")
        ])
        let units = UsagePeriod.Unit.allCases.enumerated().map { index, unit in
            let item = own(unit.label, #selector(MainMenuActions.showUnit), "\(index + 1)")
            item.tag = index
            return item
        }
        _ = add("表示", units + [
            .separator(),
            own("前の期間", #selector(MainMenuActions.goBack), "["),
            own("次の期間", #selector(MainMenuActions.goForward), "]"),
            own("現在の期間", #selector(MainMenuActions.goToCurrent), "t"),
            .separator(),
            own("再読み込み", #selector(MainMenuActions.reload), "r"),
            .separator(),
            system("フルスクリーンにする", #selector(NSWindow.toggleFullScreen), "f", [.command, .control])
        ])
        NSApp.windowsMenu = add("ウインドウ", [
            system("しまう", #selector(NSWindow.performMiniaturize), "m"),
            system("拡大／縮小", #selector(NSWindow.performZoom)),
            .separator(),
            own("使用状況", #selector(MainMenuActions.showUsage), "0")
        ])
        NSApp.helpMenu = add("ヘルプ", [own("Tokfuel ヘルプ", #selector(MainMenuActions.openHelp), "?")])
        return main
    }

    private static func system(_ title: String, _ action: Selector, _ key: String = "",
                               _ modifiers: NSEvent.ModifierFlags = .command) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.keyEquivalentModifierMask = modifiers
        return item
    }
}
