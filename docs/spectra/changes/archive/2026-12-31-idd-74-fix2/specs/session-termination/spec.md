## MODIFIED Requirements

### Requirement: The gateway is told when this Mac ends the session

When this Mac ends a session that the gateway has accepted, Che VPN SHALL send the gateway the message of the protocol for the end of a session by the client (Juniper frame 0x89 without a payload), once, before it closes the connection. This holds for a disconnect by the person, for the disconnect at the return of the last borrow, for a connection that fails or is given up between the sign-in and the transfer of data, for a resumed session that is not used, and for a transfer that ends because of something on this Mac. It SHALL NOT be sent when the time for an attempt to resume the session is over, also for the last one: another attempt may need the session, and the connection of this one is given up.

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
| the gateway took the sign-in, and the settings do not come in time | yes |
| the gateway did not take the sign-in | no |

#### Scenario: This Mac gives a session up

- **WHEN** this Mac gives a session up as in the Example
- **THEN** the gateway hears of it as the Example says

##### Example: which of them the gateway hears of

| What happens | The gateway is told |
| ------------ | ------------------- |
| the resumed session has other settings | yes |
| the settings of the resumed session cannot be read | yes |
| the person disconnects while the settings of the resumed session are waited for | yes |
| the time for an attempt to resume the session is over | no |
| the tunnel program is gone while data is transferred | yes |

#### Scenario: The gateway does not take the last message

- **WHEN** the message cannot be sent within one second
- **THEN** the disconnect goes on
