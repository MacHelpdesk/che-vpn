import AppKit
import VPNCore

/// The add mode of the login program: one dialog in which the person pastes the address of a VPN entry and, when
/// they like, gives the connection a name. Both are validated and stored here. The caller learns the outcome from the exit status (`AddExit`) and, for
/// an address that is configured now, the identifier on standard output. The address is never printed.
@MainActor
enum AddDialog {
    /// The dialog closes by itself two minutes after it opened, however often it asked again. Not a date: that would
    /// move when the clock of the computer is set.
    static func deadline(from start: ContinuousClock.Instant) -> ContinuousClock.Instant {
        start.advanced(by: .seconds(120))
    }

    /// Whether the dialog has to close. The time itself counts as over.
    nonisolated static func isOver(_ deadline: ContinuousClock.Instant, now: ContinuousClock.Instant = .now) -> Bool { now >= deadline }

    /// What the dialog says before it asks again: every rule of the validation.
    static var refusal: String { "剛才的網址無法使用。" + Endpoint.rules + "\n\n" }

    /// What the dialog says before it asks again after a name it did not accept: every rule of a name.
    static var nameRefusal: String { "剛才的名稱無法使用，網址也還沒有儲存。" + ProfileName.rules + "\n\n" }

    /// The dialog as the program shows it each time it asks: its text, which begins with a refusal when there is
    /// one, the two fields below the text, the two buttons, and the field that takes the keyboard. Put together
    /// here and not in the loop that runs the window, so that a test can read it.
    static func dialog(refused: String, address: String, name: String) -> (
        alert: NSAlert, address: NSTextField, name: NSTextField
    ) {
        let alert = NSAlert()
        alert.messageText = "新增 VPN 連線"
        alert.informativeText =
            refused
            + "請貼上 VPN 的 HTTPS 登入網址。請確認網址來自提供這項服務的單位，不要使用來源不明的網址。\n\n這裡只收網址與名稱，請勿輸入帳號、密碼或驗證碼。網址只存在這台 Mac，不會傳給 AI。\n\n"
            + nameNote
        let fields = fields(address: address, name: name)
        alert.accessoryView = fields.view
        alert.addButton(withTitle: "新增")
        alert.addButton(withTitle: "取消").keyEquivalent = "\u{1b}"
        alert.window.initialFirstResponder = fields.first
        alert.window.level = .floating
        return (alert, fields.address, fields.name)
    }

    /// The two fields of the dialog, the address above the name, each below its label, in the view the dialog shows.
    /// A placeholder goes away when something is typed: the label still says which field it is.
    /// `first` is the field that takes the keyboard when the window opens.
    static func fields(address: String, name: String) -> (
        view: NSView, address: NSTextField, name: NSTextField, first: NSTextField
    ) {
        let field = NSTextField(frame: NSRect(x: 0, y: 54, width: 380, height: 24))
        field.placeholderString = "https://"
        field.stringValue = address
        let nameField = NSTextField(frame: NSRect(x: 0, y: 0, width: 380, height: 24))
        nameField.placeholderString = "名稱（選填），例如單位的簡稱"
        nameField.stringValue = name
        field.nextKeyView = nameField
        nameField.nextKeyView = field
        let view = NSView(frame: NSRect(x: 0, y: 0, width: 380, height: 98))
        for (field, title) in [(field, "登入網址"), (nameField, "名稱（選填，會顯示給 AI）")] {
            let label = NSTextField(labelWithString: title)
            label.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
            label.frame = NSRect(x: 0, y: field.frame.maxY + 3, width: 380, height: 16)
            field.setAccessibilityTitleUIElement(label)
            view.addSubview(label)
            view.addSubview(field)
        }
        return (view, field, nameField, field)
    }

    /// What the two fields show when the dialog asks again.
    /// After a refused name the address stays: it was accepted, and nobody types it twice. After a refused address
    /// the field is empty again, as it always was: a refused text can be anything, a password included.
    static func shownNext(after result: AddResult, address: String, name: String) -> (address: String, name: String) {
        (result == .invalidName ? address : "", name)
    }

    /// What the dialog says about the optional name.
    static let nameNote = "名稱是選填的，會顯示給 AI，方便分辨是哪一組連線；請勿在名稱裡放網址、帳號或密碼。"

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
        let end = deadline(from: .now)
        let status = withExtendedLifetime(lock) { ask(store, until: end) { modal($0.alert, until: end) } }
        exit(status.rawValue)
    }

    typealias Made = (alert: NSAlert, address: NSTextField, name: NSTextField)

    /// Shows the dialog as a modal window and returns the answer, or `.abort` when its time is over.
    static func modal(_ alert: NSAlert, until deadline: ContinuousClock.Instant) -> NSApplication.ModalResponse {
        // Looked at every second, not set once for the rest of the time: a timer stands still while the
        // computer sleeps, and the clock of the deadline does not.
        let timer = Timer(timeInterval: 1, repeats: true) { _ in
            if isOver(deadline) { MainActor.assumeIsolated { NSApp.abortModal() } }
        }
        RunLoop.main.add(timer, forMode: .common)
        NSApp.activate()
        let response = alert.runModal()
        timer.invalidate()
        return response
    }

    /// Asks until there is an outcome. `present` shows one dialog and returns the answer: the program gives
    /// `modal`, a test gives a function that answers without a window.
    static func ask(
        _ store: Store, until deadline: ContinuousClock.Instant, present: (Made) -> NSApplication.ModalResponse
    ) -> AddExit {
        var refused = ""
        var address = ""
        var name = ""
        while true {
            guard !isOver(deadline) else { return .timedOut }
            // What `shownNext` decided when the dialog asks again.
            let made = dialog(refused: refused, address: address, name: name)
            let response = present(made)
            // The person can submit in the second before the timer looks: the time is looked at again.
            if response == .abort || isOver(deadline) { return .timedOut }
            guard response == .alertFirstButtonReturn else { return .cancelled }
            let typed = (address: made.address.stringValue, name: made.name.stringValue)
            guard let result = try? AddEntry.submit(typed.address, name: typed.name, store: store) else { return .failed }
            (address, name) = shownNext(after: result, address: typed.address, name: typed.name)
            switch result {
            case .added(let id), .existing(let id): print(id)
            case .limit: break
            case .invalid: refused = refusal
            case .invalidName: refused = nameRefusal
            }
            if let exit = result.exit { return exit }
        }
    }
}
