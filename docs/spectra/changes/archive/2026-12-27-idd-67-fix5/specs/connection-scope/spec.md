## MODIFIED Requirements

### Requirement: A stored scope that cannot be read is never taken for global

The scope SHALL be stored under the key `scope` of its connection as a list of texts, and the key SHALL be absent for a global connection. A state file without the key SHALL be read as before. A stored value under that key that is not a list the rules accept SHALL be reported as `unreadable`, SHALL leave the file and every connection readable as long as the file is JSON that the JSON reader of the system accepts (it refuses a file whose values are nested hundreds of levels deep, under any key), and SHALL be kept as it is when the file is written for another reason, unless the file would then be larger than what is read. Setting a scope or `global` SHALL replace it. An entry that a stored list holds more than once SHALL be shown once.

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

### Requirement: The terminal command scope shows and changes the scope

`che-vpn scope ID` SHALL print `global`, or the stored entries of the scope one per line, whether the gateway gives them or not. For a scope that cannot be read it SHALL print nothing on standard output, say on standard error how to set the scope again, and end with the exit status 1. `che-vpn scope ID global` SHALL make the connection global, and `che-vpn scope ID ADDRESS...` SHALL set the entries. After a change the command SHALL print the scope it has set in the same form, also when another command changes it a moment later. A refused text SHALL be answered on standard error with the rules, without repeating the text.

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

### Requirement: The sign-in program uses only a tunnel program that takes its settings

The tunnel program SHALL answer `--check` with `che-vpn/` and the number of the form of the settings it takes, which is 5 since the settings say whether a connection is limited. Before the person signs in, the sign-in program SHALL ask for that answer, and with any other one, or none within 10 seconds, or a program that has not ended by then, the connection SHALL fail with `helperUnavailable`.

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

A state file of more than 262144 bytes is not read. No write SHALL be refused for the size of the file, because a connection is ended through a write as well. A write whose file would be larger than what is read SHALL leave out what this version cannot read, and nothing else: a scope that cannot be read becomes `null`, which is still `unreadable` and never global; the repeated entries of a scope, and a name that is not shown, are left out, and the entries that stay are not rewritten; a failure code this version does not know becomes `unrecognized`; a stored reason for the end of a session that is not one of those shown is left out. Everything else has a largest length, and 64 connections of the largest settings SHALL fit.

#### Scenario: A write would make the file too large

- **WHEN** a state file is full to the last 100 bytes with the stored scope of the Example, and a scope of 32 addresses and a name are set for another connection
- **THEN** both are stored, the file is not larger than what is read, and the first scope is reported as the Example says

##### Example: what a full file holds

| Stored scope | After the write |
| ------------ | --------------- |
| a text of slashes | `unreadable` |
| a list of numbers `1e15` | `unreadable` |
| a list that repeats `192.0.2.10/32` and ends with `192.0.2.10` | `192.0.2.10/32`, once in the file |

#### Scenario: A connection is ended while the file is full

- **WHEN** the state file has 262144 bytes before a session starts and again before its end is requested, and the steps of the Example follow
- **THEN** each step is written

##### Example: a session in a full file

| Step | State afterwards |
| ---- | ---------------- |
| the connection is requested, and the tunnel is up | `connected` |
| a disconnect is requested | `disconnecting` |
| the tunnel has ended | `disconnected` |

