## Problem

The second look at issue #72 found that the question whether to cancel stayed on the screen behind the message about a failure when the sign-in had failed meanwhile.

## Root Cause

The message was opened inside the question, which can go away only after that.

## Proposed Solution

- The message comes when the question is gone.

## Non-Goals

- Another message.

## Success Criteria

- The new test passes, and fails without the change.
- `make test` passes.

## Impact

- Affected specs: tunnel-start
- Affected code:
  - Modified: Sources/CheVPNLogin/Entry.swift, Tests/LoginTests/ScopeTests.swift
  - New: (none)
  - Removed: (none)
