## Problem

The sign-in window opens in the middle of the screen and comes to the front, so that a click meant for something else can land on its cancel button. The sign-in then ends at once, and the state is only `disconnected`, as if the program had ended by itself (issue #72).

## Root Cause

Cancelling was not asked about, and it was recorded like a disconnect that a client had asked for.

## Proposed Solution

- Ask once before a sign-in is cancelled, by the button, the menu or the close button.
- Record what the person cancelled as the failure `loginCancelled`, without a failure dialog.

## Non-Goals

- Where the window opens, and that it comes to the front.
- A time during which the button does nothing: one of the three cases came after 49 seconds.

## Success Criteria

- The rows of the Example pass, and fail without the change.
- `make test` passes.

## Impact

- Affected specs: tunnel-start
- Affected code:
  - Modified: Sources/CheVPNLogin/Entry.swift, Sources/VPNCore/API.swift, Tests/LoginTests/ScopeTests.swift, README.md, CHANGELOG.md
  - New: (none)
  - Removed: (none)
