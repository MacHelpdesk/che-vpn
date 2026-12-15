## 1. Reader gets a grace period

- [x] 1.1 An end-of-session frame that has arrived wins over a transport error of the sender: add a failing test in Tests/NativePulseTests/DataPlaneTests.swift, marked `spec-example: session-termination / send failure followed by an end-of-session frame`, with a stream whose sends fail and whose end-of-session frame arrives 100 ms later, for the rows of the Example, and a test marked `spec-example: session-termination / errors reported without waiting`; then make `relay` in Sources/NativePulse/DataPlane.swift wait for the reader when the first result is a transport error. Verification: `swift test --filter DataPlaneTests` passes.

## 2. Documentation and full run

- [x] 2.1 [after: 1.1] README.md says that an end notice that arrived just before the connection was closed is still reported as an ended session. Verification: agent content review against the spec.
- [x] 2.2 [after: 1.1] The whole suite passes. Verification: `make test` exits 0.
