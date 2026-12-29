## 1. Behaviour

- [x] 1.1 The rows of what happens to the sign-in; test with the marker `spectra-scenario: tunnel-start / The gateway closed the session that waited for the sign-in / what happens to the sign-in`. Requirement: A sign-in that took long is not lost.
- [x] 1.2 The session knows whether the sign-in was answered; test `theSessionKnowsWhetherTheGatewayHasAnsweredTheSignIn`. Requirement: A sign-in that took long is not lost.
- [x] 1.3 `make test` passes; verification: its exit status is 0.
