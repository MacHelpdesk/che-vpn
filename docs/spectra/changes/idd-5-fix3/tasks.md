## 1. Record instead of compare

- [ ] 1.1 An end-of-session frame that has arrived wins over a transport error of the sender: the reader records the frame in the session before it raises the error, and `relay` reports the recorded end of session when the wait is over (Sources/NativePulse/DataPlane.swift, Sources/NativePulse/Session.swift); the decision function and its test are removed; the tests marked `spec-example: session-termination / send failure followed by an end-of-session frame` and `spec-example: session-termination / errors reported without waiting` pass unchanged, and fail when the recording line or the reporting line is removed. Verification: `swift test --filter DataPlaneTests` passes three times in a row.

## 2. Documentation and full run

- [ ] 2.1 [after: 1.1] README.md and CHANGELOG.md say which send failures wait. Verification: agent content review against the spec.
- [ ] 2.2 [after: 1.1] The whole suite passes. Verification: `make test` exits 0.
