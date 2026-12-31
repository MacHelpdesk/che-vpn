## Problem

The sign-in window has two ways to use the stored login. The first one only fills it in, and the choice to sign in by itself is a check box in its dialog.

## Root Cause

Filling in was there first, and signing in by itself was added to its dialog.

## Proposed Solution

- One button, 自動登入. The person confirms the site once, and the login is filled in and sent at once.
- The button is there only when the person has to do something and the login is stored.
- After a login that failed, the person can have it sent once more with the same button.

## Non-Goals

- Another place for the stored login.
- A way to confirm a site outside the window.

## Success Criteria

- On a confirmed site the window has no button for the login.
- No login is sent twice by itself.

## Impact

- Affected specs: auto-login, keychain-fill
- Affected code:
  - Modified: Sources/CheVPNLogin/Entry.swift, Sources/CheVPNLogin/SignIn.swift, Sources/CheVPNLogin/SignInChoice.swift, Sources/CheVPNLogin/SecureFill.swift, Sources/VPNCore/AutoLogin.swift, README.md, docs/security.md, docs/compatibility.md, CHANGELOG.md
  - New: (none)
  - Removed: (none)
