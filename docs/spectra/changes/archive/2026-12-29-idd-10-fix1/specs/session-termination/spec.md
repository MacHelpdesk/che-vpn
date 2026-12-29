## MODIFIED Requirements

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
