## 1. Parser

- [x] 1.1 Gateway end-of-session frame is classified by its error type: add a failing test in Tests/NativePulseTests/DataPlaneTests.swift, marked `spec-example: session-termination / digit count and overflow of the error type`, for the six rows of the Example; then make `SessionEnd.errorType` read every digit and return no value on overflow. The existing test marked `spec-example: session-termination / end-of-session payload classification` keeps passing, and its helper closes each socket pair as soon as it is created. Verification: `swift test --filter DataPlaneTests` fails before the code change and passes after it.

## 2. Resumption

- [x] 2.1 A session ended while it is being resumed is classified as ended: add a failing test in Tests/NativePulseTests/RecoveryTests.swift, marked `spec-example: session-termination / 0x93 while resuming and while first connecting`, for the three rows of the Example; then have the plan request of a resumption raise the session-ended error. Verification: `swift test --filter RecoveryTests` fails before the code change and passes after it.

## 3. Keeping the number

- [x] 3.1 [after: 1.1] The gateway error type is kept with the failure: add a failing test in Tests/VPNCoreTests/SessionTests.swift, marked `spec-example: session-termination / status field for the gateway error type`, that records the four rows of the Example through the worker and reads the encoded status; then store the error type in the session state and expose it as `gateway_error_type`. scripts/test_mcp.py accepts the new optional field. Verification: `swift test --filter SessionTests` fails before the code change and passes after it.
- [x] 3.2 [after: 3.1] The gateway error type is kept with the failure, in the dialog: add a failing test in Tests/LoginTests/LoginTests.swift, marked `spec-example: session-termination / diagnostic line of the failure dialog`, for the four rows of the Example; then carry the error type from the tunnel error to the dialog and to the worker. Verification: `swift test --filter LoginTests` fails before the code change and passes after it.

## 4. Documentation and full run

- [x] 4.1 [after: 2.1] README.md says that the three codes are reported for a session ended while relaying or while resuming, and that `gateway_error_type` carries the gateway's number when one was read. Verification: agent content review of the README sentence against the spec.
- [x] 4.2 [after: 3.2] The whole suite passes. Verification: `make test` exits 0.
