# connection-scope Specification

## Purpose

The scope of a connection says which addresses go through the VPN: everything the gateway names, or only the addresses the person gave. It covers how the person chooses it, what is applied to the computer, and what an AI client is told.

## Requirements

### Requirement: A scope is global or a list of addresses

A stored connection SHALL have a scope. A connection without a stored scope SHALL be global. A limited scope SHALL be a list of 1 to 32 entries, each an IPv4 address or an IPv4 prefix written as `address/length` with a length from 8 to 32. The address of a prefix SHALL be its first address, and every number SHALL be written without leading zeros. The first number of an address SHALL be from 1 to 223 and not 127. An address SHALL be stored as it was written; `address/32` SHALL be stored as the address. An entry that repeats an earlier one SHALL be dropped. A list with an entry that breaks a rule SHALL be refused as a whole, and the stored scope SHALL stay as it was.

#### Scenario: Texts are offered as a scope

- **WHEN** the texts of the Example are offered as the scope of a connection
- **THEN** they are stored as the Example says, or refused

##### Example: texts offered as a scope

| Offered | Stored |
| ------- | ------ |
| `192.0.2.10` | `192.0.2.10` |
| `192.0.2.10/32` | `192.0.2.10` |
| `198.51.100.0/24` `192.0.2.10` | `198.51.100.0/24` `192.0.2.10` |
| `192.0.2.10` `192.0.2.10/32` | `192.0.2.10` |
| 32 different addresses | the 32 addresses |
| 33 different addresses | refused |
| nothing | refused |
| `192.0.2.10/24` | refused |
| `0.0.0.0/0` | refused |
| `64.0.0.0/7` | refused |
| `192.0.2.0/33` | refused |
| `192.0.2.0/024` | refused |
| `192.0.2.010` | refused |
| `192.0.2` | refused |
| `127.0.0.1` | refused |
| `224.0.0.1` | refused |
| `2001:db8::1` | refused |
| `host.example.org` | refused |
| `global` `192.0.2.10` | refused |
| `192.0.2.10` `host.example.org` | refused |

---
### Requirement: A stored scope that cannot be read is never taken for global

The scope SHALL be stored under the key `scope` of its connection as a list of texts, and the key SHALL be absent for a global connection. A state file without the key SHALL be read as before. A stored value under that key that is not a list the rules accept SHALL be reported as `unreadable`, SHALL leave the file and every connection readable, and SHALL be kept as it is when the file is written for another reason. Setting a scope or `global` SHALL replace it. An entry that a stored list holds more than once SHALL be shown once.

#### Scenario: The state file is read

- **WHEN** a state file holds the value of the Example under `scope`
- **THEN** the scope is reported as the Example says, and the value is still there after the name of the connection was changed

##### Example: stored scopes

| Stored `scope` | `scope` in the status |
| -------------- | --------------------- |
| no key | no field |
| `["192.0.2.10"]` | `limited` |
| `[]` | `unreadable` |
| `null` | `unreadable` |
| `"192.0.2.10"` | `unreadable` |
| `["host.example.org"]` | `unreadable` |
| `["192.0.2.10", 7]` | `unreadable` |
| `{"later": ["192.0.2.10"]}` | `unreadable` |

---
### Requirement: The scope is changed only while the connection is not in use

Setting a scope or `global` SHALL be refused as busy unless the connection is disconnected or failed, also when the offered text would be refused by the rules. A change SHALL clear the last failure of that connection; setting a scope that covers the same addresses as the stored one SHALL change nothing, whatever the order and the form of the entries: the file is not written, the last failure stays, and the stored scope is what is shown. The scope SHALL survive every other write of the state file.

#### Scenario: A scope is set in each state

- **WHEN** the scope of a connection in the state of the Example is set
- **THEN** the result is the one of the Example

##### Example: setting a scope in each state

| State | Result |
| ----- | ------ |
| `disconnected` | set |
| `failed` | set, and the state is `disconnected` |
| `connecting` | busy |
| `authentication_required` | busy |
| `connected` | busy |
| `reconnecting` | busy |
| `disconnecting` | busy |

#### Scenario: The same addresses are set again

- **WHEN** the scope of the Example is set on a failed connection that has the stored scope of the Example
- **THEN** the file is not written, the failure is still reported, and the stored scope is shown

##### Example: scopes that cover the same addresses

| Stored | Set |
| ------ | --- |
| `192.0.2.10/32` `192.0.2.10` | `192.0.2.10` |
| `192.0.2.10` `198.51.100.0/24` | `198.51.100.0/24` `192.0.2.10` |
| `198.51.100.0/24` | `198.51.100.0/25` `198.51.100.128/25` |
| `198.51.100.0/24` | `198.51.100.0/24` `198.51.100.7` |


<!-- @trace
source: idd-67-fix2
updated: 2026-12-27
code:
  - CHANGELOG.md
  - README.md
  - Sources/CheVPNLogin/Entry.swift
  - Sources/CheVPNLogin/Tunnel.swift
  - Sources/CheVPNTunnel/main.swift
  - Sources/NativePulse/Configuration.swift
  - Sources/NativePulse/NetworkLease.swift
  - Sources/NativePulse/Wire.swift
  - Sources/Packaging/BundleCheck.swift
  - Sources/VPNCore/API.swift
  - Sources/VPNCore/Command.swift
  - Sources/VPNCore/Scope.swift
  - Sources/VPNCore/Session.swift
  - Sources/VPNCore/Store.swift
  - Tests/LoginTests/ScopeTests.swift
  - Tests/NativePulseTests/RecoveryTests.swift
  - Tests/NativePulseTests/ScopeTests.swift
  - Tests/VPNCoreTests/ScopeTests.swift
  - docs/compatibility.md
  - docs/security.md
  - plugin/skills/vpn-borrow/SKILL.md
-->

---
### Requirement: A scope only narrows what the gateway gives

With a limited scope the program SHALL apply only addresses that are in the scope and in the ranges the gateway gives, and that the gateway does not exclude. It SHALL NOT apply the DNS servers or the search domains of the gateway, and SHALL leave the DNS settings of the computer as they are. Queries to a DNS server of the computer go through the VPN when a route that was applied covers that server, like all traffic to it; the documents SHALL say so. The address and the MTU of the tunnel SHALL stay those of the gateway. For a global connection the settings of the gateway SHALL be applied unchanged.

When no address is left, the connection SHALL fail with `scopeUnavailable` before the person is asked to authorize the network change. A result that needs more than 1024 routes SHALL fail with `configurationFailed`, also before that authorization. Every other result SHALL be applied, also with more ranges than a gateway can send. For a global connection the limit of 255 ranges SHALL stay. The tunnel program SHALL refuse settings of a limited connection that name no address or that carry a DNS server or a search domain.

A prefix that another interface already holds is left to it, as for a global connection. When that is so for every prefix of a limited connection, the set-up or the restoration SHALL fail with `configurationFailed`: a limited connection without a route is not connected.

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
- **THEN** the settings the gateway gives are compared with those it gave before, and the same routes are applied again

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
| global, one prefix | that one | set up, as before |


<!-- @trace
source: idd-67-fix2
updated: 2026-12-27
code:
  - CHANGELOG.md
  - README.md
  - Sources/CheVPNLogin/Entry.swift
  - Sources/CheVPNLogin/Tunnel.swift
  - Sources/CheVPNTunnel/main.swift
  - Sources/NativePulse/Configuration.swift
  - Sources/NativePulse/NetworkLease.swift
  - Sources/NativePulse/Wire.swift
  - Sources/Packaging/BundleCheck.swift
  - Sources/VPNCore/API.swift
  - Sources/VPNCore/Command.swift
  - Sources/VPNCore/Scope.swift
  - Sources/VPNCore/Session.swift
  - Sources/VPNCore/Store.swift
  - Tests/LoginTests/ScopeTests.swift
  - Tests/NativePulseTests/RecoveryTests.swift
  - Tests/NativePulseTests/ScopeTests.swift
  - Tests/VPNCoreTests/ScopeTests.swift
  - docs/compatibility.md
  - docs/security.md
  - plugin/skills/vpn-borrow/SKILL.md
-->

---
### Requirement: A connection whose scope cannot be used does not start

A connection whose stored scope cannot be read SHALL fail with `scopeUnavailable`. The sign-in program SHALL look at the scope first: before the tunnel program is looked for, before the person is asked anything, and before the gateway is contacted. The next action of `scopeUnavailable` SHALL be `review_failure`, and its message SHALL name the terminal command that shows and changes the scope.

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


<!-- @trace
source: idd-67-fix2
updated: 2026-12-27
code:
  - CHANGELOG.md
  - README.md
  - Sources/CheVPNLogin/Entry.swift
  - Sources/CheVPNLogin/Tunnel.swift
  - Sources/CheVPNTunnel/main.swift
  - Sources/NativePulse/Configuration.swift
  - Sources/NativePulse/NetworkLease.swift
  - Sources/NativePulse/Wire.swift
  - Sources/Packaging/BundleCheck.swift
  - Sources/VPNCore/API.swift
  - Sources/VPNCore/Command.swift
  - Sources/VPNCore/Scope.swift
  - Sources/VPNCore/Session.swift
  - Sources/VPNCore/Store.swift
  - Tests/LoginTests/ScopeTests.swift
  - Tests/NativePulseTests/RecoveryTests.swift
  - Tests/NativePulseTests/ScopeTests.swift
  - Tests/VPNCoreTests/ScopeTests.swift
  - docs/compatibility.md
  - docs/security.md
  - plugin/skills/vpn-borrow/SKILL.md
-->

---
### Requirement: Replies say that a scope is limited and never which addresses

The status of a connection SHALL have the field `scope` with the value `limited` or `unreadable`, and no such field for a global connection. No reply of a tool SHALL contain an address of a scope, and no tool SHALL take one. The guidance the server sends to a client SHALL say what `limited` means, that a program that needs another address does not reach it through the VPN, and that only the person changes the scope, in the terminal.

#### Scenario: A client lists the connections and reads the guidance

- **WHEN** a client lists a global and a limited connection
- **THEN** only the limited one has the field, and the reply holds none of its addresses

##### Example: scope in the replies

| Connection | `scope` | Address of the scope in the reply |
| ---------- | ------- | --------------------------------- |
| global | no field | none |
| limited to `192.0.2.10` | `limited` | none |

---
### Requirement: The terminal command scope shows and changes the scope

`che-vpn scope ID` SHALL print `global`, or the entries of the scope one per line. `che-vpn scope ID global` SHALL make the connection global, and `che-vpn scope ID ADDRESS...` SHALL set the entries. After a change the command SHALL print the scope it has set in the same form, also when another command changes it a moment later. A refused text SHALL be answered on standard error with the rules, without repeating the text.

#### Scenario: The command is run on a temporary profile

- **WHEN** the commands of the Example are run in order
- **THEN** each prints the text of the Example and ends with the exit status of the Example

##### Example: terminal output of scope

| Command | Standard output | Exit status |
| ------- | --------------- | ----------- |
| `scope ID` | `global` | 0 |
| `scope ID 198.51.100.0/24 192.0.2.10/32` | `198.51.100.0/24` and `192.0.2.10`, one per line | 0 |
| `scope ID` | `198.51.100.0/24` and `192.0.2.10`, one per line | 0 |
| `scope ID host.example.org` | nothing | 1 |
| `scope ID` | `198.51.100.0/24` and `192.0.2.10`, one per line | 0 |
| `scope ID global` | `global` | 0 |
| `scope ID` | `global` | 0 |
| `scope` | nothing | 1 |
| `scope` with an identifier that is not configured | nothing | 1 |

---
### Requirement: The state file is never written larger than it is read

A state file of more than 262144 bytes is not read. A write that makes the stored connections and their settings larger SHALL be refused when the file would have more than 245760 bytes, and the file SHALL stay as it was. The remaining 16384 bytes are for the state of a session, which is always smaller: a write that does not make the settings larger SHALL NOT be refused for its size, so that a connection can always be ended.

#### Scenario: A write would make the file too large

- **WHEN** a scope is set in a state file of the size of the Example
- **THEN** the write is done or refused as the Example says, and every connection stays readable

##### Example: size of the state file

| Size before | Setting `192.0.2.10` | File after |
| ----------- | -------------------- | ---------- |
| 300 bytes below 245760 | done | holds the scope |
| 245760 bytes | refused | unchanged |

#### Scenario: A connection is ended while the file is full

- **WHEN** the state file has 245760 bytes before a session starts, and the steps of the Example follow
- **THEN** each step is written

##### Example: a session in a full file

| Step | State afterwards |
| ---- | ---------------- |
| the connection is requested, and the tunnel is up | `connected` |
| a disconnect is requested | `disconnecting` |
| the network clean-up fails | `failed` |

<!-- @trace
source: idd-67-fix2
updated: 2026-12-27
code:
  - CHANGELOG.md
  - README.md
  - Sources/CheVPNLogin/Entry.swift
  - Sources/CheVPNLogin/Tunnel.swift
  - Sources/CheVPNTunnel/main.swift
  - Sources/NativePulse/Configuration.swift
  - Sources/NativePulse/NetworkLease.swift
  - Sources/NativePulse/Wire.swift
  - Sources/Packaging/BundleCheck.swift
  - Sources/VPNCore/API.swift
  - Sources/VPNCore/Command.swift
  - Sources/VPNCore/Scope.swift
  - Sources/VPNCore/Session.swift
  - Sources/VPNCore/Store.swift
  - Tests/LoginTests/ScopeTests.swift
  - Tests/NativePulseTests/RecoveryTests.swift
  - Tests/NativePulseTests/ScopeTests.swift
  - Tests/VPNCoreTests/ScopeTests.swift
  - docs/compatibility.md
  - docs/security.md
  - plugin/skills/vpn-borrow/SKILL.md
-->
