## ADDED Requirements

### Requirement: A wait says which seconds it takes

`vpn_wait` and the terminal command `wait` SHALL take a whole number of seconds from 1 to 45, and 15 when none is given. When the seconds are anything else, the reply SHALL be an error with the code `invalidArguments` whose message names `timeout_seconds`, states the range and the default, and says that a longer wait is another call. The message SHALL NOT repeat what was given. The terminal command SHALL give the same reply for an argument that is not a whole number, and SHALL end with the exit status 1. No state is read and nothing is changed.

Another argument that does not fit (an unknown argument, an identifier of the wrong form, a target that is not one of the two) SHALL keep the general message of `invalidArguments`. The arguments are looked at in this order: the identifier and unknown arguments, the seconds, the target. The first that does not fit decides the message; seconds and target given in the wrong order are therefore answered with the message about the seconds.

The usage text of the program SHALL state the range and the default in the line of `wait`. The range and the default SHALL be written once in the program: the schema of the tool, the check, the message and the usage text use the same values.

#### Scenario: The seconds of a wait are outside the range or not a whole number

- **WHEN** a wait of the Example is asked for
- **THEN** the reply has the code and the message of the Example and the wait does not begin

##### Example: seconds of a wait

| Asked by | Seconds | Target | Code | Message |
| -------- | ------- | ------ | ---- | ------- |
| the tool | 0 | none | `invalidArguments` | names `timeout_seconds`, 1, 45 and 15 |
| the tool | -1 | none | `invalidArguments` | the same |
| the tool | 46 | none | `invalidArguments` | the same |
| the tool | 240 | `connected` | `invalidArguments` | the same |
| the tool | 1.5 | none | `invalidArguments` | the same |
| the tool | the text `30` | none | `invalidArguments` | the same |
| the tool | 1 | `disconnected`, on a connection that is disconnected | `target_reached` | the wait ends at once |
| the tool | 45 | `disconnected`, on a connection that is disconnected | `target_reached` | the wait ends at once |
| the tool | none | `disconnected`, on a connection that is disconnected | `target_reached` | the wait ends at once |
| the tool | 30 | `other` | `invalidArguments` | the general message |
| the tool | 60 | `other` | `invalidArguments` | names `timeout_seconds`, 1, 45 and 15 |
| the tool, with the identifier `1` | 60 | none | `invalidArguments` | the general message |

##### Example: seconds of a wait in the terminal

| Arguments | Standard output | Exit status |
| --------- | --------------- | ----------- |
| `wait ID 60` | the reply with the code `invalidArguments` and the message that names the range | 1 |
| `wait ID 240 connected` | the same | 1 |
| `wait ID abc` | the same; `abc` is not in it | 1 |
| `wait ID connected` | the same | 1 |
| `wait ID connected 30` | the same | 1 |

#### Scenario: The person reads the usage text

- **WHEN** the usage text is printed
- **THEN** the line of `wait` states the range and the default that the tool declares

##### Example: the line of wait in the usage text

- **GIVEN** the schema of `vpn_wait` declares a minimum of 1, a maximum of 45 and a default of 15
- **WHEN** the usage text is read
- **THEN** its line that begins with `che-vpn wait` contains `1 到 45` and `預設 15`
