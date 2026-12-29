## Problem

The verification of issue #79 compared the old and the new script on the same pages: a login beside a form for a forgotten password was refused now, a form for signing up counted as one without a password, a second field marked not to be filled in blocked the first, and fields outside a form had a false reason.

## Root Cause

Every form with an account counted the same, and fields for codes and new passwords were left out before the passwords were counted.

## Proposed Solution

- A form with a password goes before forms that ask for an account only.
- Count every password field that can be seen.
- Leave a field marked `off` alone without counting it.
- A reason for fields that belong to no form.

## Non-Goals

- Filling in fields that belong to no form.

## Success Criteria

- The new pages of the tests fail without the change.
- `make test` passes.

## Impact

- Affected specs: keychain-fill
- Affected code:
  - Modified: Sources/CheVPNLogin/SecureFill.swift, Tests/LoginTests/SecureFillTests.swift
  - New: (none)
  - Removed: (none)
