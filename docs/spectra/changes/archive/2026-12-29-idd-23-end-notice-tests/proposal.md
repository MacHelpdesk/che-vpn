## Problem

No test covers the case that made earlier versions of #5 wrong: the time is over first, but the reader has recorded the end-of-session frame (issue #23). The test of the shipped waiting time also passes with 1000 ms. The documents name a failure of the sender that the shipped transport does not report, and read as if half a second were a promise about the report.

## Root Cause

The tests let the frame arrive long before the time was over, and measured the shipped waiting time instead of asking for it.

## Proposed Solution

- The transfer tells the caller how long it waits at most, not only that it waits.
- A test records the end of the session as the reader does, lets the time be over first, and expects the end of the session.
- The documents say from when the half second counts and which failure the shipped transport reports.

## Non-Goals

- The time itself and what the transfer reports.

## Success Criteria

- The new test fails when the transfer uses the error of the child that finished first.
- The test of the shipped waiting time fails when it is 1000 ms.
- `make test` passes.

## Impact

- Affected specs: session-termination
- Affected code:
  - Modified: Sources/NativePulse/DataPlane.swift, Tests/NativePulseTests/DataPlaneTests.swift, README.md, CHANGELOG.md
  - New: (none)
  - Removed: (none)
