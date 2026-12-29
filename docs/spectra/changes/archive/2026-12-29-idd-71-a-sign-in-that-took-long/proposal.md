## Problem

The session that is to carry the tunnel is opened before the sign-in window and waits for the sign-in. When the person takes some minutes, the gateway has closed it, and a sign-in that succeeded ends with `transportError` (issue #71, seen once with a real gateway after 6 minutes and 48 seconds).

## Root Cause

That the waiting session is gone shows only when the sign-in is handed over, and nothing was tried after that. That the gateway closes it for the wait is inferred from the times; the record of that run does not show it.

## Proposed Solution

- When the transport is lost before the gateway answered the sign-in, open one more session and hand the same sign-in to it.

## Non-Goals

- Watching the waiting session while the window is open.
- More than one more session.

## Success Criteria

- The rows of the Example pass, and fail without the change.
- `make test` passes.

## Impact

- Affected specs: tunnel-start
- Affected code:
  - Modified: Sources/NativePulse/Session.swift, Sources/NativePulse/Authentication.swift, Sources/CheVPNLogin/Tunnel.swift, Sources/CheVPNLogin/Entry.swift, Tests/LoginTests/ScopeTests.swift, Tests/NativePulseTests/AuthenticationTests.swift, CHANGELOG.md
  - New: (none)
  - Removed: (none)
