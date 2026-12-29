import AppKit
import Testing

@testable import CheVPNLogin

// spectra-scenario: sign-in-window / The sign-in window opens
// spectra-scenario: sign-in-window / The sign-in window opens / size of the sign-in window
@Test func theSignInWindowIsAsWideAsASignInPageNeeds() {
    // What the screen leaves free, and the content of the window.
    let rows: [((Double, Double), (Double, Double))] = [
        ((1920, 1055), (1280, 880)), ((1728, 1079), (1280, 880)), ((1512, 945), (1280, 877)),
        ((1470, 860), (1280, 792)), ((1280, 775), (1240, 707)), ((1024, 640), (984, 572)), ((300, 200), (480, 440)),
    ]
    for (screen, content) in rows {
        let size = LoginWindow.size(on: NSSize(width: screen.0, height: screen.1))
        #expect(size == NSSize(width: content.0, height: content.1), "\(screen)")
    }
    // The person can make it smaller, not smaller than what the two rows of controls need.
    #expect(LoginWindow.smallest == NSSize(width: 480, height: 440))
}

// spectra-scenario: sign-in-window / The sign-in window opens / what the sign-in window says
@MainActor
@Test func theSignInWindowSaysWhatThePageIs() {
    for remember in [true, false] {
        let note = LoginWindow.note(remember: remember)
        for part in ["VPN 入口的網站登入", "Che VPN 建立", "不需要另外開 Pulse Secure", "AI"] { #expect(note.contains(part), "\(part)") }
        #expect(note.contains(remember ? "已啟用記住登入" : "私密視窗"))
        #expect(!note.contains(remember ? "私密視窗" : "已啟用記住登入"))
        // At most two lines at the width the window opens with, beside the button.
        let label = NSTextField(wrappingLabelWithString: note)
        label.font = .systemFont(ofSize: 12)
        let line = NSTextField(labelWithString: "字")
        line.font = label.font
        label.preferredMaxLayoutWidth = 1000
        #expect(label.intrinsicContentSize.height <= 2 * line.intrinsicContentSize.height + 2)
    }
}
