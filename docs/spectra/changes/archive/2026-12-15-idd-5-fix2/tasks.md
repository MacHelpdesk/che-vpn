## 1. Decision and tests

- [x] 1.1 An end-of-session frame that has arrived wins over a transport error of the sender: write the test marked `spec-example: session-termination / decision after a send failure` in Tests/NativePulseTests/DataPlaneTests.swift first and see it fail; then add `PulseSession.afterSendFailure`, record the reader's moment and take the waiting time as a parameter in `relay` (Sources/NativePulse/DataPlane.swift); the tests marked `spec-example: session-termination / send failure followed by an end-of-session frame` and `spec-example: session-termination / errors reported without waiting` run with a waiting time of 1000 ms and stop relay on every exit. Verification: `swift test --filter DataPlaneTests` passes three times in a row.

## 2. Documentation and full run

- [x] 2.1 [after: 1.1] README.md and CHANGELOG.md say the mechanism was not tested against a real gateway. Verification: agent content review against the spec.
- [x] 2.2 [after: 1.1] The whole suite passes. Verification: `make test` exits 0.
