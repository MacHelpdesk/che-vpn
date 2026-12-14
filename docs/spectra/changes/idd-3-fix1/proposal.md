## Problem

The first verify round of issue #3 found three gaps in the session-termination change. The parser of the gateway's end-of-session frame rejects numbers longer than nine digits, although the spec sets no limit, so `errorType=0000000006` is read as absent and the replaced-session case is routed to `retry`. A session that the gateway ends while Che VPN is resuming it after a network drop is still reported as `gatewayDenied`. And every error type other than 6 and 8 is dropped after classification, so the person, `vpn_status` and the maintainers cannot see what the gateway sent.

## Root Cause

`SessionEnd.errorType` in Sources/NativePulse/DataPlane.swift reads at most ten bytes after the prefix and refuses more than nine digits. `PulseSession.receivePlan` in Sources/NativePulse/Configuration.swift throws the sign-in refusal error for a 0x93 frame, and `resume` calls it for a session that was already established. `Tunnel.failure` in Sources/CheVPNLogin/Tunnel.swift maps the error type to a failure code, and `Failure` has no payload, so the number is not stored anywhere.

## Proposed Solution

Read every decimal digit and treat a value that does not fit in an unsigned 32-bit integer as absent. Let `receivePlan` know it runs while resuming an established session and, in that case, raise the session-ended error with the parsed error type. Carry the error type next to the failure code into stored session state, into the status payload as `gateway_error_type`, and into the diagnostic line of the failure dialog. This removes each cause where it originates.

## Non-Goals (optional)

- A 0x93 frame received during the first tunnel setup of a session that was never connected keeps its current handling (issue #4).
- An HTTP 401 or 403 answered while resuming keeps its current handling.
- The order in which a send error and a received 0x93 are reported when the gateway closes the link immediately after the frame.

## Success Criteria

- `errorType=0000000006` is read as 6 and `errorType=4294967296` as absent (Tests/NativePulseTests/DataPlaneTests.swift).
- Resuming a session whose gateway answers the plan request with a 0x93 frame of `errorType=8` raises the session-ended error with error type 8 (Tests/NativePulseTests/RecoveryTests.swift).
- A failed session stored with error type 7 reports `gateway_error_type` 7 in its status, and a failed session without one has no such field (Tests/VPNCoreTests).
- The diagnostic line of the dialog for `sessionEnded` with error type 7 reads `sessionEnded (7) · pulse` (Tests/LoginTests/LoginTests.swift).
- `make test` passes.

## Impact

- Affected specs: session-termination
- Affected code:
  - Modified: Sources/NativePulse/DataPlane.swift, Sources/NativePulse/Configuration.swift, Sources/NativePulse/Authentication.swift, Sources/CheVPNLogin/Tunnel.swift, Sources/CheVPNLogin/Entry.swift, Sources/VPNCore/Session.swift, Tests/NativePulseTests/DataPlaneTests.swift, Tests/NativePulseTests/RecoveryTests.swift, Tests/LoginTests/LoginTests.swift, Tests/VPNCoreTests/SessionTests.swift, scripts/test_mcp.py, README.md
  - New: none
  - Removed: none
