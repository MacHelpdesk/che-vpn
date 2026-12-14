## Problem

When Che VPN resumes an established session after a network drop and the gateway refuses the resumption before the network plan is requested, the failure is still `gatewayDenied` with the next action `check_policy`. The gateway refuses in this way when it invalidated the session while the link was down: with an HTTP 401 or 403 on the upgrade request, or during the EAP exchange that presents the stored session grant. The person then sees the message that issue #3 reports, although signing in again is what restores the connection.

## Root Cause

`PulseSession.resume` in Sources/NativePulse/Authentication.swift runs `negotiate`, `startAuthentication` and `finishAuthentication` again. Each raises the sign-in refusal error on a refusal, and `resume` passes it through unchanged. Only a 0x93 frame at the plan request was reclassified by the previous change.

## Proposed Solution

In `resume`, convert the sign-in refusal error raised by any step of the resumption into the session-ended error with no error type. The session was established, so a refusal of its stored grant means the gateway no longer honours that session. This follows the maintainer's decision recorded on issue #3 on 2026-12-15 and supersedes the Non-Goal of change idd-3-fix1 that kept an HTTP 401 or 403 while resuming as `gatewayDenied`. A refusal during the first sign-in is untouched, because `resume` is the only place that converts.

## Non-Goals (optional)

- Other errors raised while resuming (an additional authentication challenge, a device check, a changed network plan) keep their own failure codes.
- A 0x93 frame during the first tunnel setup (issue #4).

## Success Criteria

- Resuming with a gateway that answers the upgrade request with HTTP 403 raises the session-ended error with no error type (Tests/NativePulseTests/RecoveryTests.swift).
- Resuming with a gateway that answers the stored grant with an EAP failure raises the session-ended error with no error type.
- A first connection answered with HTTP 403 still raises the sign-in refusal error.
- `make test` passes.

## Impact

- Affected specs: session-termination
- Affected code:
  - Modified: Sources/NativePulse/Authentication.swift, Tests/NativePulseTests/RecoveryTests.swift, README.md
  - New: none
  - Removed: none
