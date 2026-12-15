## 1. Reading an unknown failure code

- [x] 1.1 An unknown failure code in the stored state is read as a generic failure: add failing tests in Tests/VPNCoreTests/StoreTests.swift, marked `spec-example: stored-state / reading a stored failure code` (the four rows) and `spec-example: stored-state / two connections and one unknown code`, that write a state file by hand and read the status; then add the case `unrecognized` and the decoding to `Failure` in Sources/VPNCore/Session.swift, report `gateway_error_type` only for the three ended-session codes where the status is built, and add the message in Sources/VPNCore/API.swift. Verification: `swift test --filter StoreTests` passes.

## 2. Documentation and full run

- [x] 2.1 [after: 1.1] README.md says that an unknown failure code no longer makes the state file unreadable from this version on, and that processes of earlier versions still need a restart. Verification: agent content review against the spec.
- [x] 2.2 [after: 1.1] The whole suite passes. Verification: `make test` exits 0.
