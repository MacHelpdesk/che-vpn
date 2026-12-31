## Problem

The verification of issue #45 found that the check box showed the choice from the start of the connection, that a refused keychain was asked again and again, that a login that was not sent paused the next connection, and that a button for a forgotten password could be pressed.

## Root Cause

The window kept a copy of the settings, and the rules did not say these cases.

## Proposed Solution

- Read the choice where it is stored, each time.
- Stop when the keychain is refused.
- Take the record back when nothing was sent.
- Never press a button that says it does something else.

## Non-Goals

- Another way to tell who asked for a connection.

## Success Criteria

- The new tests fail without the change.
- `make test` passes.

## Impact

- Affected specs: auto-login
- Affected code:
  - Modified: Sources/VPNCore/AutoLogin.swift, Sources/CheVPNLogin/SignIn.swift, Sources/CheVPNLogin/SecureFill.swift, Sources/CheVPNLogin/Entry.swift, Tests/LoginTests/SignInTests.swift, Tests/VPNCoreTests/AutoLoginTests.swift, README.md, docs/security.md
  - New: (none)
  - Removed: (none)
