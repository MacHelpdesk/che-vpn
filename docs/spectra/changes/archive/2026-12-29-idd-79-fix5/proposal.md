## Problem

The verification of issue #79 found that harmless buttons kept a login from being filled in: one that closes a dialog, one that does not send the form, and one that names this window in another way.

## Root Cause

Every button with one of the three attributes was looked at, and the names of windows were compared letter by letter.

## Proposed Solution

- Look only at buttons that send the form.
- Know the names of this window.

## Non-Goals

- Buttons whose program sends the fields.

## Success Criteria

- The new test fails without the change.
- `make test` passes.

## Impact

- Affected specs: keychain-fill
- Affected code:
  - Modified: Sources/CheVPNLogin/SecureFill.swift, Tests/LoginTests/SecureFillTests.swift
  - New: (none)
  - Removed: (none)
