## ADDED Requirements

### Requirement: The person allows the background service once

The tunnel program SHALL be a background service that the system runs with administrator rights. The person allows it once, in the settings of the system. After that no connection SHALL ask for the password of an administrator, also after an update. `osascript` SHALL NOT be used.

Before each connection the sign-in program SHALL register the service, so that the system starts the one of this version. As long as the person has not allowed it, or has switched it off, the sign-in program SHALL say where to allow it, open those settings when the person asks for it, and go on by itself once it is allowed. This SHALL come before the gateway is contacted. When the person cancels there, the failure SHALL be `loginCancelled`.

When the service does not take the request, the sign-in program SHALL remove the registration, register again and ask once more, and not a third time. The failure SHALL then be `timeout`, or `notAuthorized` when the service is not allowed any more.

A build that has no signature of a developer SHALL NOT connect: the failure SHALL be `helperUnavailable`, before anything is asked.

No executable check: that the system keeps the permission, runs only the registered program, and that a connection goes on when a new version is installed. That needs the system and the person; it is tried by hand before a release.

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

#### Scenario: The person looks at the service or removes it

- **WHEN** the person runs `che-vpn service` or `che-vpn service off`
- **THEN** the first says whether the service is allowed and changes nothing, and the second removes the registration, but not while a connection is there; both say that the permission is taken back in the settings of the system

### Requirement: The background service serves the sign-in program and nothing else

The tunnel program SHALL be the background service itself. It SHALL NOT start another program of Che VPN: the system checks the signature when it starts the service, and a file that is started later by its path could have been exchanged by a program of the person's account.

The service SHALL answer only a program whose signature has the team of the service itself and the identifier of the sign-in program, and the sign-in program SHALL talk only to one with the same team and the identifier of the tunnel program. The service SHALL take one request: to come to the socket that the request names. The user and the process SHALL come from the connection and not from the request, and the socket SHALL be one of that user where that process waits. It SHALL refuse a request that is meant for another copy of the tunnel program, and one from the administrator.

The service SHALL serve each connection until the sign-in program has ended it or is gone. It SHALL end by itself when there was no connection and nothing to do for some seconds, and never while a connection is there.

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
- **THEN** it comes to the socket, or refuses, as the Example says

##### Example: which requests are taken

| The request | Outcome |
| ----------- | ------- |
| names this tunnel program, from the user and the process that wait at the socket | taken, with the user and the process of the connection |
| names this tunnel program, and that process does not wait at the socket | not taken |
| names another copy of the tunnel program | refused |
| comes from the administrator | refused |

#### Scenario: Nothing is to do

- **WHEN** the last connection has ended and no request comes for some seconds
- **THEN** the service ends

### Requirement: Only the installed tunnel program is accepted

After the service has taken the request, the sign-in program SHALL accept only a program that runs as the expected user and is the installed tunnel program, and SHALL go on waiting after it refused any other. When none was accepted within 15 seconds, the failure SHALL be `timeout`.

#### Scenario: The tunnel program connects

- **WHEN** the sign-in program waits for the tunnel program
- **THEN** the wait ends as the Example says

##### Example: how the wait for the tunnel program ends

| The tunnel program | Result |
| ------------------ | ------ |
| connects within the wait | accepted |
| never connects | `timeout` |
| connected and left before it could be accepted | `timeout` |
| is not there, and another program connects in its place | `timeout` |
| connects after another program was refused | accepted |

#### Scenario: The failure is shown

- **WHEN** a connection failed with `timeout` because no tunnel program was accepted
- **THEN** the next action is `retry`, and the message does not tell the person to check the installation

##### Example: what a late tunnel program is reported as

| Failure | Next action | The message mentions the installation |
| ------- | ----------- | ------------------------------------- |
| `timeout` | `retry` | no |

## MODIFIED Requirements

### Requirement: The log of the system tells why no tunnel program was accepted

The tunnel program, as the background service, and the sign-in program that waits for it SHALL write each step of the Examples to the log of the system, with the subsystem `org.psychquant.che-vpn`. From these records a tunnel program that did not start, one that refused and one that connected but was not accepted SHALL be told apart. The failure stays `timeout` for all three, because what the person does is the same.

A record SHALL be one of a fixed list of sentences. It SHALL NOT hold an address, an account, a path, a number or anything the server gave.

The system adds the path of the program and the number of the user to each entry; the documents SHALL say so.

No executable check: that the record of a program that runs as root is kept. It needs the permission of the person; the same function writes it, and the records of the test program are read back.

#### Scenario: A record is written

- **WHEN** one of the programs writes a record
- **THEN** the log of the system holds that sentence under the subsystem, at a level that is kept on the disk

#### Scenario: The tunnel program did not arrive

- **WHEN** the sign-in program asked the service and waits for the tunnel program
- **THEN** each writes what the Examples say

##### Example: what the tunnel program writes

| The request | Records |
| ----------- | ------- |
| is for another copy, or comes from the administrator | it refused a request |
| names a socket where the sign-in program is not reached | that |
| is taken | that it connected, and that the connection ended when it does |

##### Example: what the sign-in program writes

| What arrives | Records |
| ------------ | ------- |
| nothing, until the time is over | no tunnel program arrived in time |
| the tunnel program, which left before it was accepted | a program was not accepted or had left; no tunnel program arrived in time |
| another program | a program was not accepted or had left; no tunnel program arrived in time |
| another program, and then the tunnel program | a program was not accepted or had left; the tunnel program was accepted |
| nothing, because the service did not answer or did not take the request | that |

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

## REMOVED Requirements

### Requirement: The tunnel program is accepted while the authorization is still running

**Reason**: No program asks for the authorization any more. The background service starts the tunnel program.

**Migration**: The checks of the program that connects are in "Only the installed tunnel program is accepted".
