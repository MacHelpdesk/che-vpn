## 1. The wait for the tunnel program

- [x] 1.1 The tunnel program is accepted while the authorization is still running; tests with the marker `spectra-scenario: tunnel-start / The person answers the authorization dialog / how the wait for the tunnel program ends`, the first row seen to fail with the order of steps before the change. Requirement: The tunnel program is accepted while the authorization is still running.
- [x] 1.2 A tunnel program that does not arrive is reported as something to try again; test with the marker `spectra-scenario: tunnel-start / The failure is shown / what a late tunnel program is reported as`. Requirement: The tunnel program is accepted while the authorization is still running.

## 2. Documents and checks

- [x] 2.1 [after: 1.2] README.md and CHANGELOG.md say what changed and that it was not yet tested with a real gateway; verification: content review.
- [x] 2.2 [after: 2.1] `make test` passes; verification: its exit status is 0.
