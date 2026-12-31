import AppKit

/// The question with which the person has the window sign in on a site, now and from then on.
@MainActor
enum SignInChoice {
    static func question(gateway: String, site: FillSite, isGateway: Bool) -> NSAlert {
        let prompt = NSAlert()
        prompt.messageText = "要在這個網站自動登入嗎？"
        prompt.informativeText =
            "VPN 入口　\(gateway)\n登入網站　\(site.origin)\n\n"
            + (isGateway ? "" : "這是和 VPN 入口不同的網站。請先確認它是你所屬單位的單一登入服務。\n\n")
            + "按下之後，Che VPN 會填入鑰匙圈裡的帳密並按下登入，網站會收到這些帳密。以後這組連線在這個網站都會這樣做，不再問你。驗證碼仍由你填。帳密不對時會暫停，不會一直送。"
            + (site.statesDestination
                ? "" : "\n\n這一頁沒有寫明帳密會送到哪裡，只能靠網站是你現在確認的這一個來把關。")
        prompt.addButton(withTitle: "取消").keyEquivalent = "\u{1b}"
        // It comes up while the person may be typing: a Return meant for the page must not send the login.
        prompt.addButton(withTitle: "自動登入").keyEquivalent = ""
        return prompt
    }
}
