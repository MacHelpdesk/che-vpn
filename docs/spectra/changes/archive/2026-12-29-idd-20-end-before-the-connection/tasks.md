## 1. Behaviour

- [x] 1.1 An end before the connection was there has its own text; tests with the markers `spectra-scenario: session-termination / The gateway ends the session before the connection was there / text of an early end` and `spectra-scenario: session-termination / The gateway ends the session before the connection was there / phase of the failure`. Requirement: An end before the connection was there is said as such.
- [x] 1.2 The title depends on whether the connection had been there; test with the marker `spectra-scenario: session-termination / The failure dialog is shown / dialog title by failure code`. Requirement: The failure dialog says an ended session has ended.
- [x] 1.3 The functions that end a tunnel say it; test with the marker `spectra-scenario: session-termination / A failure is recorded with whether the session was established / where the failure happens`. Requirement: The failure dialog says an ended session has ended.
- [x] 1.4 README and changelog; verification: content review.
- [x] 1.5 `make test` passes; verification: its exit status is 0.
