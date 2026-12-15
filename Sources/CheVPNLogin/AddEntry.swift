import AppKit
import VPNCore

/// The add mode of the login program: one dialog in which the person pastes the address of a VPN entry.
/// The address is validated and stored here. The caller learns the outcome from the exit status
/// (0 added, 3 already configured, 2 cancelled, 4 timed out, 5 limit reached, 6 another dialog is open)
/// and, for 0 and 3, the identifier on standard output. The address is never printed.
@MainActor
enum AddDialog {
    /// The dialog closes by itself this long after it opened, however often it asked again.
    static let lifetime: TimeInterval = 120

    static func run() -> Never {
        // A caller that stopped reading must not end this program between storing and exiting.
        signal(SIGPIPE, SIG_IGN)
        let store = Store.local
        let lock: Lease
        do {
            guard let held = try AddEntry.lock(store) else { exit(6) }
            lock = held
        } catch { exit(1) }
        // Started as a plain executable, not through LaunchServices: without this the dialog can open behind
        // the window the person is looking at.
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        app.mainMenu = MainMenu.make()
        let status = withExtendedLifetime(lock) { ask(store, until: Date(timeIntervalSinceNow: lifetime)) }
        exit(status)
    }

    /// Asks until there is an outcome, and returns the exit status for it.
    private static func ask(_ store: Store, until deadline: Date) -> Int32 {
        var refused = ""
        while true {
            let remaining = deadline.timeIntervalSinceNow
            guard remaining > 0 else { return 4 }
            let alert = NSAlert()
            alert.messageText = "新增 VPN 連線"
            alert.informativeText =
                refused
                + "請貼上 VPN 的 HTTPS 登入網址。請確認網址來自提供這項服務的單位，不要使用來源不明的網址。\n\n這裡只收網址，請勿輸入帳號、密碼或驗證碼。網址只存在這台 Mac，不會傳給 AI。"
            let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 380, height: 24))
            field.placeholderString = "https://"
            alert.accessoryView = field
            alert.addButton(withTitle: "新增")
            alert.addButton(withTitle: "取消").keyEquivalent = "\u{1b}"
            alert.window.initialFirstResponder = field
            alert.window.level = .floating
            let timer = Timer(timeInterval: remaining, repeats: false) { _ in
                MainActor.assumeIsolated { NSApp.abortModal() }
            }
            RunLoop.main.add(timer, forMode: .common)
            NSApp.activate()
            let response = alert.runModal()
            timer.invalidate()
            if response == .abort { return 4 }
            guard response == .alertFirstButtonReturn else { return 2 }
            switch try? AddEntry.submit(field.stringValue, store: store) {
            case .added(let id):
                print(id)
                return 0
            case .existing(let id):
                print(id)
                return 3
            case .limit: return 5
            case .invalid:
                refused = "剛才的網址無法使用。只接受 https:// 開頭的登入網址：主機要寫完整名稱（例如 vpn.example.org）；有連接埠時要在 1 到 65535 之間；路徑只能有英文字母、數字與 . _ ~ - /，不能有連續的 / 或 .. 這種段落；也不能含有帳號、密碼、問號之後的參數或 # 之後的片段。\n\n"
            case nil: return 1
            }
        }
    }
}
