## 1. Behaviour

- [x] 1.1 Eight readers at once see one answer; test with the marker `spectra-scenario: stored-state / Two requests ask at the same time whether the sign-in program runs / who holds the lock`. Requirement: Asking for the state changes nothing.
- [x] 1.2 `make test` passes; verification: its exit status is 0.
