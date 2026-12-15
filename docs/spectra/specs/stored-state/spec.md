# stored-state Specification

## Purpose

TBD - created by archiving change 'idd-6-unrecognized-failure-code'. Update Purpose after archive.

## Requirements

### Requirement: An unknown failure code in the stored state is read as a generic failure

When the state file holds a session whose failure code is not one this version of Che VPN knows, the file SHALL still be read: every stored connection SHALL be listed, and that session's failure SHALL be reported as the generic code `unrecognized`. The file SHALL NOT be reported as having an invalid format for this reason alone. The next action for a failed session with the code `unrecognized` SHALL be `review_failure`, and its message SHALL tell the person to restart the AI client. A failure code this version knows SHALL be read unchanged. The status of a session whose failure is `unrecognized` SHALL have no `gateway_error_type` field, also when the state file holds an error type for it.

Known limitation: when a process that read a code as `unrecognized` writes the same session back, the state file holds `unrecognized` from then on, and the original code is lost.

#### Scenario: The state file holds a failure code this version does not know

- **WHEN** the status is requested and the stored session failed with an unknown failure code
- **THEN** every connection is listed, and the failed one reports `unrecognized` with the next action `review_failure`

##### Example: reading a stored failure code

| Stored `failure` | Stored error type | Reported `failure` | `next_action` | `gateway_error_type` in status |
| ---------------- | ----------------- | ------------------ | ------------- | ------------------------------ |
| `codeFromANewerVersion` | none | `unrecognized` | `review_failure` | field absent |
| `codeFromANewerVersion` | 8 | `unrecognized` | `review_failure` | field absent |
| `sessionTimedOut` | 8 | `sessionTimedOut` | `retry` | 8 |
| `gatewayDenied` | none | `gatewayDenied` | `check_policy` | field absent |

#### Scenario: Other connections stay readable

- **WHEN** the state file has two connections and the session of the first failed with an unknown failure code
- **THEN** both connections are listed and the second is reported as disconnected

##### Example: two connections and one unknown code

- **GIVEN** a state file with the connections one.example.org and two.example.org, and a failed session for the first with the failure code `codeFromANewerVersion`
- **WHEN** the status is requested
- **THEN** two connections are listed, the first with the failure `unrecognized` and the second with the state `disconnected` and no failure

<!-- @trace
source: idd-6-unrecognized-failure-code
updated: 2026-12-15
code:
  - CHANGELOG.md
  - README.md
  - Sources/VPNCore/API.swift
  - Sources/VPNCore/Session.swift
  - Tests/VPNCoreTests/StoreTests.swift
-->