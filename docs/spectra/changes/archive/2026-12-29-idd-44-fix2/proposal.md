## Problem

The verification of issue #44 found that the line about the page stayed after the page was gone, and that the sentences of the README could be checked.

## Root Cause

The line was made where nothing could hide it later.

## Proposed Solution

- Hide the line when the page is taken away.
- Check the README.

## Non-Goals

- Other sentences of the README.

## Success Criteria

- The changed tests pass.
- `make test` passes.

## Impact

- Affected specs: sign-in-window
- Affected code:
  - Modified: Sources/CheVPNLogin/LoginWindow.swift, Sources/CheVPNLogin/Entry.swift, Tests/LoginTests/LoginWindowTests.swift, CHANGELOG.md
  - New: (none)
  - Removed: (none)
