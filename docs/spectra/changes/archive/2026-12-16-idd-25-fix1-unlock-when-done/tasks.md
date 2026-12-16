## 1. Giving back a lock

- [x] 1.1 A lock is unlocked when its holder is done, except one handed to a program that may still run; marker `spec-example: mcp-tools / a lock after its holder is done`. Verified by the test failing without the unlocking, and failing when every lock is unlocked. Requirement: A lock is free when its holder is done.
- [x] 1.3 After a real clearing the lock is taken back, and it is still held while the settings are written; same marker. Verified by three changes to the code that the test fails on: no taking back after the end, none after a failed start, and unlocking at that moment. Requirement: A lock is free when its holder is done.
- [x] 1.2 CHANGELOG.md names the spurious `busy`. Requirement: A lock is free when its holder is done.
