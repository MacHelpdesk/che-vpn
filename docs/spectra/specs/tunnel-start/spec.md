# tunnel-start Specification

## Purpose

Tunnel start covers how the sign-in program gets hold of the tunnel program, which the person allows to run with administrator rights, and what is reported when that does not succeed.

## Requirements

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

Until the person has signed in, cancelling with the button or the menu, or closing the window, SHALL ask once whether to cancel, with going on as the default answer. Going on SHALL change nothing. When the sign-in is finished or has ended while the question is there, the question SHALL go away as if the answer were to go on, and before the person is told that the sign-in has failed. When the person cancels, quits the sign-in program, or cancels at the question about remembering the sign-in, about allowing the connection or about allowing the background service, the connection SHALL fail with `loginCancelled`, whose next action is `retry`, and no failure dialog SHALL be shown. A disconnect that a client or the terminal asks for is not a cancelled sign-in, and neither is the end of the program because the person logs out, restarts or shuts down the computer: the connection is then disconnected, without a failure and without a question.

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
| cancels at the question about allowing the connection | none | | failed, `loginCancelled` |

---
### Requirement: The log of the system tells why no tunnel program was accepted

The tunnel program, as the background service, and the sign-in program that asks for it SHALL write each step of the Examples to the log of the system, with the subsystem `org.psychquant.che-vpn`. From these records a tunnel program that did not start, one that refused and one that took the connection SHALL be told apart. The failure stays `timeout` for all three, because what the person does is the same.

A record SHALL be one of a fixed list of sentences. It SHALL NOT hold an address, an account, a path, a number or anything the server gave.

The system adds the path of the program and the number of the user to each entry; the documents SHALL say so.

No executable check: that the record of a program that runs as root is kept. It needs the permission of the person; the same function writes it, and the records of the test program are read back.

#### Scenario: A record is written

- **WHEN** one of the programs writes a record
- **THEN** the log of the system holds that sentence under the subsystem, at a level that is kept on the disk

#### Scenario: The tunnel program did not arrive

- **WHEN** the sign-in program asks the service
- **THEN** each writes what the Examples say

##### Example: what the tunnel program writes

| The request | Records |
| ----------- | ------- |
| is not taken | it refused a request |
| is taken | that it took a connection, and that the connection ended when it does |

##### Example: what the sign-in program writes

| The service | Records |
| ----------- | ------- |
| takes the request | that |
| does not answer, or refuses | the tunnel program did not take the request |
| serves another connection | that |

---
### Requirement: The person allows the background service once

The tunnel program SHALL be a background service that the system runs with administrator rights. The person allows it once, in the settings of the system. After that no connection SHALL ask for the password of an administrator, also after an update. `osascript` SHALL NOT be used.

Before it registers or removes the service, the sign-in program SHALL ask it whether a connection is there, for about a second. It is one of another account, or one of this account that is still being cleaned up, and it could end: nothing SHALL be registered or removed then, and a connection SHALL fail with `timeout`.

Before each connection the sign-in program SHALL register the service, so that the system starts the one of this version. As long as the person has not allowed it, or has switched it off, the sign-in program SHALL say where to allow it, open those settings when the person asks for it, and go on by itself once it is allowed. This SHALL come before the gateway is contacted. When the person cancels there, the failure SHALL be `loginCancelled`.

When the service says that it serves another connection, the failure SHALL be `timeout` and the registration SHALL stay: that connection would end with it. When it does not take the request for another reason, the sign-in program SHALL remove the registration, register again and ask once more, and not a third time. The failure SHALL then be `timeout`, or `notAuthorized` when the service is not allowed any more.

A build that has no signature of a developer SHALL NOT connect: the failure SHALL be `helperUnavailable`, before anything is asked.

No executable check: that the system keeps the permission, runs only the registered program, and that a connection goes on when a new version is installed or another account asks for one. That needs the system and the person; it is tried by hand before a release.

#### Scenario: A connection needs the service

- **WHEN** a connection starts and the service is in one of the states of the Example
- **THEN** the sign-in program does what the Example says before the gateway is contacted

##### Example: what the state of the service leads to

| The service | Then |
| ----------- | ---- |
| is allowed | nothing is asked |
| is not allowed, and the person allows it while the question is there | the question goes away and the connection goes on |
| is not allowed, and the person asks for the settings | they are opened, and the question stays |
| is not allowed, and the person cancels | failed, `loginCancelled` |
| cannot be registered, or this build has no signature of a developer | failed, `helperUnavailable` |
| serves another connection | failed, `timeout`, and nothing is registered |

#### Scenario: The service is asked for a connection

- **WHEN** the sign-in program asks the service
- **THEN** it registers again and asks as often as the Example says

##### Example: how often the service is asked

| The service | Registered again | Asked | Outcome |
| ----------- | ---------------- | ----- | ------- |
| takes the request | no | once | goes on |
| does not at first, and does after that | once | twice | goes on |
| does not either time | once | twice | `timeout` |
| is not allowed any more | no | once | `notAuthorized` |
| is not allowed any more after it was registered again | once | once | `notAuthorized` |
| serves another connection | no | once | `timeout` |

#### Scenario: The person looks at the service or removes it

- **WHEN** the person runs `che-vpn service` or `che-vpn service off`
- **THEN** the first says whether the service is allowed and changes nothing, and the second removes the registration, but not while a connection of any account is there; when it was not removed, that is said and the command fails; both say that the permission is taken back in the settings of the system

---
### Requirement: The background service serves the sign-in program and nothing else

The tunnel program SHALL be the background service itself. It SHALL NOT start another program of Che VPN: the system checks the signature when it starts the service, and a file that is started later by its path could have been exchanged by a program of the person's account.

The service SHALL answer only a program whose signature has the team of the service itself and the identifier of the sign-in program, and the sign-in program SHALL talk only to one with the same team and the identifier of the tunnel program. The team SHALL be the one of the program that runs, as the system confirms it, and not only what its file says: the file can be exchanged after the start. When the system does not confirm it, nobody is answered.

The service SHALL take one request: to serve the channel that comes with it. Besides that it SHALL only say whether a connection is there. The user SHALL come from the connection and not from the request. It SHALL refuse a request that is meant for another copy of the tunnel program, one from the administrator, and one from any account but the one that owns its file: only the account that installed it was told what it allows. When it refuses a request while it serves a connection, it SHALL say so in the answer.

The service SHALL serve each connection until the sign-in program has ended it or is gone. It SHALL end by itself when there was no connection and nothing to do for some seconds, and never while a connection is there. A request that comes while it ends SHALL NOT be taken.

#### Scenario: A program asks the service

- **WHEN** a program connects to the service
- **THEN** it is answered only when its signature is the expected one

##### Example: who is answered

| The signature the service asks for | The program | Answered |
| ---------------------------------- | ----------- | -------- |
| one that the program has | connects and asks | yes |
| the one of the sign-in program | has another signature | no |

#### Scenario: The service takes a request

- **WHEN** the service gets a request
- **THEN** it serves the channel, or refuses, as the Example says

##### Example: which requests are taken

| The request | Outcome |
| ----------- | ------- |
| names this tunnel program and has a channel, from the account that installed it | taken |
| has no channel | refused |
| names another copy of the tunnel program | refused |
| comes from the administrator | refused |
| comes from another account than the one that installed it | refused |
| is refused while a connection is there | refused, and the answer says that it is busy |

#### Scenario: Nothing is to do

- **WHEN** the last connection has ended and no request comes for some seconds
- **THEN** the service ends

---
### Requirement: The tunnel program is given its end of the channel

The network settings SHALL go over a channel that the sign-in program makes for this connection and that has no name. The sign-in program SHALL give the one end to the service with its request, over the connection on which the system checked the signatures, and keep the other. No program SHALL be able to come to that channel in another way: a path, or the number of a process, does not tell who is there, because a process keeps its number when it becomes another program. The sign-in program SHALL NOT keep the end of the service, and each request SHALL have a channel of its own.

When the sign-in program is gone, however it ended, its end is closed, and the service SHALL withdraw the network settings and end the connection. The service SHALL close the channel of a request that it does not take.

#### Scenario: The tunnel program is given its end of the channel

- **WHEN** the service has taken the request
- **THEN** what it sends comes to the sign-in program, and the sign-in program notices when the service lets go of the channel

#### Scenario: The failure is shown

- **WHEN** a connection failed with `timeout` because the service did not take the request
- **THEN** the next action is `retry`, and the message does not tell the person to check the installation

##### Example: what a late tunnel program is reported as

| Failure | Next action | The message mentions the installation |
| ------- | ----------- | ------------------------------------- |
| `timeout` | `retry` | no |
