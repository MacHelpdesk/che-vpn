## Problem

The verification of issue #74 found three ends at which the connection was closed before the message was sent: the settings do not come in time, a resumed session is given up, and the transfer ends because of something on this Mac.

## Root Cause

Giving up a read closes the connection, and the message was sent after that.

## Proposed Solution

- Send it before the read is given up.
- Hand it on to the session that is taking the place of the old one.

## Non-Goals

- A recovery that goes on: the session is needed then.

## Success Criteria

- The new tests fail without the change.
- `make test` passes.

## Impact

- Affected specs: session-termination
- Affected code:
  - Modified: Sources/NativePulse/Wire.swift, Sources/NativePulse/Session.swift, Sources/NativePulse/Authentication.swift, Sources/NativePulse/DataPlane.swift, Sources/CheVPNLogin/Tunnel.swift, Tests/LoginTests/ScopeTests.swift, Tests/NativePulseTests/DataPlaneTests.swift
  - New: (none)
  - Removed: (none)
