## 1. Network plan request of a first tunnel setup

- [x] 1.1 A session ended while it is being resumed is classified as ended: change the test in Tests/NativePulseTests/RecoveryTests.swift marked `spec-example: session-termination / 0x93 while resuming and while first connecting` so that the two first-tunnel-setup rows expect the session-ended error with error type 8 and with none, see it fail, then make `receivePlan` in Sources/NativePulse/Configuration.swift raise the session-ended error for every 0x93 frame and remove the `resuming` parameter (Sources/NativePulse/Authentication.swift follows). Verification: `swift test --filter endOfSession` passes.

## 2. Failure dialog title

- [x] 2.1 The failure dialog says an ended session has ended: change the test in Tests/LoginTests/LoginTests.swift marked `spec-example: session-termination / dialog title by failure code` to the eight rows of the Example, and add a test marked `spec-example: session-termination / established flag of the tunnel event` for its three rows, see them fail, then add the established flag to `TunnelEvent.failed`, `Tunnel.failed` and `FailureAlert.title` in Sources/CheVPNLogin/Tunnel.swift, mark only the errors of the data transfer in `runSession`, and pass the flag in Sources/CheVPNLogin/Entry.swift. Verification: `swift test --filter LoginTests` passes.

## 3. Documentation and full run

- [x] 3.1 [after: 1.1, 2.1] README.md says that an end notice during a first tunnel setup is reported with one of the three codes and its number, under the title that the connection could not be completed. Verification: agent content review of the README sentence against the spec.
- [x] 3.2 [after: 1.1, 2.1] The whole suite passes. Verification: `make test` exits 0.
