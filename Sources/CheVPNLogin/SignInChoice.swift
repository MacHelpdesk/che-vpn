import AppKit

/// The check box with which the person allows the window to sign in by itself, in the dialog that confirms a site.
@MainActor
enum SignInChoice {
    static let title = "以後在這個網站自動填入並送出"

    static func text(statesDestination: Bool) -> String {
        "\n\n勾選之後，這組連線下次會自動填入並按下登入，不再問你。AI 工具要求的連線，要先等你按「允許這次連線」。驗證碼仍由你填。macOS 詢問鑰匙圈權限時，要按「永遠允許」，否則每次連線都會再問。帳密不對時會暫停，直到你自己登入成功一次。"
            + (statesDestination
                ? "" : "\n\n這一頁沒有寫明帳密會送到哪裡，所以自動送出時，只能靠網站是你現在確認的這一個來把關。")
    }

    static func add(to prompt: NSAlert, on: Bool, statesDestination: Bool) {
        prompt.informativeText += text(statesDestination: statesDestination)
        prompt.showsSuppressionButton = true
        prompt.suppressionButton?.title = title
        prompt.suppressionButton?.state = on ? .on : .off
    }
}
