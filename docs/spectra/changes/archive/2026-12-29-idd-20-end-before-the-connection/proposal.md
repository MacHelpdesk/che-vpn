## Problem

When the gateway ends the session after the sign-in and before the first connection is there, the text says that the gateway ended this connection, which had never been there, and asks to sign in again, also when that ends the same way each time (issue #20). The other way round, a connection that had been there and failed for a reason that is not one of four codes is titled as one that could not be completed. The specification says in a circular way when a failure counts as one of an established connection (issue #19).

## Root Cause

The text was chosen by the failure code alone, and the title by the code and a list.

## Proposed Solution

- The text of the three codes depends on whether the connection had been there, in the dialog and in the replies.
- The text asks the person to turn to the service when it ends there each time. Nothing counts.
- The title depends only on whether the connection had been there.
- The specification names what counts as established, and tests go through the functions that end a tunnel.

## Non-Goals

- Counting how often a sign-in ended this way, or another next action: the text covers it without a new state.

## Success Criteria

- The tests of the new Example rows pass and fail when the calls that say `established` are swapped.
- `make test` passes.

## Impact

- Affected specs: session-termination
- Affected code:
  - Modified: Sources/VPNCore/API.swift, Sources/VPNCore/Session.swift, Sources/CheVPNLogin/Tunnel.swift, Sources/CheVPNLogin/Entry.swift, Tests/LoginTests/LoginTests.swift, Tests/LoginTests/ScopeTests.swift, Tests/VPNCoreTests/SessionTests.swift, README.md, CHANGELOG.md
  - New: (none)
  - Removed: (none)
