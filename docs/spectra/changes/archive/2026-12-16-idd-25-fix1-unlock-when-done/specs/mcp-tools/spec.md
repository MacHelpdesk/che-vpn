## ADDED Requirements

### Requirement: A lock is free when its holder is done

A lock that keeps two actions apart SHALL be free for the next action at the moment its holder gives it back, also when the server is starting a program at that moment. A lock that was handed to the program that clears website data SHALL stay taken until that program has ended.

#### Scenario: The holder of a lock is done while a program is being started

- **WHEN** the holder of a lock gives it back while another copy of the open file exists
- **THEN** the lock is free, unless it was handed to a program that can still be running

##### Example: a lock after its holder is done

| The lock | Another copy of the open file | Afterwards |
| -------- | ----------------------------- | ---------- |
| was kept by the server | a program that is being started | free |
| was handed to the program that clears | that program, still running | taken |
| was handed to the program that clears | that program has ended | free |
| was handed over and taken back after the program ended | a program that is being started | free |
