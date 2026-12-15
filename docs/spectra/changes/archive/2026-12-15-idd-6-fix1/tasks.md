## 1. Keep the stored code

- [x] 1.1 An unknown failure code in the stored state is read as a generic failure: add failing tests in Tests/VPNCoreTests/StoreTests.swift marked `spec-example: stored-state / write-back keeps the stored code` and `spec-example: stored-state / status as it is sent`; then store the failure code as text in `Session` (Sources/VPNCore/Session.swift) with `failure` derived from it, remove the decoder of `Failure`, and reword the message in Sources/VPNCore/API.swift. Verification: `swift test --filter StoreTests` passes.

## 2. Documentation and full run

- [x] 2.1 [after: 1.1] README.md says that the state file keeps the code the other version recorded. Verification: agent content review against the spec.
- [x] 2.2 [after: 1.1] The whole suite passes. Verification: `make test` exits 0.
