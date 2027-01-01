## MODIFIED Requirements

### Requirement: The network settings do not point to a tunnel that is gone

When the transport of an established session is lost, Che VPN SHALL withdraw the routes and the DNS it added before it makes the first attempt to resume the session, and SHALL apply the routes and the DNS of the same settings again only after the session was resumed. Every prefix of those settings SHALL be tried then: one that another interface held at the set-up and holds no longer is applied, and one that another interface took meanwhile is left to it. The tunnel interface SHALL keep its address meanwhile, and the person SHALL NOT be asked for the authorization again. The privileged program SHALL have the same time for each of these requests as for the first set-up, which is 60 seconds. A transport is lost when it reports a transport error, a disconnection or a time-out. The end of the session by the gateway is not a lost transport. None of this applies to an outward connection: it has no session to resume, and its routes and DNS stay (see the capability outward-connection).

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

#### Scenario: The network settings have many routes

- **WHEN** the privileged program takes longer than 30 and less than 60 seconds to withdraw the settings or to apply them again
- **THEN** the recovery goes on

#### Scenario: The network settings cannot be withdrawn

- **WHEN** the privileged program does not confirm the withdrawal
- **THEN** no attempt is made and the connection ends with the failure `configurationFailed`, or `networkCleanup` when the end is not confirmed either

#### Scenario: The network settings cannot be applied again

- **WHEN** the session was resumed and the routes or the DNS cannot be applied
- **THEN** what was applied of them is removed and the connection ends with the failure `configurationFailed`
