## REMOVED Requirements

### Requirement: The MCP server lists sixteen tools with a closed set of arguments

**Reason**: the server lists eighteen tools.
**Migration**: replaced by the requirement about eighteen tools.

## ADDED Requirements

### Requirement: The MCP server lists eighteen tools with a closed set of arguments

The MCP server SHALL list exactly the eighteen tools of the Example. Every tool SHALL refuse arguments that are not in its row (`additionalProperties` is false), and a call with any other argument, with a `profile_id` that does not have the form `vpn_` followed by sixteen hexadecimal digits, or with a `borrow_id` that does not have the form `bor_` followed by sixteen hexadecimal digits, SHALL be answered with the error code `invalidArguments`. No tool SHALL have an argument for an address, an account name, a password, a verification code or a program path.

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

### Requirement: Borrowing a connection records who still needs it

`vpn_borrow` SHALL record one borrow of the connection `profile_id` and answer with its `borrow_id` when the connection is up, being set up or waiting for the person to sign in. When the connection is down it SHALL start it as `vpn_connect` does and mark this session as opened to be borrowed. It SHALL answer without waiting for the sign-in. Where `vpn_connect` would not leave a session in use, no borrow SHALL be recorded and the reply SHALL have no `borrow_id`. A session SHALL hold at most 64 borrows. A session is in use while it is being set up, waits for the sign-in, is connected or is reconnecting.

#### Scenario: A client borrows a connection

- **WHEN** `vpn_borrow` is called
- **THEN** the reply and the record are those of the Example

##### Example: borrowing in each state

| State before | Reply code | `borrow_id` | Borrows after | Opened to be borrowed |
| ------------ | ---------- | ----------- | ------------- | --------------------- |
| disconnected | `borrow_pending` | yes | 1 | yes |
| connected by the person | `borrowed` | yes | 1 | no |
| waiting for the sign-in the person started | `borrow_pending` | yes | 1 | no |
| reconnecting, opened by the person | `borrow_pending` | yes | 1 | no |
| disconnecting | `in_progress` | no | 0 | no |
| failed | `retry_required` | no | 0 | no |
| another connection is up | `busy` | no | 0 | no |
| the sign-in window cannot be opened | `failed` | no | none is shown | not shown |
| connected with 64 borrows | `borrow_limit` | no | 64 | no |

### Requirement: A borrow belongs to its caller and to one session

A borrow whose identifier the caller did not get SHALL NOT stay recorded, and a borrow that is recorded for a window that was opened SHALL be reported even when the settings cannot be read for the reply. When the call that started a session is cancelled, only what is its own SHALL end: the start SHALL go on when another borrow is recorded, or when the call was a borrow and the person asked for the connection. A `vpn_wait` with a `borrow_id` SHALL look at the session that holds this borrow only, and SHALL be answered with the error `borrow_gone` when there is none, and also when it waits for `connected` and that session has ended.

#### Scenario: The call that started a session is cancelled

- **WHEN** the call is cancelled during the version check, after the step of a row
- **THEN** the start goes on or ends as the Example says

##### Example: a cancelled borrow

| Cancelled call | Meanwhile | Sign-in window | Borrows left |
| -------------- | --------- | -------------- | ------------ |
| `vpn_borrow` | nothing | not opened | 0 |
| `vpn_borrow` | `vpn_borrow` by another client | opened | 1 |
| `vpn_borrow` | `vpn_connect` | opened | 0 |
| `vpn_connect` | nothing | not opened | 0 |
| `vpn_connect` | `vpn_borrow` | opened | 1 |

#### Scenario: Another session takes the place of the borrowed one

- **WHEN** the borrowed session ended and another borrow opened the connection again
- **THEN** a wait with a borrow answers as the Example says

##### Example: waiting with a borrow

| Borrow | Reply code |
| ------ | ---------- |
| of the session that is connected | `target_reached` |
| of the session that ended | `borrow_gone` |

### Requirement: Returning disconnects only what was opened to be borrowed

`vpn_return` SHALL end the borrow `borrow_id`. It SHALL disconnect only when no other borrow of the session is left, the session is in use, and the session is marked as opened to be borrowed. In every other case it SHALL leave the connection as it is. `vpn_connect` and `vpn_reconnect` for a connection whose session is in use SHALL take that mark away and keep the borrows. A `borrow_id` that no session holds SHALL be answered with `borrow_gone`, which is not an error, and no file SHALL be written.

#### Scenario: A borrow is returned

- **WHEN** `vpn_return` is called after the steps of a row
- **THEN** the reply and the state of the connection are those of the Example

##### Example: returning a borrow

| Steps before the return | Reply code | Connection after |
| ----------------------- | ---------- | ---------------- |
| borrow opened it, connected | `returned_disconnecting` | disconnecting |
| borrow opened it, the person has not signed in | `returned_disconnecting` | disconnecting |
| two borrows, the first one is returned | `returned` | connected |
| two borrows, both are returned | `returned_disconnecting` | disconnecting |
| the person connected, then borrow | `returned` | connected |
| borrow opened it, then `vpn_connect` | `returned` | connected |
| borrow opened it, then `vpn_reconnect` | `returned` | connected |
| borrow opened it, it ended, the person connected again | `borrow_gone` | connected |
| borrow opened it, an older version wrote the state file | `borrow_gone` | connected |
| borrow opened it, an older version wrote the state file, then a second borrow is returned | `returned` | connected |
| borrow opened it, the session ended | `returned` | disconnected |
| borrow opened it, already returned once and the person connected again | `borrow_gone` | connected |

### Requirement: A status shows the borrows of a session in use

The status of a connection whose session is in use and has borrows SHALL have the key `borrows`, their number, and the key `closes_on_return`, whether the return of the last one disconnects it. In every other case the status SHALL have neither key. No status SHALL carry a borrow identifier.

#### Scenario: A connection is listed

- **WHEN** `vpn_status` is called
- **THEN** the keys are those of the Example

##### Example: borrows in a status

| Session | `borrows` | `closes_on_return` |
| ------- | --------- | ------------------ |
| connected by the person, no borrow | absent | absent |
| connected by the person, one borrow | 1 | false |
| opened by a borrow, two borrows | 2 | true |
| opened by a borrow, disconnected | absent | absent |

### Requirement: The terminal commands borrow and return do what the tools do

`che-vpn borrow <id>` and `che-vpn return <borrow id>` SHALL print the reply of the tool and SHALL end with status 1 when the reply is an error, otherwise with status 0. A missing or extra argument SHALL be refused.

#### Scenario: The commands are used in a terminal

- **WHEN** a command of the Example is run
- **THEN** its exit status and its reply are those of the Example

##### Example: terminal use of borrow and return

| Command | Exit status | Reply code |
| ------- | ----------- | ---------- |
| `che-vpn borrow` | 1 | none |
| `che-vpn borrow vpn_0000000000000000` | 1 | `notFound` |
| `che-vpn return` | 1 | none |
| `che-vpn return bor_0000000000000000` | 0 | `borrow_gone` |
| `che-vpn return vpn_0000000000000000` | 1 | `invalidArguments` |

### Requirement: The server tells a client how to borrow

The guidance the MCP server sends when a client connects SHALL say what the Example lists.

#### Scenario: A client connects and reads about borrowing

- **WHEN** the guidance of the server is read
- **THEN** it contains what the Example lists

##### Example: guidance about borrowing

| The guidance contains |
| --------------------- |
| the names `vpn_borrow` and `vpn_return` |
| that a borrow is returned after success and after failure |
| that a client returns only its own borrows |
