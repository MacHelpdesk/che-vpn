# session-termination Specification

## Purpose

Session termination covers how Che VPN classifies and reports an established VPN session that the gateway ends, so that the person and an AI caller are told to sign in again and are not sent to investigate compatibility.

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

The session-ended error SHALL map to a failure code by error type: 8 to `sessionTimedOut`, 6 to `sessionReplaced`, and every other value or an absent error type to `sessionEnded`. The next action for a failed session SHALL be `retry` for `sessionTimedOut` and `sessionEnded`, and `review_failure` for `sessionReplaced`. Each of the three codes SHALL have a message that differs from the message of `gatewayDenied`.

#### Scenario: An ended session is reported

- **WHEN** an established session fails with the session-ended error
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

For the failure codes `sessionTimedOut`, `sessionReplaced` and `sessionEnded`, the failure dialog title SHALL state that the connection has ended. For every other failure code the title SHALL state that the connection could not be completed.

#### Scenario: The failure dialog is shown

- **WHEN** the failure dialog is prepared for a failure code
- **THEN** its title is chosen by whether the code is one of the three ended-session codes

##### Example: dialog title by failure code

| Failure code | Title |
| ------------ | ----- |
| `sessionTimedOut` | Che VPN 連線已結束 |
| `sessionReplaced` | Che VPN 連線已結束 |
| `sessionEnded` | Che VPN 連線已結束 |
| `gatewayDenied` | Che VPN 無法完成連線 |
| `timeout` | Che VPN 無法完成連線 |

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
### Requirement: A session ended while it is being resumed is classified as ended

When Che VPN resumes a session that was already established and the gateway answers the request for the network plan with a Juniper frame of type 0x93, the session-ended error SHALL be raised with the error type parsed as for the data plane, and the sign-in refusal error SHALL NOT be raised. When any step of the resumption is refused by the gateway (an HTTP 401 or 403 on the upgrade request, or a refusal during the EAP exchange that presents the stored session grant), the session-ended error SHALL be raised with no error type, and the sign-in refusal error SHALL NOT be raised. When a step of the resumption is answered with a fresh sign-in challenge, so that the additional-authentication error would be raised, the session-ended error SHALL be raised with no error type as well, and the stored session grant SHALL NOT be sent again. A device check requested while resuming SHALL keep its own error. When the network plan is requested for a session that has not been established yet, a 0x93 frame SHALL keep raising the sign-in refusal error, and a refusal during a first connection SHALL keep raising the sign-in refusal error. A fresh challenge during a first sign-in SHALL keep raising the additional-authentication error.

#### Scenario: The gateway ends a session during resumption

- **WHEN** the plan request of a resumption is answered with a 0x93 frame
- **THEN** the resumption fails with the session-ended error carrying the parsed error type

##### Example: 0x93 while resuming and while first connecting

| Stage | Payload | Error raised |
| ----- | ------- | ------------ |
| resuming an established session | `errorType=8 errorString=x\n` | session ended, error type 8 |
| resuming an established session | `garbage` | session ended, no error type |
| first tunnel setup | `errorType=8 errorString=x\n` | sign-in refusal |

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
source: idd-3-fix3
updated: 2026-12-15
code:
  - README.md
  - Sources/NativePulse/Authentication.swift
  - Tests/NativePulseTests/RecoveryTests.swift
  - Tests/VPNCoreTests/APITests.swift
-->

---
### Requirement: The gateway error type is kept with the failure

When an established session fails with the session-ended error, the numeric error type SHALL be stored with the failure in the session state and SHALL appear in the status of that connection as `gateway_error_type`. When no error type was read, or the failure is not an ended session, the status SHALL have no `gateway_error_type` field. The diagnostic line of the failure dialog SHALL show the error type in parentheses after the failure code when one is stored.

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
### Requirement: An end-of-session frame that has arrived wins over a transport error of the sender

While data is being transferred, when sending fails with a transport error (the connection was closed or the transport failed) before the reader has finished, Che VPN SHALL wait for the reader until 500 milliseconds after the moment the send failed. When the session-ended error that the reader raises is picked up by that deadline, the transfer SHALL fail with the session-ended error and its parsed error type. In every other case, including an end-of-session frame that arrives after the deadline, the transfer SHALL fail with the transport error that came first, and it SHALL do so no earlier than the deadline unless the reader fails first with another error. An error of the sender that is not a transport error SHALL be reported at once, and so SHALL an error of the reader that comes first: when the reader itself meets the closed connection, there is nothing to wait for.

Known limitation: when the connection is reset in a way that discards the frame that had arrived, the reader cannot read it and the transport error is reported. This behaviour has not been tested against a real gateway.

#### Scenario: The gateway sends an end-of-session frame and closes the connection

- **WHEN** sending fails with a transport error and an end-of-session frame arrives within the waiting time
- **THEN** the transfer fails with the session-ended error carrying the parsed error type

##### Example: send failure followed by an end-of-session frame

| Send fails with | Arrives afterwards | The transfer fails with |
| --------------- | ------------------ | ----------------------- |
| connection closed | `errorType=8 errorString=x\n` after 100 ms | session ended, error type 8 |
| transport failure | `errorType=6 errorString=x\n` after 100 ms | session ended, error type 6 |
| connection closed | nothing | connection closed |
| transport failure | nothing | transport failure |
| connection closed | a frame of an unsupported type after 100 ms | connection closed |
| connection closed | `errorType=8 errorString=x\n` after 700 ms | connection closed |

#### Scenario: An error that is not a transport error of the sender

- **WHEN** the sender fails with an error that is not a transport error, or the reader itself fails first
- **THEN** the transfer fails with that error without waiting

##### Example: errors reported without waiting

| What fails first | The transfer fails with | Waiting time |
| ---------------- | ----------------------- | ------------ |
| the sender, with a configuration error | configuration error | none: the result is there in less than 400 ms |
| the reader, with a closed connection | connection closed | none: the result is there less than 400 ms after the connection closed |

<!-- @trace
source: idd-5-fix1
updated: 2026-12-15
code:
  - README.md
  - Sources/NativePulse/DataPlane.swift
  - Tests/NativePulseTests/DataPlaneTests.swift
-->