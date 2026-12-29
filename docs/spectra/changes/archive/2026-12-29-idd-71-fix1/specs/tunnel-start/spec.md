## MODIFIED Requirements

### Requirement: A sign-in that took long is not lost

The session that waits for the sign-in is opened before the sign-in window. When its transport turns out to be lost after the person has signed in, and the gateway has not answered the sign-in on it, Che VPN SHALL open one more session with the same gateway and hand the same sign-in to it. When that one fails as well, the connection SHALL fail with its failure. After the gateway has answered the sign-in, or with any other error, no other session SHALL be opened.

#### Scenario: The gateway closed the session that waited for the sign-in

- **WHEN** the person has signed in, and the sign-in is handed to the session that waited
- **THEN** another session is opened, and the connection goes on or fails, as the Example says

##### Example: what happens to the sign-in

| The session that waited | The next session | Sessions opened again | Then |
| ----------------------- | ---------------- | --------------------- | ---- |
| has lost its transport | takes the sign-in | 1 | goes on: the network settings are asked for on the next session |
| has answered the sign-in, and loses its transport then | none | 0 | fails with `transportError` |
| has lost its transport | gets the sign-in, and is ended with the error type 8 | 1 | fails with `sessionTimedOut` |
| does not answer any more | gets the sign-in, and is ended with the error type 8 | 1 | fails with `sessionTimedOut` |
| has lost its transport | loses it as well | 1 | fails with `transportError` |
| has lost its transport | cannot be opened, because of its certificate | 1 | fails with `certificateInvalid` |
| is ended with the error type 8 | none | 0 | fails with `sessionTimedOut` |
| refuses the sign-in | none | 0 | fails with `gatewayDenied` |
