## Problem

Verify round 1 of issue #5 found that the waiting time of change idd-5-end-notice-before-send-error was not a real deadline: the timer started only when its child task was scheduled, and a session-ended error raised by the reader after the 500 milliseconds was still used whenever it was picked up before the timer. The tests did not make sure that the sender had failed before the end-of-session frame arrived, did not bound the waiting time from either side, and the remaining limitation (a reset connection, no test against a real gateway) was written only in the archived proposal.

## Root Cause

The waiting time was implemented as a relative sleep of a new child task and never compared with the moment at which the reader's error was raised. The tests ordered the events with a fixed sleep.

## Proposed Solution

- The moment the send failed is recorded with the error. The deadline is that moment plus 500 milliseconds; the timer sleeps until the deadline, and a session-ended error is used only when it is picked up before the deadline.
- The test stream counts failed sends; the tests wait for the first one before anything else arrives and measure from that moment. They check that the wait is neither skipped nor much longer than 500 milliseconds, and that a frame arriving after 700 milliseconds is not used.
- The spec and README state the remaining limitation.

## Non-Goals (optional)

- A deterministic test of the case where the reader's error is raised just after the deadline but picked up before the timer: it depends on scheduling and cannot be reproduced offline.
- Send failures that the real stream classifies as a timeout or a certificate error: they are not transport errors and are reported at once, as before.

## Success Criteria

- With nothing arriving, the transport error is reported no earlier than 450 milliseconds and no later than 1500 milliseconds after the failed send (Tests/NativePulseTests/DataPlaneTests.swift).
- An end-of-session frame arriving 700 milliseconds after the failed send does not change the reported error.
- `make test` passes.

## Impact

- Affected specs: session-termination
- Affected code:
  - Modified: Sources/NativePulse/DataPlane.swift, Tests/NativePulseTests/DataPlaneTests.swift, README.md
  - New: none
  - Removed: none
