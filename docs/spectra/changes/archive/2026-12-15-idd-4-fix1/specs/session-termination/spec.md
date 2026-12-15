## MODIFIED Requirements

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

### Requirement: The gateway error type is kept with the failure

When a session fails with the session-ended error, whether it had been established or the error was raised during a first tunnel setup, the numeric error type SHALL be stored with the failure in the session state and SHALL appear in the status of that connection as `gateway_error_type`. When no error type was read, or the failure is not an ended session, the status SHALL have no `gateway_error_type` field. The diagnostic line of the failure dialog SHALL show the error type in parentheses after the failure code when one is stored.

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

