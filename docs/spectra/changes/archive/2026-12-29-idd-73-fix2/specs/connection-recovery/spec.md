## MODIFIED Requirements

### Requirement: A resumed session can come with another address

When a session is resumed, Che VPN SHALL compare the settings the gateway gives with those it gave last. The address it gives to this Mac may differ. Everything else SHALL be the same: the ranges that go through the tunnel and those that do not, the DNS servers, the search domains, the mask, the MTU, and the address of the gateway when it is reached over IPv4. Nothing of the tunnel depends on an IPv6 address of the gateway.

With another address the session SHALL go on without a new sign-in and without a new authorization. The interface SHALL have the new address before the routes and the DNS are applied, data SHALL be transferred with the new address only, and the next recovery SHALL be compared with the new settings. The scope of a limited connection SHALL stay as it was.

When anything else differs, no settings SHALL be applied and the connection SHALL end with the failure `settingsChanged`, without another attempt. Settings that Che VPN does not accept or cannot read SHALL count as different. An answer that holds no settings is not a change of the settings: it SHALL end the connection with the failure it has at the first set-up. The text of the failure SHALL say that the gateway gave other network settings and ask the person to connect again, and its next action SHALL be `retry`.

#### Scenario: The gateway gives its settings again

- **WHEN** an attempt to resume the session succeeds and the gateway gives its settings
- **THEN** the session goes on when they differ in nothing or in the address, and otherwise the connection ends with the failure of the Example

##### Example: what may differ

| What the gateway gives differently | Result |
| ---------------------------------- | ------ |
| nothing | resumed with the same address |
| the address | resumed with the new address |
| a range that goes through the tunnel | `settingsChanged` |
| a DNS server | `settingsChanged` |
| a search domain | `settingsChanged` |
| the MTU | `settingsChanged` |
| the mask | `settingsChanged` |
| the IPv4 address of the gateway | `settingsChanged` |
| the address and a DNS server | `settingsChanged` |
| an MTU above 9000, which is not accepted | `settingsChanged` |
| an address in 127.0.0.0/8, which is not accepted | `settingsChanged` |
| settings of another format | `settingsChanged` |
| a length in the settings that goes beyond their end | `settingsChanged` |
| something else than settings | `configurationFailed` |

#### Scenario: The session goes on with another address

- **WHEN** the gateway gives another address at a recovery, and the transport is lost again later
- **THEN** the network is put back and data is transferred with the address of the latest recovery, and the next recovery is compared with it

##### Example: two recoveries

| Step | Address in use |
| ---- | -------------- |
| connected | `10.24.0.31` |
| resumed with another address | `10.24.0.33` |
| resumed with the same address again | `10.24.0.33` |
