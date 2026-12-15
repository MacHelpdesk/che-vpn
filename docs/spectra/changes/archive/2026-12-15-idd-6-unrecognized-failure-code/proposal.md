## Problem

After an upgrade, a Che VPN process that was already running keeps the version it started with. When the newer version records a failure code the older process does not know, the older process cannot read the state file at all and reports every connection as `invalidStorage` ("the settings file has an unexpected format"), although the settings are intact. Every new failure code has this property; the three ended-session codes of issue #3 are written during normal use, so the case is now likely.

## Root Cause

`Failure` in Sources/VPNCore/Session.swift is a string-backed enum with synthesized decoding, which throws for a raw value that is not a case. `Store.load` decodes the whole registry in one `try?`, so one unknown value makes the whole file unreadable.

## Proposed Solution

- Add a generic failure code `unrecognized` and decode any unknown raw value as it. Encoding is unchanged.
- Give `unrecognized` a message that tells the person to restart the AI client so that the installed version is used.
- Report `gateway_error_type` only for the three ended-session codes when the status is built, so that a process that reads a newer ended-session code as `unrecognized` shows no number, as the session-termination spec requires.

## Non-Goals (optional)

- Keeping the original code when an older process writes the record back: that needs a type that can carry any string. The spec states this as a known limitation.
- The other string-backed values of the state file (`state`, `phase`, `transport`): issue #14.
- Processes built before this change (they also report version 0.3.2): they do not have it and still need a restart.

## Success Criteria

- A state file whose session has an unknown failure code is read: every connection is listed, and the failed one reports `unrecognized` with the next action `review_failure` (Tests/VPNCoreTests/StoreTests.swift).
- A known failure code is read as before.
- A stored error type is not reported for `unrecognized`.
- `make test` passes.

## Impact

- Affected specs: stored-state (new)
- Affected code:
  - Modified: Sources/VPNCore/Session.swift, Sources/VPNCore/API.swift, Tests/VPNCoreTests/StoreTests.swift, README.md
  - New: none
  - Removed: none
