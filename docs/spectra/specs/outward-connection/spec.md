# outward-connection Specification

## Purpose

An outward connection leads the traffic of this Mac out of the network it is in, over WireGuard, to a VPN provider the person has an account with. The capability covers how it is added and kept, how it starts, what happens while the server does not answer, and how an AI client learns which way web traffic leaves this Mac.

### Words

The **server** is the one peer of the WireGuard file. The **engine** is the program `che-vpn-wireguard`. An **inward** connection is one that leads into an institution, as every connection did before.

## Requirements

### Requirement: An outward connection is made from a WireGuard file

`che-vpn outward add <file> [name]` SHALL add an outward connection from a WireGuard file, print its identifier, and keep only the public key and the address of the server, the address of this Mac in the tunnel, the DNS servers and the MTU. No part of a private key in the file SHALL be kept or printed. The MTU SHALL be 1420 when the file has none. IPv6 addresses in `Address`, `DNS` and `AllowedIPs` SHALL be left out. A file that is not accepted SHALL change nothing, and the message SHALL name the reason and never the value. A file for a server that is configured already SHALL replace its settings under the same identifier, and only while the connection is not in use. Names follow the rules of every connection. The file SHALL be at most 65536 bytes.

#### Scenario: A file is added

- **WHEN** `che-vpn outward add` is given a file with the change of the Example
- **THEN** the connection has the values of the Example, and the settings file holds nothing of the private key

##### Example: files that are accepted

| Change to the file | Kept |
| ------------------ | ---- |
| none: a private key line with a placeholder, one IPv4 address, one DNS server, `AllowedIPs = 0.0.0.0/0` | the server, the address, the DNS server, MTU 1420 |
| `MTU = 1380` | MTU 1380 |
| IPv6 entries beside the IPv4 ones in `Address`, `DNS` and `AllowedIPs` | the IPv4 ones |
| names of fields in other letters, comments, blank lines and Windows line ends | the same as without |
| the private key of this Mac in the file | the same as without |
| added a second time with another DNS server | one connection, the same identifier, the new DNS server |

#### Scenario: A file is not accepted

- **WHEN** the file has the flaw of the Example
- **THEN** the command ends with exit status 1, and nothing is stored

##### Example: files that are refused

| Flaw |
| ---- |
| `PostUp`, `PreUp`, `PostDown` or `PreDown` |
| a second peer, or none |
| a pre-shared key |
| no DNS server, or only one with IPv6 |
| a DNS entry that is a name |
| a DNS entry that is the address of the server |
| `AllowedIPs` without `0.0.0.0/0` |
| a server with an IPv6 address, or without a port |
| a public key that is not 32 bytes in base64 |
| a private key of another pair |
| a field this version does not know |
| a field twice |
| more than 65536 bytes |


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
### Requirement: The private key stays in the keychain of this Mac

`che-vpn outward key` SHALL print the public key of this Mac, for the person to register with a provider, and nothing else. The sign-in program SHALL make the pair when there is none, SHALL keep the private key in the login keychain under the service `org.psychquant.che-vpn.outward`, and SHALL use the same pair for every outward connection. The private key SHALL be given to the engine only, over the channel made for that connection, and never in an argument, the environment, a file or a log. The system SHALL be told at the start of the engine to run only the program that is signed under the name of the engine by the same developer as the sign-in program; a build without the signature of a developer SHALL start none. When the keychain does not give the key, no new pair SHALL be made.

#### Scenario: The public key is asked for

- **WHEN** the keychain is as the Example says and the public key is asked for
- **THEN** the outcome is the one of the Example

##### Example: what becomes of the pair

| Keychain | Outcome |
| -------- | ------- |
| has no pair | a new pair is stored, and its public key printed |
| has the pair | the same public key as before; nothing is stored |
| does not give it | refused; nothing is stored |
| has something that is not a key | refused; nothing is stored |
| has the private key of section 6.1 of RFC 7748 | the public key of that section |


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
### Requirement: A connection says that it leads outward

The status of an outward connection SHALL have the field `direction` with the value `outward` and the protocol `wireguard`. An inward connection SHALL NOT have the field. What only makes sense with a sign-in page or a gateway SHALL be refused for an outward connection with the code `notApplicable`, and SHALL change nothing.

#### Scenario: The connections are listed

- **WHEN** an inward and an outward connection are configured and `vpn_list` is called
- **THEN** the statuses have the values of the Example, and the reply holds no address, key or server

##### Example: direction in the list

| Connection | `direction` | `transport` |
| ---------- | ----------- | ----------- |
| inward | absent | `auto` |
| outward | `outward` | `wireguard` |

#### Scenario: A tool that needs a sign-in page is used on an outward connection

- **WHEN** the call of the Example is made for an outward connection
- **THEN** the reply has the code of the Example, and the settings are as before

##### Example: what does not apply to an outward connection

| Call | Reply code |
| ---- | ---------- |
| `vpn_check` | `not_applicable` |
| `vpn_protocol` without `mode` | `protocol`, with `wireguard` |
| `vpn_protocol` with `mode` = `pulse` | `notApplicable` |
| `vpn_preference`, `vpn_remember`, `vpn_forget` | `notApplicable` |
| `vpn_keychain_status`, `vpn_keychain_setup` | `notApplicable` |
| `che-vpn scope` with and without addresses | `notApplicable` |
| `vpn_protocol` with `mode` = `wireguard`, for an inward connection | `invalidArguments` |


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
### Requirement: Settings of an outward connection that cannot be read are not taken for inward

When the settings of an outward connection are missing or not valid, because an older version has written the file or another program has changed it, the connection SHALL still be listed as `outward`, the other connections SHALL stay usable, and the connection SHALL fail with `outwardUnreadable` before the person is asked anything.

#### Scenario: The settings of an outward connection are damaged

- **WHEN** the settings file has the change of the Example
- **THEN** every connection is listed, this one as `outward`, and a start of it fails with `outwardUnreadable`

##### Example: damaged settings

| Change |
| ------ |
| the settings of the server are gone, as after a write by version 0.9.0 |
| they are a text |
| the public key is too short |
| the address in the tunnel is `127.0.0.1` |
| the list of DNS servers is empty |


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
### Requirement: An outward connection starts with the consent of the person and the answer of the server

An outward connection SHALL open no sign-in page. When an AI tool asks for it, the person SHALL be asked first, as for every connection; the question SHALL name the server and say that all traffic of this Mac goes through it. The connection SHALL count as `connected` only after the first handshake with the server. Without one within 20 seconds of the start of the engine it SHALL fail with `noHandshake`, and the network SHALL be given back. The name of the server SHALL be looked up before the network is changed.

#### Scenario: An outward connection is started

- **WHEN** the engine does what the Example says after the network was set up
- **THEN** the states and the outcome are those of the Example, and the network is given back in every case

##### Example: how a start ends

| Engine | States | Outcome |
| ------ | ------ | ------- |
| reports a handshake; the person disconnects | `connected` | ended without a failure |
| reports nothing | none | failed with `noHandshake` |
| ends before a handshake | none | failed with `helperUnavailable` |
| reports nothing; the person disconnects | none | ended without a failure |

#### Scenario: The name of the server cannot be looked up

- **WHEN** the name of the server has no IPv4 address, or none within 10 seconds
- **THEN** the connection fails with `transportError`, and the tunnel program is not asked for anything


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
### Requirement: An outward connection leads all traffic into the tunnel

The tunnel program SHALL lead every IPv4 address into the tunnel but those of the server, of this Mac itself and of multicast, and SHALL lead every IPv6 address into it as the two halves `::/1` and `8000::/1`. The engine carries no IPv6, so nothing of it leaves this Mac past the tunnel. Networks this Mac is directly connected to keep their own routes. When one of these routes cannot be added, or another interface holds it, the set-up SHALL fail and SHALL be undone. The DNS servers of the file SHALL be used for every name. An inward connection SHALL be set up as before, without the IPv6 routes.

#### Scenario: The network is set up for an outward connection

- **WHEN** the tunnel program is given the settings of an outward connection with the server `192.0.2.7`
- **THEN** it does what the Example says, in this order, and undoes it at the end

##### Example: the set-up of an outward connection

| Step |
| ---- |
| the address of this Mac in the tunnel |
| IPv4 routes that cover everything but the server, 127.0.0.0/8 and 224.0.0.0/3 |
| `::/1` and `8000::/1` |
| DNS |

#### Scenario: A route is held by another interface

- **WHEN** the route of the Example is held by another interface at the set-up
- **THEN** an outward connection fails and nothing of the set-up stays; an inward connection goes on without it

##### Example: routes that must not be missing

| Route |
| ----- |
| the first IPv4 route |
| `::/1` |
| `8000::/1` |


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
### Requirement: Traffic is held while the server does not answer

While the server of an established outward connection does not answer, the routes and the DNS SHALL stay as they are, the state SHALL be `reconnecting`, and it SHALL be `connected` again when the server answers. There SHALL be no limit on that time: the connection ends when the person or an AI client ends it. When the engine ends by itself, it SHALL be started again with the same interface, and the state is `reconnecting` until the server answers. The menu bar SHALL say in words that the server does not answer and that the network is held. A return of the last borrow SHALL end a connection in this state as in any other.

What this does not cover: when the sign-in program is ended by force, the tunnel program gives the network back as it was, and traffic leaves through it again. The documents say so.

#### Scenario: The server stops answering

- **WHEN** the engine of an established connection does what the Example says
- **THEN** the states are those of the Example, and the tunnel program is asked for nothing until the end

##### Example: states while traffic is held

| Engine | States |
| ------ | ------ |
| handshake, no answer, answer | `connected`, `reconnecting`, `connected` |
| handshake, no answer; the person disconnects | `connected`, `reconnecting` |
| handshake, ends, is started again, handshake | `connected`, `reconnecting`, `connected` |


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
### Requirement: The engine carries the traffic with the rights of the person

`che-vpn-wireguard` SHALL take its settings and the interface from the channel that is its standard input, and SHALL end when that channel is closed. It SHALL refuse to run as root, with arguments it does not know, and with settings that are not complete. It SHALL report a change only: that the server answers, or that it does not. The server counts as silent when nothing was received for 20 seconds although more than 400 bytes were sent in that time, or when nothing was received for 180 seconds. It SHALL send a keepalive every 25 seconds. `--version` SHALL print its name and the version of Che VPN.

#### Scenario: The engine carries traffic to a server and back

- **WHEN** the engine gets its settings and a stand-in for the interface over the channel, the server is one on this Mac, and a packet is given to each side
- **THEN** each side gets the packet of the other, the engine has reported once that the server answers, and it ends when the channel is closed

#### Scenario: The server falls silent

- **WHEN** the counters of the Example are read
- **THEN** the report is the one of the Example

##### Example: when a server counts as silent

| Since the last byte received | Bytes sent since | Report |
| ---------------------------- | ---------------- | ------ |
| no handshake yet | any | none |
| 19 seconds | 5000 | answers |
| 20 seconds | 5000 | silent |
| 120 seconds | 308: keepalives and one handshake | answers |
| 126 seconds | 456: keepalives and two handshakes | silent |
| 180 seconds | 0 | silent |
| a byte was received after it was silent | any | answers |

#### Scenario: The engine is started wrongly

- **WHEN** the engine is started as the Example says
- **THEN** it ends with the exit status of the Example and prints nothing

##### Example: starts that are refused

| Start | Exit status |
| ----- | ----------- |
| with an argument it does not know | 64 |
| with a standard input that is no channel | 64 |
| with settings that lack the private key | 1 |
| with an interface that is none | 1 |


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
### Requirement: A tool says which way web traffic leaves this Mac

`vpn_exit` SHALL say in the field `exit` which way traffic to public addresses leaves this Mac now. It SHALL find this out from the routes of this Mac and the state of Che VPN alone: nothing SHALL be sent for it. What cannot be told SHALL be `unknown`, never one of the others. The reply SHALL hold no address, no name of an interface and nothing of the network but what the person said of it. When a connection of Che VPN is in use, its status SHALL be in the reply. The terminal command `exit` SHALL do what the tool does.

#### Scenario: The way out is asked for

- **WHEN** the routes and the connection of Che VPN are as the Example says
- **THEN** `exit` has the value of the Example

##### Example: ways out

| Situation | `exit` |
| --------- | ------ |
| an outward connection is `connected` | `outward_vpn` |
| an outward connection is `reconnecting` | `held` |
| an inward connection is `connected` and carries all traffic | `institution_vpn` |
| an inward connection is `connected` and carries only some addresses, in a network without a mark | `unmarked_network` |
| another client carries all traffic | `other_vpn` |
| no tunnel, in a network marked as the institution's | `institution_network` |
| no tunnel, in a network without a mark | `unmarked_network` |
| IPv4 goes into a tunnel and IPv6 does not | `mixed` |
| a connection is being made or ended | `unknown` |
| the routes cannot be read | `unknown` |
| no route to public addresses | `unknown` |
| the network has nothing to be known by | `unknown` |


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
### Requirement: The person marks the networks of an institution

`che-vpn network institution` SHALL mark the network this Mac is in now as one of an institution, `che-vpn network clear` SHALL take the mark away, and `che-vpn network` SHALL print `institution` or `unmarked`. Only a digest of what macOS knows a network by SHALL be kept, with a random value of this Mac, in a file of its own that only the person can read. No tool of the MCP server SHALL set or clear a mark. A file of marks that cannot be read SHALL NOT be taken for "no mark".

#### Scenario: A network is marked

- **WHEN** the steps of the Example are done in order
- **THEN** each has the outcome of the Example

##### Example: marking step by step

| Step | Outcome |
| ---- | ------- |
| `network` in network A | `unmarked` |
| `network institution` in A | `institution` |
| `network` in A | `institution` |
| `network` in network B | `unmarked` |
| `network clear` in A, then `network` in A | `unmarked` |
| `network institution` without a network | refused, exit status 1 |
| `network` with a damaged file of marks | refused, exit status 1 |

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