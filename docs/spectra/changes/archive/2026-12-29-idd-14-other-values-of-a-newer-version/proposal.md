## Problem

A failure code that a version does not know is read as `unrecognized` and kept (issue #6). The state, the phase and the protocol of a session, and the protocol chosen for a connection, had no such rule: one new value would have made an older process, still running after an upgrade, report every connection as an invalid settings file (issue #14).

## Root Cause

The other values were decoded into closed lists.

## Proposed Solution

- Keep each value as text. An unknown state or phase is read as `unknown`, an unknown protocol of a session as none, an unknown choice as no choice.
- A full file drops the unknown text like that of a failure code.

## Non-Goals

- Values that are not text: the file is refused as before.
- A new value of any of these lists.

## Success Criteria

- Each of the four values has a row in a test.
- `make test` passes.

## Impact

- Affected specs: connection-scope, stored-state
- Affected code:
  - Modified: Sources/VPNCore/Store.swift, Sources/VPNCore/Session.swift, Tests/VPNCoreTests/StoreTests.swift
  - New: (none)
  - Removed: (none)
