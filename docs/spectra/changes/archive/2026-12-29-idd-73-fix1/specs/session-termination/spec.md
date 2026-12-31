## MODIFIED Requirements

### Requirement: The failure dialog says an ended session has ended

For the failure codes `sessionTimedOut`, `sessionReplaced`, `sessionEnded` and `settingsChanged`, the failure dialog title SHALL state that the connection has ended when the session had been established, that is, when the failure was raised while data was being transferred or while the session was being resumed. When one of these codes is raised before the session was established, and for every other failure code, the title SHALL state that the connection could not be completed. A failure raised by the data transfer SHALL be recorded as one of an established session, and a failure raised by any earlier step SHALL NOT.

#### Scenario: The failure dialog is shown

- **WHEN** the failure dialog is prepared for a failure code
- **THEN** its title is chosen by whether the code is one of these four codes and whether the session had been established

##### Example: dialog title by failure code

| Failure code | Session established | Title |
| ------------ | ------------------- | ----- |
| `sessionTimedOut` | yes | Che VPN 連線已結束 |
| `sessionReplaced` | yes | Che VPN 連線已結束 |
| `sessionEnded` | yes | Che VPN 連線已結束 |
| `settingsChanged` | yes | Che VPN 連線已結束 |
| `sessionTimedOut` | no | Che VPN 無法完成連線 |
| `sessionReplaced` | no | Che VPN 無法完成連線 |
| `sessionEnded` | no | Che VPN 無法完成連線 |
| `settingsChanged` | no | Che VPN 無法完成連線 |
| `gatewayDenied` | no | Che VPN 無法完成連線 |
| `timeout` | yes | Che VPN 無法完成連線 |

#### Scenario: A failure is recorded with whether the session was established

- **WHEN** an error is turned into the event that ends the tunnel
- **THEN** the event records the session as established only when the caller says the error was raised by the data transfer

##### Example: established flag of the tunnel event

| Error | Raised by | Failure code | Error type | Established |
| ----- | --------- | ------------ | ---------- | ----------- |
| session ended, error type 6 | the data transfer | `sessionReplaced` | 6 | yes |
| session ended, error type 6 | an earlier step | `sessionReplaced` | 6 | no |
| sign-in refusal | an earlier step | `gatewayDenied` | none | no |
