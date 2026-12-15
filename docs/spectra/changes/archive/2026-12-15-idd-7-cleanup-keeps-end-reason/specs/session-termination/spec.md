## ADDED Requirements

### Requirement: A failed network clean-up keeps the reason the gateway ended the session

When the data transfer of an established session ended with the session-ended error and the network settings were then not restored, the failure code SHALL be `networkCleanup`, and the tunnel event SHALL additionally carry the ended-session code the error type maps to (`sessionTimedOut`, `sessionReplaced` or `sessionEnded`) and the error type when one was read. When the transfer ended in any other way and the settings were not restored, the event SHALL carry neither. When the settings were restored, the event SHALL be the same as before this requirement.

The stored session SHALL keep that code only when the failure is `networkCleanup` and the code is one of the three ended-session codes. The status of the connection SHALL then have the field `ended_by` with that code; in every other case the status SHALL have no `ended_by` field. `next_action` SHALL be the one of `networkCleanup`.

The failure dialog for such a failure SHALL show the message of `networkCleanup`, an empty line, and the message of the ended-by code, and its diagnostic line SHALL name both codes, with the error type in parentheses after the ended-by code when one was read. The reply text of `vpn_status` for such a failure SHALL be the same two messages.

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
- **THEN** its diagnostic line is the one the Example gives, and its text is the message of the failure, an empty line, and the message of the ended-by code

##### Example: diagnostic line with an ended-by code

| Failure code | Ended by | Error type | Protocol | Diagnostic line |
| ------------ | -------- | ---------- | -------- | --------------- |
| `networkCleanup` | `sessionTimedOut` | 8 | pulse | `networkCleanup · sessionTimedOut (8) · pulse` |
| `networkCleanup` | `sessionEnded` | none | pulse | `networkCleanup · sessionEnded · pulse` |
| `networkCleanup` | none | none | auto | `networkCleanup · auto` |

## MODIFIED Requirements

### Requirement: The gateway error type is kept with the failure

When a session fails with the session-ended error, whether it had been established or the error was raised during a first tunnel setup, the numeric error type SHALL be stored with the failure in the session state and SHALL appear in the status of that connection as `gateway_error_type`. When the failure is `networkCleanup` and the stored state carries the reason the gateway ended the session, the error type SHALL be stored and SHALL appear in the same way. When no error type was read, or the failure is neither an ended session nor such a `networkCleanup`, the status SHALL have no `gateway_error_type` field. The diagnostic line of the failure dialog SHALL show the error type in parentheses after the failure code when one is stored.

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
