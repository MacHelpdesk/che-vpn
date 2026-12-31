## 1. Behaviour

- [x] 1.1 A wait that reaches its target does not sleep, a refused one reads no settings, and one without seconds lasts 15; tests with the markers `spectra-scenario: mcp-tools / The connection is in the target state already / seconds a wait takes` and `spectra-scenario: mcp-tools / The target is not reached / how long a wait lasts`. Requirement: A wait says which seconds it takes.
- [x] 1.2 The changelog and the Example of the usage text are exact; verification: content review.
- [x] 1.3 `make test` passes; verification: its exit status is 0.
