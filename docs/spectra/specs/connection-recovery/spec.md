# connection-recovery Specification

## Purpose

Connection recovery covers what Che VPN does with the routes and the DNS of the Mac while the transport of an established session is lost, so that a VPN that is gone does not take the network of the whole computer with it.

## Requirements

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


<!-- @trace
source: idd-113-outward-connection
updated: 2027-01-02
code:
  - wireguard/engine.go
  - wireguard/go.mod
  - wireguard/go.sum
  - wireguard/main.go
tests:
  - wireguard/engine_test.go
-->

---
### Requirement: Each loss of the transport gets three attempts

Che VPN SHALL make at most three attempts to resume the session after a loss, waiting 2, 5 and 15 seconds before them. When data was transferred for less than 120 seconds since the last recovery, counted until the loss was noticed, the attempts SHALL go on counting from the loss before.

#### Scenario: The transport is lost again

- **WHEN** the transport is lost after a recovery
- **THEN** the attempts start at the first one when the transfer lasted 120 seconds or more, and otherwise go on with the next one, until there is none left

##### Example: which attempt follows a later loss

| Each transfer lasts | Losses, all resumed at once | Waiting time of the attempts | Then |
| ------------------- | --------------------------- | ---------------------------- | ---- |
| 120 seconds | 4 | 2, 2, 2, 2 | connected |
| 119 seconds | 4 | 2, 5, 15 | failed at the fourth loss |

---
### Requirement: Only routes of this tunnel are counted as added

After adding a route, the privileged program SHALL check in the routing table of the system that the route is there on its own interface. When it is not, another interface holds that prefix: the set-up or the restoration SHALL go on without that route, and the route SHALL NOT be removed later. Before removing a route it SHALL make the same check. When the table cannot be read, the result of the command counts.

#### Scenario: The network of another interface has the same prefix

- **WHEN** a route of the plan has the prefix of a route that another interface already has
- **THEN** the other routes and the DNS are applied, and the route of the other interface stays, also when the connection ends

---
### Requirement: A silent transport is given up within a bounded time

The transport of a session SHALL have a drop time of 15 seconds for data that was sent and stays unanswered, and a keepalive that starts after 30 seconds and gives up after three unanswered probes 10 seconds apart when nothing was sent. The system checks the drop time only when it sends again. A transport that is given up in this way counts as lost.

#### Scenario: The transport stops without a word

- **WHEN** the gateway stops answering without closing the connection
- **THEN** the transport is configured with a drop time of 15 seconds and a keepalive of 30 seconds, 10 seconds and three probes

---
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

---
### Requirement: The privileged program takes another address and nothing else

The request to put the network settings back SHALL carry the settings to apply. The privileged program SHALL compare them itself with those it applied when the connection was set up, and SHALL refuse them, without changing anything, when they differ in anything but the address of this Mac and the address of the gateway, which only says what stays outside the tunnel. It SHALL do the same with settings it cannot read, and when the network settings are not withdrawn. When no complete settings follow the request at all, it cannot tell where the next request starts: it SHALL end as when it is asked for the end, with the network settings withdrawn.

When the address differs, it SHALL put the new address on the interface first and check that the interface has it. When that fails, it SHALL add no route and no DNS and refuse the request.

#### Scenario: The privileged program is asked to put the network back

- **WHEN** the network settings are withdrawn and the sign-in program asks for settings to be applied
- **THEN** the privileged program applies them when they are those of the set-up or differ in these addresses only, and otherwise refuses them and changes nothing

##### Example: what it takes

| Settings in the request | Done to the Mac | Answer |
| ----------------------- | --------------- | ------ |
| those of the set-up | routes, DNS | done |
| another address | address, routes, DNS | done |
| another address of the gateway | routes around that one, DNS | done |
| another address of the gateway, in the scope of a limited connection | the addresses of the scope without that one | done |
| another address and another range | nothing | refused |
| not limited, when those of the set-up are limited | nothing | refused |
| not settings at all | nothing | refused |

---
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

---
### Requirement: A TLS handshake that does not succeed is reported as what it is

When macOS does not accept the certificate of the gateway, the connection SHALL be ended at once with the failure `certificateInvalid`, also when the system itself would go on waiting. When the handshake ends for another reason, because the other side closes the connection, reports an error or does not speak TLS, the transport is lost. Nothing of the person SHALL be sent in either case.

A certificate that is not accepted at an attempt to resume the session SHALL use up that attempt and not end the recovery, and the attempt SHALL take about 25 seconds, as one without an answer does: the sign-in page of a wireless network can answer in place of the gateway until the person has signed in there. When the last attempt met it, the connection SHALL end with `certificateInvalid`.

#### Scenario: A TLS handshake does not succeed

- **WHEN** Che VPN connects to a server of the Example
- **THEN** the attempt ends as the Example says

##### Example: what it is reported as

| The server | Reached by | Result |
| ---------- | ---------- | ------ |
| has a certificate that nobody signed | a host name | certificate, at once |
| has a certificate that nobody signed | an address | certificate, at once |
| closes the connection, with a notification or without, or resets it | a host name or an address | lost transport, at once or at the time limit of the attempt |
| reports an error, or answers without TLS | a host name or an address | lost transport, at once or at the time limit of the attempt |

#### Scenario: An attempt meets a certificate that is not accepted

- **WHEN** the attempts of a recovery end as in the Example
- **THEN** the recovery goes on or ends as the Example says

##### Example: how long an attempt takes

| The attempt | Takes |
| ----------- | ----- |
| meets a certificate that is not accepted | the time limit less one second |
| gets no answer | the time limit, which is 25 seconds |
| loses the transport, or resumes the session | no longer than that takes |

##### Example: attempts with a certificate

| Attempts | Result |
| -------- | ------ |
| certificate, resumed | connected |
| certificate, certificate, certificate | `certificateInvalid` |
| time-out, lost, certificate | `certificateInvalid` |
| certificate, certificate, time-out | `transportError` |
