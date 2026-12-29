## MODIFIED Requirements

### Requirement: A resumed session can come with another address

When a session is resumed, Che VPN SHALL compare the settings the gateway gives with those it gave last. The address it gives to this Mac may differ. The gateway itself may be reached at another address, and over IPv6 in place of IPv4 or the other way round, when its certificate is valid for the same host name. Everything else SHALL be the same: the ranges that go through the tunnel and those that do not, the DNS servers, the search domains, the mask and the MTU. The routes SHALL be computed with the IPv4 address at which the gateway is reached now, which stays outside the tunnel. Nothing of the tunnel depends on an IPv6 address of the gateway.

With another address the session SHALL go on without a new sign-in and without a new authorization. The interface SHALL have the new address before the routes and the DNS are applied, data SHALL be transferred with the new address only, and the next recovery SHALL be compared with the new settings. The scope of a limited connection SHALL stay as it was, also when it holds the address of the gateway before or now: that one address is left out. When the address of the gateway is all that the scope holds, the connection SHALL end with `scopeUnavailable`, as at the first set-up.

When anything else differs, no settings SHALL be applied and the connection SHALL end with the failure `settingsChanged`, without another attempt. Settings that Che VPN does not accept or cannot read SHALL count as different. An answer that holds no settings, or that ends with something unknown after settings that could be read, is not a change of the settings, also when those settings differ: it SHALL end the connection with the failure it has at the first set-up. The text of the failure SHALL say that the gateway gave other network settings and ask the person to connect again, and its next action SHALL be `retry`.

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
| the IPv4 address of the gateway | resumed, with routes around the new one |
| IPv6 in place of IPv4 to the gateway | resumed, without a route around it |
| IPv4 in place of IPv6 to the gateway | resumed, with routes around it |
| the address and a DNS server | `settingsChanged` |
| an MTU above 9000, which is not accepted | `settingsChanged` |
| an address in 127.0.0.0/8, which is not accepted | `settingsChanged` |
| settings of another format | `settingsChanged` |
| a length in the settings that goes beyond their end | `settingsChanged` |
| something else than settings | `configurationFailed` |
| another DNS server, and then something else than the end of the settings | `configurationFailed` |

#### Scenario: The session goes on with another address

- **WHEN** the gateway gives another address at a recovery, and the transport is lost again later
- **THEN** the network is put back and data is transferred with the address of the latest recovery, and the next recovery is compared with it

##### Example: two recoveries

| Step | Address in use |
| ---- | -------------- |
| connected | `10.24.0.31` |
| resumed with another address | `10.24.0.33` |
| resumed with the same address again | `10.24.0.33` |

### Requirement: The privileged program takes another address and nothing else

The request to put the network settings back SHALL carry the settings to apply. The privileged program SHALL compare them itself with those it applied when the person authorized it, and SHALL refuse them, without changing anything, when they differ in anything but the address of this Mac and the address of the gateway, which only says what stays outside the tunnel. It SHALL do the same with settings it cannot read, and when the network settings are not withdrawn. When no complete settings follow the request at all, it cannot tell where the next request starts: it SHALL end as when it is asked for the end, with the network settings withdrawn.

When the address differs, it SHALL put the new address on the interface first and check that the interface has it. When that fails, it SHALL add no route and no DNS and refuse the request.

#### Scenario: The privileged program is asked to put the network back

- **WHEN** the network settings are withdrawn and the sign-in program asks for settings to be applied
- **THEN** the privileged program applies them when they are the authorized ones or differ in these addresses only, and otherwise refuses them and changes nothing

##### Example: what it takes

| Settings in the request | Done to the Mac | Answer |
| ----------------------- | --------------- | ------ |
| the authorized ones | routes, DNS | done |
| another address | address, routes, DNS | done |
| another address of the gateway | routes around that one, DNS | done |
| another address of the gateway, in the scope of a limited connection | the addresses of the scope without that one | done |
| another address and another range | nothing | refused |
| not limited, when the authorized ones are limited | nothing | refused |
| not settings at all | nothing | refused |
