## Problem

Whether the sign-in program runs was found out by trying to take its lock. Two requests that read the state at the same moment could take each other for the program, and report a connection that had ended as one in use (issue #30).

## Root Cause

The one that asks held the lock for an instant itself.

## Proposed Solution

- Ask about the lock (`F_GETLK`) and take nothing.

## Non-Goals

- The locks that keep a check and a start apart: they are meant to be taken.

## Success Criteria

- The test with eight readers at once fails with the old question.
- `make test` passes.

## Impact

- Affected specs: stored-state
- Affected code:
  - Modified: Sources/VPNCore/Store.swift, Sources/VPNCore/Session.swift, Tests/VPNCoreTests/StoreTests.swift, CHANGELOG.md
  - New: (none)
  - Removed: (none)
