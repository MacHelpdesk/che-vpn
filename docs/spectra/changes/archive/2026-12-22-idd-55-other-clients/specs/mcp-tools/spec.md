## REMOVED Requirements

### Requirement: The MCP server lists eighteen tools with a closed set of arguments

**Reason**: the server lists nineteen tools.
**Migration**: replaced by the requirement about nineteen tools.

## ADDED Requirements

### Requirement: The MCP server lists nineteen tools with a closed set of arguments

The MCP server SHALL list exactly the nineteen tools of the Example. Every tool SHALL refuse arguments that are not in its row (`additionalProperties` is false), and a call with any other argument, with a `profile_id` that does not have the form `vpn_` followed by sixteen hexadecimal digits, or with a `borrow_id` that does not have the form `bor_` followed by sixteen hexadecimal digits, SHALL be answered with the error code `invalidArguments`. No tool SHALL have an argument for an address, an account name, a password, a verification code or a program path.

#### Scenario: A client lists the tools

- **WHEN** a client asks for the list of tools
- **THEN** the list has the names, arguments and required arguments of the Example

##### Example: tools and their arguments

| Tool | Arguments | Required |
| ---- | --------- | -------- |
| `vpn_list` | none | none |
| `vpn_add` | none | none |
| `vpn_status` | `profile_id` | `profile_id` |
| `vpn_check` | `profile_id` | `profile_id` |
| `vpn_connect` | `profile_id` | `profile_id` |
| `vpn_reconnect` | `profile_id` | `profile_id` |
| `vpn_disconnect` | `profile_id` | `profile_id` |
| `vpn_wait` | `profile_id`, `target`, `timeout_seconds`, `borrow_id` | `profile_id` |
| `vpn_keychain_status` | `profile_id` | `profile_id` |
| `vpn_keychain_setup` | `profile_id` | `profile_id` |
| `vpn_remove` | `profile_id` | `profile_id` |
| `vpn_forget` | `profile_id` | `profile_id` |
| `vpn_remember` | `profile_id` | `profile_id` |
| `vpn_preference` | `profile_id` | `profile_id` |
| `vpn_protocol` | `profile_id`, `mode` | `profile_id` |
| `vpn_rename` | `profile_id`, `name` | `profile_id`, `name` |
| `vpn_borrow` | `profile_id` | `profile_id` |
| `vpn_return` | `borrow_id` | `borrow_id` |
| `vpn_others` | none | none |

#### Scenario: A call carries an argument the tool does not have

- **WHEN** a tool is called with an argument outside its row
- **THEN** the reply is an error with the code `invalidArguments` and nothing is changed

##### Example: refused arguments

| Call | Reply code |
| ---- | ---------- |
| `vpn_add` with `url` = `https://vpn.example.org` | `invalidArguments` |
| `vpn_remove` with `profile_id` and `force` = true | `invalidArguments` |
| `vpn_protocol` with `profile_id` and `mode` = `esp` | `invalidArguments` |
| `vpn_preference` with `profile_id` = `1` | `invalidArguments` |
| `vpn_rename` with `profile_id` and no `name` | `invalidArguments` |
| `vpn_rename` with `profile_id` and `name` = 7 | `invalidArguments` |
| `vpn_rename` with `profile_id`, `name` and `url` = `https://vpn.example.org` | `invalidArguments` |
| `vpn_borrow` with `profile_id` and `purpose` = `papers` | `invalidArguments` |
| `vpn_return` with `profile_id` | `invalidArguments` |
| `vpn_return` with `borrow_id` = `1` | `invalidArguments` |
| `vpn_wait` with `profile_id` and `borrow_id` = `1` | `invalidArguments` |
| `vpn_others` with `profile_id` | `invalidArguments` |

### Requirement: The tunnels of other clients can be seen

`vpn_others` SHALL say whether another VPN client has a tunnel (`present`), whether it carries everything (`full_tunnel`), and to which configured connections it leads (`leads_to`). It SHALL read the network services and the table of routes of the system, for IPv4 and IPv6, and SHALL NOT change anything or read text that follows the language of the system.

- A tunnel is the interface of a VPN service that has an address other than a link-local one, or a `utun` or `ipsec` interface without such a service that has a route to something other than link-local or multicast addresses. A `ppp` interface counts only for a service of the kind L2TP or PPTP; where the kind is not known, nothing is measured.
- It carries everything when the default route of IPv4 or of IPv6, or both of its halves, go into it; the route of a half wins over the default route. Routes that are used only when an interface is named, or that refuse, do not count.
- It leads to a configured connection when an IPv4 address of that entry has a host route by way of a router, added by a program, outside the tunnels. Where no such sign is found, `leads_to` SHALL be absent: that says nothing about where the tunnel leads. The names of entries SHALL be looked up only when there is a tunnel and such a route.
- The tunnel of Che VPN itself has no service. While its connection is connected, one tunnel without a service is taken for it. With more than one, or while the connection is in use but not connected, which is whose cannot be told.

What cannot be measured or told, or changes during the measurement, SHALL be answered with `network_unknown` and SHALL NOT be answered as "none". No reply SHALL carry an address or the name of an interface or of a client.

#### Scenario: The surroundings are measured

- **WHEN** `vpn_others` is called with the network of a row
- **THEN** the reply is that of the Example

##### Example: measuring other clients

| Tunnels | Routes into tunnels | Host route to the entry | Own connection | Reply code | `present` | `full_tunnel` | `leads_to` |
| ------- | ------------------- | ----------------------- | -------------- | ---------- | --------- | ------------- | ---------- |
| none | none | no | down | `others` | false | false | empty |
| none | link-local and multicast only | no | down | `others` | false | false | empty |
| a VPN service | a part | no | down | `others` | true | false | absent |
| a VPN service | a part | yes | down | `others` | true | false | that connection |
| a VPN service | default | yes | down | `others` | true | true | that connection |
| a VPN service | default | no | down | `others` | true | true | absent |
| a VPN service | default | no, the entry is in a network outside | down | `others` | true | true | absent |
| a VPN service | default | yes, the name is not found | down | `others` | true | true | absent |
| a VPN service | both halves | no | down | `others` | true | true | absent |
| a VPN service | one half | no | down | `others` | true | false | absent |
| a VPN service | default, and both halves outside | no | down | `others` | true | false | absent |
| a VPN service | default of IPv6 only | no | down | `others` | true | true | absent |
| `utun` without a service | default | no | down | `others` | true | true | absent |
| `ppp` of a VPN service | default | no | down | `others` | true | true | absent |
| `ppp` of an internet access | default | no | down | `others` | false | false | empty |
| `utun` without a service | default | no | connected | `others` | false | false | empty |
| that and a VPN service | default into the first, a part into the second | no | connected | `others` | true | false | absent |
| two `utun` without a service | default and a part | no | connected | `network_unknown` | absent | absent | absent |
| `utun` without a service | default | no | reconnecting | `network_unknown` | absent | absent | absent |
| not readable | not readable | - | down | `network_unknown` | absent | absent | absent |

### Requirement: A borrow does not start a connection beside another client

A borrow that would start a connection SHALL measure the other clients first and SHALL answer as the Example says. Where it does not start the connection, no borrow SHALL be recorded and nothing SHALL be changed. When the session has come into use during the measurement, the borrow SHALL be one of that session, whatever was measured. A host with more than one configured connection SHALL NOT count as leading to one of them. When the call is cancelled during the measurement, no borrow SHALL remain. A borrow of a session in use SHALL NOT be measured, and `vpn_connect` SHALL NOT be measured.

#### Scenario: A connection is borrowed beside another client

- **WHEN** a connection that is down is borrowed
- **THEN** the reply is that of the Example

##### Example: borrowing beside another client

| Other clients | Reply code | Error | Connection started |
| ------------- | ---------- | ----- | ------------------ |
| none | `borrow_pending` | no | yes |
| a tunnel that carries a part, not known where it leads | `borrow_pending` | no | yes |
| a tunnel that carries a part and leads to this entry | `other_client_connected` | no | no |
| a tunnel that carries everything and leads to this entry | `other_client_connected` | no | no |
| a tunnel that carries everything, not known where it leads | `other_vpn` | yes | no |
| not measured | `network_unknown` | yes | no |

### Requirement: The terminal command others does what the tool does

`che-vpn others` SHALL print the reply of `vpn_others` and SHALL end with status 1 when the reply is an error, otherwise with status 0. An argument SHALL be refused.

#### Scenario: The command others is run

- **WHEN** a command of the Example is run
- **THEN** its exit status is that of the Example

##### Example: terminal use of others

| Command | Exit status |
| ------- | ----------- |
| `che-vpn others`, reply `others` | 0 |
| `che-vpn others`, reply `network_unknown` | 1 |
| `che-vpn others now` | 1 |
