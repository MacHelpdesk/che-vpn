# session-termination Specification

## Purpose

Session termination covers how Che VPN classifies and reports a VPN session that the gateway ends, whether the session was established, was being resumed, or was still being set up for the first time after a successful sign-in, so that the person and an AI caller are told to sign in again and are not sent to investigate compatibility.

## Requirements

### Requirement: Gateway end-of-session frame is classified by its error type

While relaying an established session, the data plane SHALL treat an incoming Juniper frame of type 0x93 as the gateway ending the session. It SHALL read the payload as ASCII text and, when the payload begins with `errorType=` followed by one or more decimal digits, take that number as the error type. The number of digits is not limited: leading zeros are read as part of the number. When the value does not fit in an unsigned 32-bit integer, or when the payload does not match that form, the error type SHALL be absent. In every case the data plane SHALL raise the session-ended error and SHALL NOT raise the sign-in refusal error.

#### Scenario: A 0x93 frame arrives on an established session

- **WHEN** the data plane receives a Juniper frame of type 0x93 while relaying
- **THEN** it raises the session-ended error carrying the parsed error type, or no error type when the payload does not match

##### Example: end-of-session payload classification

| Payload (ASCII) | Error raised | Notes |
| --------------- | ------------ | ----- |
| `errorType=8 errorString=session timed out\n` | session ended, error type 8 | timeout |
| `errorType=6 errorString=agentd error\n` | session ended, error type 6 | replaced by another session |
| `errorType=7 errorString=terminated\n` | session ended, error type 7 | terminated |
| `garbage` | session ended, no error type | format does not match |
| empty payload | session ended, no error type | nothing to read |

#### Scenario: The error type has many digits

- **WHEN** the digits after `errorType=` have leading zeros or describe a value too large for an unsigned 32-bit integer
- **THEN** leading zeros are read as part of the number, and a value that does not fit yields no error type

##### Example: digit count and overflow of the error type

| Text after `errorType=` | Error type |
| ----------------------- | ---------- |
| `0000000006 errorString=x` | 6 |
| `000000000000000000008` | 8 |
| `4294967295` | 4294967295 |
| `4294967296` | absent |
| `99999999999999999999` | absent |
| ` 8` | absent |


<!-- @trace
source: idd-3-fix1
updated: 2026-12-14
code:
  - README.md
  - Sources/CheVPNLogin/Entry.swift
  - Sources/CheVPNLogin/Tunnel.swift
  - Sources/NativePulse/Authentication.swift
  - Sources/NativePulse/Configuration.swift
  - Sources/NativePulse/DataPlane.swift
  - Sources/VPNCore/Session.swift
  - Tests/LoginTests/LoginTests.swift
  - Tests/NativePulseTests/DataPlaneTests.swift
  - Tests/NativePulseTests/RecoveryTests.swift
  - Tests/VPNCoreTests/SessionTests.swift
tests:
  - scripts/test_mcp.py
-->

---
### Requirement: Ended sessions map to their own failure codes and next actions

The session-ended error SHALL map to a failure code by error type: 8 to `sessionTimedOut`, 6 to `sessionReplaced`, and every other value or an absent error type to `sessionEnded`. The mapping SHALL be the same whether the error was raised for an established session, while that session was being resumed, or during a first tunnel setup. The next action for a failed session SHALL be `retry` for `sessionTimedOut` and `sessionEnded`, and `review_failure` for `sessionReplaced`. Each of the three codes SHALL have a message that differs from the message of `gatewayDenied`.

#### Scenario: An ended session is reported

- **WHEN** a session fails with the session-ended error, whether or not it had been established
- **THEN** the stored failure code and the next action follow the mapping for its error type

##### Example: failure codes and next actions for ended sessions

| Error type | Failure code | Next action |
| ---------- | ------------ | ----------- |
| 8 | `sessionTimedOut` | `retry` |
| 6 | `sessionReplaced` | `review_failure` |
| 7 | `sessionEnded` | `retry` |
| 42 | `sessionEnded` | `retry` |
| absent | `sessionEnded` | `retry` |


<!-- @trace
source: idd-4-fix1
updated: 2026-12-15
code:
  - Sources/CheVPNLogin/Entry.swift
  - Sources/CheVPNLogin/Tunnel.swift
  - Sources/NativePulse/Wire.swift
  - Sources/VPNCore/Session.swift
  - Tests/LoginTests/LoginTests.swift
-->

---
### Requirement: Sign-in refusals keep the gatewayDenied code

A refusal raised during a first sign-in or its EAP exchange SHALL still map to the failure code `gatewayDenied` with the next action `check_policy`. A refusal raised while resuming an established session is not a sign-in refusal: it is covered by the requirement on resumed sessions.

#### Scenario: The gateway refuses during sign-in

- **WHEN** the sign-in refusal error is mapped to a failure
- **THEN** the failure code is `gatewayDenied` and the next action is `check_policy`

##### Example: sign-in refusal is unchanged

- **GIVEN** the sign-in refusal error
- **WHEN** it is mapped to a failure for a session in state failed
- **THEN** the failure code is `gatewayDenied` and the next action is `check_policy`


<!-- @trace
source: idd-3-fix2
updated: 2026-12-15
code:
  - README.md
  - Sources/NativePulse/Authentication.swift
  - Tests/NativePulseTests/RecoveryTests.swift
-->

---
### Requirement: Server-supplied error text is discarded

The text that follows `errorString=` in a 0x93 payload SHALL NOT be kept in the raised error, in stored state, in a tool response or in a dialog. Only the numeric error type is used.

#### Scenario: A 0x93 frame carries error text

- **WHEN** the data plane classifies a 0x93 frame whose payload contains error text
- **THEN** the raised error contains the error type and none of that text

##### Example: error text of an end-of-session frame is dropped

- **GIVEN** a 0x93 payload `errorType=8 errorString=MUST_NOT_ECHO\n`
- **WHEN** the data plane raises the session-ended error
- **THEN** the textual description of the raised error does not contain `MUST_NOT_ECHO`


<!-- @trace
source: idd-3-gateway-ended-session
updated: 2026-12-14
code:
  - README.md
  - Sources/CheVPNLogin/Entry.swift
  - Sources/CheVPNLogin/Tunnel.swift
  - Sources/NativePulse/DataPlane.swift
  - Sources/NativePulse/Wire.swift
  - Sources/VPNCore/API.swift
  - Sources/VPNCore/Session.swift
  - Tests/LoginTests/LoginTests.swift
  - Tests/NativePulseTests/DataPlaneTests.swift
-->

---
### Requirement: The failure dialog says an ended session has ended

For the failure codes `sessionTimedOut`, `sessionReplaced` and `sessionEnded`, the failure dialog title SHALL state that the connection has ended when the session had been established, that is, when the failure was raised while data was being transferred or while the session was being resumed. When one of these codes is raised before the session was established, and for every other failure code, the title SHALL state that the connection could not be completed. A failure raised by the data transfer SHALL be recorded as one of an established session, and a failure raised by any earlier step SHALL NOT.

#### Scenario: The failure dialog is shown

- **WHEN** the failure dialog is prepared for a failure code
- **THEN** its title is chosen by whether the code is one of the three ended-session codes and whether the session had been established

##### Example: dialog title by failure code

| Failure code | Session established | Title |
| ------------ | ------------------- | ----- |
| `sessionTimedOut` | yes | Che VPN 連線已結束 |
| `sessionReplaced` | yes | Che VPN 連線已結束 |
| `sessionEnded` | yes | Che VPN 連線已結束 |
| `sessionTimedOut` | no | Che VPN 無法完成連線 |
| `sessionReplaced` | no | Che VPN 無法完成連線 |
| `sessionEnded` | no | Che VPN 無法完成連線 |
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


<!-- @trace
source: idd-4-first-setup-end-of-session
updated: 2026-12-15
code:
  - README.md
  - Sources/CheVPNLogin/Entry.swift
  - Sources/CheVPNLogin/Tunnel.swift
  - Sources/NativePulse/Authentication.swift
  - Sources/NativePulse/Configuration.swift
  - Tests/LoginTests/LoginTests.swift
  - Tests/NativePulseTests/RecoveryTests.swift
-->

---
### Requirement: A session ended while it is being resumed is classified as ended

When Che VPN resumes a session that was already established and the gateway answers the request for the network plan with a Juniper frame of type 0x93, the session-ended error SHALL be raised with the error type parsed as for the data plane, and the sign-in refusal error SHALL NOT be raised. When any step of the resumption is refused by the gateway (an HTTP 401 or 403 on the upgrade request, or a refusal during the EAP exchange that presents the stored session grant), the session-ended error SHALL be raised with no error type, and the sign-in refusal error SHALL NOT be raised. When a step of the resumption is answered with a fresh sign-in challenge, so that the additional-authentication error would be raised, the session-ended error SHALL be raised with no error type as well, and the stored session grant SHALL NOT be sent again. A device check requested while resuming SHALL keep its own error. When the network plan is requested for a session that has not been established yet, a 0x93 frame SHALL raise the session-ended error with the error type parsed in the same way, and SHALL NOT raise the sign-in refusal error. A refusal during a first connection SHALL keep raising the sign-in refusal error. A fresh challenge during a first sign-in SHALL keep raising the additional-authentication error.

#### Scenario: The gateway ends a session during resumption

- **WHEN** the plan request of a resumption or of a first tunnel setup is answered with a 0x93 frame
- **THEN** the request fails with the session-ended error carrying the parsed error type

##### Example: 0x93 while resuming and while first connecting

| Stage | Payload | Error raised |
| ----- | ------- | ------------ |
| resuming an established session | `errorType=8 errorString=x\n` | session ended, error type 8 |
| resuming an established session | `garbage` | session ended, no error type |
| first tunnel setup | `errorType=8 errorString=x\n` | session ended, error type 8 |
| first tunnel setup | `garbage` | session ended, no error type |

#### Scenario: The gateway refuses a resumption

- **WHEN** a step of the resumption before the plan request is refused by the gateway
- **THEN** the resumption fails with the session-ended error and no error type, while the same refusal on a first connection stays a sign-in refusal

##### Example: refusal while resuming and while first connecting

| Stage | Gateway answer | Error raised |
| ----- | -------------- | ------------ |
| resuming an established session | HTTP 403 on the upgrade request | session ended, no error type |
| resuming an established session | HTTP 401 on the upgrade request | session ended, no error type |
| resuming an established session | EAP failure for the stored grant | session ended, no error type |
| first connection | HTTP 403 on the upgrade request | sign-in refusal |
| first connection | EAP failure for the grant | sign-in refusal |

#### Scenario: The gateway asks for a new sign-in during resumption

- **WHEN** the stored session grant of a resumption is answered with a fresh sign-in challenge
- **THEN** the resumption fails with the session-ended error and no error type, while the same answer during a first sign-in stays an additional-authentication error

##### Example: fresh challenge while resuming and while first signing in

| Stage | Gateway answer | Error raised |
| ----- | -------------- | ------------ |
| resuming an established session | a second initial-information challenge | session ended, no error type |
| first sign-in | a second initial-information challenge | additional authentication |
| resuming an established session | a device check request | device check |


<!-- @trace
source: idd-4-fix1
updated: 2026-12-15
code:
  - Sources/CheVPNLogin/Entry.swift
  - Sources/CheVPNLogin/Tunnel.swift
  - Sources/NativePulse/Wire.swift
  - Sources/VPNCore/Session.swift
  - Tests/LoginTests/LoginTests.swift
-->

---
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

---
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

---
### Requirement: An end-of-session frame that has arrived wins over a transport error of the sender

While data is being transferred, when sending fails with a transport error (the connection was closed or the transport failed) before the reader has finished, Che VPN SHALL wait for the reader until a deadline: the waiting time, 500 milliseconds unless the caller of the transfer gives another, counted once from the moment the sending side of the transfer caught the error. The reader SHALL record the moment it raises an error. When the reader raises the session-ended error no later than the deadline, the transfer SHALL fail with the session-ended error and its parsed error type, whenever that result is picked up. In every other case, including a session-ended error raised after the deadline, the transfer SHALL fail with the transport error that came first, and it SHALL do so no earlier than the deadline unless the reader fails first with another error or the transfer is cancelled. An error of the sender that is not a transport error SHALL be reported at once, and so SHALL an error of the reader that comes first: when the reader itself meets the closed connection, there is nothing to wait for.

Known limitations: nothing in this requirement has been tested against a real gateway, so whether the network layer still delivers a frame that had arrived once a send has failed is not known. When the connection is reset in a way that discards the frame, the reader cannot read it and the transport error is reported. The moment the sending side catches its error is later than the moment the send failed in the transport by the time the task takes to resume. When the reader fails with another error just before the sender but the sender's failure is seen first, the transport error of the sender is reported, at once.

#### Scenario: The gateway sends an end-of-session frame and closes the connection

- **WHEN** sending fails with a transport error and an end-of-session frame arrives within the waiting time
- **THEN** the transfer fails with the session-ended error carrying the parsed error type

##### Example: send failure followed by an end-of-session frame

The transfer runs with a waiting time of 1000 ms. Times are counted from the failed send.

| Send fails with | Arrives afterwards | The transfer fails with |
| --------------- | ------------------ | ----------------------- |
| connection closed | `errorType=8 errorString=x\n` after 100 ms | session ended, error type 8 |
| transport failure | `errorType=6 errorString=x\n` after 100 ms | session ended, error type 6 |
| connection closed | nothing | connection closed |
| transport failure | nothing | transport failure |
| connection closed | a frame of an unsupported type after 100 ms | connection closed |
| connection closed | `errorType=8 errorString=x\n` after 1300 ms | connection closed |
| connection closed | nothing; the transfer is cancelled after 100 ms | connection closed, less than 700 ms after the failed send |

#### Scenario: An error that is not a transport error of the sender

- **WHEN** the sender fails with an error that is not a transport error, or the reader itself fails first
- **THEN** the transfer fails with that error without waiting

##### Example: errors reported without waiting

| What fails first | The transfer fails with | Waiting time |
| ---------------- | ----------------------- | ------------ |
| the sender, with a configuration error | configuration error | none: with a waiting time of 1000 ms the result is there in less than 700 ms |
| the reader, with a closed connection | connection closed | none: with a waiting time of 1000 ms the result is there less than 700 ms after the connection closed |

#### Scenario: The reader raises the end of the session around the deadline

- **WHEN** the sending side has failed with a transport error and the reader has raised an error, or nothing
- **THEN** the transfer reports the error the Example gives for the moment the reader raised it

##### Example: decision after a send failure

The deadline is 500 ms after the moment the sending side caught its error.

| Error of the sender | The reader raises | The transfer reports |
| ------------------- | ----------------- | -------------------- |
| transport failure | session ended, error type 8, 100 ms after that moment | session ended, error type 8 |
| transport failure | session ended, error type 8, 500 ms after that moment | session ended, error type 8 |
| transport failure | session ended, error type 8, 501 ms after that moment | transport failure |
| connection closed | session ended, error type 8, 2000 ms after that moment | connection closed |
| transport failure | a malformed frame, 100 ms after that moment | transport failure |
| connection closed | nothing | connection closed |
