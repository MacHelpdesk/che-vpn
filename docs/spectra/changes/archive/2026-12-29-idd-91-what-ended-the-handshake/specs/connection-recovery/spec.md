## ADDED Requirements

### Requirement: A TLS handshake that does not succeed is reported as what it is

When macOS does not accept the certificate of the gateway, the connection SHALL be ended at once with the failure `certificateInvalid`, also when the system itself would go on waiting. When the other side closes the connection during the handshake, the transport is lost. Nothing of the person SHALL be sent in either case. Any other error of the handshake SHALL count as a certificate that is not accepted.

A certificate that is not accepted at an attempt to resume the session SHALL use up that attempt and not end the recovery: the sign-in page of a wireless network can answer in place of the gateway until the person has signed in there. When the last attempt met it, the connection SHALL end with `certificateInvalid`.

#### Scenario: A TLS handshake does not succeed

- **WHEN** Che VPN connects to a server of the Example
- **THEN** the attempt ends as the Example says

##### Example: what it is reported as

| The server | Reached by | Result |
| ---------- | ---------- | ------ |
| has a certificate that nobody signed | a host name | certificate, at once |
| has a certificate that nobody signed | an address | certificate, at once |
| closes the connection, with a notification or without, or resets it | an address | lost transport, at once |
| closes the connection | a host name | the time limit of the attempt, which is a lost transport |

#### Scenario: An attempt meets a certificate that is not accepted

- **WHEN** the attempts of a recovery end as in the Example
- **THEN** the recovery goes on or ends as the Example says

##### Example: attempts with a certificate

| Attempts | Result |
| -------- | ------ |
| certificate, resumed | connected |
| certificate, certificate, certificate | `certificateInvalid` |
| time-out, lost, certificate | `certificateInvalid` |
| certificate, certificate, time-out | `transportError` |
