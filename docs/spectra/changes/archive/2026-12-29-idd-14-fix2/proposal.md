## Problem

The second look at issue #14 found that `vpn_borrow` of a server that was started before an update could leave a borrow without an owner when the program it opened wrote a state it does not know, and that two sentences of the specification were not exact.

## Root Cause

The reply took an unknown state for a session that had ended, and the return that follows is refused in that state.

## Proposed Solution

- Reply with the identifier.
- A borrow whose identifier the caller does not get is taken away in any state.
- Name the exceptions.

## Non-Goals

- Ending a connection whose state is not known.

## Success Criteria

- The new test passes, and fails without the change.
- `make test` passes.

## Impact

- Affected specs: mcp-tools, stored-state
- Affected code:
  - Modified: Sources/VPNCore/API.swift, Sources/VPNCore/Session.swift, Tests/VPNCoreTests/BorrowTests.swift
  - New: (none)
  - Removed: (none)
