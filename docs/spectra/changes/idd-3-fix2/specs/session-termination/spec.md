## MODIFIED Requirements

### Requirement: A session ended while it is being resumed is classified as ended

When Che VPN resumes a session that was already established and the gateway answers the request for the network plan with a Juniper frame of type 0x93, the session-ended error SHALL be raised with the error type parsed as for the data plane, and the sign-in refusal error SHALL NOT be raised. When any step of the resumption is refused by the gateway (an HTTP 401 or 403 on the upgrade request, or a refusal during the EAP exchange that presents the stored session grant), the session-ended error SHALL be raised with no error type, and the sign-in refusal error SHALL NOT be raised. When the network plan is requested for a session that has not been established yet, a 0x93 frame SHALL keep raising the sign-in refusal error, and a refusal during a first connection SHALL keep raising the sign-in refusal error.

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

### Requirement: Sign-in refusals keep the gatewayDenied code

A refusal raised during a first sign-in or its EAP exchange SHALL still map to the failure code `gatewayDenied` with the next action `check_policy`. A refusal raised while resuming an established session is not a sign-in refusal: it is covered by the requirement on resumed sessions.

#### Scenario: The gateway refuses during sign-in

- **WHEN** the sign-in refusal error is mapped to a failure
- **THEN** the failure code is `gatewayDenied` and the next action is `check_policy`

##### Example: sign-in refusal is unchanged

- **GIVEN** the sign-in refusal error
- **WHEN** it is mapped to a failure for a session in state failed
- **THEN** the failure code is `gatewayDenied` and the next action is `check_policy`
