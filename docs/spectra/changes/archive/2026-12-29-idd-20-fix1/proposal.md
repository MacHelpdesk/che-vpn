## Problem

The first verification of issues #20 and #21 found cases in which the dialog and the replies did not agree on whether a connection had been there: a request to disconnect during the set-up, a failure right before the first data was carried, and a state file that cannot be read while connected. Texts of a failed recovery said that no VPN was there yet, below the title of an ended connection. A long failure code of another version was not shortened any more when the state file is full.

## Root Cause

Whether the connection had been there was taken from the place in the program where the error was caught.

## Proposed Solution

- The transfer says when it begins; a failure before that is one of a connection that was not there.
- What ends a tunnel after the person asked to disconnect, and before the connection was there, is not a failure, except for network settings that were not restored.
- The texts of the handshake say that no tunnel was made, which holds for a first connection and for a recovery.
- A full state file drops the long code again.

## Non-Goals

- Another title or another next action.

## Success Criteria

- The tests of the new rows pass, and fail without the fixes.
- `make test` passes.

## Impact

- Affected specs: session-termination
- Affected code:
  - Modified: Sources/CheVPNLogin/Tunnel.swift, Sources/CheVPNLogin/Entry.swift, Sources/VPNCore/API.swift, Sources/VPNCore/Store.swift, Tests/LoginTests/ScopeTests.swift, Tests/VPNCoreTests/SessionTests.swift, Tests/VPNCoreTests/ScopeTests.swift, CHANGELOG.md
  - New: (none)
  - Removed: (none)
