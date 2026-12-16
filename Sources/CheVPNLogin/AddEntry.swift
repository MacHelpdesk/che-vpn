import AppKit
import VPNCore

/// The add mode of the login program: one dialog in which the person pastes the address of a VPN entry.
/// The address is validated and stored here. The caller learns the outcome from the exit status (`AddExit`) and, for
/// an address that is configured now, the identifier on standard output. The address is never printed.
@MainActor
enum AddDialog {
    /// The dialog closes by itself two minutes after it opened, however often it asked again. Not a date: that would
    /// move when the clock of the computer is set.
    static func deadline(from start: ContinuousClock.Instant) -> ContinuousClock.Instant {
        start.advanced(by: .seconds(120))
    }

    static func run() -> Never {
        // A caller that stopped reading must not end this program between storing and exiting.
        signal(SIGPIPE, SIG_IGN)
        let store = Store.local
        let lock: Lease
        do {
            guard let held = try AddEntry.lock(store) else { exit(AddExit.busy.rawValue) }
            lock = held
        } catch { exit(AddExit.failed.rawValue) }
        // Started as a plain executable, not through LaunchServices: without this the dialog can open behind
        // the window the person is looking at.
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        app.mainMenu = MainMenu.make()
        let status = withExtendedLifetime(lock) { ask(store, until: deadline(from: .now)) }
        exit(status.rawValue)
    }

    /// Asks until there is an outcome.
    private static func ask(_ store: Store, until deadline: ContinuousClock.Instant) -> AddExit {
        var refused = ""
        while true {
            let remaining = (deadline - .now) / .seconds(1)
            guard remaining > 0 else { return .timedOut }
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
            // The timer can be late, after the computer slept for one: the time is looked at again.
            if response == .abort || ContinuousClock.now >= deadline { return .timedOut }
            guard response == .alertFirstButtonReturn else { return .cancelled }
            guard let result = try? AddEntry.submit(field.stringValue, store: store) else { return .failed }
            switch result {
            case .added(let id), .existing(let id): print(id)
            case .limit: break
            case .invalid: refused = "剛才的網址無法使用。" + Endpoint.rules + "\n\n"
            }
            if let exit = result.exit { return exit }
        }
    }
}
