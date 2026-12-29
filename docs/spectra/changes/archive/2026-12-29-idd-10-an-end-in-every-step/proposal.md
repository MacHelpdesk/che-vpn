## Problem

When the gateway ends an established session while it is being resumed, only the request for the network settings reads its notice. In the version exchange the same notice is reported as an incompatible version, and in the authentication as an incompatible protocol, with a next action that does not help (issue #10). On a first connection the same happens in the authentication after the person has signed in.

## Root Cause

Each step looked only for the answer it expects.

## Proposed Solution

- One function reads the answer of every step before the request for the settings, and takes the notice for the end of the session: at every step of a resumption, and on a first connection once the sign-in was handed over.
- README and changelog say so.

## Non-Goals

- A notice before the sign-in of a first connection: there is no session yet that could end, so the codes of that step stay.

## Success Criteria

- The tests of the Example fail when a step does not read the notice.
- `make test` passes.

## Impact

- Affected specs: session-termination
- Affected code:
  - Modified: Sources/NativePulse/Session.swift, Sources/NativePulse/Authentication.swift, Tests/NativePulseTests/RecoveryTests.swift, README.md, CHANGELOG.md
  - New: (none)
  - Removed: (none)
