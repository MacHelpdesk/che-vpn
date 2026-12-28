## MODIFIED Requirements

### Requirement: The failure dialog says an ended session has ended

The title of the failure dialog SHALL state that the connection has ended when the session had been established, and that the connection could not be completed when it had not, whatever the failure code is. A session had been established when its data transfer had begun, which is when its state became `connected`: a failure while data was being transferred, while the session was being resumed, or of the clean-up after that. A failure of any earlier step (the sign-in, the request for the network settings, the authorization, the set-up of the interface), and a failed clean-up when no transfer had begun, is one of a session that had not been established.

When the person asked to disconnect a session that had not been established, what ends it after that SHALL NOT be reported as a failure: the session is disconnected, and there is no dialog. Network settings that were not restored SHALL be reported also then.

#### Scenario: The failure dialog is shown

- **WHEN** the failure dialog is prepared for a failure code
- **THEN** its title is chosen by whether the session had been established

##### Example: dialog title by failure code

| Failure code | Session established | Title |
| ------------ | ------------------- | ----- |
| `sessionTimedOut` | yes | Che VPN 連線已結束 |
| `sessionReplaced` | yes | Che VPN 連線已結束 |
| `sessionEnded` | yes | Che VPN 連線已結束 |
| `settingsChanged` | yes | Che VPN 連線已結束 |
| `networkCleanup` | yes | Che VPN 連線已結束 |
| `transportError` | yes | Che VPN 連線已結束 |
| `timeout` | yes | Che VPN 連線已結束 |
| `sessionTimedOut` | no | Che VPN 無法完成連線 |
| `sessionReplaced` | no | Che VPN 無法完成連線 |
| `sessionEnded` | no | Che VPN 無法完成連線 |
| `settingsChanged` | no | Che VPN 無法完成連線 |
| `gatewayDenied` | no | Che VPN 無法完成連線 |
| `transportError` | no | Che VPN 無法完成連線 |
| `timeout` | no | Che VPN 無法完成連線 |

#### Scenario: A failure is recorded with whether the session was established

- **WHEN** an error is turned into the event that ends the tunnel
- **THEN** the event records whether the session had been established when the failure happened; settings that were not restored are a failure of an established session only when a transfer had begun

##### Example: established flag of the tunnel event

| Error | Raised by | Failure code | Error type | Established |
| ----- | --------- | ------------ | ---------- | ----------- |
| session ended, error type 6 | the data transfer | `sessionReplaced` | 6 | yes |
| session ended, error type 6 | an earlier step | `sessionReplaced` | 6 | no |
| sign-in refusal | an earlier step | `gatewayDenied` | none | no |
| none, but the settings were not restored | the clean-up after the data transfer | `networkCleanup` | none | yes |

##### Example: where the failure happens

| The tunnel | Title | Stored |
| ---------- | ----- | ------ |
| is ended by the gateway with the error type 6 while data is carried | Che VPN 連線已結束 | `sessionReplaced`, 6, established |
| is ended by the gateway with the error type 6 before the tunnel program was allowed | Che VPN 無法完成連線 | `sessionReplaced`, 6, not established |
| fails before the gateway gave its settings | Che VPN 無法完成連線 | the failure, not established |
| is ended by the gateway with the error type 8 while data is carried, and the settings are not restored | Che VPN 連線已結束 | `networkCleanup`, 8, ended by `sessionTimedOut`, established |
| is stopped by the person before data is carried, and the settings are not restored | Che VPN 無法完成連線 | `networkCleanup`, not established |
| is stopped by the person | no dialog | disconnected, no failure |
| is stopped by the person during the authorization, and the gateway ends it at the same time | no dialog | disconnected, no failure |

### Requirement: An end before the connection was there is said as such

When a session fails with `sessionTimedOut`, `sessionReplaced` or `sessionEnded` before it was established, the failure dialog and every reply of the MCP tools that explains the failed status SHALL say that the gateway ended the session after the sign-in and before the connection was there. They SHALL NOT say that a connection was ended. For `sessionTimedOut` and `sessionEnded` the text SHALL also say whom to ask when it ends there each time: the service can refuse this account or this kind of client with such an end. How often it happened is not counted, and the next action SHALL stay the one of the code.

A reply knows it from the phase the session had when it failed: a session that had been connected has the phase `online`, `recovering` or `stopping`. A record of an older version without a phase SHALL be explained like an ended connection.

#### Scenario: The gateway ends the session before the connection was there

- **WHEN** a session fails with a code of the Example before it was established
- **THEN** the dialog and the replies give the text of the Example, and when it had been established the message of the code

##### Example: text of an early end

| Failure code | Text |
| ------------ | ---- |
| `sessionTimedOut` | 登入之後、連線建立之前，閘道就結束了工作階段：工作階段已逾時。請重新連線並登入。每次都停在這裡時，請向服務單位確認這個帳號能不能用這種方式連線。 |
| `sessionReplaced` | 登入之後、連線建立之前，閘道就結束了工作階段：同一個帳號在別處建立了新的連線。重新連線可能中斷另一邊，請先確認。 |
| `sessionEnded` | 登入之後、連線建立之前，閘道就結束了工作階段。請重新連線並登入。每次都停在這裡時，請向服務單位確認這個帳號能不能用這種方式連線。 |
| `gatewayDenied` | the message of the code, as when established |

##### Example: phase of the failure

| Phase before the failure `sessionEnded` | The replies of `vpn_status`, `vpn_wait` and `vpn_connect` begin with |
| --------------------------------------- | --------------------------------------------------------------------- |
| `eap_confirm` | the text of an early end |
| `tunnel_setup` | the text of an early end |
| `system_approval` | the text of an early end |
| `tunnel` | the text of an early end |
| `online` | the message of the code |
| `recovering` | the message of the code |
| none, in a record of an older version | the message of the code |
