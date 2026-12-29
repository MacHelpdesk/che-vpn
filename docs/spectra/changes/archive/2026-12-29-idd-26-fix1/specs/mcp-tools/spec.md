## MODIFIED Requirements

### Requirement: A request that comes too early is answered

A client that follows the protocol waits for the reply to `initialize` before it sends another request. When it does not wait, the server SHALL still answer each request that it receives while its input is open: with the result, or with the error `-32600` when the handshake is not done. A request SHALL NOT stay without an answer, unless the client cancels it. Which of the two answers comes is not promised.

#### Scenario: Requests are sent without waiting for initialize

- **WHEN** a client sends the messages of the Example in one piece, without waiting between them
- **THEN** every request in it is answered, and the answer to `initialize`, when it is sent, is a result

##### Example: requests that come early

| Messages, in the order they are sent | Requests that are answered |
| ------------------------------------ | -------------------------- |
| `initialize`, `notifications/initialized`, `tools/list` | both |
| `initialize`, `tools/list` | both |
| `tools/list`, `initialize` | both |
| `tools/list` | `tools/list` |

### Requirement: A wait says which seconds it takes

`vpn_wait` and the terminal command `wait` SHALL take a whole number of seconds from 1 to 45, and 15 when none is given. When the seconds are anything else, the reply SHALL be an error with the code `invalidArguments` whose message names `timeout_seconds`, states the range and the default, and says that a longer wait is another call. The message SHALL NOT repeat what was given. The terminal command SHALL give the same reply for an argument that is not a whole number. No state is read and nothing is changed.

Another argument that does not fit (an unknown argument, an identifier of the wrong form, a target that is not one of the two) SHALL keep the general message of `invalidArguments`. The arguments are looked at in this order: the identifier and unknown arguments, the seconds, the target. The first that does not fit decides the message; seconds and target given in the wrong order are therefore answered with the message about the seconds.

The terminal command `wait` SHALL print every such refusal as the reply on standard output and end with the exit status 1, whichever argument did not fit. Only a wrong number of arguments is answered with the general message on standard error.

The usage text of the program SHALL state the range and the default in the line of `wait`. The range and the default SHALL be written once in the program: the schema of the tool, the check, the message and the usage text use the same values.

#### Scenario: An argument of a wait does not fit

- **WHEN** a wait of the Example is asked for
- **THEN** the reply is an error with the code `invalidArguments` and the message of the Example, no settings are read and the wait does not begin

##### Example: arguments a wait refuses

| Identifier | Seconds | Target | Message |
| ---------- | ------- | ------ | ------- |
| of a connection | 0 | none | names `timeout_seconds`, 1, 45 and 15 |
| of a connection | -1 | none | the same |
| of a connection | 46 | none | the same |
| of a connection | 240 | `connected` | the same, and 240 is not in it |
| of a connection | 1.5 | none | the same |
| of a connection | the text `30` | none | the same |
| of a connection | 60 | `other` | the same |
| of a connection | 30 | `other` | the general message |
| `1` | 60 | none | the general message |

#### Scenario: The connection is in the target state already

- **WHEN** a wait for `disconnected` is asked for on a connection that is disconnected
- **THEN** the reply has the code `target_reached` and comes at once: the wait does not sleep

##### Example: seconds a wait takes

| Seconds |
| ------- |
| 1 |
| 45 |
| none |

#### Scenario: The target is not reached

- **WHEN** a wait for `connected` is asked for on a connection that stays disconnected
- **THEN** the reply has the code `timeout`, and it comes when the seconds of the Example are over

##### Example: how long a wait lasts

| Seconds asked for | Seconds until the reply |
| ----------------- | ----------------------- |
| 1 | 1 |
| 45 | 45 |
| none | 15 |

Between two looks at the connection the wait sleeps 350 milliseconds, so a reply comes up to that much later.

#### Scenario: The wait is asked for in the terminal

- **WHEN** the program is run with the arguments of the Example, where ID is a connection that is disconnected
- **THEN** its standard output, standard error and exit status are those of the Example

##### Example: a wait in the terminal

| Arguments | Standard output | Standard error | Exit status |
| --------- | --------------- | -------------- | ----------- |
| `wait ID 60` | the reply with the code `invalidArguments` and the message that names the range | empty | 1 |
| `wait ID 240 connected` | the same | empty | 1 |
| `wait ID abc` | the same; `abc` is nowhere in it | empty | 1 |
| `wait ID connected` | the same | empty | 1 |
| `wait ID connected 30` | the same | empty | 1 |
| `wait 1 abc` | the reply with the code `invalidArguments` and the general message | empty | 1 |
| `wait ID 1 disconnected` | the reply with the code `target_reached` | empty | 0 |
| `wait` | empty | the general message | 1 |

#### Scenario: The person reads the usage text

- **WHEN** the usage text is printed
- **THEN** the line of `wait` states the range and the default that the tool declares

##### Example: the line of wait in the usage text

- **GIVEN** the schema of `vpn_wait` declares a minimum of 1, a maximum of 45 and a default of 15
- **WHEN** `che-vpn --help` is run
- **THEN** the line of its standard output that begins with `che-vpn wait`, not counting the spaces before it, contains `1 到 45` and `預設 15`
