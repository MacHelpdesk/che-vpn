## Problem

The verification of issue #14 found that returning the last borrow of a session in an unknown state removed the borrow without ending the connection, so that nothing could end it later. The requirement also left out what happens when the program of such a session is gone, and which text an unknown phase gets.

## Root Cause

Whether a returned borrow ends the connection depends on the state, and an unknown one counted as not in use.

## Proposed Solution

- Refuse the return and change nothing while the state is unknown.
- Say in the requirement what holds without the program, and for an unknown phase.

## Non-Goals

- Ending a connection whose state is not known.

## Success Criteria

- The new tests pass, and fail without the change.
- `make test` passes.

## Impact

- Affected specs: stored-state
- Affected code:
  - Modified: Sources/VPNCore/Session.swift, Tests/VPNCoreTests/StoreTests.swift
  - New: (none)
  - Removed: (none)
