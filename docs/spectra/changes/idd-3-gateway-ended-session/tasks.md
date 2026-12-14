## 1. Classify the end-of-session frame

- [x] 1.1 Gateway end-of-session frame is classified by its error type: add a failing test in Tests/NativePulseTests/DataPlaneTests.swift, marked `spec-example: session-termination / end-of-session payload classification`, that feeds the five payloads of the Example to the data plane and expects the session-ended error with error type 8, 6, 7, absent and absent; then make `PulseSession.incoming` read the 0x93 payload and raise that error. Verification: `swift test --filter DataPlaneTests` fails before the code change and passes after it.
- [x] 1.2 Server-supplied error text is discarded: add a test in Tests/NativePulseTests/DataPlaneTests.swift, marked `spec-example: session-termination / error text of an end-of-session frame is dropped`, that sends `errorType=8 errorString=MUST_NOT_ECHO\n` and checks the textual description of the raised error does not contain `MUST_NOT_ECHO`; the error type carries a number only. Verification: `swift test --filter DataPlaneTests` passes.

## 2. Report ended sessions

- [x] 2.1 [after: 1.1] Ended sessions map to their own failure codes and next actions: add a failing test in Tests/LoginTests/LoginTests.swift, marked `spec-example: session-termination / failure codes and next actions for ended sessions`, covering the five rows of the Example through `Tunnel.failure` and the next action of a failed session, and checking each of the three messages differs from the `gatewayDenied` message; then add the failure codes `sessionTimedOut`, `sessionReplaced`, `sessionEnded`, their messages and next actions. Verification: `swift test --filter LoginTests` fails before the code change and passes after it.
- [x] 2.2 [after: 2.1] Sign-in refusals keep the gatewayDenied code: add a test in Tests/LoginTests/LoginTests.swift, marked `spec-example: session-termination / sign-in refusal is unchanged`, that maps the sign-in refusal error and expects `gatewayDenied` with next action `check_policy`. Verification: `swift test --filter LoginTests` passes.
- [x] 2.3 [after: 2.1] The failure dialog says an ended session has ended: add a failing test in Tests/LoginTests/LoginTests.swift, marked `spec-example: session-termination / dialog title by failure code`, for the five rows of the Example; then have the failure dialog take its title from a function of the failure code. Verification: `swift test --filter LoginTests` fails before the code change and passes after it.

## 3. Documentation and full run

- [x] 3.1 [after: 2.1] README.md states what `sessionTimedOut`, `sessionReplaced` and `sessionEnded` mean and what to do for each, next to the existing status notes. Verification: agent content review of the README section against the spec's mapping table.
- [x] 3.2 [after: 2.3] The whole suite passes with the change in place. Verification: `make test` exits 0.
