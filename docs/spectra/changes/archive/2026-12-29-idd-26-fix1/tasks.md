## 1. Behaviour

- [x] 1.1 Each sleep of a wait is 350 milliseconds; test with the marker `spectra-scenario: mcp-tools / The target is not reached / how long a wait lasts`. Requirement: A wait says which seconds it takes.
- [x] 1.2 The exception for a cancelled request; verification: content review. Requirement: A request that comes too early is answered.
- [x] 1.3 `make test` passes; verification: its exit status is 0.
