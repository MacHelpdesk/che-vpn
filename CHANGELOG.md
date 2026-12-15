# 變更紀錄

這份檔案記錄使用者看得到的行為變更。格式參考 [Keep a Changelog](https://keepachangelog.com/zh-TW/1.1.0/)。

## 未發布

### 變更

- 登入成功後、第一次建立通道時收到閘道的結束通知，改為讀出通知裡的數字並回報 `sessionTimedOut`、`sessionReplaced` 或 `sessionEnded`，不再回報 `gatewayDenied`；`next_action` 因此從 `check_policy` 變成 `retry`（`sessionReplaced` 是 `review_failure`）。通知裡有數字時，狀態帶 `gateway_error_type`。這時連線還沒有建立過，視窗標題維持「Che VPN 無法完成連線」。(#4)
- 已連上的連線被閘道結束時，回報 `sessionTimedOut`、`sessionReplaced` 或 `sessionEnded`，不再回報 `gatewayDenied`；視窗標題是「Che VPN 連線已結束」。通知裡有數字時，狀態多一個 `gateway_error_type` 欄位，視窗的診斷代碼也附上這個數字。斷線後恢復時被閘道拒絕，回報 `sessionEnded`。(#3)

### 文件

- README 分開說明哪些情況回報連線結束類的代碼、哪些情況有 `gateway_error_type`。(#8)

### 升級注意

- 新版裝好之後要重新啟動 AI 用戶端，讓 MCP 伺服器換成新版。還在執行的舊版程序讀到新的失敗代碼時，會把設定回報成格式不符；設定本身沒有壞。(#6)
