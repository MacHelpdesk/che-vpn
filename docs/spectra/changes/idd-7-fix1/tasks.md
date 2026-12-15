## 1. Text, report and replies

- [ ] 1.1 A failed network clean-up keeps the reason the gateway ended the session: write the tests marked `spec-example: session-termination / sentence for the ended-by code` and `spec-example: session-termination / report of a tunnel event` in Tests/LoginTests/LoginTests.swift and `spec-example: session-termination / replies that explain a failed clean-up` in Tests/VPNCoreTests/APITests.swift first and see them fail; then give the ended-by sentence its own text (Sources/VPNCore/API.swift), add `FailureAlert.report` (Sources/CheVPNLogin/Tunnel.swift) and use it in `Entry.finish` (Sources/CheVPNLogin/Entry.swift). Verification: `swift test --filter LoginTests` and `swift test --filter APITests` pass.
- [ ] 1.2 [after: 1.1] The gateway error type is kept with the failure: the requirement states where the number goes; the test marked `spec-example: session-termination / diagnostic line of the failure dialog` still passes. Verification: `swift test --filter LoginTests` passes.

## 2. Documentation and full run

- [ ] 2.1 [after: 1.1] README.md and CHANGELOG.md state when `ended_by` appears and which replies carry the text. Verification: agent content review against the spec.
- [ ] 2.2 [after: 1.1] The whole suite passes. Verification: `make test` exits 0.
