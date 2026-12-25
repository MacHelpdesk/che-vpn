# 變更紀錄

這份檔案記錄使用者看得到的行為變更。格式參考 [Keep a Changelog](https://keepachangelog.com/zh-TW/1.1.0/)。

## 未發布

### 修正

- VPN 的傳輸中斷後嘗試恢復的期間，路由與 DNS 不再指向不通的通道。以前最多有 97 秒，走 VPN 的流量與名稱查詢都沒有回應；主要流量走 VPN 時，整台 Mac 上不了網，而恢復本身要查閘道的主機名稱，也可能因此失敗。現在先撤回，恢復後再套用，不再詢問授權。這段期間原本走 VPN 的流量會改走一般網路。(#62)
- 對方無聲中斷時（例如換了 Wi‑Fi），有資料送出而 15 秒沒有回應就放棄這條傳輸並嘗試恢復。以前沒有設時限，而且逾時會直接結束連線、不嘗試恢復。(#62)

## 0.6.0（2026-12-22）

### 新增

- 借用連線。新的 MCP 工具 `vpn_borrow`、`vpn_return` 與終端機指令 `che-vpn borrow <id>`、`che-vpn return <借用識別碼>`：需要機構網路的步驟借用連線，用完歸還。歸還最後一筆時，只有為借用而開的連線會中斷；本人自己開的、或本人後來要求連線或重新連線的，都不會。有借用的連線，狀態多 `borrows` 與 `closes_on_return` 兩個欄位；沒有借用時回覆不變。`vpn_wait` 可以帶 `borrow_id`，只等借到的那一次連線。借用沒有期限。MCP 伺服器現在列出十九個工具。更新後請重新啟動 AI 用戶端：還在執行的 0.5.0 或更早的版本寫回設定時會丟掉借用紀錄，連線會留著。(#54)
- 看得到別的 VPN 用戶端的通道。新的 MCP 工具 `vpn_others` 與終端機指令 `che-vpn others` 只讀取，回報有沒有通道、是不是所有流量都走它、連的是不是已設定的入口。借用而需要開新連線時會先檢查：別的用戶端已經連到同一個入口就不另外開啟，所有流量走別的通道或量不到時不開啟並說明。`vpn_connect` 不做這個檢查。(#55)
- plugin 附上 `vpn-borrow` skill，用封閉列舉寫出 AI 借用時直接做、先問與不做的事。(#54)

### 修正

- 連線前的版本檢查逾時或被取消時，偶爾會一直不回覆：檢查程式其實已經結束，等它的那一步卻沒有收到。現在一定會回覆；檢查程式不肯結束時會強制結束它。(#56)

## 0.5.0（2026-12-22）

### 新增

- 連線可以有名稱。在新增連線的視窗裡填（選填），或用新的 MCP 工具 `vpn_rename` 與終端機指令 `che-vpn rename <id> <名稱>` 設定；名稱給空字串時清除。有名稱的連線，`vpn_list`、`vpn_status` 與其他回傳狀態的回覆多一個 `name` 欄位；沒有名稱的連線，回覆不變。名稱最多 40 個字元、80 個碼位，不收換行（頭尾的空白與換行會先去掉）、控制字元、看不見的字元、`://`、`/`、`\`、`@`、雙引號、連續兩個冒號與連線識別碼的形式，文字、數字或連字號之間也不能有點或冒號（這擋的是網址、主機名稱與 IP 位址常見的寫法，擋不住每一種寫法），同一份設定裡不能重複；不合規則時回覆 `invalidName`。一段普通文字是不是帳號、密碼或一句指令，程式分辨不出來，所以請勿把這些放進名稱。設定檔裡不是文字、或不是儲存形式的名稱不會顯示，也不影響讀取設定。MCP 伺服器現在列出十六個工具。0.4.0 與更早的版本寫回設定時會把名稱丟掉：更新之前請先中斷所有連線，更新之後請重新啟動每一個 AI 用戶端。(#38)

### 變更

- repo 從 PsychQuant 轉到 [MacHelpdesk](https://github.com/MacHelpdesk/che-vpn)。plugin 從新位址下載發布檔，並改由 `mac-helpdesk` 這個 marketplace 安裝；換過來的步驟見 README。簽章的識別名稱與鑰匙圈的項目不變，所以已安裝的版本、連線設定與已存的帳密照常可用。(#51)
- 發布檔與 plugin 都附上 MIT 授權條款的全文：發布檔放在 `Che VPN.app/Contents/Resources/LICENSE`，plugin 放在最上層。(#2)
- plugin 啟動失敗的說明寫明：手動安裝要先有 Swift 工具鏈與 Xcode 命令列工具。(#2)
- `make release-notarize` 上傳之前先確認每個程式都是發布者簽的，所以 `make release-signed DEVELOPER_ID=-` 不會再把本機簽章的程式送到 Apple。沒有通過最後檢查的發布檔不會放進 `.build/dist`；那裡已經有同一版的壓縮檔或摘要時會停下，不再覆寫。兩個發版的步驟同時要用同一個工作目錄時，第二個會停下。`che-vpn-package` 的 `check` 與 `release-verify` 在任何目錄都可以執行。(#2)

### 修正

- `vpn_wait` 與 `che-vpn wait` 的秒數超出範圍或不是整數時，訊息會寫明是 `timeout_seconds`、可用的範圍（1 到 45）與預設值（15），代碼仍是 `invalidArguments`。`che-vpn --help` 的 `wait` 那一行也寫出範圍與預設值。終端機的秒數不是整數、或大到程式放不下時，現在和超出範圍一樣把回覆印在標準輸出，不再印在標準錯誤，識別碼同時不對時也是；結束狀態碼仍是 1。(#39)
- plugin 安裝新版的最後一刻被中斷時，新版已經生效，`~/.local/bin/che-vpn` 卻被刪掉；或是反過來，沒有生效卻留下這個連結。現在兩者一致，接連收到兩個訊號、或訊號送給整組程式時也是；被強制結束（`KILL`）時，由下一次啟動補完。(#2)
- plugin 檢查發布檔的檔名與 App 的版本時，檢查程式印出正確的結果之後才失敗，仍會繼續安裝。現在會拒絕。(#2)
- 別的帳號的程式，或任何一個引數裡剛好有安裝暫存目錄的程式，會讓 plugin 的安裝鎖一直不放開。現在只等自己帳號正在搬移檔案的程式。(#2)
- `make install` 會換掉名稱以 `che-vpn-build-` 開頭、但不是 Che VPN 建立的目錄的連結。現在只認十六位的十六進位名稱。`HOME` 是空的或不是絕對路徑時，現在會停下，不再安裝到目前的目錄。(#2)

### 文件

- README 的發版說明補上：公證剛通過時，`make release-finish`（包含在 `make release-signed` 裡）可能停下一次，過幾分鐘只要重做這一步，不必重新簽章或上傳（#36）；啟動程式不另外檢查哪些條件；已發布的檔案怎麼自己檢查一次。(#2)

## 0.4.0（2026-12-18）

### 新增

- Claude Code 的 plugin（`plugin/`）。啟動時使用已安裝的 Che VPN；沒有安裝或版本較舊時，下載同一版的發布檔，驗證簽章與公證後安裝。可以從 `psychquant-claude-plugins` 這個 marketplace 安裝。版本改為 0.4.0。(#2)
- 終端機獨有的六個動作可以透過 MCP 使用：`vpn_add`、`vpn_remove`、`vpn_forget`、`vpn_remember`、`vpn_preference`、`vpn_protocol`。`vpn_add` 不收引數，開啟本機視窗由本人貼上網址，網址不經過 AI；視窗拒收網址時列出全部的規則，開啟兩分鐘後自動關閉，這個期限不受系統時鐘調整影響。這六個終端機指令的用法與成功時的輸出不變。(#2, #25)

- 發布檔的製作：`make release-sign`、`make release-notarize`、`make release-finish`（或 `make release-signed` 一次做完）建出 arm64 加 x86_64 的通用執行檔，用 Developer ID 簽章、送 Apple 公證，並照 plugin 啟動程式的條件檢查壓縮檔。(#2)
- 授權條款：MIT。(#2)

### 變更

- 還沒有設定任何連線時，`vpn_list` 與 `che-vpn list` 的說明文字同時寫出 `vpn_add` 與 `che-vpn add` 兩種新增方式。(#2)
- 清除網站登入或移除連線的途中（最長約 40 秒），任何一組連線都不能開始連線或做版本檢查，會回報使用中。以前在這個空檔開始連線，可能登入資料已清掉而設定沒有改。反過來，`vpn_check` 進行中時 `vpn_forget`、`vpn_remove` 與終端機的 `forget`、`remove` 也會回報使用中。(#2)
- 清除網站登入的程式最多執行 40 秒，到時就終止並回報失敗，設定不變，伺服器已經不在時它也會自己結束。清除途中伺服器被結束時，清除做完之前仍然不能開始連線。(#25)
- 登入成功後、第一次建立通道時收到閘道的結束通知，改為讀出通知裡的數字並回報 `sessionTimedOut`、`sessionReplaced` 或 `sessionEnded`，不再回報 `gatewayDenied`；`next_action` 因此從 `check_policy` 變成 `retry`（`sessionReplaced` 是 `review_failure`）。通知裡有數字時，狀態帶 `gateway_error_type`。這時連線還沒有建立過，視窗標題維持「Che VPN 無法完成連線」。(#4)
- 已連上的連線被閘道結束時，回報 `sessionTimedOut`、`sessionReplaced` 或 `sessionEnded`，不再回報 `gatewayDenied`；視窗標題是「Che VPN 連線已結束」。通知裡有數字時，狀態多一個 `gateway_error_type` 欄位，視窗的診斷代碼也附上這個數字。斷線後恢復時被閘道拒絕，回報 `sessionEnded`。(#3)
- 連線被閘道結束（收到結束通知，或恢復時被閘道拒絕）、而網路設定還原又失敗時，失敗代碼仍是 `networkCleanup`，狀態另外多一個 `ended_by` 欄位（`sessionTimedOut`、`sessionReplaced` 或 `sessionEnded`），有數字時也帶 `gateway_error_type`；視窗與說明這個失敗的回覆（`vpn_status`、`vpn_wait`、被拒絕的 `vpn_connect`）在還原失敗的說明之後，多一句閘道先前結束了連線與原因，診斷代碼同時列出兩個代碼。先前只回報 `networkCleanup`。(#7)
- 閘道送出結束通知後立刻關閉連線、送出資料先以連線中斷或傳輸錯誤失敗時，先等最多半秒讓已經到達的通知被讀完，讀到了就回報連線結束與原因，不再當成斷網而進入恢復。送出失敗被歸成逾時或憑證錯誤時不等。沒有對真的閘道測過。(#5)
- 打包與安裝（`make build`、`make install`）改由 Swift 寫的 `che-vpn-package` 執行，不再需要 Python；安裝出來的內容與連結的寫法不變。`scripts/package.py` 與 `scripts/test_bundle.py` 已移除，檢查一個建置結果改用 `che-vpn-package check <目錄>`。(#2)

### 文件

- README 分開說明哪些情況回報連線結束類的代碼、哪些情況有 `gateway_error_type`。(#8)

### 修正

- 在 macOS 27.3 上，清除網站登入的程式每次都當掉，所以終端機的 `forget`、以及用 `remove` 移除有記住登入的連線都會失敗。0.3.2 就有這個問題；這一版新增的 `vpn_forget` 與 `vpn_remove` 用的是同一個程式。(#28)
- 沒有人使用時，`vpn_connect` 與 `vpn_check` 偶爾回覆 `busy`：伺服器剛好在啟動另一個程式時，已經用完的鎖會晚一瞬間才放開。(#29)
- 狀態檔裡的失敗代碼是目前版本不認得的值時，`vpn_status` 回報 `unrecognized` 並說明原因，不再把整份設定回報成格式不符；原本的代碼原樣留在檔案裡。(#6)

### 升級注意

- 新版裝好之後要重新啟動 AI 用戶端，讓 MCP 伺服器換成新版。升級之前就在執行的程序讀到新的失敗代碼時，仍會把設定回報成格式不符；設定本身沒有壞。(#6)
