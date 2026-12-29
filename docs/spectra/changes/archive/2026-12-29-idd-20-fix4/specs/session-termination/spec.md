## MODIFIED Requirements

### Requirement: The failure dialog says an ended session has ended

The title of the failure dialog SHALL state that the connection has ended when the session had been established, and that the connection could not be completed when it had not, whatever the failure code is. A session had been established when its data transfer had begun, which is when its state became `connected`: a failure while data was being transferred, while the session was being resumed, or of the clean-up after that. A failure of any earlier step (the sign-in, the request for the network settings, the authorization, the set-up of the interface), and a failed clean-up when no transfer had begun, is one of a session that had not been established.

When the person asked to disconnect a session that had not been established, what ends it after that SHALL NOT be reported as a failure: the session is disconnected, and there is no dialog. A failure after which network settings may be left SHALL be reported also then: `networkCleanup`, and `configurationFailed`, which is what an unconfirmed set-up by the tunnel program gives. That code also stands for settings of the gateway that cannot be used, with which nothing was set up; it does not tell the two apart, so it is reported in both cases. The look at what the person asked and the record SHALL be one step.

The message of a failure code that can come both before and after the connection was there SHALL NOT say whether it was there: the title does. The three codes of an ended session are the exception: they have a text for each case (see the requirement on an end before the connection was there).

Known limitation: what the gateway sends while the person is asked for the authorization is read when the data transfer begins. An end of the session that was sent then counts as one of an established session.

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

##### Example: messages of failures that come before and after

| Failure code | The message does not contain |
| ------------ | ---------------------------- |
| `pulseNegotiation` | 尚未, 沒有建立, 未提供, 連線已結束, 連線中斷 |
| `gatewayRedirect` | 尚未, 沒有建立, 未提供, 連線已結束, 連線中斷 |
| `protocolMismatch` | 尚未, 沒有建立, 未提供, 連線已結束, 連線中斷 |
| `networkCleanup` | 尚未, 沒有建立, 未提供, 連線已結束, 連線中斷 |
| `transportError` | 尚未, 沒有建立, 未提供, 連線已結束, 連線中斷, 斷了 |
| `unsupportedGateway` | 尚未, 沒有建立, 未提供, 連線已結束, 連線中斷 |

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
| is ended by the gateway with the error type 8 before it gave its settings | Che VPN 無法完成連線 | `sessionTimedOut`, 8, not established |
| is not allowed by the person | Che VPN 無法完成連線 | `notAuthorized`, not established |
| is ended by the gateway with the error type 8 while data is carried, and the settings are not restored | Che VPN 連線已結束 | `networkCleanup`, 8, ended by `sessionTimedOut`, established |
| is stopped by the person before data is carried, and the settings are not restored | Che VPN 無法完成連線 | `networkCleanup`, not established |
| is stopped by the person | no dialog | disconnected, no failure |
| is stopped by the person during the authorization, which is then refused | no dialog | disconnected, no failure |
| is stopped by the person while the interface is set up, and the tunnel program does not confirm it | Che VPN 無法完成連線 | `configurationFailed`, not established |

### Requirement: Ended sessions map to their own failure codes and next actions

The session-ended error SHALL map to a failure code by error type: 8 to `sessionTimedOut`, 6 to `sessionReplaced`, and every other value or an absent error type to `sessionEnded`. The mapping SHALL be the same whether the error was raised for an established session, while that session was being resumed, or during a first tunnel setup. The next action for a failed session SHALL be `retry` for `sessionTimedOut` and `sessionEnded`, and `review_failure` for `sessionReplaced`. Each of the three codes SHALL have a message that differs from the message of `gatewayDenied`. There are two exceptions. When the network settings of an established session are not restored, the failure is `networkCleanup`, and the code of the mapping is kept next to it (see the requirement on a failed network clean-up). When the person had asked to disconnect before the connection was there, there is no failure (see the requirement on the failure dialog).

#### Scenario: An ended session is reported

- **WHEN** a session fails with the session-ended error, whether or not it had been established, and the network settings were restored or never changed
- **THEN** the stored failure code and the next action follow the mapping for its error type

##### Example: failure codes and next actions for ended sessions

| Error type | Failure code | Next action |
| ---------- | ------------ | ----------- |
| 8 | `sessionTimedOut` | `retry` |
| 6 | `sessionReplaced` | `review_failure` |
| 7 | `sessionEnded` | `retry` |
| 42 | `sessionEnded` | `retry` |
| absent | `sessionEnded` | `retry` |
