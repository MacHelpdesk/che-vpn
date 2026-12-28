## Problem

The code `unrecognized` is how a failure of another version is reported. Nothing kept it from being stored: a later change that gives a failure back that it has read would replace the recorded code, and no test would fail (issue #15). The message was tested for a requirement that no longer holds, and the README describes only the upgrade.

## Root Cause

The property that stores the code took every value.

## Proposed Solution

- Storing `unrecognized` changes nothing.
- The test of the message looks for what the specification asks.
- The README covers the downgrade and says until when the recorded code stays.

## Non-Goals

- The other values another version can write (issue #14).

## Success Criteria

- The new test fails when the property stores the value it is given.
- `make test` passes.

## Impact

- Affected specs: stored-state
- Affected code:
  - Modified: Sources/VPNCore/Session.swift, Tests/VPNCoreTests/StoreTests.swift, README.md
  - New: (none)
  - Removed: (none)
