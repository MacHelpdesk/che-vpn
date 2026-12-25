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
