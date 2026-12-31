import AppKit

/// The size of the sign-in window and what it says about the page it shows.
enum LoginWindow {
    static let smallest = NSSize(width: 480, height: 440)

    /// The content of the window when it opens. Sign-in pages are made for a wide window: the one of a gateway can have
    /// two columns, which are cut off or squeezed below about 1280 by 780. The rest is for the controls above and below.
    /// `screen` is what the screen leaves free.
    static func size(on screen: NSSize) -> NSSize {
        NSSize(
            width: max(smallest.width, min(1280, screen.width - 40)),
            height: max(smallest.height, min(880, screen.height - 68)))
    }

    /// The window when it opens. `isReleasedWhenClosed` is off: the program holds it.
    @MainActor
    static func make(on screen: NSSize) -> NSWindow {
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: size(on: screen)),
            styleMask: [.titled, .resizable, .closable, .miniaturizable], backing: .buffered, defer: false)
        window.title = "Che VPN"
        window.isReleasedWhenClosed = false
        window.contentMinSize = smallest
        return window
    }

    /// What the page is. It stays below the page while the line under it changes, and goes with the page.
    static let about = "這是 VPN 入口的網站登入，登入後由 Che VPN 建立通道，不需要另外開 Pulse Secure。"

    /// The row below the page.
    @MainActor
    static func foot(about: NSTextField, hint: NSTextField, button: NSButton) -> NSStackView {
        for label in [about, hint] {
            label.textColor = .secondaryLabelColor
            label.font = .systemFont(ofSize: 12)
            label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        }
        button.setContentCompressionResistancePriority(.required, for: .horizontal)
        let words = NSStackView(views: [about, hint])
        words.orientation = .vertical
        words.alignment = .leading
        words.spacing = 2
        let foot = NSStackView(views: [words, button])
        foot.spacing = 15
        return foot
    }

    /// The page is gone: the window keeps the line about what happens, and room for that.
    @MainActor
    static func withoutPage(_ window: NSWindow?, about: NSTextField) {
        about.isHidden = true
        window?.contentMinSize = NSSize(width: 460, height: 110)
        window?.setContentSize(NSSize(width: 540, height: 110))
    }

    /// What the window says while nothing is done before the person allowed the connection, at first and as a reminder.
    static let allowFirst =
        "這次連線不是你在終端機要求的，可能是 AI 工具。要自動登入請按右上方的「允許這次連線」，也可以自己在網站登入。"

    static func reminder(asks: Bool) -> String {
        asks ? allowFirst : "登入仍在等待確認。請在網站完成驗證，或取消這次連線。"
    }

    static func note(remember: Bool) -> String {
        (remember ? "已啟用記住登入。" : "本次使用私密視窗。") + "請在網站完成驗證，不要把密碼或驗證碼傳給 AI。"
    }
}
