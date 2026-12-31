import AppKit
import Testing

@testable import CheVPNLogin

// spectra-scenario: sign-in-window / The sign-in window opens
// spectra-scenario: sign-in-window / The sign-in window opens / size of the sign-in window
@MainActor
@Test func theSignInWindowIsAsWideAsASignInPageNeeds() {
    // What the screen leaves free, and the content of the window.
    let rows: [((Double, Double), (Double, Double))] = [
        ((1920, 1055), (1280, 880)), ((1728, 1079), (1280, 880)), ((1512, 945), (1280, 877)),
        ((1470, 860), (1280, 792)), ((1280, 775), (1240, 707)), ((1024, 640), (984, 572)), ((300, 200), (480, 440)),
    ]
    for (screen, content) in rows {
        let size = LoginWindow.size(on: NSSize(width: screen.0, height: screen.1))
        #expect(size == NSSize(width: content.0, height: content.1), "\(screen)")
        // The window the program opens.
        let window = LoginWindow.make(on: NSSize(width: screen.0, height: screen.1))
        #expect(window.contentView?.frame.size == size && window.contentMinSize == NSSize(width: 480, height: 440))
        #expect(window.styleMask.isSuperset(of: [.resizable, .closable]) && window.title == "Che VPN")
    }
}

// spectra-scenario: sign-in-window / The sign-in window opens / what the sign-in window says
@MainActor
@Test func theSignInWindowSaysWhatThePageIs() throws {
    let hint = NSTextField(wrappingLabelWithString: "")
    let button = NSButton(title: "取消連線", target: nil, action: nil)
    let about = NSTextField(wrappingLabelWithString: LoginWindow.about)
    let foot = LoginWindow.foot(about: about, hint: hint, button: button)
    func labels() -> [NSTextField] {
        func below(_ view: NSView) -> [NSView] { [view] + view.subviews.flatMap(below) }
        return below(foot).compactMap { $0 as? NSTextField }
    }
    // The other line changes while the person signs in. This one stays.
    for text in [LoginWindow.note(remember: true), LoginWindow.note(remember: false), LoginWindow.reminder(asks: true), LoginWindow.reminder(asks: false)] {
        hint.stringValue = text
        let shown = labels().map(\.stringValue)
        #expect(shown == [LoginWindow.about, text])
    }
    for part in ["VPN 入口的網站登入", "Che VPN 建立", "不需要另外開 Pulse Secure"] { #expect(LoginWindow.about.contains(part), "\(part)") }
    #expect(LoginWindow.note(remember: true).contains("已啟用記住登入") && LoginWindow.note(remember: false).contains("私密視窗"))
    #expect([true, false].allSatisfy { LoginWindow.note(remember: $0).contains("AI") })
    // In the smallest window every line is whole, and the button too.
    hint.stringValue = LoginWindow.note(remember: false)
    foot.translatesAutoresizingMaskIntoConstraints = false
    let root = NSView(frame: NSRect(origin: .zero, size: LoginWindow.smallest))
    root.addSubview(foot)
    NSLayoutConstraint.activate([
        foot.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 18),
        foot.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -18),
        foot.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -12),
    ])
    root.layoutSubtreeIfNeeded()
    for label in labels() {
        let needed = try #require(label.cell).cellSize(forBounds: NSRect(x: 0, y: 0, width: label.frame.width, height: 1000))
        #expect(label.frame.height >= needed.height - 1, "\(label.stringValue)")
    }
    #expect(button.frame.width >= button.intrinsicContentSize.width && foot.frame.height < 120)
    // It is about the page, and goes with it.
    let window = LoginWindow.make(on: NSSize(width: 1920, height: 1055))
    #expect(!about.isHidden)
    LoginWindow.withoutPage(window, about: about)
    #expect(about.isHidden && !hint.isHidden && window.contentView?.frame.size == NSSize(width: 540, height: 110))
}

// spectra-scenario: sign-in-window / The README is read
@Test func theReadmeSaysWhatTheSignInIs() throws {
    let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    let lines = try String(contentsOf: root.appendingPathComponent("README.md"), encoding: .utf8).split(separator: "\n")
    #expect(lines.contains { ["Pulse 的協定", "不經過 Pulse Secure", "不需要另外開 Pulse Secure"].allSatisfy($0.contains) })
    #expect(lines.contains { ["登入頁的顯示", "亂碼", "閘道自己的程式"].allSatisfy($0.contains) })
}
