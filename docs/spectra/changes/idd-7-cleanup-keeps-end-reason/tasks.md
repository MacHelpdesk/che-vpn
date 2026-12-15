## 1. Tunnel event and dialog

- [x] 1.1 A failed network clean-up keeps the reason the gateway ended the session: write the tests in Tests/LoginTests/LoginTests.swift marked `spec-example: session-termination / tunnel event after the data transfer` and `spec-example: session-termination / diagnostic line with an ended-by code` first and see them fail; then add the ended-by code to `TunnelEvent.failed`, fill it in `Tunnel.conclude`, and build the dialog text and diagnostic line in `FailureAlert` (Sources/CheVPNLogin/Tunnel.swift, Sources/CheVPNLogin/Entry.swift). Verification: `swift test --filter LoginTests` passes.

## 2. Stored state and status

- [x] 2.1 [after: 1.1] A failed network clean-up keeps the reason the gateway ended the session, and The gateway error type is kept with the failure: write the test in Tests/VPNCoreTests/SessionTests.swift marked `spec-example: session-termination / status fields for a failed clean-up` first and see it fail; then store the ended-by code, accept it in `Worker.change`, report `ended_by` and `gateway_error_type` in `Store.snapshot`, and add the second message to the reply text (Sources/VPNCore/Session.swift, Sources/VPNCore/API.swift); extend Tests/VPNCoreTests/APITests.swift and scripts/test_mcp.py for the new field. Verification: `swift test --filter VPNCoreTests` passes.

## 3. Documentation and full run

- [x] 3.1 [after: 2.1] README.md and CHANGELOG.md describe the new field and the dialog. Verification: agent content review against the spec.
- [x] 3.2 [after: 2.1] The whole suite passes. Verification: `make test` exits 0.
