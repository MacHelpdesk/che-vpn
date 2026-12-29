import Foundation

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

    static func note(remember: Bool) -> String {
        "這是 VPN 入口的網站登入，登入後由 Che VPN 建立通道，不需要另外開 Pulse Secure。"
            + (remember ? "已啟用記住登入。" : "本次使用私密視窗。") + "請在網站完成驗證，不要把密碼或驗證碼傳給 AI。"
    }
}
