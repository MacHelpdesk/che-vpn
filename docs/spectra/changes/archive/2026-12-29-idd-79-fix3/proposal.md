## Problem

The verification of issue #79 found that a field named `loose` in a form made the script skip the check of where the form is sent, that a field named `action` had done the same before, and that the window said that a page has no password field when it only cannot be seen.

## Root Cause

A field of a form hides the property of the form with the same name.

## Proposed Solution

- Read what a form says of itself from the interface of forms.
- Say what can be seen.

## Non-Goals

- Looking into frames.

## Success Criteria

- The new pages of the tests fail without the change.
- `make test` passes.

## Impact

- Affected specs: keychain-fill
- Affected code:
  - Modified: Sources/CheVPNLogin/SecureFill.swift, Tests/LoginTests/SecureFillTests.swift
  - New: (none)
  - Removed: (none)
