## Problem

The verification of issues #41 and #42 found that half-width kana after a colon were refused although the rules allow kana, that a bound was given too small, and that one pair of kana that looks the same was missing.

## Root Cause

The rule looked at the character as it is written in one of its two readings; the bound was computed with an older table of Unicode.

## Proposed Solution

- Look at the compatibility form of the character after the colon.
- Correct the bound.
- Add the pair.

## Non-Goals

- More letters that look alike.

## Success Criteria

- The new rows fail without the change.
- `make test` passes.

## Impact

- Affected specs: stored-state
- Affected code:
  - Modified: Sources/VPNCore/Store.swift, Tests/VPNCoreTests/NameTests.swift, CHANGELOG.md
  - New: (none)
  - Removed: (none)
