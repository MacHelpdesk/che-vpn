## Problem

A VPN connection that was established and carrying traffic is ended by the gateway. Che VPN reports it with the failure code `gatewayDenied`, the text "the gateway did not accept this tunnel authentication; confirm which connection methods this entry supports", and the next action `check_policy`. The dialog title says the connection could not be completed. The entry had connected successfully hours earlier, so the advice sends the person to investigate compatibility when a new sign-in is what is needed. An AI caller that reads `check_policy` stops retrying and asks the person to confirm policy.

Observed once on 2026-12-14: a session failed 3 hours 1 minute after it was created, in phase `online`, with no sleep or wake in between (issue #3).

## Root Cause

`PulseSession.incoming` in Sources/NativePulse/DataPlane.swift throws `PulseError.denied` for an incoming Juniper frame of type 0x93 and never reads its payload. `PulseError.denied` is also thrown for four sign-in stage refusals, and `Tunnel.failure` in Sources/CheVPNLogin/Tunnel.swift maps every `denied` to `Failure.gatewayDenied`. A frame that ends an established session is therefore indistinguishable from a refusal to sign in. The payload, which other Pulse clients read as the text `errorType=<decimal> errorString=<text>`, carries the reason and is discarded.

## Proposed Solution

Read the 0x93 payload in the data plane and throw a distinct error that carries the optional numeric `errorType`. Map it to three new failure codes: `sessionTimedOut` (errorType 8), `sessionReplaced` (errorType 6) and `sessionEnded` (any other number, or a payload that does not match the format). `gatewayDenied` stays reserved for sign-in stage refusals. Each new code gets its own message and next action, and the failure dialog uses a title that says the connection ended. The server-supplied `errorString` is never shown, stored or returned. This removes the root cause: the frame is classified by what it is, and its reason is used.

## Non-Goals (optional)

- A 0x93 frame received while the tunnel is still being set up (Sources/NativePulse/Configuration.swift) keeps its current handling.
- Automatic re-sign-in after a session ends. The person still signs in again.
- Confirming the gateway's session time limit. That is a question for the service operator.

## Success Criteria

- A synthetic 0x93 frame with `errorType=8` received by the data plane yields the failure `sessionTimedOut` with next action `retry` (Swift tests in Tests/NativePulseTests and Tests/LoginTests).
- `errorType=6` yields `sessionReplaced` with next action `review_failure`; `errorType=7` and a payload that does not match the format yield `sessionEnded` with next action `retry`.
- `Tunnel.failure(PulseError.denied)` is still `gatewayDenied`.
- No message, status payload or stored state contains the `errorString` text of a test frame.
- `swift test` passes.

## Impact

- Affected specs: session-termination
- Affected code:
  - Modified: Sources/NativePulse/Wire.swift, Sources/NativePulse/DataPlane.swift, Sources/CheVPNLogin/Tunnel.swift, Sources/CheVPNLogin/Entry.swift, Sources/VPNCore/Session.swift, Sources/VPNCore/API.swift, Tests/NativePulseTests/DataPlaneTests.swift, Tests/LoginTests/LoginTests.swift, Tests/VPNCoreTests/SessionTests.swift, README.md
  - New: none
  - Removed: none
