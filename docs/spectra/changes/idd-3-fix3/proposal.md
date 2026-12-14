## Problem

When Che VPN resumes an established session and the gateway does not accept the stored session grant, the gateway can answer with a fresh sign-in challenge instead of a refusal. Che VPN then reports `additionalAuthentication` with the next action `check_policy`, although signing in again is what restores the connection. Other Pulse clients treat a reconnect answered without a new grant as the stored grant not being accepted, so this is a usual way for a gateway to turn down an expired session.

## Root Cause

`PulseSession.resume` in Sources/NativePulse/Authentication.swift converts only the sign-in refusal error into the session-ended error. A fresh challenge makes `EAP.inspect` or `finishAuthentication` raise the additional-authentication error, which `resume` passes through. Change idd-3-fix2 listed this case as a Non-Goal, which does not follow the maintainer's decision of 2026-12-15 that a turned-down resumption is always reported as `sessionEnded`.

## Proposed Solution

In `resume`, also convert the additional-authentication error into the session-ended error with no error type. This supersedes the first Non-Goal of change idd-3-fix2 for that error. A device check requested while resuming and a changed network plan keep their own failure codes: they are not the gateway turning down the stored grant.

## Non-Goals (optional)

- A device check requested while resuming keeps `hostCheckRequired`.
- A changed network plan while resuming keeps `configurationFailed`.
- A fresh challenge during a first sign-in keeps `additionalAuthentication`.

## Success Criteria

- Resuming with a gateway that answers the stored grant with a fresh challenge raises the session-ended error with no error type, and the stored grant is not sent a second time (Tests/NativePulseTests/RecoveryTests.swift).
- A first sign-in answered with a fresh challenge still raises the additional-authentication error.
- The status tool returns `gateway_error_type` 6 and `next_action` `review_failure` for a session recorded as `sessionReplaced` with error type 6 (Tests/VPNCoreTests/APITests.swift).
- `make test` passes.

## Impact

- Affected specs: session-termination
- Affected code:
  - Modified: Sources/NativePulse/Authentication.swift, Tests/NativePulseTests/RecoveryTests.swift, Tests/VPNCoreTests/APITests.swift, README.md
  - New: none
  - Removed: none
