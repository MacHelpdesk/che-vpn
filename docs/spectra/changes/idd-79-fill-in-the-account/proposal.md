## Problem

On a sign-in page that shows only the account at first, because another way to verify is chosen, 從鑰匙圈填入 filled in nothing and said that it could not find a single login form, whatever the reason was.

## Root Cause

A form without a password was taken only when its field had `autocomplete="username"`, and every obstacle had the same text.

## Proposed Solution

- Take a single field that says it is for the account.
- Say which obstacle there is.
- Keep every guard: the person presses and confirms, one form of this site with POST, no field for a code, nothing is sent.

## Non-Goals

- Choosing the way to verify, or pressing the button of the page.

## Success Criteria

- The new tests pass.
- `make test` passes.

## Impact

- Affected specs: keychain-fill
- Affected code:
  - Modified: Sources/CheVPNLogin/SecureFill.swift, Sources/CheVPNLogin/Entry.swift, Tests/LoginTests/SecureFillTests.swift, README.md, docs/security.md, CHANGELOG.md
  - New: (none)
  - Removed: (none)
