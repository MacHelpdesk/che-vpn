## Problem

Change idd-6-unrecognized-failure-code made an unknown failure code readable as `unrecognized`, and accepted as a known limitation that a process writing the session back stores `unrecognized`. Verify round 1 of issue #6 showed the limitation is wider than stated: `Store.update` rewrites the whole state file on every call, also when nothing changed, so any write by the older process (a repeated connect request, adding a connection) replaces the newer code with the literal `unrecognized`. The newest version then reads that literal as a case of its own and tells the person that the running version is too old and should be restarted, which is false and does not help. The message also assumed an upgrade, while a downgrade leads to the same state.

## Root Cause

The unknown code was replaced when it was decoded, so the text the other version wrote was gone before the file was written back.

## Proposed Solution

- The session keeps the failure code as text (`failureCode`, stored under the key `failure`, so the file format is unchanged). `failure` is derived from it: `unrecognized` for a code this version does not know. Writing the file back keeps the text.
- `unrecognized` is therefore never written to the state file by a process that only reads the code.
- The message names "another version" and covers both an upgrade and a downgrade.
- Tests for the write-back and for the status as it is sent (no `gateway_error_type` key).

## Non-Goals (optional)

- The other string-backed values of the state file: issue #14.

## Success Criteria

- After an update by a version that does not know the stored code, the state file still holds that code and its error type (Tests/VPNCoreTests/StoreTests.swift).
- The encoded status of such a session has `failure` `unrecognized`, `next_action` `review_failure` and no `gateway_error_type` key.
- `make test` passes.

## Impact

- Affected specs: stored-state
- Affected code:
  - Modified: Sources/VPNCore/Session.swift, Sources/VPNCore/API.swift, Tests/VPNCoreTests/StoreTests.swift, README.md
  - New: none
  - Removed: none
