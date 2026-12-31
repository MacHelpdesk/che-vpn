## Problem

The page that issue #79 is about was read: its fields belong to no form, and its password is marked `autocomplete="off"`. The change so far would still have refused it. The verification also found that a second press could write the account into a form for a forgotten password.

## Root Cause

The script took only forms, and read `autocomplete="off"` as a refusal, although the person asks for each filling. A form for an account only was taken when the login itself was refused.

## Proposed Solution

- Take the fields that belong to no form as one login, and tell the person that the page does not say where they are sent.
- Do not read `autocomplete="off"` as a refusal.
- Take a form for an account only when no password field can be seen on the page.

## Non-Goals

- Reading what the program of a page does with the fields.

## Success Criteria

- The new tests pass.
- `make test` passes.

## Impact

- Affected specs: keychain-fill
- Affected code:
  - Modified: Sources/CheVPNLogin/SecureFill.swift, Sources/CheVPNLogin/Entry.swift, Tests/LoginTests/SecureFillTests.swift, docs/security.md, CHANGELOG.md
  - New: (none)
  - Removed: (none)
