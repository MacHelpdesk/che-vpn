## MODIFIED Requirements

### Requirement: An attempt is made only with a network

Before each attempt to resume the session Che VPN SHALL wait until the system reports that the computer has a network, and SHALL go on at once when it has one. The wait SHALL NOT count as an attempt. The waiting time of the attempt begins after it, and when that is over Che VPN SHALL look again and wait in the same way. An attempt during which the network goes away counts. When there is no network for 10 minutes, the connection SHALL end with the failure `transportError`; time in which the computer sleeps does not count. A request to disconnect SHALL end the wait.

A network is there when the system has a route to other networks. Whether the gateway can be reached is found out by the attempt.

#### Scenario: The computer has no network when the tunnel is lost

- **WHEN** the transport of an established session is lost and the system reports what the Example says
- **THEN** the wait ends as the Example says, and the routes and the DNS of the tunnel stay withdrawn during it

##### Example: waiting for a network

| Reports of the system, in this order | The wait |
| ------------------------------------ | -------- |
| a network | ends at once, and the attempt is made |
| no network, no network, a network | ends with the last report, and the attempt is made |
| no network, and nothing more | ends after 10 minutes, and no attempt is made |
| nothing | ends after 10 minutes, and no attempt is made |
