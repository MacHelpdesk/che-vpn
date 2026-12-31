## Problem

After a disconnect in Che VPN the session stayed at the gateway until it timed out. The next sign-in warned that another session is in progress, with the moment of the disconnect as its last use (issue #74). Seen with a real gateway, after a disconnect by the person and after the return of the last borrow.

## Root Cause

A disconnect only closed the connection. The protocol has a message for the end of a session by the client, which was never sent.

## Proposed Solution

- Send it when this Mac ends a session the gateway has accepted, before the connection is closed.
- Give it one second at most.

## Non-Goals

- A session whose connection is lost at the disconnect: there is nothing to send with.
- Ending the session of the web page in the window.

## Success Criteria

- The new tests fail without the message.
- `make test` passes.

## Impact

- Affected specs: session-termination
- Affected code:
  - Modified: Sources/NativePulse/Session.swift, Sources/NativePulse/Wire.swift, Sources/NativePulse/DataPlane.swift, Sources/NativePulse/Authentication.swift, Sources/CheVPNLogin/Tunnel.swift, Tests/LoginTests/ScopeTests.swift, Tests/NativePulseTests/DataPlaneTests.swift, CHANGELOG.md, docs/security.md
  - New: (none)
  - Removed: (none)
