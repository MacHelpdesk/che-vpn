## Problem

The person has to press two buttons for a login that is in the keychain already, at every connection.

## Root Cause

The window fills in the login only when asked, and never sends it.

## Proposed Solution

- The person can allow it for a site, in the dialog that confirms the site.
- Send at most one login, and record it before it is sent.
- Wait for the person when an AI tool asked for the connection.

## Non-Goals

- Signing in without the web page: the gateway accepts only what the page gives.
- Filling in a code, or choosing a way to verify.

## Success Criteria

- The new tests fail when one of the limits is taken out.
- `make test` passes.

## Impact

- Affected specs: auto-login, keychain-fill
- Affected code:
  - Modified: Sources/CheVPNLogin/Entry.swift, Sources/CheVPNLogin/SecureFill.swift, Sources/VPNCore/API.swift, Sources/VPNCore/Command.swift, Sources/VPNCore/Session.swift, Sources/VPNCore/Store.swift, Tests/VPNCoreTests/ServeTests.swift, README.md, CHANGELOG.md, docs/security.md
  - New: Sources/CheVPNLogin/SignIn.swift, Sources/CheVPNLogin/SignInChoice.swift, Sources/VPNCore/AutoLogin.swift, Tests/LoginTests/SignInTests.swift, Tests/VPNCoreTests/AutoLoginTests.swift
  - Removed: (none)
