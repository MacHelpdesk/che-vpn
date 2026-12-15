## 1. Wait signal and tests

- [x] 1.1 An end-of-session frame that has arrived wins over a transport error of the sender: change the test marked `spec-example: session-termination / send failure followed by an end-of-session frame` in Tests/NativePulseTests/DataPlaneTests.swift so that frames arrive only after relay has said it is waiting, add the row without a waiting time, and see it fail; then call the closure in `relay` (Sources/NativePulse/DataPlane.swift). Verification: `swift test --filter DataPlaneTests` passes three times in a row.

## 2. Documentation and full run

- [x] 2.1 [after: 1.1] README.md separates the reset case from the cases that do not wait. Verification: agent content review against the spec.
- [x] 2.2 [after: 1.1] The whole suite passes. Verification: `make test` exits 0.
