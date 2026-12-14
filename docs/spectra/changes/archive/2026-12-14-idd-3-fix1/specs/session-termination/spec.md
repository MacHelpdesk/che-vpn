## MODIFIED Requirements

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

## ADDED Requirements

### Requirement: A session ended while it is being resumed is classified as ended

When Che VPN resumes a session that was already established and the gateway answers the request for the network plan with a Juniper frame of type 0x93, the session-ended error SHALL be raised with the error type parsed as for the data plane, and the sign-in refusal error SHALL NOT be raised. When the network plan is requested for a session that has not been established yet, a 0x93 frame SHALL keep raising the sign-in refusal error.

#### Scenario: The gateway ends a session during resumption

- **WHEN** the plan request of a resumption is answered with a 0x93 frame
- **THEN** the resumption fails with the session-ended error carrying the parsed error type

##### Example: 0x93 while resuming and while first connecting

| Stage | Payload | Error raised |
| ----- | ------- | ------------ |
| resuming an established session | `errorType=8 errorString=x\n` | session ended, error type 8 |
| resuming an established session | `garbage` | session ended, no error type |
| first tunnel setup | `errorType=8 errorString=x\n` | sign-in refusal |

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
