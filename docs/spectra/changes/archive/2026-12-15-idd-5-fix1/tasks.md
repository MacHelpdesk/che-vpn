## 1. Deadline and tests

- [x] 1.1 An end-of-session frame that has arrived wins over a transport error of the sender: rewrite the tests in Tests/NativePulseTests/DataPlaneTests.swift marked `spec-example: session-termination / send failure followed by an end-of-session frame` and `spec-example: session-termination / errors reported without waiting` so that they wait for the failed send, measure from it, bound the wait from both sides and include the row of a frame that arrives after 700 ms; then count the deadline from the failed send in `relay` (Sources/NativePulse/DataPlane.swift). Verification: `swift test --filter DataPlaneTests` passes.

## 2. Documentation and full run

- [x] 2.1 [after: 1.1] README.md states the limitation of a reset connection. Verification: agent content review against the spec.
- [x] 2.2 [after: 1.1] The whole suite passes. Verification: `make test` exits 0.
