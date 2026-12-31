## Problem

In the first real test the person chose 永遠允許 when macOS asked about the keychain. From then on nothing was filled in, by itself or when asked.

## Root Cause

The window first asked che-keychain whether the login is there. That tool answers only for an item that it alone may read, and 永遠允許 adds this program to those who may.

## Proposed Solution

- Read the item also when che-keychain cannot say that it is its own alone; the keychain decides.
- Say in the dialog that the automatic sign-in needs 永遠允許.

## Non-Goals

- Changing the permissions of the item.

## Success Criteria

- The new test fails without the change.
- `make test` passes.
- The second connection of the real test signs in by itself.

## Impact

- Affected specs: keychain-fill
- Affected code:
  - Modified: Sources/CheVPNLogin/SecureFill.swift, Sources/CheVPNLogin/Entry.swift, Sources/CheVPNLogin/SignInChoice.swift, Sources/VPNCore/API.swift, Tests/LoginTests/SignInTests.swift, README.md, docs/security.md
  - New: (none)
  - Removed: (none)
