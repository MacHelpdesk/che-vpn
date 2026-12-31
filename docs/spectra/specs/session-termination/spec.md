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
  - Tests/VPNCoreTests/ServeTests.swift
-->

---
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

---
### Requirement: A session ended while it is being resumed is classified as ended

When Che VPN resumes a session that was already established and the gateway answers the request for the network plan with a Juniper frame of type 0x93, the session-ended error SHALL be raised with the error type parsed as for the data plane, and the sign-in refusal error SHALL NOT be raised. When any step of the resumption is refused by the gateway (an HTTP 401 or 403 on the upgrade request, or a refusal during the EAP exchange that presents the stored session grant), the session-ended error SHALL be raised with no error type, and the sign-in refusal error SHALL NOT be raised. When a step of the resumption is answered with a fresh sign-in challenge, so that the additional-authentication error would be raised, the session-ended error SHALL be raised with no error type as well, and the stored session grant SHALL NOT be sent again. A Juniper frame of type 0x93 in place of the answer to an earlier step of the resumption (the version exchange, the start of the authentication, the request for the sign-in, the answer to the grant, or its confirmation) SHALL raise the session-ended error with the error type parsed in the same way. A device check requested while resuming SHALL keep its own error. When the network plan is requested for a session that has not been established yet, a 0x93 frame SHALL raise the session-ended error with the error type parsed in the same way, and SHALL NOT raise the sign-in refusal error. The same SHALL hold for a 0x93 frame that comes on a first connection in place of the answer to the grant or of its confirmation. Before the grant of a first connection was sent there is no session that could end: a 0x93 frame there SHALL raise the error that any other unexpected answer to that step raises. A 0x93 frame that comes while the person signs in is read when the grant is sent, and counts as one in place of the answer to it. A refusal during a first connection SHALL keep raising the sign-in refusal error. A fresh challenge during a first sign-in SHALL keep raising the additional-authentication error.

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

#### Scenario: The gateway ends the session before the plan request

- **WHEN** a step before the plan request is answered with a 0x93 frame whose payload is `errorType=8 errorString=x\n`
- **THEN** the step fails with the error of the Example

##### Example: 0x93 in each earlier step

| Step whose answer is replaced | Resuming | First connection |
| ----------------------------- | -------- | ---------------- |
| version exchange | session ended, error type 8 | unsupported version |
| start of the authentication | session ended, error type 8 | unexpected frame |
| request for the sign-in | session ended, error type 8 | unexpected frame |
| answer to the grant | session ended, error type 8 | session ended, error type 8 |
| confirmation | session ended, error type 8 | session ended, error type 8 |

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

---
### Requirement: An end-of-session frame that has arrived wins over a transport error of the sender

While data is being transferred, when the sending side fails with a transport error (the connection was closed or the transport failed; the TLS transport of Che VPN reports a failed send as a transport failure in both cases) before the reader has finished, Che VPN SHALL wait for the reader. The wait SHALL end when the reader finishes, when the waiting time has passed since the moment the sending side caught the error, or when the transfer is cancelled, whichever comes first. The waiting time is 500 milliseconds unless the caller of the transfer gives another. When the caller asks for it, the transfer SHALL tell the caller that the wait has started, and the waiting time. The waiting time is counted from the failed send; it is not a promise of when the end of the session is reported.

The reader SHALL record an end-of-session frame it reads before it raises the session-ended error. When the wait is over and an end-of-session frame was recorded, the transfer SHALL fail with the session-ended error and its parsed error type, whichever of the reader and the timer finished first; no moments are compared. Otherwise the transfer SHALL fail with the transport error of the sender.

An error of the sender that is not one of those two transport errors SHALL be reported at once, and so SHALL an error of the reader that comes before any error of the sender: when the reader itself meets the closed connection, there is nothing to wait for.

Known limitations: nothing in this requirement has been tested against a real gateway, so whether the network layer still delivers a frame that had arrived once a send has failed is not known. When the connection is reset in a way that discards the frame, the reader cannot read it and the transport error is reported. A send failure that the stream reports as a timeout or as a certificate error is not one of the two transport errors and is reported at once. Measured on macOS 27 with a TLS server on the same computer, no way of closing the connection leads there: after a regular close, a close without the TLS notice, or a reset, a failed send is a transport failure, and after the TLS notice alone no send fails and the reader meets the end. The moment the sending side catches its error is later than the moment the send failed in the transport by the time the task takes to resume; no test tells the two apart. When the reader fails with another error just before the sender but the failure of the sender is seen first, the transport error of the sender is reported, at once. A session runs one transfer: the recorded frame is not cleared, and a resumed connection uses a new session.

#### Scenario: The gateway sends an end-of-session frame and closes the connection

- **WHEN** sending fails with a transport error and the reader reads an end-of-session frame before the wait is over
- **THEN** the transfer fails with the session-ended error carrying the parsed error type

##### Example: send failure followed by an end-of-session frame

The transfer runs with a waiting time of 1000 ms unless a row says otherwise. Frames arrive, and the transfer is cancelled, the stated time after the transfer has said that it is waiting.

| Send fails with | Arrives afterwards | The transfer fails with |
| --------------- | ------------------ | ----------------------- |
| connection closed | `errorType=8 errorString=x\n` after 100 ms | session ended, error type 8 |
| transport failure | `errorType=6 errorString=x\n` after 100 ms | session ended, error type 6 |
| connection closed | nothing | connection closed |
| transport failure | nothing | transport failure |
| transport failure | a frame of an unsupported type after 100 ms | transport failure |
| transport failure | the end of the connection after 100 ms | transport failure, less than 700 ms after the failed send |
| transport failure | `errorType=8 errorString=x\n` after 2000 ms | transport failure |
| transport failure | nothing; the transfer is cancelled after 100 ms | transport failure, less than 700 ms after the failed send |
| transport failure | nothing; no waiting time is given | transport failure, no earlier than 500 ms after the failed send; the caller is told 500 ms |

##### Example: a recorded frame and the end of the waiting time

- **GIVEN** a waiting time of 50 ms, a send that failed with a transport failure, and a reader that has recorded an end-of-session frame with the error type 8 and has not finished
- **WHEN** the waiting time is over
- **THEN** the transfer fails with session ended, error type 8

#### Scenario: An error that is not a transport error of the sender

- **WHEN** the sender fails with an error that is not a transport error, or the reader itself fails first
- **THEN** the transfer fails with that error without waiting

##### Example: errors reported without waiting

| What fails first | The transfer fails with | Waiting time |
| ---------------- | ----------------------- | ------------ |
| the sender, with a configuration error | configuration error | none: with a waiting time of 1000 ms the result is there in less than 700 ms |
| the reader, with a closed connection | connection closed | none: with a waiting time of 1000 ms the result is there less than 700 ms after the connection closed |

---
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

---
### Requirement: The gateway is told when this Mac ends the session

When this Mac ends a session that the gateway has accepted, Che VPN SHALL send the gateway the message of the protocol for the end of a session by the client (Juniper frame 0x89 without a payload), once, before it closes the connection. This holds for a disconnect by the person, for the disconnect at the return of the last borrow, for a connection that fails or is given up between the sign-in and the transfer of data, for a resumed session that is not used, and for a transfer that ends because of something on this Mac. It SHALL NOT be sent when the time for an attempt to resume the session is over, also for the last one: another attempt may need the session, and the connection of this one is given up.

No answer SHALL be waited for. The message SHALL take one second at most, and the disconnect SHALL go on when it cannot be sent. Before the gateway has accepted the sign-in nothing SHALL be sent, because there is no session.

#### Scenario: This Mac ends a session

- **WHEN** a session ends as in the Example
- **THEN** the gateway is told as the Example says

##### Example: who is told

| How it ends | The gateway is told |
| ----------- | ------------------- |
| the person disconnects while data is transferred | yes, before the transfer is given up |
| the last borrow is returned while data is transferred | yes, in the same way |
| the session was resumed, and the network settings are not applied | yes |
| the gateway took the sign-in, and the settings do not come in time | yes |
| the gateway did not take the sign-in | no |

#### Scenario: This Mac gives a session up

- **WHEN** this Mac gives a session up as in the Example
- **THEN** the gateway hears of it as the Example says

##### Example: which of them the gateway hears of

| What happens | The gateway is told |
| ------------ | ------------------- |
| the resumed session has other settings | yes |
| the settings of the resumed session cannot be read | yes |
| the person disconnects while the settings of the resumed session are waited for | yes |
| the time for an attempt to resume the session is over | no |
| the tunnel program is gone while data is transferred | yes |

#### Scenario: The gateway does not take the last message

- **WHEN** the message cannot be sent within one second
- **THEN** the disconnect goes on
