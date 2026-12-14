## 1. Fresh challenge while resuming

- [x] 1.1 A session ended while it is being resumed is classified as ended: add a failing test in Tests/NativePulseTests/RecoveryTests.swift, marked `spec-example: session-termination / fresh challenge while resuming and while first signing in`, for the three rows of the Example, which also checks that the stored grant is sent once; then make `PulseSession.resume` raise the session-ended error with no error type when a step raises the additional-authentication error. Verification: `swift test --filter RecoveryTests` fails before the code change and passes after it.

## 2. Status tool, documentation and full run

- [x] 2.1 The status tool returns the stored number: add a test in Tests/VPNCoreTests/APITests.swift, marked `spec-example: session-termination / status field for the gateway error type`, that records `sessionReplaced` with error type 6 through the worker and reads `gateway_error_type` 6 and `next_action` `review_failure` from the `vpn_status` response, and reads no `gateway_error_type` for `sessionEnded` without a number. Verification: `swift test --filter APITests` passes.
- [x] 2.2 [after: 1.1] README.md says that a gateway asking for a new sign-in while resuming is reported as `sessionEnded`. Verification: agent content review of the README sentence against the spec.
- [x] 2.3 [after: 1.1] The whole suite passes. Verification: `make test` exits 0.
