import AppKit
import TokfuelCore

@objc @MainActor
public protocol MainMenuActions {
    func showUsage(_ sender: Any?)
    func showSettings(_ sender: Any?)
    func showAbout(_ sender: Any?)
    func exportCSV(_ sender: Any?)
    func reload(_ sender: Any?)
    func openHelp(_ sender: Any?)
    func sendFeedback(_ sender: Any?)
}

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
        _ = add("表示", [
            own("使用状況", #selector(MainMenuActions.showUsage), "0"),
            own("今すぐ更新", #selector(MainMenuActions.reload), "r")
        ])
        NSApp.windowsMenu = add("ウインドウ", [
            system("しまう", #selector(NSWindow.performMiniaturize), "m"),
            system("拡大／縮小", #selector(NSWindow.performZoom))
        ])
        NSApp.helpMenu = add("ヘルプ", [
            own("Tokfuel ヘルプ", #selector(MainMenuActions.openHelp), "?"),
            own("フィードバックを送る…", #selector(MainMenuActions.sendFeedback))
        ])
        return main
    }

    private static func system(_ title: String, _ action: Selector, _ key: String = "",
                               _ modifiers: NSEvent.ModifierFlags = .command) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.keyEquivalentModifierMask = modifiers
        return item
    }
}
