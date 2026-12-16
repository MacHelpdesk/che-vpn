## 1. The time of the clearing

- [x] 1.1 The server asks the program to end after 38 seconds, ends it by force after 39 and answers within 40; marker `spec-example: mcp-tools / fixed limit of the clearing`. Requirement: The sign-in preference tools do what the terminal commands do.
- [x] 1.2 A program is not asked to end before its time, and one that ignores the request is ended by force only while it runs; marker `spec-example: mcp-tools / the clearing program does not end`. Same requirement.
- [x] 1.3 The real login program ends itself by its alarm although it was started with the alarm signal held back, in more than 38 and less than 50 seconds; marker `spec-example: mcp-tools / a clearing nobody waits for`. Same requirement.
- [x] 1.4 The descriptor that carries the lock is marked so that no started program gets it; marker `spec-example: mcp-tools / the lock stays with the program that clears`. Same requirement.
- [x] 1.5 `release` leaves a lock that was handed over; marker `spec-example: mcp-tools / a lock after its holder is done`, checked in the same test as 2.4. No requirement changes: the requirement "A lock is free when its holder is done" already says such a lock stays taken.

## 2. Tests that drive their Example

- [x] 2.1 The check of `vpn_connect` itself runs while the other connection is cleared and removed; marker `spec-example: mcp-tools / a management tool while a connection checks the version`. Same requirement.
- [x] 2.2 In every round of a removal a write of the other program lies between the check and the removal; marker `spec-example: mcp-tools / remembering is switched on again and again during a removal`. Same requirement.
- [x] 2.3 The reasons are compared as whole rules; marker `spec-example: mcp-tools / reasons an address is not accepted`. Requirement: Adding a connection takes the address from the person on this computer.
- [x] 2.4 The test of a lock that was handed over waits for programs other tests start; marker `spec-example: mcp-tools / a lock after its holder is done`. No requirement changes.

## 3. The add dialog and the texts

- [x] 3.1 The add dialog looks at its time again when the person submits, and the specification lists what only reading Sources/CheVPNLogin/AddEntry.swift confirms. Requirement: Adding a connection takes the address from the person on this computer.
- [x] 3.2 README.md and CHANGELOG.md say what `vpn_preference` and `vpn_list` show, which connections the version check of `vpn_connect` concerns, when a restart helps, and nothing about behaviour that was never released. Requirement: The sign-in preference tools do what the terminal commands do.
