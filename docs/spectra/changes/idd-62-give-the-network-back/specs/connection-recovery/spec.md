## Purpose

Connection recovery covers what Che VPN does with the routes and the DNS of the Mac while the transport of an established session is lost, so that a VPN that is gone does not take the network of the whole computer with it.

## ADDED Requirements

### Requirement: The network settings do not point to a tunnel that is gone

When the transport of an established session is lost, Che VPN SHALL withdraw the routes and the DNS it added before it makes the first attempt to resume the session, and SHALL apply the same routes and DNS again only after the session was resumed. The tunnel interface SHALL keep its address meanwhile, and the person SHALL NOT be asked for the authorization again. A transport is lost when it reports a transport error, a disconnection or a time-out. The end of the session by the gateway is not a lost transport.

#### Scenario: The tunnel is lost and comes back

- **WHEN** the transport of an established session is lost and an attempt to resume the session succeeds
- **THEN** the routes and the DNS are withdrawn before the first attempt, stay withdrawn during every attempt, and are applied again before data is transferred

##### Example: what the privileged program does with the network settings

| Request, in order | Done to the Mac | Answer |
| ----------------- | --------------- | ------ |
| the first set-up | address, routes, DNS | the interface |
| withdraw | the DNS and the routes are removed | done |
| withdraw again | nothing | done |
| restore | routes and DNS, without the address | done |
| end | the DNS and the routes are removed | cleared |

##### Example: the order of a recovery

| Step | State or action |
| ---- | --------------- |
| 1 | connected, data is transferred, the transport is lost |
| 2 | reconnecting |
| 3 | the network settings are withdrawn |
| 4 | attempt after 2 seconds, fails with a time-out |
| 5 | attempt after 5 seconds, succeeds |
| 6 | the network settings are applied |
| 7 | connected, data is transferred |

#### Scenario: The tunnel does not come back

- **WHEN** three attempts to resume the session fail
- **THEN** the connection ends as failed and the network settings stay withdrawn

#### Scenario: The network settings cannot be applied again

- **WHEN** the session was resumed and the routes or the DNS cannot be applied
- **THEN** what was applied of them is removed and the connection ends with the failure `configurationFailed`

### Requirement: A silent transport is given up within a bounded time

The transport of a session SHALL be given up when data that was sent stays unanswered for 15 seconds, and when nothing was sent, by a keepalive that starts after 30 seconds and gives up after three unanswered probes 10 seconds apart.

#### Scenario: The transport stops without a word

- **WHEN** the gateway stops answering without closing the connection
- **THEN** the transport is configured with a drop time of 15 seconds and a keepalive of 30 seconds, 10 seconds and three probes
