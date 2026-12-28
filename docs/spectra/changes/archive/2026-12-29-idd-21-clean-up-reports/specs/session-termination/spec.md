## MODIFIED Requirements

### Requirement: Ended sessions map to their own failure codes and next actions

The session-ended error SHALL map to a failure code by error type: 8 to `sessionTimedOut`, 6 to `sessionReplaced`, and every other value or an absent error type to `sessionEnded`. The mapping SHALL be the same whether the error was raised for an established session, while that session was being resumed, or during a first tunnel setup. The next action for a failed session SHALL be `retry` for `sessionTimedOut` and `sessionEnded`, and `review_failure` for `sessionReplaced`. Each of the three codes SHALL have a message that differs from the message of `gatewayDenied`. There is one exception: when the network settings of an established session are not restored, the failure is `networkCleanup`, and the code of the mapping is kept next to it (see the requirement on a failed network clean-up).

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

### Requirement: A failed network clean-up keeps the reason the gateway ended the session

When the data transfer of an established session ended with the session-ended error and the network settings were then not restored, the failure code SHALL be `networkCleanup`, and the tunnel event SHALL additionally carry the ended-session code the error type maps to (`sessionTimedOut`, `sessionReplaced` or `sessionEnded`) and the error type when one was read. When the transfer ended in any other way and the settings were not restored, the event SHALL carry neither. When the settings were restored, the event SHALL be the same as before this requirement.

The stored session SHALL keep that code only when the failure is `networkCleanup` and the code is one of the three ended-session codes. The status of the connection SHALL then have the field `ended_by` with that code; in every other case the status SHALL have no `ended_by` field. `next_action` SHALL be the one of `networkCleanup`.

The text that explains such a failure SHALL be the message of `networkCleanup`, an empty line, and one sentence for the ended-by code that says the gateway had ended the session before and, for `sessionTimedOut` and `sessionReplaced`, why. That sentence SHALL NOT tell the person to reconnect: the clean-up is what the person acts on. The failure dialog SHALL show this text, and its diagnostic line SHALL name both codes, with the error type in parentheses after the ended-by code when one was read. Every reply of the MCP tools that explains the failed status SHALL begin with the same text: the reply of `vpn_status` and of `vpn_wait` for the failed connection, and the reply that refuses `vpn_connect` because of the failure (`vpn_reconnect` is not refused because of the failure: it starts a new connection, whose status no longer holds the failure; while another connection is in use it answers `busy`).

One function SHALL turn a tunnel event into what is stored (failure code, ended-by code, error type) and what the dialog shows (title, text, diagnostic line), and the code that ends the tunnel SHALL use its result for both. An ended-by code or an error type that does not go with the failure SHALL be left out of both.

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

#### Scenario: A reply explains a failed clean-up

- **WHEN** a tool of the Example is called for a connection whose stored failure is `networkCleanup` with an ended-by code
- **THEN** its reply has the code of the Example, and its text begins with the text of the dialog where the Example says so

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
| failed `networkCleanup`, error type 8, established, ended by `sessionTimedOut` | pulse | `networkCleanup` | `sessionTimedOut` | 8 | Che VPN 連線已結束 | `networkCleanup · sessionTimedOut (8) · pulse` |
| failed `sessionReplaced`, error type 6, established | pulse | `sessionReplaced` | none | 6 | Che VPN 連線已結束 | `sessionReplaced (6) · pulse` |
| failed `sessionReplaced`, error type 6, not established | pulse | `sessionReplaced` | none | 6 | Che VPN 無法完成連線 | `sessionReplaced (6) · pulse` |
| failed `gatewayDenied`, not established | auto | `gatewayDenied` | none | none | Che VPN 無法完成連線 | `gatewayDenied · auto` |
| failed `gatewayDenied`, error type 8, established, ended by `sessionTimedOut` | pulse | `gatewayDenied` | none | none | Che VPN 連線已結束 | `gatewayDenied · pulse` |
| failed `networkCleanup`, error type 8, established, ended by `gatewayDenied` | pulse | `networkCleanup` | none | none | Che VPN 連線已結束 | `networkCleanup · pulse` |
| disconnected | pulse | no report | | | | |
