## 1. Giving back a lock

- [x] 1.1 A lock is unlocked when its holder is done, except one handed to a program that may still run; marker `spec-example: mcp-tools / a lock after its holder is done`. Verified by the test failing without the unlocking, and failing when every lock is unlocked. Requirement: A lock is free when its holder is done.
- [x] 1.2 CHANGELOG.md names the spurious `busy`. Requirement: A lock is free when its holder is done.
