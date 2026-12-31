## 1. Behaviour

- [x] 1.1 The rows of what the person does; test with the marker `spectra-scenario: tunnel-start / The person ends the sign-in / what the person does`. Requirement: A sign-in that the person cancels is said to be cancelled.
- [x] 1.2 A request of a client is not a cancelled sign-in; test `aSignInThatWasEndedByARequestIsNotCancelled`. Requirement: A sign-in that the person cancels is said to be cancelled.
- [x] 1.3 `make test` passes; verification: its exit status is 0.
