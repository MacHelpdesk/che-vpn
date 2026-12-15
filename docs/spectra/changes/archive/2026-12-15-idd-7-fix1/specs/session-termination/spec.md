## MODIFIED Requirements

### Requirement: A failed network clean-up keeps the reason the gateway ended the session

When the data transfer of an established session ended with the session-ended error and the network settings were then not restored, the failure code SHALL be `networkCleanup`, and the tunnel event SHALL additionally carry the ended-session code the error type maps to (`sessionTimedOut`, `sessionReplaced` or `sessionEnded`) and the error type when one was read. When the transfer ended in any other way and the settings were not restored, the event SHALL carry neither. When the settings were restored, the event SHALL be the same as before this requirement.

The stored session SHALL keep that code only when the failure is `networkCleanup` and the code is one of the three ended-session codes. The status of the connection SHALL then have the field `ended_by` with that code; in every other case the status SHALL have no `ended_by` field. `next_action` SHALL be the one of `networkCleanup`.

The text that explains such a failure SHALL be the message of `networkCleanup`, an empty line, and one sentence for the ended-by code that says the gateway had ended the session before and why. That sentence SHALL NOT tell the person to reconnect: the clean-up is what the person acts on. The failure dialog SHALL show this text, and its diagnostic line SHALL name both codes, with the error type in parentheses after the ended-by code when one was read. Every reply of the MCP tools that explains the failed status SHALL begin with the same text: the reply of `vpn_status` and of `vpn_wait` for the failed connection, and the reply that refuses `vpn_connect` because of the failure (`vpn_reconnect` is not refused: it starts a new connection, whose status no longer holds the failure).

One function SHALL turn a tunnel event into what is stored (failure code, ended-by code, error type) and what the dialog shows (title, text, diagnostic line), and the code that ends the tunnel SHALL use its result for both.

Known limitation: a process started before the upgrade that introduced the stored field drops it when it writes the state file back.

#### Scenario: The gateway ends a session and the network settings are not restored

- **WHEN** the data transfer ends and the network clean-up reports whether the settings were restored
- **THEN** the tunnel event is the one the Example gives for that transfer error and clean-up result

##### Example: tunnel event after the data transfer

| Transfer error | Settings restored | Failure | Ended by | Error type |
| -------------- | ----------------- | ------- | -------- | ---------- |
| session ended, error type 6 | no | `networkCleanup` | `sessionReplaced` | 6 |
| session ended, error type 8 | no | `networkCleanup` | `sessionTimedOut` | 8 |
| session ended, no error type | no | `networkCleanup` | `sessionEnded` | none |
| none | no | `networkCleanup` | none | none |
| transport failure | no | `networkCleanup` | none | none |
| session ended, error type 6 | yes | `sessionReplaced` | none | 6 |

#### Scenario: The status of a failed clean-up is produced

- **WHEN** a failure is recorded with an ended-by code and an error type, and the status of the connection is produced
- **THEN** the status has the fields the Example gives

##### Example: status fields for a failed clean-up

| Recorded failure | Ended-by code passed | Error type passed | `ended_by` | `gateway_error_type` | `next_action` |
| ---------------- | -------------------- | ----------------- | ---------- | -------------------- | ------------- |
| `networkCleanup` | `sessionTimedOut` | 8 | `sessionTimedOut` | 8 | `review_failure` |
| `networkCleanup` | `sessionEnded` | none | `sessionEnded` | field absent | `review_failure` |
| `networkCleanup` | none | 9 | field absent | field absent | `review_failure` |
| `networkCleanup` | `gatewayDenied` | 9 | field absent | field absent | `review_failure` |
| `gatewayDenied` | `sessionTimedOut` | 8 | field absent | field absent | `check_policy` |
| `sessionTimedOut` | `sessionTimedOut` | 8 | field absent | 8 | `retry` |

#### Scenario: The failure dialog of a failed clean-up is shown

- **WHEN** the failure dialog is produced for a failure with an ended-by code
- **THEN** its diagnostic line is the one the Example gives, and its text is the message of the failure, an empty line, and the sentence the Example gives for the ended-by code

##### Example: diagnostic line with an ended-by code

| Failure code | Ended by | Error type | Protocol | Diagnostic line |
| ------------ | -------- | ---------- | -------- | --------------- |
| `networkCleanup` | `sessionTimedOut` | 8 | pulse | `networkCleanup · sessionTimedOut (8) · pulse` |
| `networkCleanup` | `sessionEnded` | none | pulse | `networkCleanup · sessionEnded · pulse` |
| `networkCleanup` | none | none | auto | `networkCleanup · auto` |

##### Example: sentence for the ended-by code

| Ended-by code | Sentence after the message of `networkCleanup` and an empty line |
| ------------- | ---------------------------------------------------------------- |
| `sessionTimedOut` | 在這之前，閘道已經結束這次連線：工作階段已逾時。 |
| `sessionReplaced` | 在這之前，閘道已經結束這次連線：同一個帳號在別處建立了新的連線。 |
| `sessionEnded` | 在這之前，閘道已經結束這次連線。 |
| `gatewayDenied` | no sentence: the text is the message of `networkCleanup` alone |

##### Example: replies that explain a failed clean-up

A connection whose stored failure is `networkCleanup` with the ended-by code `sessionTimedOut` and the error type 8.

| Tool called | Reply code | Reply text begins with the two-part text |
| ----------- | ---------- | ---------------------------------------- |
| `vpn_status` | `failed` | yes |
| `vpn_wait` | `failed` | yes |
| `vpn_connect` | `retry_required` | yes |
| `vpn_disconnect` | `unchanged` | no |

#### Scenario: A tunnel event becomes the stored failure and the dialog

- **WHEN** the tunnel ends with an event
- **THEN** the report made from the event has the values the Example gives, and a disconnected event has no report

##### Example: report of a tunnel event

| Event | Protocol | Failure | Ended by | Error type | Title | Diagnostic line |
| ----- | -------- | ------- | -------- | ---------- | ----- | --------------- |
| failed `networkCleanup`, error type 8, established, ended by `sessionTimedOut` | pulse | `networkCleanup` | `sessionTimedOut` | 8 | Che VPN 無法完成連線 | `networkCleanup · sessionTimedOut (8) · pulse` |
| failed `sessionReplaced`, error type 6, established | pulse | `sessionReplaced` | none | 6 | Che VPN 連線已結束 | `sessionReplaced (6) · pulse` |
| failed `sessionReplaced`, error type 6, not established | pulse | `sessionReplaced` | none | 6 | Che VPN 無法完成連線 | `sessionReplaced (6) · pulse` |
| failed `gatewayDenied`, not established | auto | `gatewayDenied` | none | none | Che VPN 無法完成連線 | `gatewayDenied · auto` |
| disconnected | pulse | no report | | | | |

### Requirement: The gateway error type is kept with the failure

When a session fails with the session-ended error, whether it had been established or the error was raised during a first tunnel setup, the numeric error type SHALL be stored with the failure in the session state and SHALL appear in the status of that connection as `gateway_error_type`. When the failure is `networkCleanup` and the stored state carries the reason the gateway ended the session, the error type SHALL be stored and SHALL appear in the same way. When no error type was read, or the failure is neither an ended session nor such a `networkCleanup`, the status SHALL have no `gateway_error_type` field. The diagnostic line of the failure dialog SHALL show the error type in parentheses when one is stored, after the code of the ended session: the failure code, or the ended-by code when the failure is `networkCleanup`.

#### Scenario: A failed session is reported with its error type

- **WHEN** an ended session is recorded as failed and its status or failure dialog is produced
- **THEN** the status carries `gateway_error_type` and the diagnostic line shows the number, or neither does when no error type is stored

##### Example: status field for the gateway error type

| Recorded failure | Recorded error type | `gateway_error_type` in status |
| ---------------- | ------------------- | ------------------------------ |
| `sessionEnded` | 7 | 7 |
| `sessionTimedOut` | 8 | 8 |
| `sessionEnded` | none | field absent |
| `gatewayDenied` | none | field absent |

##### Example: diagnostic line of the failure dialog

| Failure code | Error type | Protocol | Diagnostic line |
| ------------ | ---------- | -------- | --------------- |
| `sessionEnded` | 7 | pulse | `sessionEnded (7) · pulse` |
| `sessionTimedOut` | 8 | pulse | `sessionTimedOut (8) · pulse` |
| `sessionEnded` | none | pulse | `sessionEnded · pulse` |
| `gatewayDenied` | none | auto | `gatewayDenied · auto` |
