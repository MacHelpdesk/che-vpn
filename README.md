# Che VPN

在 macOS 用自然語言管理 Pulse VPN。Che VPN 自行處理 TLS、IF-T 訊息、EAP 驗證和 IPv4 通道。執行時無須安裝 Ivanti、OpenConnect 或 Homebrew。它用的就是 Pulse 的協定，只是不經過 Pulse Secure（Ivanti）App：登入視窗裡是同一個閘道的網站登入，登入後由 Che VPN 建立 Pulse 通道，不需要另外開 Pulse Secure。網站登入與兩步驟驗證留在 Mac 上。

目前的版本是 **0.9.0**，[發布檔](https://github.com/MacHelpdesk/che-vpn/releases/tag/v0.9.0)經過 Developer ID 簽章與 Apple 公證。0.3 系列已在一組獲授權的入口完成原生交握、網站登入、EAP 和雙向傳輸。伺服器的驗證方式可能不同，請先看 [支援範圍與實測結果](docs/compatibility.md)。

## 安裝與第一次使用

需要 macOS 15 以上、Swift 6.2.3 以上、macOS 27 SDK、Xcode 命令列工具與 Go 1.23.1 以上（`brew install go`，建置向外連線的引擎用）。首次建置會下載 Swift MCP SDK、Go 的模組與相依套件。沒有開發者憑證時，用 `make install` 也能建置與安裝，但不能建立 VPN 通道；要連線請改用[發布檔](https://github.com/MacHelpdesk/che-vpn/releases)或 Claude Code 的 plugin。

```sh
make install DEVELOPER_ID=<你的開發者憑證>
"$HOME/.local/bin/che-vpn" add
codex mcp add che-vpn -- "$HOME/.local/bin/che-vpn" serve
codex mcp get che-vpn
```

1. 在終端機貼上服務單位提供的 HTTPS 入口，保留指定的登入路徑，例如 `https://vpn.example.org/staff`。不要貼登入後附有驗證參數的轉址。程式會顯示這組設定的識別碼。
2. 在重新載入 MCP 工具的 Codex 對話中說「列出 VPN，幫我連第一組」。如果有多組，先確認要用哪一組。
3. 第一次使用該組設定時，選擇要不要記住這個網站的登入狀態。確認網站後，依頁面指示完成身分驗證。
4. 第一次連線時，Che VPN 會請你在「系統設定 → 一般 → 登入項目與延伸功能」允許它的背景服務，並輸入一次管理者密碼。以後連線與更新版本都不再詢問。見[允許一次](#允許一次)。
5. 連線後，登入視窗會收起。可從選單列中斷連線，也可以請 AI 操作。關閉 AI 對話不會中斷 VPN。

App 裝在 `/Applications/Che VPN.app`，指令 `~/.local/bin/che-vpn` 是指向 App 裡面程式的連結。位置的細節見[安裝的位置](#安裝的位置)。

升級時再執行一次同樣的安裝指令。原有識別碼、登入偏好和 MCP 註冊路徑會保留。登入視窗開著或 VPN 連著時不會更新，指令會請你中斷連線後再試，連線不受影響。升級後請重新啟動 AI 用戶端，讓 MCP 伺服器換成新版。要替連線取名稱時，請先中斷所有連線再升級，並重新啟動每一個 AI 用戶端：還在執行的舊版程序寫回設定時會把名稱丟掉（見 [MCP 指令](#mcp-指令)裡關於名稱的說明）。不同版本共用同一份狀態檔：升級後還在執行的舊版程序，或降版後的舊版，讀到自己認不得的失敗代碼時，會把那一筆失敗顯示成 `unrecognized`，其他設定照常讀得出來。下一次連線會換掉整筆紀錄；在那之前，狀態檔裡原本的代碼不會被改掉，換成認得它的版本就讀得出來。加入這項處理之前建置的程序沒有這個行為（版本號同樣是 0.3.2），會回報設定檔格式不符，重新啟動後就正常，設定本身沒有壞。

### 在 Claude Code 使用

從 marketplace 安裝 plugin。不必先建置，也不需要 Swift 工具鏈：沒有安裝 Che VPN 時，plugin 第一次啟動會下載發布檔並安裝。

```sh
claude plugin marketplace add MacHelpdesk/mac-helpdesk
claude plugin install che-vpn@mac-helpdesk
```

第一次新增連線：

1. 重新啟動 Claude Code。第一次啟動會下載並安裝程式，在 `/mcp` 看得到 `che-vpn` 是否已連上。
2. 請 AI「新增一組 VPN」，在本機跳出的視窗貼上服務單位提供的 HTTPS 入口；或在終端機執行 `"$HOME/.local/bin/che-vpn" add`。
3. 之後從「列出 VPN，幫我連第一組」開始，與上面 Codex 的第 2 到 5 步相同。

升級：

```sh
claude plugin marketplace update mac-helpdesk
claude plugin update che-vpn@mac-helpdesk
```

再重新啟動 Claude Code，plugin 會在啟動時安裝新版的程式。登入視窗開著或 VPN 連著時，plugin 這次先用已安裝的版本，不動它；中斷連線後，下次啟動 Claude Code 時再更新。

0.4.0 是從 `psychquant-claude-plugins` 安裝的。換到新的來源時，先移除舊的再安裝。程式、連線設定與已存的帳密都不受影響：

```sh
claude plugin uninstall che-vpn@psychquant-claude-plugins
claude plugin marketplace add MacHelpdesk/mac-helpdesk
claude plugin install che-vpn@mac-helpdesk
```

plugin 的檔案在這個 repo 的 `plugin/`。開發時可以不經 marketplace，直接從 repo 載入：

```sh
claude --plugin-dir ./plugin
```

plugin 啟動時會看 `~/.local/bin/che-vpn` 的版本：

- 與 plugin 相同或更新：直接使用，不下載任何東西。
- 沒有安裝，或比 plugin 舊：從 GitHub 下載同一版的發布檔，確認 Developer ID 簽章、四個程式的身分與 Apple 公證，通過才安裝到 `/Applications` 並啟動。
- 正在使用中而不能更新時，這次先用已安裝的舊版。這是唯一會用舊版的情況。
- 任何一步失敗就停下並寫出原因，不會改用舊版，也不會覆寫不是 Che VPN 建立的檔案。原因可以在 Claude Code 的 `/mcp` 看到。
- 家目錄、`~/.local` 裡相關的目錄或安裝的 App 若有其他帳號能改寫，也會停下，連已安裝的版本都不啟動；用 `chmod go-w ~/.local ~/.local/bin` 與 `chmod -R go-w "/Applications/Che VPN.app"` 修正。`/Applications` 本身可以由管理者帳號改寫，這是 macOS 的預設，不算。家目錄在外接磁碟上時，若那個磁碟設成忽略擁有者，也會停下；用 `sudo diskutil enableOwnership` 加上磁碟的位置修正。家目錄在 SMB、WebDAV、AFP、FAT、exFAT 或 FUSE 的磁碟上時不能使用（FUSE-T 這類由本機程式以 NFS 提供的也算）：那類磁碟的擁有者與權限是這台電腦或某個程式編出來的，看不出實際上誰能改寫。家目錄在別台伺服器的 NFS 上時可以使用，擁有者與權限以伺服器說的為準。

第一次下載可能比 Claude Code 等待 MCP 伺服器啟動的時間久。被中斷的下載不會接續，所以遇到時請用 `MCP_TIMEOUT` 放寬時間再啟動一次，例如 `MCP_TIMEOUT=120000 claude`。

Codex 的註冊不受影響，兩邊可以同時使用同一份安裝。停用與移除的方式見[測試與移除](#測試與移除)。

### 安裝的位置

| 項目 | 位置 |
| --- | --- |
| App | `/Applications/Che VPN.app` |
| 指令 | `~/.local/bin/che-vpn`，連到 App 裡的 `Contents/Helpers/che-vpn` |

- `/Applications` 是所有帳號共用的，要管理者帳號才能寫入。其他帳號可以請管理者安裝，或自己用一份：把 App 放到自己家目錄的 `Applications`，再執行裡面的 `Contents/Helpers/che-vpn install`。之後都在那裡更新。
- 兩個位置都有時不會替你選，訊息會列出兩份各是哪一版，移除其中一份再試。
- 同一台 Mac 的另一個帳號已經把它裝在 `/Applications` 時，你的帳號不會去更新那一份。
- 0.8.0 與更早的版本裝在 `~/.local/libexec`。更新時會換到新的位置；舊的目錄沒有程式在執行時就會移除。連線設定與已存的帳密都不必重做。更新前就開著的 AI 用戶端（Codex、Claude Code）要重新啟動，在那之前它不能連線，會說找不到 Che VPN；0.8.0 的 plugin 也不認得新的位置，請一起更新。

### 允許一次

建立 VPN 通道需要管理者權限。第一次連線時，Che VPN 會說明並打開「系統設定 → 一般 → 登入項目與延伸功能」：在「背景 App 活動」的清單找到 Che VPN，打開開關，輸入一次管理者密碼，連線就會接著進行。之後連線與更新版本都不再詢問。

- **AI 工具要求的連線，每次都要你按「允許這次連線」**，不用密碼；按之前不會接觸閘道，也不會開登入頁。直接在終端機下指令的，算是你要求的，不問；其他都算 AI 工具。這是用有沒有終端機來分的，用來避免弄錯，擋不住刻意假裝的程式。
- `che-vpn service` 查看是否已允許。要收回，在系統設定的同一個地方關掉 Che VPN。
- 背景服務只給安裝它的帳號用，同一台 Mac 一次只能有一個帳號連線。
- 允許之後，建立通道就少了密碼這道防線。詳見[安全與儲存設計](docs/security.md#允許一次的背景服務)。

## 帳密與兩步驟驗證

三者各自管理，請不要在 AI 對話中貼上任何密碼或驗證碼。

| 功能 | 行為 |
| --- | --- |
| 記住網站登入 | 每組連線有自己的 WebKit 儲存區。網站若允許，可沿用登入狀態。選「不要記住」時使用私密視窗 |
| 儲存帳號與固定密碼 | 選用 [che-keychain](https://github.com/PsychQuant/che-keychain) 的簽章版本，安裝到 `~/bin/che-keychain`。在該程式的原生視窗輸入帳密，程式分別驗證兩個項目 |
| 自動登入 | 帳密存好之後，在登入視窗按一次「自動登入」並確認網站，就填入並送出；以後在同一個網站都自動登入，見〈自動登入〉 |
| 登入頁的顯示 | 除了自動登入填入的欄位，登入視窗照網站給的內容顯示，不修改網頁。實際見過一個 Pulse 閘道的登入頁，密碼欄的中文標籤是亂碼：那是閘道自己的程式把中文逐位元組寫進網頁，別的瀏覽器以中文開同一頁也會這樣，不影響登入 |
| 第二步驗證 | 由服務單位決定是否重新驗證。程式不儲存也不填入驗證碼，也不會替使用者核准通知 |

若帳密已經存在，Che VPN 不會覆寫。請在 Mac 的「鑰匙圈存取」管理現有項目。簽章驗證失敗、存取受限或資料不完整時，也會保留原有項目。

### 終端機管理

以下以 `ID` 代表 `che-vpn list` 回傳的 `id`，請換成實際值。若執行檔不在搜尋路徑，請使用 `"$HOME/.local/bin/che-vpn"`。

| 指令 | 用途 |
| --- | --- |
| `che-vpn preference ID` | 查看尚未選擇（ask）、記住登入（remember）或私密模式（private） |
| `che-vpn remember ID` | 允許這組連線保留網站資料 |
| `che-vpn forget ID` | 清除該組網站資料，不刪除鑰匙圈帳密 |
| `che-vpn keychain ID status` | 只查帳密是否已儲存，不回傳內容 |
| `che-vpn keychain ID save` | 在兩個欄位均未儲存時開啟本機帳密視窗 |
| `che-vpn protocol ID pulse` | 連線前先單獨確認 Pulse 版本交握，支援只檢查而不登入 |
| `che-vpn protocol ID auto` | 直接在登入程序中啟動原生 Pulse 交握，略去額外的預先檢查 |
| `che-vpn remove ID` | 移除本機設定和相對應的網站資料。已儲存的鑰匙圈項目保留 |
| `che-vpn rename ID 名稱` | 替這組連線取一個名稱，`list` 與 `status` 會顯示它。名稱含空白時請加引號；名稱給 `""` 時清除，不給名稱時不做任何事並回報錯誤 |
| `che-vpn autologin ID` | 查看自動登入：`on`（開啟）、`paused`（暫停）或 `off`。只能在登入視窗開啟，見〈自動登入〉 |
| `che-vpn autologin ID off` | 關閉自動登入 |
| `che-vpn scope ID` | 查看存下的範圍。沒有縮小時顯示 `global` |
| `che-vpn scope ID 位址…` | 只讓指定的位址走 VPN，見〈連線範圍〉 |
| `che-vpn scope ID global` | 改回照閘道的設定，不縮小 |

兩種模式都使用原生 Pulse。0.3 系列不再使用 Network Connect。變更協定或網站偏好前請先中斷對應的連線。儲存帳密不會切換 VPN。

### 自動登入

登入視窗可以自動填入鑰匙圈裡的帳密並按下登入。每個網站都要你先確認一次。

1. 先用 `che-vpn keychain ID save` 儲存帳密。
2. 連線時在登入視窗按「自動登入」，核對 VPN 入口與登入網站，再按一次「自動登入」。帳密會馬上填入並送出。
3. 以後這組連線在這個網站都自動填入並送出，按鈕不再出現。登入會經過兩個網站時，兩個各確認一次；分兩步填帳號與密碼的網站，確認一次就好。

按鈕只在用得到的時候出現：這一頁有登入欄位、帳密已經儲存，而且這個網站還沒確認過，或自動登入停下來了。按了卻不能填時，視窗下方會說明原因。

什麼時候不會自動送出：

- **頁面上還有空的欄位**（例如驗證碼），或找不到唯一的登入鈕時，只填入，由你完成。驗證碼永遠不會自動填。
- **換了網站**，即使是同一組連線。
- **上次送出之後沒有登入成功**：會暫停，不會一直送而讓帳號被鎖。你自己登入成功一次就恢復；也可以按「自動登入」並確認，再送一次。只填入、由你自己送出的不算。自動送出之後在第二步驗證取消，也算沒有成功。

有些登入頁沒有寫明帳密會送到哪裡，由網頁自己的程式送出。這種頁面也可以開啟，但只能靠「網站是你確認過的那一個」來把關，確認的對話框會寫明。

要關閉，用 `che-vpn autologin ID off`。清除登入（`che-vpn forget`）也會關閉它。開啟時，AI 看得到狀態多一個 `auto_login` 欄位，看不到是哪些網站，也不能開啟。0.7.0 與更早的版本寫回設定時會丟掉這項選擇，自動登入因此變回關閉。

### 連線範圍

閘道常常讓整台 Mac 的流量都走 VPN。只需要連一台電腦時，可以把那組連線縮小到指定的位址，其他流量照常走一般網路：

```sh
che-vpn scope ID 192.0.2.10 198.51.100.0/24
```

每組連線各有一個範圍，預設是 `global`：完全照閘道的設定，和沒有這個功能時一樣。

- 可以給 1 到 32 個 IPv4 位址或網段，網段的長度從 `/8` 到 `/32`，而且要寫網段的第一個位址。不能用主機名稱或 IPv6，也不能依程式分流。
- **只能縮小，不能放大。** 走 VPN 的只有「你指定的」與「閘道提供的」都有的位址。指定的位址只有一部分在閘道的範圍內時照常連線，其餘的不走 VPN；沒有任何位址能走這條 VPN 時（全部都不在、被閘道排除，或只有閘道自己的位址）不建立通道，回報 `scopeUnavailable`，這時還沒有啟動通道程式。
- **不套用閘道的 DNS。** 這台 Mac 的 DNS 設定維持原樣，所以只有機構內部 DNS 才查得到的主機名稱可能查不到，查不到時請直接用 IP 位址連線。DNS 查詢和其他流量一樣，走這台 Mac 最後選用的路由：到目前 DNS 伺服器的路由是這條 VPN 時，查詢也會走 VPN。不希望這樣時，請不要把它放進範圍。
- **通道自己的位址不受範圍限制。** 閘道會分配一個位址給這台 Mac。它如果剛好和你區域網路裡某台主機相同，連線期間會連不到那台主機；沒有縮小範圍時也一樣。
- 連線使用中不能改，會回覆已有作業進行中，請先中斷。短暫斷線恢復之後，範圍不變；範圍裡原本被別的網路介面占用的位址，恢復時如果空出來了，也會走 VPN。
- 指定的網段剛好與 Wi‑Fi 或別的介面的網段相同時，那個網段不走 VPN，其餘的照常；全部都被占用時不算連上，回報 `configurationFailed`。這時請改成指定單一位址。
- 縮小之後需要的路由超過 1024 條時（閘道的範圍切得很碎才會發生）不建立通道，回報 `configurationFailed`，這時也還沒有啟動通道程式。
- AI 只看得到這組連線有沒有縮小（狀態的 `scope` 是 `limited`），看不到位址，也不能修改。範圍由你在終端機輸入；指令可能留在 shell 的歷史紀錄裡，讓 AI 讀那份紀錄就會看到位址。
- 設定檔裡的範圍讀不出來時，狀態的 `scope` 是 `unreadable`，那組連線不會連線，也不會當成 `global`。重新設定範圍或設回 `global` 就能用。
- 0.6.0 與更早的版本不認得範圍。更新後還在執行的舊版程式寫回設定、或降版之後，範圍會消失，**那組連線會變回 `global`，全部流量又照閘道的設定走**。更新之前開啟的連線，由舊版的登入程式管理，它結束時也會寫回設定。所以更新之後請先中斷所有連線，再重新啟動每一個 AI 用戶端，然後才設定範圍。
- 有些服務單位規定連著 VPN 時全部流量都要走 VPN。使用之前請先確認規定。
- 在一個真的閘道上測過：只有指定的電腦走 VPN、DNS 不變、斷網恢復之後範圍不變。其他閘道可能不同，見[實測紀錄](docs/compatibility.md)。

## MCP 指令

伺服器使用標準輸入輸出（stdio）。`vpn_list`、`vpn_add`、`vpn_others` 與 `vpn_exit` 不需引數，`vpn_return` 用 `borrow_id`，其餘工具都以 `profile_id` 選擇已設定的連線。AI 可以要求新增、移除連線，清除或記住網站登入，切換通道協定，以及依本人的話替連線取名稱。工具沒有網址、帳密、驗證碼或自訂執行檔的參數，回覆也不帶設定裡的網址與鑰匙圈的帳密：新增連線時，網址由本人在這台 Mac 的視窗裡貼上。唯一的自由文字是連線的名稱，它會出現在回覆裡，見下面的說明。

| 工具 | 終端機 | 行為 |
| --- | --- | --- |
| `vpn_list` | `che-vpn list` | 列出順序、識別碼、模式及連線狀態；有名稱的連線一併列出名稱，縮小過範圍的帶 `scope` 欄位 |
| `vpn_status` | `che-vpn status ID` | 查詢進度、下一步及失敗原因 |
| `vpn_check` | `che-vpn check ID` | 僅檢查設定為 pulse 的入口，不登入、不改變原有通道 |
| `vpn_connect` | `che-vpn connect ID` | 啟動連線，不重複登入 |
| `vpn_reconnect` | `che-vpn reconnect ID` | 依使用者要求重試中斷或失敗的連線，保留仍有效的連線 |
| `vpn_disconnect` | `che-vpn disconnect ID` | 取消登入或中斷指定通道 |
| `vpn_wait` | `che-vpn wait ID 30 connected` | 等待狀態變化，不發起登入 |
| `vpn_keychain_status` | `che-vpn keychain ID status` | 確認帳密的儲存狀態 |
| `vpn_keychain_setup` | `che-vpn keychain ID save` | 應本人要求，開啟原生輸入視窗 |
| `vpn_add` | `che-vpn add` | 應本人要求，開啟本機視窗，由本人貼上網址。終端機版從標準輸入讀取 |
| `vpn_remove` | `che-vpn remove ID` | 移除連線設定，並清除它記住的網站登入 |
| `vpn_forget` | `che-vpn forget ID` | 清除記住的網站登入，並停用記住登入 |
| `vpn_remember` | `che-vpn remember ID` | 應本人明確要求，允許網站保留登入狀態 |
| `vpn_preference` | `che-vpn preference ID` | 查詢登入偏好：`ask`、`remember` 或 `private` |
| `vpn_protocol` | `che-vpn protocol ID [auto\|pulse]` | 查詢通道協定，帶 `mode` 時改用該協定 |
| `vpn_rename` | `che-vpn rename ID 名稱` | 應本人要求，設定或清除連線的名稱 |
| `vpn_borrow` | `che-vpn borrow ID` | 借用連線；沒連上時開啟登入視窗，由本人登入 |
| `vpn_return` | `che-vpn return 借用識別碼` | 歸還借用；只中斷為借用而開的連線 |
| `vpn_others` | `che-vpn others` | 查有沒有別的 VPN 用戶端連著，只讀取 |
| `vpn_exit` | `che-vpn exit` | 查對外的流量現在從哪裡出去，只讀取。見[向外的連線](#向外的連線) |

- `vpn_borrow` 與 `vpn_return` 給「某個步驟需要機構網路」的情況用，見下面的〈借用連線〉。
- `vpn_wait` 可另指定 `target`（`connected` 或 `disconnected`）、`timeout_seconds`（1 至 45 秒，預設 15）和 `borrow_id`（只有 MCP 工具有，見〈借用連線〉）。逾時只停止等待，終端機回傳狀態碼 2。
- `vpn_add` 最多等待 45 秒。視窗還開著時回覆 `add_pending`，完成後用 `vpn_list` 查看結果。視窗開啟 120 秒後自動關閉，同時只能開一個，第二次呼叫會回覆 `busy`。
- 連線可以有名稱，方便分辨哪一組是哪個單位的 VPN。名稱是選填的：在新增連線的視窗裡填，或之後用 `vpn_rename`（終端機是 `che-vpn rename`）設定，`name` 給空字串就是清除。有名稱的連線，回覆裡的狀態多一個 `name` 欄位；沒有名稱的不帶這個欄位。名稱去掉頭尾空白後要有 1 到 40 個字元、最多 80 個 Unicode 碼位，不能以疊加符號開頭，空格後面也不能直接接疊加符號，不能有換行、控制字元或看不見的字元，空白只能用一般空格或全形空格，不能含有 `://`、`/`、`\`、`@` 或雙引號，不能有連續兩個冒號，不能含有連線的識別碼（`vpn_` 加十六個十六進位字元），文字、數字或連字號之間不能有點或冒號（冒號後面是漢字或假名時可以，例如 `臺大：圖書館`），也不能與另一組連線的名稱相同（只差在大小寫、全形半形或相容寫法的算相同，例如 `Ⅱ` 與 `II`；用西里爾字母、希臘字母或片假名寫成看起來一樣的常見字也算，例如 `工` 與片假名 `エ`。其他看起來像的字，例如 `I` 與 `l`，仍算不同）；不合規則時回覆 `invalidName`，設定不變。這些規則擋的是網址、主機名稱與 IP 位址常見的寫法（直接貼上的、用全形字寫的、用括號裡的數字或字母寫的），`v1.2` 這種寫法也會一起被擋。它們擋不住每一種寫法：點的旁邊加空白或別的符號、用其他文字系統的標點代替點或斜線、只有一段的主機名稱（例如 `localhost`）都會通過。一段普通文字是不是帳號、密碼，或是不是一句指令，程式也分辨不出來。連線中也可以改名，不影響通道。原本有別的名稱時，改名的回覆帶 `previous_name`，看得出是從什麼改來的。名稱可以被改成另一組原本的名稱，所以登入前請看視窗上方的主機名稱，那才是真正連的網站。指定連線仍然只用 `profile_id`，不能用名稱。名稱會顯示給 AI，請勿放入網址、帳號或密碼。0.4.0 與更早的版本不認得名稱：它讀設定時會略過名稱，寫回設定時會把名稱丟掉。舊版的伺服器與還連著的舊版登入程式都會寫設定（登入程式在連線結束時寫），所以更新之前請先中斷所有連線，更新之後請重新啟動每一個 AI 用戶端（Claude Code 與 Codex 共用同一份安裝時，兩邊都要），再替連線取名稱。
- 移除、清除或記住登入、變更協定都要在連線中斷或失敗時才能執行，使用中會回覆 `busy`。`vpn_check` 進行中也不能移除或清除登入；`vpn_connect` 開始時也會檢查版本，這時正在連線的那一組不能移除或清除登入，其他組仍然可以。反過來，移除或清除登入的途中（最長約 40 秒），任何一組連線都不能開始連線或做版本檢查，會回覆 `busy`，稍後再試即可；清除開始前就已經在做開始前版本檢查的那一組不受影響，會繼續連線。清除的途中若關掉 AI 用戶端或終端機，網站資料可能已經清掉而設定沒有改；設定有沒有改看得出來：清除登入用 `vpn_preference`（仍是 `remember` 就是沒有改），移除用 `vpn_list`（連線還在就是沒有移除）。網站資料有沒有清掉則看不出來。再要求一次就會完成。若清除失敗後過了一分鐘，沒有任何一組連線在使用（用 `vpn_list` 確認），也沒有別的 AI 用戶端或終端機正在做版本檢查、清除登入或移除，其他連線卻仍一直回覆 `busy`，請重新啟動這台 Mac。終端機指令相同。
- `pulse_check_passed` 只表示版本交握通過，`requested` 表示已送出要求。只有 `connected` 代表已建立通道。特定內網服務是否可用仍取決於權限、路由及 DNS。
- `eap_start` 表示準備登入，`web_login` 等待本人完成網站驗證，`eap_confirm` 等待閘道核准，`tunnel_setup` 取得網路設定，`system_approval` 等待本人在這台 Mac 允許這次連線，或在系統設定允許背景服務。通道程式沒有及時連上時回報 `timeout`，請重新連線；要查是哪一步，見下面〈通道程式沒有連上〉。請依 `next_action` 判斷下一步，不要循環呼叫重連。
- 在登入視窗按取消或關閉，會先確認一次。本人取消後狀態是 `failed`，`failure` 是 `loginCancelled`；要再登入時用 `vpn_reconnect`。
- 登入視窗在背景等待達 90 秒會提醒一次。短暫斷網時，在工作階段仍有效的前提下，每次中斷最多嘗試恢復三次，不重新開登入視窗；恢復後不到兩分鐘又中斷，次數接著算。這台 Mac 完全沒有網路時不用掉次數，等網路回來才嘗試；醒著等了 10 分鐘還沒有網路，就結束連線（`transportError`）。嘗試恢復的期間（狀態是 `reconnecting`），VPN 的路由與 DNS 會先撤回，這台 Mac 照沒有 VPN 時的樣子上網；恢復後再套用，不會再詢問。所以這段期間，原本走 VPN 的流量會改走一般網路。恢復時閘道可能核發另一個位址給這台 Mac，換到另一個網路之後，閘道自己的位址也可能不同：路由、DNS 與其他設定都相同時，會用新的位址繼續，但核發的位址換了時，在這之前已經開著的連線（例如 SSH）綁在舊位址上，要重新連。其他設定改變時不會套用，連線結束，`failure` 是 `settingsChanged`，請重新連線並登入。要重新驗證或伺服器拒絕時也會停止。

### 通道程式沒有連上

這時回報 `timeout`。程式把啟動的每一步寫進這台 Mac 的系統紀錄。剛失敗之後在終端機看（要寫完整路徑，zsh 有同名的內建指令）：

```bash
/usr/bin/log show --last 15m --predicate 'subsystem == "org.psychquant.che-vpn"'
```

只看最後一次連線的時間之後，由上往下比對，第一個符合的就是。那段時間沒有任何紀錄時，連線還沒走到啟動通道程式這一步，`timeout` 來自更早的步驟，例如登入等太久。

| 那一次的紀錄裡 | 表示 |
| --- | --- |
| 有 `sign-in program: the tunnel program took the request` | 通道程式接下了連線，`timeout` 來自別的步驟 |
| 有 `sign-in program: the tunnel program serves another connection` | 這台 Mac 的另一個帳號正在連線，或上一條連線的網路設定還在還原。等它結束之後再連 |
| 有 `tunnel program: refused a request` | 執行中的背景服務是別的版本，或是另一個帳號安裝的，拒絕了要求。再連線一次；仍然一樣時，用自己的帳號安裝一份 |
| 有 `tunnel program: started` | 背景服務啟動了，但沒有接下要求；接著若有 `ended, it could not turn off core files`，是自己的檢查沒過 |
| 只有 `sign-in program: the tunnel program did not take the request` | 背景服務沒有回應。用 `che-vpn service` 確認是已允許，再連線一次 |

寫進去的只有固定的英文句子，不含位址、帳號、檔案路徑或伺服器給的內容。系統自己會替每一筆加上程式的路徑與使用者編號，上面的指令不會顯示；要把紀錄交給別人時，請貼這個指令的輸出，不要給整份紀錄檔。

### 閘道結束連線時的回報

閘道結束工作階段時，`failure` 是下面三個代碼之一，與登入階段被拒絕的 `gatewayDenied` 不同。分類看閘道通知裡的數字：

| `failure` | 意思 | 數字 | `next_action` |
|---|---|---|---|
| `sessionTimedOut` | 工作階段逾時 | 8 | `retry`：重新連線並由本人登入 |
| `sessionReplaced` | 同一個帳號在別處建立了新的連線 | 6 | `review_failure`：重新連線可能中斷另一邊，請本人先確認 |
| `sessionEnded` | 其他原因，或不知道原因 | 其他數字，或沒有 | `retry` |

有數字時，狀態多一個 `gateway_error_type` 欄位，視窗的診斷代碼也附上它。隨通知送來的文字不會顯示或儲存。

這三個代碼會在四種時候出現。前三種，連線已經建立過：

1. 傳輸中收到閘道的結束通知。
2. 恢復時收到結束通知，不論在哪一步。
3. 恢復時被閘道拒絕，沒有收到結束通知（HTTP 401、403、驗證階段的拒絕，或要求重新登入）。沒有數字，一律是 `sessionEnded`。
4. 登入成功後、連線建立之前收到結束通知。這時連線還沒有建立過，說明會寫「連線建立之前」；每次都停在這裡時，請向服務單位確認這個帳號能不能用這種方式連線。啟動通道程式的期間送來的通知，要到開始傳輸才讀得到，所以算成第 1 種。

視窗的標題只看連線有沒有建立過：建立過是「Che VPN 連線已結束」，沒有建立過是「Che VPN 無法完成連線」。

閘道送出通知後立刻關閉連線時，送出資料可能先以傳輸錯誤失敗。這時 Che VPN 從送出失敗起最多等半秒，讓已經到達的通知被讀完，讀到了就照通知回報，沒有才當成斷網。半秒是等通知的上限，不是保證多久之內回報。連線若是被重設、已經到達的通知讀不出來，照原本的錯誤回報；送出失敗被歸成逾時或憑證錯誤時不等；在本機量測，對方關閉連線不會被歸成這兩種（見[相容性紀錄](docs/compatibility.md)）。這個做法沒有對真的閘道測過。

其他情況回報別的代碼，例如：

- 閘道沒有送出結束通知就中斷，或很久沒有回應：先嘗試恢復，三次都連不上時是 `transportError`。
- 閘道的憑證不被 macOS 接受：`certificateInvalid`，馬上回報，不等到時限。恢復時遇到的話，三次嘗試照樣做完，每次約 25 秒，因為無線網路的登入頁也可能代替閘道回答；最後一次仍是這樣才回報。
- 恢復時閘道要求裝置檢查：`hostCheckRequired`。
- 第一次連線、登入視窗開啟之前收到結束通知：這時沒有工作階段可以結束，和其他不該出現的回答一樣，版本交握階段是 `pulseNegotiation`，之後是 `protocolMismatch`。登入視窗開著的期間送來的通知，要到登入完成後才讀得到，所以算成上面的第 4 種。
- 連線結束後網路設定還原失敗：`networkCleanup`，`next_action` 是 `review_failure`。不論連線為什麼結束都一樣，因為這是要先處理的事。

還原失敗、而連線原本是在前三種時候結束的，上面的代碼改放在 `ended_by` 欄位，有數字時也帶 `gateway_error_type`。視窗與說明這個失敗的回覆（`vpn_status`、`vpn_wait`、被拒絕的 `vpn_connect`）先說明還原失敗，再用一句話說明閘道先前結束了這次連線；診斷代碼寫成 `networkCleanup · sessionTimedOut (8) · pulse` 這樣的形式。還原失敗、而連線是因為別的原因結束時，沒有 `ended_by`，也沒有 `gateway_error_type`。

## 借用連線

抓期刊全文、連只對機構開放的主機這類步驟，只在做的時候需要 VPN。借用讓 AI 用完就放掉，又不會關掉你自己開的連線。plugin 附的 `vpn-borrow` skill 寫明 AI 哪些直接做、哪些先問、哪些不做。

| 情況 | 歸還最後一筆借用時 |
| --- | --- |
| 沒連上，由借用開啟 | 中斷 |
| 你自己開的，後來被借用 | 不中斷 |
| 由借用開啟，之後你要求 `vpn_connect` 或 `vpn_reconnect` | 不中斷，這次連線算你的 |
| 還有別的借用沒歸還 | 不中斷 |
| 那一次連線已經結束，後來又連上 | 不中斷，回覆 `borrow_gone` |

- 借用不等登入就回覆；設定為 `pulse` 的連線會先做版本檢查。回覆是 `borrowed`（已連上）或 `borrow_pending`（等登入或正在連線），兩者都帶 `borrow_id`。沒有 `borrow_id` 就是沒有借到。等連線時請在 `vpn_wait` 帶上 `borrow_id`：借到的那一次連線已經不在時會回覆 `borrow_gone`，不會把別人後來開的連線當成借到的。上次連線失敗時不會自動重試，回覆 `retry_required`。
- 有借用時，狀態多兩個欄位：`borrows` 是筆數，`closes_on_return` 是歸還最後一筆時會不會中斷。沒有借用時，回覆和以前相同。
- 你隨時可以中斷，不受借用影響。
- 借用沒有期限。AI 沒有歸還就結束對話時，連線會留著，請自己中斷。一次連線最多 64 筆借用。
- 0.5.0 與更早的版本不認得借用。更新後還在執行的舊版程式寫回設定時會丟掉紀錄，結果是連線留著、不會誤關。更新之後請重新啟動 AI 用戶端。
- 借用、歸還與接手的判斷有自動測試；從登入到歸還的整個流程在一個真的閘道上測過，見[實測紀錄](docs/compatibility.md)。

### 別的 VPN 用戶端

借用而需要開新連線時，會先看這台 Mac 上有沒有別的 VPN 用戶端（例如 Ivanti Secure Access、FortiClient）的通道。`vpn_connect` 是你自己要求的，不做這個檢查。

| 別的用戶端 | 借用時 |
| --- | --- |
| 連的是同一個入口 | 不另外開啟，回覆 `other_client_connected`：直接使用那一條 |
| 所有流量都走它，看不出連的是不是這個入口 | 不開啟，回覆 `other_vpn` |
| 只有部分流量走它，看不出連的是不是這個入口 | 照常開啟 |
| 沒有通道 | 照常開啟 |
| 量不到，或分不出是不是 Che VPN 自己的通道 | 不開啟，回覆 `network_unknown` |

- `vpn_others` 單獨查這些：`present`（有沒有）、`full_tunnel`（是不是所有流量都走它，IPv4 或 IPv6 其中一種就算）、`leads_to`（連到哪幾組已設定的連線；沒有這個欄位表示不知道）。回覆不帶位址、介面或用戶端的名稱。
- 只讀取系統的網路服務與路由表，從不開、關或切換別的用戶端。只有看到別的通道、而且有可以比對的路由時，才會查各組入口主機名稱的 DNS。
- 判斷「同一個入口」的依據：用戶端會替自己連著的伺服器加一條不走通道的主機路由。用戶端沒有加這條路由、入口只有 IPv6 位址，或同一個主機有兩組以上的連線時看不出來；別的程式剛好替入口加了同樣的路由時會判斷錯。
- 用很多條小網段拼成的全通道（例如 WireGuard 排除區域網路時）會被當成只有部分流量走它。
- Che VPN 連著時，唯一一條沒有登記網路服務的通道會當成它自己的。
- 檢查之後、登入視窗開啟之前才連上的用戶端看不到。瀏覽器裡的網頁模式 VPN 不改變路由，也看不到。
- 上次用 Che VPN 連線失敗時，借用也會先看這些：別的用戶端已連著同一個入口就回覆 `other_client_connected`，否則回覆 `retry_required`，不自動重試。
- 已實測（macOS 27.4）：沒有別的用戶端連著時，回覆沒有通道；Ivanti Secure Access 以全通道連著一組已設定的入口時，正確指出那一組，借用那一組回覆 `other_client_connected`，借用另一組被拒絕。
- 只有自動測試：FortiClient、只有部分流量走別的用戶端、兩個用戶端同時連著、Che VPN 自己也連著。

## 向外的連線

前面的連線都是連進機構。這一種相反：人在機構的網路裡，讓這台 Mac 的流量從你向業者租的 VPN 出去。用的是 WireGuard，業者要能讓你登記自己的公鑰並下載設定檔（例如 Surfshark 的手動設定）。連線之前，請先確認機構的網路使用規範允許這樣做。

1. `che-vpn outward key` 顯示這台 Mac 的公鑰。第一次執行時產生一對金鑰，私鑰留在登入鑰匙圈，不會顯示。
2. 到業者的網站登記這個公鑰，選一台伺服器，下載 WireGuard 設定檔。
3. `che-vpn outward add <檔案> [名稱]` 加入連線。同一台伺服器再加入一次，就更新那一組。
4. 之後和其他連線一樣，用 `vpn_connect` 或 `che-vpn connect ID` 連線。沒有登入網頁。AI 工具要求時，視窗會寫出伺服器的名稱，並說明全部流量都會走它，按「允許這次連線」才開始。

設定檔要剛好有一台伺服器、`AllowedIPs` 含 `0.0.0.0/0`、有 IPv4 的 DNS。含 `PostUp` 這類指令、`PresharedKey`，或別台電腦的私鑰時不接受。原因會寫在訊息裡，不會重複檔案的內容。

- **全部流量都走通道。** IPv6 也導進通道，但引擎不傳送 IPv6，所以連線期間 IPv6 不通，程式會改用 IPv4。所在的區域網路照常直接連。任何一條路由加不上就不算連上。
- **伺服器沒有回應時，流量停住，不會改走原本的網路。** 狀態是 `reconnecting`，選單列寫「VPN 沒有回應，網路暫停」。伺服器回應後自己接上；要恢復上網就中斷連線。
- **擋不住的情況**：你中斷連線、登入程式或引擎自己結束、這台 Mac 重新開機，流量都會回到原本的網路。自己指定網路介面的程式也可以繞過通道。這不是防火牆。
- 一次只能有一組連線，向外與連進機構的不能同時用。
- 登入、帳密、協定與範圍的指令對向外的連線不適用，也不能借用。

`vpn_list` 的狀態對向外的連線多一個 `direction: outward`。

### 從哪裡出去

`vpn_exit` 比對這台 Mac 的路由，回覆 `exit`，不送出任何東西，也不帶位址或介面的名稱：

| `exit` | 意思 |
| --- | --- |
| `outward_vpn` | 經過向外的連線 |
| `held` | 向外的連線沒有回應，流量停住 |
| `institution_vpn` | 經過連進機構的連線 |
| `other_vpn` | 經過別的 VPN 用戶端 |
| `institution_network` | 直接從這個網路出去，你標記過它是機構的 |
| `unmarked_network` | 直接從這個網路出去，沒有標記。不代表它不是機構的 |
| `mixed` | 走不同的路 |
| `unknown` | 看不出來，或連線正在變動 |

程式看不出哪個網路是機構的，要由你標記：人在那裡時執行 `che-vpn network institution`，用 `che-vpn network clear` 取消。AI 工具不能標記。同一個機構的有線與無線可能是不同的網路，要各標記一次。

向外的連線還沒有用真的伺服器測過，見[實測紀錄](docs/compatibility.md)。

## 測試與移除

```sh
make test
make build
.build/release/che-vpn-package check .build/package
CHE_VPN_PRODUCTS=".build/package/Che VPN.app/Contents/Helpers" swift test --filter ServeTests
```

最後一行對 `.build/package` 裡打包好的 `che-vpn` 再跑一次 MCP 與終端機指令的測試。測試使用合成資料、暫時的家目錄與本機通訊，不讀你的連線設定，不會登入 VPN 或取用真實密碼。詳見 [安全與儲存設計](docs/security.md)。

先中斷現有連線。若要保留程式但停用 AI 操作，Codex 執行 `codex mcp remove che-vpn`；Claude Code 執行 `claude plugin disable che-vpn@mac-helpdesk` 停用，或 `claude plugin uninstall che-vpn@mac-helpdesk` 移除，再重新啟動（用 `--plugin-dir` 載入的，啟動時不加它）。兩者都會留下程式與設定。移除前先執行 `che-vpn service off` 取消登記背景服務，可再用 `che-vpn remove ID` 清除各組設定，並在「鑰匙圈存取」處理不再需要的項目。程式是 `/Applications/Che VPN.app`（或你家目錄的 `Applications` 裡那一份），另外有連結 `~/.local/bin/che-vpn` 與空的鎖檔 `~/.local/bin/.che-vpn-install.lock`。安裝被強制中斷時，App 旁邊可能留下隱藏的 `.che-vpn-` 加一串識別碼的資料夾，一小時後再安裝時會清掉；下載被強制中斷時，留下的檔案在系統的暫存目錄，由 macOS 清掉。只刪除這些專屬項目。

## 發版（維護者）

發布檔是一個壓縮檔 `che-vpn-<版本>-macos.zip`，最上層只有 `Che VPN.app`，指令 `che-vpn` 在它裡面。四個程式都是 arm64 加 x86_64 的通用執行檔，各自以自己的識別名稱用 Developer ID 簽章並開啟強化執行環境，整包送 Apple 公證，公證票證附在 `Che VPN.app` 上，授權條款在 `Che VPN.app/Contents/Resources/LICENSE`，用到的套件的授權條款與聲明在旁邊的 `THIRD-PARTY-NOTICES.txt`。

第三方聲明每次打包時重新產生，內容取自 `Package.resolved` 鎖定的每一個套件，以及 `wireguard/go.mod` 列出的 Go 模組；Go 自己的授權條款放在 `Resources/notices/go/`。套件的原始碼不是鎖定的那一版、或最上層找不到授權條款時，打包會停下。打包不會檢查程式是不是用這些套件建置的，所以換過套件之後要先建置；上面的 `make` 指令都會先做。連進程式的套件裡若收了別人的程式卻沒有附授權（目前只有 Yams 裡的 libyaml），把那一份放在 `Resources/notices/<套件>/`；新增或升級套件時要自己看有沒有這種情況，程式看不出來。

plugin 的啟動程式檢查壓縮檔裡的檔名、版本、簽章與公證，有一項不符就不安裝。它不另外檢查的有：程式是不是兩種架構都有、有沒有開啟強化執行環境、有沒有附授權條款與第三方聲明，以及票證有沒有附在 App 上（它只問有沒有公證，而且一定會連到 Apple 查）。這些由下面的步驟負責：不是通用執行檔時第一步就停下；強化執行環境在第一步簽章時開啟，授權條款與第三方聲明也在第一步放入；票證附不上時第三步就停下。

需要鑰匙圈裡的 Developer ID Application 憑證，以及用 `xcrun notarytool store-credentials` 存好的公證設定。分三步，依序執行，不要在同一個目錄同時跑兩步。三步都會連到 Apple（時間戳、公證、票證），只有第二步會把程式上傳：

```sh
make release-sign DEVELOPER_ID="<憑證的名稱或 SHA-1>"    # 建置、簽章、本機檢查
make release-notarize NOTARY_PROFILE="<公證設定的名稱>"   # 確認是發布者簽的，再上傳到 Apple 公證並等待結果
make release-finish                                        # 附上票證、重新壓縮、解開後檢查內容、版本、簽章與公證
```

`make release-signed` 依序做完三步。公證剛通過時，Apple 那邊可能還查不到；第三步會說明原因，每 30 秒再查一次，最多等 15 分鐘。還是查不到才停下，那時確認網路，再執行一次 `make release-finish`，不必重做前兩步。

結果在 `.build/dist/`，旁邊有 SHA-256；沒有通過檢查的檔案不會放進去。那裡已經有同一版的壓縮檔或它的 `.sha256` 時，第三步會停下，不會覆寫；要重做同一版，先把這兩個檔移走。啟動程式不比對這個 `.sha256`。發布到 GitHub 時，tag 是 `v<版本>`，檔名照上面的格式，plugin 才找得到。

想先試做第一步而手邊沒有憑證時，用 `make release-sign DEVELOPER_ID=-`。這樣做出來的只有本機簽章，後兩步會拒絕它，不會上傳。

打包與檢查由 `che-vpn-package` 執行（`Sources/Packaging`），它不在安裝的內容裡。安裝由 App 裡的 `che-vpn install` 自己做（`Sources/Installing`），`make install` 與 plugin 都用它。已經發布的檔案，任何人都可以用它做一次與第三步相同的檢查；要連上網路，不需要憑證。它比啟動程式嚴格：啟動程式會重設檔案的權限，這裡則照壓縮檔裡的權限檢查：

```sh
swift build -c release
.build/release/che-vpn-package release-verify <下載的壓縮檔> <版本>
```

## 授權

MIT，見 [LICENSE](LICENSE)。
