# che-vpn

在 macOS 上讓 AI 透過本機 MCP 管理 VPN。登入和兩步驟驗證在獨立的 Che VPN 視窗完成，通道使用 OpenConnect。執行時不需要安裝或啟動 Ivanti App。

> 這是本機開發版。能開啟網站、通過身分驗證與成功建立 VPN 通道是三個不同的結果。只有 `connected` 表示程式已確認虛擬網路介面啟用，並取得閘道核發的位址。能否存取特定內部服務仍取決於授權、路由和 DNS。

本次實測的閘道可完成網站登入，但仍無法建立通道。詳見 [相容性紀錄與詢問範本](docs/compatibility.md)。

## 開始使用

需要 macOS 14 以上、安裝 Xcode 命令列工具、Swift 6.1 以上、Homebrew 及 OpenConnect。使用 macOS 27 SDK 編譯。已在 Apple Silicon 上以 OpenConnect 9.21 測試本機功能。其他版本若更新了路由指令稿，需先核對來源與雜湊。

```sh
brew install openconnect
make install
"$HOME/.local/bin/che-vpn" add
```

在終端機貼上組織提供的 HTTPS 登入網址，包含指定路徑，例如 `https://vpn.example.org/staff`。請勿使用附帶一次性參數的重新導向網址。程式會回傳這組連線的識別碼。

在 Codex 註冊一次即可。其他支援 MCP 的應用程式也可以把相同執行檔設為標準輸入輸出（stdio）伺服器，啟動參數為 `serve`。

```sh
codex mcp add che-vpn -- "$HOME/.local/bin/che-vpn" serve
codex mcp get che-vpn
```

開啟載入新工具的 Codex 對話，就可以說「幫我看看 VPN 有沒有連上。如果還沒連，請連第一組」。若列出多組，請先確認要連哪一組。

## 登入與隱私

1. 每組連線在這台 Mac 上第一次啟動時，Che VPN 會先詢問是否記住登入。選「不要記住」會開啟私密視窗，選「記住登入」會為這組連線建立獨立的 WebKit 網站資料儲存區。取消不會代替你作決定。
2. 確認視窗顯示的登入網站正確，再依網站指示完成驗證。是否能沿用單一登入，以及是否需要再次輸入密碼或驗證碼，都由網站決定。請勿在 AI 對話中輸入帳密。
3. 網站核發新的 VPN 工作階段後，macOS 才會要求授權建立通道和設定網路。只在你剛要求連線時授權。MCP 本身以一般使用者身分執行。
4. 成功後登入視窗會收起。可以從 macOS 選單列中斷連線，或直接請 AI 操作。結束對話不會順便切斷 VPN。

che-vpn 不讀取 Safari 或其他瀏覽器的登入資料。網站資料依連線隔離。通道所需的短期憑證只在本機登入程式和通道程式之間傳送，不進入工具參數、指令列、程式紀錄或設定檔。網站可能依其規則保留單一登入資料。

### 更改記住登入的選擇

先結束該組連線。下列指令以 `ID` 代表 `che-vpn list` 回傳的 `id`，執行時換成實際值。如果 `~/.local/bin` 不在搜尋路徑，請使用上方的完整執行檔路徑。

| 指令 | 用途 |
| --- | --- |
| `che-vpn preference ID` | 查看尚未選擇（ask）、記住登入（remember）或私密模式（private） |
| `che-vpn remember ID` | 啟用這組連線的記住登入功能 |
| `che-vpn forget ID` | 刪除這組登入網站資料，改用私密視窗 |
| `che-vpn remove ID` | 移除連線設定與這組登入網站資料 |

新增、移除及記住登入只提供本機操作，MCP 沒有這些工具。連線網址和偏好保存在使用者的 `~/Library/Application Support/che-vpn/`，不會寫入專案。

## MCP 與終端機

| MCP 工具 | 終端機指令 | 行為 |
| --- | --- | --- |
| `vpn_list` | `che-vpn list` | 列出 che-vpn 管理的識別碼、順序及目前狀態 |
| `vpn_status` | `che-vpn status ID` | 查詢連線狀態與去除私人資訊的錯誤分類 |
| `vpn_connect` | `che-vpn connect ID` | 啟動登入。已連線或等待驗證時不重複發起 |
| `vpn_reconnect` | `che-vpn reconnect ID` | 重試已失敗或中斷的連線。保留仍有效的通道 |
| `vpn_disconnect` | `che-vpn disconnect ID` | 取消登入或中斷這組通道 |
| `vpn_wait` | `che-vpn wait ID 30 connected` | 限時等待目標狀態，不改變網路 |

`vpn_list` 不帶參數，其他工具都需要 `profile_id`。只有 `vpn_wait` 接受選填參數 `target`（`connected` 或 `disconnected`）和 `timeout_seconds`（1 至 45 秒，預設 15 秒）。逾時只停止等待，終端機回傳狀態碼 2。

- `requested` 表示已送出要求。看到 `authentication_required` 時，請使用者在本機完成驗證，之後再查詢狀態。
- `connecting` 和 `reconnecting` 表示正在處理。OpenConnect 可在有效工作階段內嘗試恢復短暫中斷的連線，重試時間設為 300 秒。工作階段過期時需重新驗證。
- `failed` 表示本次未成功。請先確認原因，取得使用者的重連指示後再用 `vpn_reconnect`。不要反覆送出登入要求。
- 一次只建立一組 che-vpn 連線。程式不會管理其他 VPN 軟體的通道。若同時開啟其他 VPN，路由可能互相影響。

## 選擇通道協定

`che-vpn protocol ID` 會顯示目前使用的模式。連線結束後可以在本機變更，AI 工具不能自行切換協定。

- `che-vpn protocol ID auto` 為初始設定。使用 Network Connect，只有伺服器明確回報停用舊協定時才使用 Pulse。遇到未授權、驗證逾期或裝置檢查時停止。
- `che-vpn protocol ID pulse` 直接使用 OpenConnect 的 Pulse 模式及原始登入路徑，不嘗試其他模式。

## 相容性與測試

本版適用於提供 HTTPS 網頁登入和 OpenConnect 相容通道的閘道。可參考 OpenConnect 的 [Network Connect](https://www.infradead.org/openconnect/juniper.html) 與 [Pulse](https://www.infradead.org/openconnect/pulse.html) 支援說明。伺服器若要求指定用戶端、裝置檢查或其他不支援的驗證方式，請向管理單位確認。程式不會替使用者核准第二步驗證或略過憑證錯誤。

```sh
make test
make build
/usr/bin/python3 scripts/test_bundle.py .build/package
/usr/bin/python3 scripts/test_mcp.py .build/package/che-vpn
```

上述測試不會連線到 VPN。網路程式以本機簽章打包，安裝時不會註冊常駐服務、修改 sudoers 或授予永久管理員權限。技術細節見 [設計與安全檢查](docs/security.md)。

## 停用與移除

先中斷連線，再為每組不再使用的設定執行 `che-vpn remove ID`。若只要停用 AI 操作，執行 `codex mcp remove che-vpn` 即可。程式安裝在 `~/.local/libexec/che-vpn-build-*`，`~/.local/libexec/che-vpn` 和 `~/.local/bin/che-vpn` 是連結。移除程式時只刪除這些 che-vpn 自有項目和已不用的設定資料夾。OpenConnect 是獨立的 Homebrew 套件，可供其他軟體共用。
