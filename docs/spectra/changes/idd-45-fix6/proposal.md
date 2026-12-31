## Problem

The dialog explained how to keep macOS from asking about the keychain each time. The maintainer does not need that.

## Root Cause

It was added with the fix for a login that this program may always read.

## Proposed Solution

- Leave the sentence out of the dialog and the README.

## Non-Goals

- What happens when the person chooses it.

## Success Criteria

- `make test` passes.

## Impact

- Affected specs: keychain-fill
- Affected code:
  - Modified: Sources/CheVPNLogin/SignInChoice.swift, Tests/LoginTests/SignInTests.swift, README.md, docs/security.md
  - New: (none)
  - Removed: (none)
