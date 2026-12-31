## ADDED Requirements

### Requirement: The gateway is told when this Mac ends the session

When this Mac ends a session that the gateway has accepted, Che VPN SHALL send the gateway the message of the protocol for the end of a session by the client (Juniper frame 0x89 without a payload), once, before it closes the connection. This holds for a disconnect by the person, for the disconnect at the return of the last borrow, for a connection that fails or is given up between the sign-in and the transfer of data, and for a resumed session that is not used.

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
| the gateway took the sign-in, and the settings do not come | yes |
| the gateway did not take the sign-in | no |

#### Scenario: The gateway does not take the last message

- **WHEN** the message cannot be sent within one second
- **THEN** the disconnect goes on
