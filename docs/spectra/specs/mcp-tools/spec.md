# mcp-tools Specification

## Purpose

The tools the che-vpn MCP server offers to an AI client: their names, the arguments each accepts, the hints each carries, and the replies of the tools that manage connections.

## Requirements

### Requirement: The MCP server lists fifteen tools with a closed set of arguments

The MCP server SHALL list exactly the fifteen tools of the Example. Every tool SHALL refuse arguments that are not in its row (`additionalProperties` is false), and a call with any other argument, or with a `profile_id` that does not have the form `vpn_` followed by sixteen hexadecimal digits, SHALL be answered with the error code `invalidArguments`. No tool SHALL have an argument for an address, an account name, a password, a verification code or a program path.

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

---
### Requirement: The six management tools state what they change

The six tools added for managing connections SHALL carry the hints of the Example. `vpn_remove` and `vpn_forget` SHALL be marked destructive; `vpn_preference` SHALL be marked read-only; none of the six SHALL be marked as reaching outside this computer.

#### Scenario: A client reads the hints of a management tool

- **WHEN** a client reads the annotations of one of the six tools
- **THEN** they are the ones of the Example

##### Example: hints of the management tools

| Tool | Read-only | Destructive | Idempotent | Open world |
| ---- | --------- | ----------- | ---------- | ---------- |
| `vpn_add` | no | no | no | no |
| `vpn_remove` | no | yes | no | no |
| `vpn_forget` | no | yes | yes | no |
| `vpn_remember` | no | no | yes | no |
| `vpn_preference` | yes | no | yes | no |
| `vpn_protocol` | no | no | yes | no |

---
### Requirement: Adding a connection takes the address from the person on this computer

`vpn_add` SHALL start the login program in its add mode. The address SHALL be typed or pasted by the person into the dialog of that program; it SHALL NOT be an argument of the tool and SHALL NOT appear in the reply. `vpn_add` SHALL wait for the program for at most 45 seconds. When the program ends in that time, the reply SHALL have the code of the Example for the outcome the program reports, and for a new or already configured connection it SHALL carry the status of that connection. When the program is still running after 45 seconds, the reply SHALL have the code `add_pending`, the dialog SHALL stay open, and the reply SHALL say that the list of connections shows the result.

The 45 seconds are below the 60 seconds after which Codex gives up on a tool call by default (https://developers.openai.com/codex/config-reference, `mcp_servers.<id>.tool_timeout_sec`, read 2026-12-15), so a client is answered before it stops waiting.

The dialog SHALL accept the paste shortcut, SHALL say that a VPN entry is being added, SHALL accept an address only under the rules of the terminal command `add`, SHALL say why an address was not accepted and ask again, and SHALL close by itself 120 seconds after it opened. Only one add dialog SHALL be open at a time: the program holds the lock file `add.lock` in the settings directory while its dialog is open, and a second program that cannot take the lock SHALL end at once and report that another dialog is open.

An outcome SHALL be read from the exit status only when the program ended by itself; a program ended by a signal SHALL be reported as `unavailable`.

The program started for `vpn_add` SHALL use the settings directory of the process that started it. A reply `unavailable` SHALL NOT claim that the settings are unchanged, because the outcome of the program is then unknown.

No executable check: that the open dialog closes when its time is over, the text of the dialog, the question it asks again, its place in front of other windows and that it keeps the lock for as long as it is open need a window of the login program and are reviewed by reading Sources/CheVPNLogin/AddEntry.swift. The lock itself, the length of both waits and the paste shortcut of the menu are covered by the Examples below. The decision the dialog makes and the outcomes it reports are covered by the Examples below.

#### Scenario: The add program reports an outcome

- **WHEN** `vpn_add` is called and the login program reports an outcome
- **THEN** the reply has the code, the error flag and the connections of the Example, its text contains no address, the text of `add_pending` and `unavailable` names `vpn_list`, and the text of `unavailable` does not say that the settings are unchanged

##### Example: replies of vpn_add

| Outcome of the login program | Reply code | Error | Connections in the reply |
| ---------------------------- | ---------- | ----- | ------------------------ |
| added, identifier of the new connection | `added` | no | that connection |
| the address was already configured, its identifier | `already_configured` | no | that connection |
| the person cancelled | `add_cancelled` | no | none |
| the dialog timed out | `add_timeout` | yes | none |
| still open after the wait | `add_pending` | no | none |
| sixty-four connections are already configured | `add_limit` | yes | none |
| another add dialog is open | `busy` | yes | none |
| the program could not be run | `unavailable` | yes | none |
| added, but the identifier is not a configured connection | `unavailable` | yes | none |

#### Scenario: The person submits an address in the dialog

- **WHEN** the text of the dialog is submitted
- **THEN** the result is the one of the Example, and only an accepted address is stored

##### Example: address submitted in the dialog

| Submitted text | Settings before | Result |
| -------------- | --------------- | ------ |
| `https://vpn.example.org/portal` | no connection | added |
| `https://vpn.example.org/portal` | the settings directory does not exist yet | added |
| `https://vpn.example.org/portal` | that address is configured | existing, the same identifier |
| two spaces, `https://vpn.example.org/portal`, a line break | that address is configured | existing, the same identifier |
| `https://vpn.example.org/portal` | sixty-four other connections | limit reached, nothing stored |
| `http://vpn.example.org/portal` | no connection | not accepted, nothing stored |
| `https://user:secret@vpn.example.org/` | no connection | not accepted, nothing stored |
| `https://vpn.example.org/portal?next=1` | no connection | not accepted, nothing stored |
| empty | no connection | not accepted, nothing stored |

#### Scenario: The add program ends, or does not end in time

- **WHEN** the program started for `vpn_add` ends in one of the ways of the Example
- **THEN** the outcome is the one of the Example

##### Example: exit status of the add program

| How the program ends | Standard output | Outcome |
| -------------------- | --------------- | ------- |
| exit status 0 | an identifier | added, that identifier |
| exit status 3 | an identifier | already configured, that identifier |
| exit status 2 | nothing | cancelled |
| exit status 4 | nothing | timed out |
| exit status 5 | nothing | limit reached |
| exit status 6 | nothing | another dialog is open |
| exit status 1 | nothing | unavailable |
| exit status 0 | text that is not an identifier | unavailable |
| exit status 0, while a child of the program still holds the output open | an identifier | added, that identifier, without waiting for the child |
| ended by signal 2 | nothing | unavailable |
| ended by signal 4 | nothing | unavailable |
| still running when the wait is over | nothing | pending, and the program is left running |
| the file is not there | — | unavailable |

#### Scenario: vpn_add runs end to end with a stand-in program

- **WHEN** `vpn_add` is called on a server whose login program is a stand-in that stores a fixed address in the temporary settings and exits with status 0
- **THEN** the reply has the code `added`, and `vpn_list` has one more connection

##### Example: vpn_add over stdio

| Call | Reply code | Connections listed afterwards |
| ---- | ---------- | ----------------------------- |
| `vpn_add` | `added` | one more than before, the new identifier among them |
| `vpn_add` again, the stand-in exits with 3 | `already_configured` | unchanged |

#### Scenario: A second add program starts while a dialog is open

- **WHEN** a program asks for the lock of the add dialog
- **THEN** it gets the lock only when no other program holds it

##### Example: one add dialog at a time

| Step | Action | Result |
| ---- | ------ | ------ |
| 1 | the first program asks for `add.lock` | it holds the lock |
| 2 | a second program asks | no lock |
| 3 | another tool changes the settings while the lock is held | the change is stored |
| 4 | the first program lets go, and a program asks again | it holds the lock |

#### Scenario: The limits of adding are fixed

- **WHEN** the installed values are read
- **THEN** they are the ones of the Example

##### Example: fixed limits of adding

| Value | Setting |
| ----- | ------- |
| longest wait of `vpn_add` for the program | 45 seconds |
| time after which the dialog closes | 120 seconds |
| shortcut of "paste" in the menu of the login program | Command-V |

---
### Requirement: The sign-in preference tools do what the terminal commands do

`vpn_preference` SHALL report the preference of a connection as `ask`, `remember` or `private` in the field `preference` of the reply and SHALL change nothing. `vpn_remember` SHALL switch the preference to `remember`. `vpn_forget` SHALL, when the connection remembers its sign-in, clear the website data of that connection through the login program and then switch the preference to `private`; when it does not, it SHALL only switch the preference to `private`. `vpn_remove` SHALL do what `vpn_forget` does when the connection remembers its sign-in, and then remove the connection. A connection that is neither disconnected nor failed SHALL be reported as `busy` by `vpn_remember`, `vpn_forget` and `vpn_remove`, and nothing SHALL change. An identifier that is not configured SHALL be reported as `notFound`. From the check that the connection is not in use until the preference is written or the connection is removed, `vpn_forget` and `vpn_remove` SHALL keep every connection from starting and from being checked: a request to connect or to check any connection in that time SHALL be reported as `busy`. Whether website data has to be cleared SHALL be decided from the preference read inside that time. The change of the settings SHALL be a single write, so that a preference changed by another program in that time cannot stop it half-way. They SHALL themselves be reported as `busy` while a version check or another such change is running. A change that was written SHALL be reported as done even when the status of the connection can no longer be read for the reply. When clearing the website data fails, the action SHALL stop with `unavailable` and the preference and the connection SHALL stay as they were.

#### Scenario: The preference of a connection is read and changed

- **WHEN** the tools are called one after the other on one connection
- **THEN** each reply and the state afterwards are the ones of the Example

##### Example: sign-in preference step by step

| Step | Call | Reply code | `preference` afterwards | Website data cleared |
| ---- | ---- | ---------- | ----------------------- | -------------------- |
| 1 | `vpn_preference` on a new connection | `preference` | `ask` | no |
| 2 | `vpn_remember` | `remember_enabled` | `remember` | no |
| 3 | `vpn_preference` | `preference` | `remember` | no |
| 4 | `vpn_forget` | `forgotten` | `private` | yes, for this connection |
| 5 | `vpn_forget` again | `forgotten` | `private` | no |
| 6 | `vpn_remove` | `removed` | the connection is gone | no |

#### Scenario: A management tool cannot do its work

- **WHEN** a tool is called on a connection that is in use, is unknown, or whose website data cannot be cleared
- **THEN** the reply is the error of the Example and the settings are unchanged

##### Example: refused management calls

| State | Call | Reply code | Afterwards |
| ----- | ---- | ---------- | ---------- |
| the connection is connecting | `vpn_remember` | `busy` | preference unchanged |
| the connection is connecting and remembers its sign-in | `vpn_forget` | `busy` | preference `remember`, data not cleared |
| the connection is connecting | `vpn_remove` | `busy` | the connection is still listed |
| the connection is connecting | `vpn_protocol` with `mode` = `pulse` | `busy` | protocol unchanged |
| no such identifier | `vpn_remove` | `notFound` | nothing changed |
| no such identifier | `vpn_preference` | `notFound` | nothing changed |
| the connection remembers its sign-in and clearing fails | `vpn_remove` | `unavailable` | the connection is still listed, preference `remember` |
| the connection remembers its sign-in | `vpn_remove` | `removed` | data cleared, the connection is gone |

#### Scenario: Another program asks to connect while website data is being cleared

- **WHEN** a request to connect arrives after the busy check of `vpn_forget` or `vpn_remove` and before the settings are written
- **THEN** the request is refused and the change is completed

##### Example: a connection starts while website data is being cleared

| Call | Request to connect this connection during the clearing | Request to connect another one | Reply code | Afterwards |
| ---- | ------------------------------------------------------ | ------------------------------ | ---------- | ---------- |
| `vpn_forget` | `busy` | `busy` | `forgotten` | preference `private`; a new request to connect starts |
| `vpn_remove` | `busy` | `busy` | `removed` | the connection is gone; a request to connect the other one starts |

#### Scenario: A version check is running

- **WHEN** `vpn_forget` or `vpn_remove` is called while a version check runs
- **THEN** the call is refused, nothing is changed, and the same call works after the check

##### Example: a management tool during a version check

| Call | Preference | Reply code during the check | Afterwards |
| ---- | ---------- | --------------------------- | ---------- |
| `vpn_forget` | `remember` | `busy` | website data not cleared, preference `remember`; the same call after the check succeeds and clears |
| `vpn_remove` | `remember` | `busy` | website data not cleared, preference `remember`; the same call after the check succeeds and clears |
| `vpn_forget` | `ask` | `busy` | preference `ask`; the same call after the check succeeds and clears nothing |
| `vpn_remove` | `ask` | `busy` | preference `ask`; the same call after the check succeeds and clears nothing |

#### Scenario: Another program switches remembering on while website data is being cleared

- **WHEN** the preference is set to `remember` by another program after the clearing has begun and before the settings are written
- **THEN** the change is completed as requested

##### Example: remembering is switched on while website data is being cleared

| Call | Reply code | Afterwards |
| ---- | ---------- | ---------- |
| `vpn_forget` | `forgotten` | preference `private` |
| `vpn_remove` | `removed` | the connection is gone |

---
### Requirement: The protocol tool reads or chooses the tunnel protocol

`vpn_protocol` without `mode` SHALL report the protocol of the connection as `auto` or `pulse` in the field `protocol` of the reply, with the code `protocol`, and SHALL change nothing. With `mode` it SHALL choose that protocol, with the code `protocol_set` and the chosen value in the field `protocol`.

#### Scenario: The protocol of a connection is read and chosen

- **WHEN** `vpn_protocol` is called with and without `mode`
- **THEN** the reply is the one of the Example

##### Example: protocol step by step

| Step | Call | Reply code | `protocol` in the reply |
| ---- | ---- | ---------- | ----------------------- |
| 1 | no `mode`, new connection | `protocol` | `auto` |
| 2 | `mode` = `pulse` | `protocol_set` | `pulse` |
| 3 | no `mode` | `protocol` | `pulse` |
| 4 | `mode` = `auto` | `protocol_set` | `auto` |

---
### Requirement: The terminal commands keep their output

The terminal commands `preference`, `remember`, `forget`, `remove` and `protocol` SHALL use the same actions as the tools and SHALL print what they printed before this change. The terminal command `add` SHALL still read the address from standard input and print the identifier.

#### Scenario: The terminal commands are run on a temporary profile

- **WHEN** the commands of the Example are run in order
- **THEN** each prints the line of the Example and ends with the exit status of the Example

##### Example: terminal output of the management commands

| Command | Standard output | Exit status |
| ------- | --------------- | ----------- |
| `add` with the address on standard input | the identifier | 0 |
| `preference ID` | `ask` | 0 |
| `remember ID` | 這組連線已啟用記住登入，實際期限依登入網站規定。 | 0 |
| `preference ID` | `remember` | 0 |
| `forget ID` | 這組連線已停用記住登入。 | 0 |
| `protocol ID` | `auto` | 0 |
| `protocol ID pulse` | `pulse` | 0 |
| `remove ID` | 已移除連線設定。 | 0 |
| `preference ID` after the removal | nothing | 1 |

---
### Requirement: An empty list says how to add a connection

`vpn_list` without any configured connection SHALL be answered with the code `profiles`, no connections and no error, and its message SHALL name both the tool `vpn_add` and the terminal command `che-vpn add`. The terminal command `list` prints the same reply.

#### Scenario: The list is read before a connection is configured

- **WHEN** `vpn_list` is called on empty settings
- **THEN** the reply is the one of the Example

##### Example: list without connections

| Connections | Reply code | Error | The message names |
| ----------- | ---------- | ----- | ----------------- |
| none | `profiles` | no | `vpn_add` and `che-vpn add` |

---
### Requirement: The server tells a client what only the person decides

The guidance the MCP server sends when a client connects SHALL name `vpn_add`, `vpn_remove`, `vpn_forget`, `vpn_remember` and `vpn_protocol` as tools for an explicit request of the person, and SHALL tell the client neither to ask for the address of a VPN entry nor to fill it in.

#### Scenario: A client connects

- **WHEN** the guidance of the server is read
- **THEN** it contains what the Example lists

##### Example: guidance for a client

| The guidance contains |
| --------------------- |
| the names `vpn_add`, `vpn_remove`, `vpn_forget`, `vpn_remember`, `vpn_protocol` |
| that these changes need the explicit request of the person |
| that the address must not be asked for or filled in |
