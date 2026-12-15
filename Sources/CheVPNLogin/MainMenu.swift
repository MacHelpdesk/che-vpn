import AppKit

/// The menu of both windows of this program. Without an edit menu, ⌘V does nothing in a text field.
@MainActor
enum MainMenu {
    static func make() -> NSMenu {
        let main = NSMenu()
        let app = main.addItem(withTitle: "Che VPN", action: nil, keyEquivalent: "")
        let appMenu = NSMenu()
        appMenu.addItem(
            withTitle: "結束 Che VPN", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        app.submenu = appMenu
        let edit = main.addItem(withTitle: "編輯", action: nil, keyEquivalent: "")
        let commands = NSMenu(title: "編輯")
        for (name, selector, key) in [
            ("還原", "undo:", "z"), ("剪下", "cut:", "x"), ("拷貝", "copy:", "c"),
            ("貼上", "paste:", "v"), ("全選", "selectAll:", "a"),
        ] {
            commands.addItem(withTitle: name, action: Selector(selector), keyEquivalent: key)
        }
        edit.submenu = commands
        return main
    }
}
