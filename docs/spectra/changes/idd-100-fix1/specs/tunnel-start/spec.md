## MODIFIED Requirements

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
