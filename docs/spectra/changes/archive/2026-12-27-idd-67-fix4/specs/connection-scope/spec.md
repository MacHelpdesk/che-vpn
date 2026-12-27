## MODIFIED Requirements

### Requirement: A scope only narrows what the gateway gives

With a limited scope the program SHALL apply only addresses that are in the scope and in the ranges the gateway gives, and that the gateway does not exclude. It SHALL NOT apply the DNS servers or the search domains of the gateway, and SHALL leave the DNS settings of the computer as they are. Queries to a DNS server of the computer take the route the computer selects for that server, like all traffic to it, and that can be the VPN; the documents SHALL say so. The address and the MTU of the tunnel SHALL stay those of the gateway, also when the address is outside the scope; the documents SHALL say that a host with the same address is not reached meanwhile. For a global connection the settings of the gateway SHALL be applied unchanged.

When no address is left (the gateway does not give any of them, excludes them, or they are its own address), the connection SHALL fail with `scopeUnavailable` before the person is asked to authorize the network change. A result that needs more than 1024 routes SHALL fail with `configurationFailed`, also before that authorization. Every other result SHALL be applied, also with more ranges than a gateway can send. For a global connection the limit of 255 ranges SHALL stay. The tunnel program SHALL refuse settings of a limited connection that name no address or that carry a DNS server or a search domain.

A prefix that another interface already holds is left to it, as for a global connection. After a loss of the transport every prefix of the narrowed settings is tried again: one that another interface held at the set-up and holds no longer SHALL be applied then. When that is so for every prefix of a limited connection, the set-up or the restoration SHALL fail with `configurationFailed`: a limited connection without a route is not connected.

An empty result SHALL NOT be applied as "no ranges", which means all traffic.

#### Scenario: The settings of the gateway are narrowed

- **WHEN** the gateway gives the ranges of the Example and the connection has the scope of the Example
- **THEN** the routes of the Example are applied, and no DNS

##### Example: routes of a limited scope

| Ranges of the gateway | Excluded by the gateway | Scope | Routes |
| --------------------- | ----------------------- | ----- | ------ |
| none (all traffic) | nothing | `192.0.2.10` | `192.0.2.10/32` |
| none (all traffic) | nothing | `192.0.2.10` `198.51.100.0/24` | `192.0.2.10/32` `198.51.100.0/24` |
| `198.51.100.0` to `198.51.100.127` | nothing | `198.51.100.0/24` | `198.51.100.0/25` |
| `198.51.100.0` to `198.51.100.127` | nothing | `198.51.100.0/24` `192.0.2.10` | `198.51.100.0/25` |
| `198.51.100.0` to `198.51.100.255` | `198.51.100.128` to `198.51.100.255` | `198.51.100.0/24` | `198.51.100.0/25` |
| none (all traffic) | nothing | `198.51.100.0/24` `198.51.100.7` | `198.51.100.0/24` |
| `198.51.100.0` to `198.51.100.255` | nothing | `192.0.2.10` | `scopeUnavailable` |
| `198.51.100.0` to `198.51.100.255` | `198.51.100.128` to `198.51.100.255` | `198.51.100.200` | `scopeUnavailable` |
| none (all traffic) | nothing | only the address of the gateway | `scopeUnavailable` |

#### Scenario: A lost transport comes back

- **WHEN** a connection with a limited scope loses its transport and resumes it
- **THEN** the settings the gateway gives are compared with those it gave before, and the routes of the same scope are applied again

##### Example: a scope through a loss

| Moment | Routes | DNS |
| ------ | ------ | --- |
| connected | `192.0.2.10/32` | not applied |
| the transport is lost | none | not applied |
| resumed | `192.0.2.10/32` | not applied |

#### Scenario: The result is larger than what can be applied

- **WHEN** the narrowed settings have the size of the Example
- **THEN** they are applied, or the connection fails as the Example says and the person is not asked to authorize anything

##### Example: size of a narrowed result

| Narrowed result | Result |
| --------------- | ------ |
| 256 ranges, from a gateway that excludes 255 single addresses of `10.0.0.0/8` | applied |
| 1024 routes | applied |
| 1025 routes | `configurationFailed` |

#### Scenario: Other interfaces hold the prefixes of the scope

- **WHEN** a limited connection is set up, or its network is restored, and other interfaces hold the prefixes of the Example
- **THEN** the result is the one of the Example

##### Example: prefixes held by other interfaces

| Connection | Held by other interfaces | Result |
| ---------- | ------------------------ | ------ |
| limited, two prefixes | one of them | the other one is applied |
| limited, two prefixes | both | `configurationFailed` |
| limited, two prefixes | one of them at the set-up, none at the restoration | both are applied after the restoration |
| limited, two prefixes | none at the set-up, one of them at the restoration | the other one is applied after the restoration |
| limited, two prefixes | none at the set-up, both at the restoration | `configurationFailed` |
| global, one prefix | that one | set up, as before |

### Requirement: A connection whose scope cannot be used does not start

A connection whose stored scope cannot be read SHALL fail with `scopeUnavailable`. That SHALL be found when the connection is started: before the gateway is asked whether it supports the protocol, and before the sign-in program is opened. The sign-in program SHALL look at the scope again, and first: before the tunnel program is looked for, before the person is asked anything, and before the gateway is contacted. The reply SHALL be about the start that was asked for, also when the connection is changed or removed right after it failed. The next action of `scopeUnavailable` SHALL be `review_failure`, and its message SHALL name the terminal command that shows and changes the scope.

#### Scenario: The sign-in program starts

- **WHEN** the sign-in program starts a connection with the scope of the Example
- **THEN** it goes on or fails as the Example says

##### Example: start by scope

| Scope | The tunnel program | Result |
| ----- | ------------------ | ------ |
| global | is installed | goes on |
| limited | is installed | goes on |
| unreadable | is installed | `scopeUnavailable` |
| global | is missing | `helperUnavailable` |
| limited | is missing | `helperUnavailable` |
| unreadable | is missing | `scopeUnavailable` |

#### Scenario: A connection of each protocol is asked for

- **WHEN** a client asks for a connection with the protocol and the scope of the Example, and the gateway refuses the negotiation
- **THEN** the failure is the one of the Example, and the sign-in program is not opened

##### Example: an unreadable scope by protocol

| Protocol | Scope | The gateway is asked | Failure |
| -------- | ----- | -------------------- | ------- |
| `pulse` | unreadable | no | `scopeUnavailable` |
| `pulse` | limited | yes | `pulseNegotiation` |
| `pulse` | global | yes | `pulseNegotiation` |
| `auto` | unreadable | no | `scopeUnavailable` |

### Requirement: The sign-in program uses only a tunnel program that takes its settings

The tunnel program SHALL answer `--check` with `che-vpn/` and the number of the form of the settings it takes, which is 5 since the settings say whether a connection is limited. Before the person signs in, the sign-in program SHALL ask for that answer, and with any other one, or none within 10 seconds, the connection SHALL fail with `helperUnavailable`.

The tunnel program can be replaced after that. Therefore the settings SHALL carry the number, in a form in which a program that knows only an earlier form finds no settings. The tunnel program SHALL refuse settings without its number, before it changes anything; the connection then fails with `configurationFailed`.

#### Scenario: The sign-in program looks for the tunnel program

- **WHEN** the tunnel program answers as the Example says
- **THEN** it is used or not as the Example says

##### Example: answers of a tunnel program

| Answer | Used |
| ------ | ---- |
| `che-vpn/5` | yes |
| `che-vpn/4` | no |
| an empty line | no |

#### Scenario: The tunnel program is given settings

- **WHEN** the tunnel program that answers `che-vpn/5` is given settings of the form of the Example
- **THEN** it takes or refuses them as the Example says

##### Example: forms of the settings

| Settings | Result |
| -------- | ------ |
| with the number 5 | taken |
| with the number 4 | refused |
| without a number, as `che-vpn/4` takes them | refused |

### Requirement: The state file is never written larger than it is read

A state file of more than 262144 bytes is not read. No write SHALL be refused for the size of the file, because a connection is ended through a write as well. A write whose file would be larger than what is read SHALL leave out what this version cannot read, and nothing else: a scope that cannot be read becomes `null`, which is still `unreadable` and never global; the repeated entries of a scope, and a name that is not shown, are left out; a failure code this version does not know becomes `unrecognized`; a stored reason for the end of a session that is not one of those shown is left out. Everything else has a largest length, and 64 connections of the largest settings SHALL fit.

#### Scenario: A write would make the file too large

- **WHEN** a state file is full to the last 100 bytes with the stored scope of the Example, and a scope of 32 addresses and a name are set for another connection
- **THEN** both are stored, the file is not larger than what is read, and the first scope is reported as the Example says

##### Example: what a full file holds

| Stored scope | After the write |
| ------------ | --------------- |
| a text of slashes | `unreadable` |
| a list of numbers `1e15` | `unreadable` |
| a list that repeats `192.0.2.10` | `192.0.2.10`, once in the file |

#### Scenario: A connection is ended while the file is full

- **WHEN** the state file has 262144 bytes before a session starts, and the steps of the Example follow
- **THEN** each step is written

##### Example: a session in a full file

| Step | State afterwards |
| ---- | ---------------- |
| the connection is requested, and the tunnel is up | `connected` |
| a disconnect is requested | `disconnecting` |
| the tunnel has ended | `disconnected` |

