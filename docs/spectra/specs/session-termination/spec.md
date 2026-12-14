# session-termination Specification

## Purpose

Session termination covers how Che VPN classifies and reports an established VPN session that the gateway ends, so that the person and an AI caller are told to sign in again and are not sent to investigate compatibility.

## Requirements

### Requirement: Gateway end-of-session frame is classified by its error type

While relaying an established session, the data plane SHALL treat an incoming Juniper frame of type 0x93 as the gateway ending the session. It SHALL read the payload as ASCII text and, when the payload begins with `errorType=` followed by one or more decimal digits, take that number as the error type. When the payload does not match that form, the error type SHALL be absent. In both cases the data plane SHALL raise the session-ended error and SHALL NOT raise the sign-in refusal error.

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

A refusal raised during sign-in or EAP SHALL still map to the failure code `gatewayDenied` with the next action `check_policy`.

#### Scenario: The gateway refuses during sign-in

- **WHEN** the sign-in refusal error is mapped to a failure
- **THEN** the failure code is `gatewayDenied` and the next action is `check_policy`

##### Example: sign-in refusal is unchanged

- **GIVEN** the sign-in refusal error
- **WHEN** it is mapped to a failure for a session in state failed
- **THEN** the failure code is `gatewayDenied` and the next action is `check_policy`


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