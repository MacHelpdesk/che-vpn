## Problem

The verification of issue #44 found that the tests looked at the helpers and not at the window, that the sentence about the page went away with the first other message, and that three sentences said more than is true.

## Root Cause

The sentence shared a line with messages that change, and the window was built where no test reaches.

## Proposed Solution

- Build the window and the row below the page in functions that a test calls.
- Give the sentence a line of its own.
- Correct the sentences.

## Non-Goals

- Changing the page.

## Success Criteria

- The changed tests pass.
- `make test` passes.

## Impact

- Affected specs: sign-in-window
- Affected code:
  - Modified: Sources/CheVPNLogin/LoginWindow.swift, Sources/CheVPNLogin/Entry.swift, Tests/LoginTests/LoginWindowTests.swift, README.md, CHANGELOG.md
  - New: (none)
  - Removed: (none)
