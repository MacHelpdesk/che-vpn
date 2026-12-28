## 1. Behaviour

- [x] 1.1 The new rows of where a failure happens; test with the marker `spectra-scenario: session-termination / A failure is recorded with whether the session was established / where the failure happens`. Requirement: The failure dialog says an ended session has ended.
- [x] 1.2 A record without a phase is explained like an ended connection; test with the marker `spectra-scenario: session-termination / The gateway ends the session before the connection was there / phase of the failure`. Requirement: An end before the connection was there is said as such.
- [x] 1.3 A failure code of any length does not keep the file full; test `aFailureCodeOfAnyLengthDoesNotKeepTheFileFull`.
- [x] 1.4 `make test` passes; verification: its exit status is 0.
