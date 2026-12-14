## 1. Refused resumption

- [x] 1.1 A session ended while it is being resumed is classified as ended: add a failing test in Tests/NativePulseTests/RecoveryTests.swift, marked `spec-example: session-termination / refusal while resuming and while first connecting`, for the five rows of the Example; then make `PulseSession.resume` raise the session-ended error with no error type when a step of the resumption raises the sign-in refusal error. The test marked `spec-example: session-termination / 0x93 while resuming and while first connecting` keeps passing. Verification: `swift test --filter RecoveryTests` fails before the code change and passes after it.

## 2. Documentation and full run

- [x] 2.1 [after: 1.1] Sign-in refusals keep the gatewayDenied code for a first sign-in only, and README.md says that a refusal while resuming an established session is reported as `sessionEnded`, and no longer says that an HTTP 401 or 403 while resuming keeps `gatewayDenied`. Verification: agent content review of the README sentence against the spec.
- [x] 2.2 [after: 1.1] The whole suite passes. Verification: `make test` exits 0.
