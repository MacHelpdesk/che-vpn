## Problem

The verification of issue #72 found that the question whether to cancel stayed on the screen when the sign-in was finished meanwhile, so that the answer could end a connection that was there; that logging out or shutting down was recorded as a cancelled sign-in; and that no test looked at which answer is the default.

## Root Cause

The question did not know that the sign-in had been finished, and every way to quit was one.

## Proposed Solution

- Take the question away when the sign-in is finished or has ended.
- Look at the reason the system gives when it ends every program.
- Test the buttons.

## Non-Goals

- Cancelling a connection that is being made: that is a disconnect.

## Success Criteria

- The new tests pass, and fail without the change.
- `make test` passes.

## Impact

- Affected specs: tunnel-start
- Affected code:
  - Modified: Sources/CheVPNLogin/Entry.swift, Tests/LoginTests/ScopeTests.swift
  - New: (none)
  - Removed: (none)
