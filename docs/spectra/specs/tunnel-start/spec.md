# tunnel-start Specification

## Purpose

Tunnel start covers how the sign-in program gets hold of the tunnel program, which the person allows to run with administrator rights, and what is reported when that does not succeed.

## Requirements

### Requirement: The tunnel program is accepted while the authorization is still running

After the sign-in program has started the program that asks the person for the authorization, it SHALL accept the tunnel program as soon as the tunnel program connects, and SHALL NOT wait for the program that asks to end. It SHALL accept only a program that runs as the expected user and is the installed tunnel program, and SHALL go on waiting after it refused any other. It SHALL NOT end the program that asks.

When the program that asks fails and no tunnel program was accepted, the failure SHALL be `notAuthorized`. When it succeeds and no tunnel program was accepted, the sign-in program SHALL wait 15 seconds more, counted from the moment it saw that success, and the failure SHALL then be `timeout`.

#### Scenario: The person answers the authorization dialog

- **WHEN** the sign-in program waits for the tunnel program
- **THEN** the wait ends as the Example says

##### Example: how the wait for the tunnel program ends

| The program that asks | The tunnel program | Result |
| --------------------- | ------------------ | ------ |
| is still running | connects, and leaves if it is not accepted before the program that asks ends | accepted |
| has ended with success | connects after that, within the wait | accepted |
| has ended with success | never connects | `timeout` |
| has ended with success | connected and left before it could be accepted | `timeout` |
| has ended with success | another program connects in its place | `timeout` |
| has ended with a failure | never connects | `notAuthorized` |

#### Scenario: The failure is shown

- **WHEN** a connection failed with `timeout` after the person allowed the network change
- **THEN** the next action is `retry`, and the message does not tell the person to check the installation

##### Example: what a late tunnel program is reported as

| Failure | Next action | The message mentions the installation |
| ------- | ----------- | ------------------------------------- |
| `timeout` | `retry` | no |

---
### Requirement: A sign-in that took long is not lost

The session that waits for the sign-in is opened before the sign-in window. When its transport turns out to be lost after the person has signed in, and the gateway has not answered the sign-in on it, Che VPN SHALL open one more session with the same gateway and hand the same sign-in to it. When that one fails as well, the connection SHALL fail with its failure. After the gateway has answered the sign-in, or with any other error, no other session SHALL be opened.

#### Scenario: The gateway closed the session that waited for the sign-in

- **WHEN** the person has signed in, and the sign-in is handed to the session that waited
- **THEN** another session is opened, and the connection goes on or fails, as the Example says

##### Example: what happens to the sign-in

| The session that waited | The next session | Sessions opened again | Then |
| ----------------------- | ---------------- | --------------------- | ---- |
| has lost its transport | takes the sign-in | 1 | goes on: the network settings are asked for on the next session |
| has answered the sign-in, and loses its transport then | none | 0 | fails with `transportError` |
| has lost its transport | gets the sign-in, and is ended with the error type 8 | 1 | fails with `sessionTimedOut` |
| does not answer any more | gets the sign-in, and is ended with the error type 8 | 1 | fails with `sessionTimedOut` |
| has lost its transport | loses it as well | 1 | fails with `transportError` |
| has lost its transport | cannot be opened, because of its certificate | 1 | fails with `certificateInvalid` |
| is ended with the error type 8 | none | 0 | fails with `sessionTimedOut` |
| refuses the sign-in | none | 0 | fails with `gatewayDenied` |

---
### Requirement: A sign-in that the person cancels is said to be cancelled

Until the person has signed in, cancelling with the button or the menu, or closing the window, SHALL ask once whether to cancel, with going on as the default answer. Going on SHALL change nothing. When the sign-in is finished or has ended while the question is there, the question SHALL go away as if the answer were to go on, and before the person is told that the sign-in has failed. When the person cancels, quits the sign-in program, or declines the question about remembering the sign-in, the connection SHALL fail with `loginCancelled`, whose next action is `retry`, and no failure dialog SHALL be shown. A disconnect that a client or the terminal asks for is not a cancelled sign-in, and neither is the end of the program because the person logs out, restarts or shuts down the computer: the connection is then disconnected, without a failure and without a question.

#### Scenario: The sign-in is finished while the question is there

- **WHEN** the person has asked to cancel, and the sign-in is finished before the person answers
- **THEN** the question goes away, and the connection is made

#### Scenario: The person ends the sign-in

- **WHEN** the person does what the Example says before the sign-in is finished
- **THEN** the question is shown and the connection ends as the Example says

##### Example: what the person does

| The person | Question | Answer | Connection |
| ---------- | -------- | ------ | ---------- |
| cancels, with the button or the menu | 要取消這次登入嗎？ | go on | goes on |
| cancels, with the button or the menu | 要取消這次登入嗎？ | cancel | failed, `loginCancelled` |
| closes the window | 要取消這次登入嗎？ | go on | goes on |
| closes the window | 要取消這次登入嗎？ | cancel | failed, `loginCancelled` |
| quits the program | none | | failed, `loginCancelled` |
| cancels at the question about remembering the sign-in | none | | failed, `loginCancelled` |

---
### Requirement: The log of the system tells why no tunnel program was accepted

The tunnel program, when it is started for a connection, and the sign-in program that waits for it SHALL write each step of the Examples to the log of the system, with the subsystem `org.psychquant.che-vpn`. From these records a tunnel program that did not start, one that ended by itself and one that connected but was not accepted SHALL be told apart. The failure stays `timeout` for all three, because what the person does is the same.

A record SHALL be one of a fixed list of sentences. It SHALL NOT hold an address, an account, a path, a number or anything the server gave.

The system adds the path of the program and the number of the user to each entry; the documents SHALL say so.

No executable check: that the record of a program that runs as root is kept. It needs the authorization of the person; the same function writes it, and the records of the test program are read back.

#### Scenario: A record is written

- **WHEN** one of the programs writes a record
- **THEN** the log of the system holds that sentence under the subsystem, at a level that is kept on the disk

#### Scenario: The tunnel program did not arrive

- **WHEN** the sign-in program waits for the tunnel program after the authorization
- **THEN** both write what the Examples say

##### Example: what the tunnel program writes

| The tunnel program | Records after that it started |
| ------------------ | ----------------------------- |
| has other arguments, or does not run as root | it was not started in the way the authorization starts it |
| cannot turn off core files | that |
| does not reach the sign-in program | that |
| connects | that it connected, and that it ended when it does |

##### Example: what the sign-in program writes

| What arrives | Records |
| ------------ | ------- |
| nothing, until the time is over | no tunnel program arrived in time |
| the tunnel program, which left before it was accepted | a program was not accepted or had left; no tunnel program arrived in time |
| another program | a program was not accepted or had left; no tunnel program arrived in time |
| another program, and then the tunnel program | a program was not accepted or had left; the tunnel program was accepted |
| nothing, because the person did not allow it | none |
