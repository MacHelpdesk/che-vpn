## REMOVED Requirements

### Requirement: The MCP server lists fifteen tools with a closed set of arguments

**Reason**: The server lists sixteen tools once `vpn_rename` exists, so the name of the requirement and its Example no longer hold.

**Migration**: Replaced by the requirement "The MCP server lists sixteen tools with a closed set of arguments" below, which keeps every rule and every row of this one and adds the rows of `vpn_rename`.

## ADDED Requirements

### Requirement: The MCP server lists sixteen tools with a closed set of arguments

The MCP server SHALL list exactly the sixteen tools of the Example. Every tool SHALL refuse arguments that are not in its row (`additionalProperties` is false), and a call with any other argument, or with a `profile_id` that does not have the form `vpn_` followed by sixteen hexadecimal digits, SHALL be answered with the error code `invalidArguments`. No tool SHALL have an argument for an address, an account name, a password, a verification code or a program path.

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
| `vpn_wait` | `profile_id`, `target`, `timeout_seconds` | `profile_id` |
| `vpn_keychain_status` | `profile_id` | `profile_id` |
| `vpn_keychain_setup` | `profile_id` | `profile_id` |
| `vpn_remove` | `profile_id` | `profile_id` |
| `vpn_forget` | `profile_id` | `profile_id` |
| `vpn_remember` | `profile_id` | `profile_id` |
| `vpn_preference` | `profile_id` | `profile_id` |
| `vpn_protocol` | `profile_id`, `mode` | `profile_id` |
| `vpn_rename` | `profile_id`, `name` | `profile_id`, `name` |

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

### Requirement: The rename tool sets or clears the name of a connection

`vpn_rename` SHALL set the name of the connection `profile_id` to `name` under the rules of a name of the capability stored-state, and SHALL clear the name when `name` is empty or white space only. It SHALL be allowed in every state of the connection, also while the connection is connecting or connected, and SHALL NOT change the session, the protocol or the sign-in preference. The reply SHALL have the code of the Example and, when the connection exists, the status of that connection. A refused name SHALL be answered with the error code `invalidName`, the message SHALL state the rules of a name, and nothing SHALL be changed. The description of the tool SHALL say that a name must not hold an address, an account name or a password.

`vpn_rename` SHALL carry the hints of the Example: it is not read-only, not destructive, idempotent, and does not reach outside this computer.

#### Scenario: A client renames a connection

- **WHEN** `vpn_rename` is called as in the Example
- **THEN** the reply has the code and the error flag of the Example, and the name stored afterwards is the one of the Example

##### Example: replies of vpn_rename

| Connection before | `name` argument | Reply code | Error | `name` in the returned status | Stored afterwards |
| ----------------- | --------------- | ---------- | ----- | ----------------------------- | ----------------- |
| disconnected, no name | `臺大` | `renamed` | no | `臺大` | `臺大` |
| connected, named `臺大` | `NTU` | `renamed` | no | `NTU` | `NTU` |
| failed, named `臺大` | empty | `name_cleared` | no | key absent | none |
| disconnected, no name | empty | `name_cleared` | no | key absent | none |
| disconnected, no name | `vpn.example.org` | `invalidName` | yes | no status in the reply | none |
| disconnected, no name, another connection is named `NTU` | `ntu` | `invalidName` | yes | no status in the reply | none |
| no connection has this identifier | `臺大` | `notFound` | yes | no status in the reply | nothing changed |

##### Example: hints of vpn_rename

| Tool | Read-only | Destructive | Idempotent | Open world |
| ---- | --------- | ----------- | ---------- | ---------- |
| `vpn_rename` | no | no | yes | no |

#### Scenario: A connection is renamed while it is in use

- **WHEN** a connection is connected and `vpn_rename` sets its name
- **THEN** the reply is `renamed`, and the state, the phase and the session of the connection are what they were

##### Example: a rename leaves the session alone

- **GIVEN** a connection whose stored session is connected
- **WHEN** `vpn_rename` is called with `name` = `臺大`
- **THEN** the returned status has `state` = `connected` and `name` = `臺大`, and the stored session is the one that was stored before

### Requirement: Replies that list connections carry the name

Every status of a connection in a reply (`vpn_list`, `vpn_status` and every other tool or terminal command that returns statuses) SHALL have the key `name` with the stored name when the connection has one, and SHALL have no `name` key when it has none. No other key of the status SHALL change. The description of `vpn_list` SHALL say that the list carries the names the person gave.

#### Scenario: Connections with and without a name are listed

- **WHEN** the connections are listed
- **THEN** each status has or lacks `name` as in the Example

##### Example: name in the listed statuses

- **GIVEN** connection A named `臺大` and connection B without a name, both disconnected
- **WHEN** `vpn_list` is called
- **THEN** the status of A is `{"id": A, "slot": 1, "state": "disconnected", "phase": "idle", "transport": "auto", "next_action": "none", "name": "臺大"}` and the status of B has exactly the keys `id`, `slot`, `state`, `phase`, `transport` and `next_action`

### Requirement: The terminal command rename does what the tool does

`che-vpn rename <id> [name]` SHALL use the action of `vpn_rename` with the same rules; without the name argument it SHALL clear the name. It SHALL print the reply of the action on standard output and end with the exit status of the Example; with a wrong number of arguments it SHALL print nothing on standard output, write the message of `invalidArguments` to standard error and end with the exit status 1. The help text of `che-vpn` SHALL have a line for `rename`.

#### Scenario: The rename command is run on a temporary profile

- **WHEN** the commands of the Example are run in order
- **THEN** each prints what the Example says and ends with the exit status of the Example

##### Example: terminal output of rename

| Command | Standard output | Exit status |
| ------- | --------------- | ----------- |
| `rename ID 臺大` | a reply with the code `renamed` | 0 |
| `list` | a reply with the code `profiles` in which the status of ID has `name` = `臺大` | 0 |
| `rename ID vpn.example.org` | a reply with the code `invalidName` | 1 |
| `rename ID` | a reply with the code `name_cleared` | 0 |
| `rename vpn_0000000000000000 臺大` | a reply with the code `notFound` | 1 |
| `rename ID 臺大 extra` | nothing; standard error is not empty | 1 |

### Requirement: The add dialog takes an optional name

The add dialog SHALL have a second field for the name of the connection. The field is optional: with an empty name the connection is added without a name. A name that the rules of the capability stored-state refuse SHALL NOT be stored and the address SHALL NOT be stored either; the dialog SHALL ask again and state the rules of a name. An address that is already configured SHALL be reported as existing and the name of that connection SHALL NOT be changed, whatever was typed in the name field. The dialog SHALL say that the name is shown to the AI and must not hold an address, an account name or a password. The terminal command `add` SHALL NOT take a name.

No executable check: the second field of the window, its label and the text of the dialog need a window of the login program and are reviewed by reading Sources/CheVPNLogin/AddEntry.swift. The decision the dialog makes for an address and a name is covered by the Example below.

#### Scenario: The person submits an address and a name in the dialog

- **WHEN** the address and the name of the dialog are submitted
- **THEN** the result and the stored name are the ones of the Example

##### Example: address and name submitted in the dialog

| Submitted address | Submitted name | Settings before | Result | Stored afterwards |
| ----------------- | -------------- | --------------- | ------ | ----------------- |
| `https://vpn.example.org/portal` | `臺大` | no connection | added | that address, named `臺大` |
| `https://vpn.example.org/portal` | empty | no connection | added | that address, no name |
| `https://vpn.example.org/portal` | two spaces | no connection | added | that address, no name |
| `https://vpn.example.org/portal` | `vpn.example.org` | no connection | name not accepted | nothing stored |
| `https://other.example.org/` | `臺大` | another connection is named `臺大` | name not accepted | nothing stored |
| `http://vpn.example.org/portal` | `臺大` | no connection | address not accepted | nothing stored |
| `https://vpn.example.org/portal` | `Lab` | that address is configured, named `臺大` | existing, the same identifier | still named `臺大` |
| `https://vpn.example.org/portal` | `Lab` | that address is configured, no name | existing, the same identifier | still no name |

### Requirement: The server tells a client what a name is for

The guidance the server gives a client SHALL say that a connection can have a name the person chose, that the client sets one with `vpn_rename` only when the person says what to call a connection, and that a name must not hold an address, an account name or a password.

#### Scenario: A client reads the guidance about names

- **WHEN** a client reads the instructions of the server
- **THEN** they contain the three statements of the Example

##### Example: guidance about names

| The instructions say | Checked by |
| -------------------- | ---------- |
| a connection can have a name | the text contains `vpn_rename` |
| a name is set only on the person's word | the text contains `本人` in the sentence that names `vpn_rename` |
| what a name must not hold | the text names 網址, 帳號 and 密碼 in that sentence |
