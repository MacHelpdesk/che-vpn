## Problem

When the gateway ends a session it sends a Juniper frame of type 0x93 and may close the connection right after. If Che VPN is sending a packet at that moment, the send fails with a transport error before the reader has read the frame that already arrived. The transport error is treated as a short network drop, so Che VPN tries to resume and reports the outcome of the resumption, not the reason the gateway gave.

## Root Cause

`PulseSession.relay` in Sources/NativePulse/DataPlane.swift waits for the first of its two child tasks to finish and throws that task's error. Nothing lets the reader finish with data that has already arrived.

## Proposed Solution

When the sender of `relay` fails first with a transport error (`disconnected` or `transport`), wait a short grace period of 500 milliseconds for the other child task. If the reader raises the session-ended error within that period, `relay` throws it. In every other case (the period ends, or the other task raises a different error) `relay` throws the first error, as before.

## Non-Goals (optional)

- A connection that was reset so that the data already sent by the gateway cannot be read: the transport error is still reported.
- Any other error than `disconnected` or `transport` of the sender, and any error of the reader that comes first: reported at once, as before.
- Behaviour against a real gateway is not tested: whether the network layer still delivers data that had arrived once a send has failed cannot be shown offline.

## Success Criteria

- A send that fails, followed within the grace period by an end-of-session frame, makes `relay` throw the session-ended error with the parsed error type (Tests/NativePulseTests/DataPlaneTests.swift).
- A send that fails with nothing arriving afterwards makes `relay` throw the transport error, after the grace period.
- `make test` passes.

## Impact

- Affected specs: session-termination
- Affected code:
  - Modified: Sources/NativePulse/DataPlane.swift, Tests/NativePulseTests/DataPlaneTests.swift, README.md
  - New: none
  - Removed: none
