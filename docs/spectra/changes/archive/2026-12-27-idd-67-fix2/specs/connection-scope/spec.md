## MODIFIED Requirements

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

