## 1. Behaviour

- [x] 1.1 Every attempt waits for a network; test with the marker `spectra-scenario: connection-recovery / The computer has no network when the tunnel is lost`. Requirement: An attempt is made only with a network.
- [x] 1.2 The wait is bounded; test with the marker `spectra-scenario: connection-recovery / The computer has no network when the tunnel is lost / waiting for a network`. Requirement: An attempt is made only with a network.
- [x] 1.3 `make test` passes; verification: its exit status is 0.
