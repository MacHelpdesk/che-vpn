## Problem

The sign-in page of a gateway was cut off and squeezed in the sign-in window, one of its labels was garbled, and nothing said that this is the sign-in of the same Pulse gateway.

## Root Cause

The window opened 760 points wide, and that page has two columns that need about 1280 by 780. The garbled label is made by the program of the gateway: it writes the bytes of the UTF-8 text as single characters into the page, so that every browser that asks for Chinese shows the same.

## Proposed Solution

- Open the window as wide as such a page needs, as far as the screen allows.
- Say what the page is.
- Say in the README where the garbled label comes from.

## Non-Goals

- Correcting the page: the window shows what the site gives, and does not change it.

## Success Criteria

- The new tests pass.
- `make test` passes.

## Impact

- Affected specs: sign-in-window
- Affected code:
  - Modified: Sources/CheVPNLogin/LoginWindow.swift, Sources/CheVPNLogin/Entry.swift, Tests/LoginTests/LoginWindowTests.swift, README.md, CHANGELOG.md
  - New: (none)
  - Removed: (none)
