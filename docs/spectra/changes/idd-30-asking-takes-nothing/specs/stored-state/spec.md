## ADDED Requirements

### Requirement: Asking for the state changes nothing

A session is in use only while the sign-in program that runs it holds the lock file `worker.lock`. Whether it does SHALL be asked without taking the lock, so that requests that read the state at the same moment neither take each other for the program nor keep it from its lock.

#### Scenario: Two requests ask at the same time whether the sign-in program runs

- **WHEN** eight callers ask for the state of a connection at the same time, again and again
- **THEN** every answer is the one of the Example

##### Example: who holds the lock

| The sign-in program | State of the connection |
| ------------------- | ----------------------- |
| runs, and waits for the person | `authentication_required` |
| has ended without recording it | `failed`, with `workerStopped` |
