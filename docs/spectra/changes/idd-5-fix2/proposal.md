## Problem

Verify round 2 of issue #5 found: the deadline was counted from the moment relay's sending side caught the error while the spec said the moment the send failed; the decision compared the deadline with the moment the reader's error was picked up, so a frame read in time could be dropped when the parent task resumed late, against the Example and README; no test protected the deadline logic; the timing tests could fail on a busy machine and did not stop relay before closing its sockets when they ended early; README limited "not tested against a real gateway" to the reset case.

## Root Cause

The decision read the clock when the result was picked up, which a test cannot control, and the tests ordered and measured by polling.

## Proposed Solution

- The reader records the moment it raises an error. `PulseSession.afterSendFailure(_:deadline:reader:)` decides from the sender's error, the deadline and the reader's error with its moment; it reads no clock. The deadline is computed once and used for the timer and the decision.
- `relay` takes the waiting time as a parameter with the shipped 500 ms as default, so the timing tests can run with 1000 ms and bounds that leave room.
- The test stream records the moment of the failed send; every exit of the test helper cancels and awaits relay before the sockets are closed.
- The requirement states where the deadline is counted from, that the reader's moment decides, and that a cancelled transfer does not wait.

## Non-Goals (optional)

- Carrying the moment of the failure up from the transport: the requirement now states the moment the sending side catches the error, and names the difference as a known limitation.
- Send failures the real stream classifies as a timeout or a certificate error (issue #18).
- A test against a real gateway.

## Success Criteria

- `afterSendFailure` returns the error of each row of the Example `decision after a send failure` (Tests/NativePulseTests/DataPlaneTests.swift).
- The timing rows pass with a waiting time of 1000 ms, three runs in a row.
- `make test` passes.

## Impact

- Affected specs: session-termination
- Affected code:
  - Modified: Sources/NativePulse/DataPlane.swift, Tests/NativePulseTests/DataPlaneTests.swift, README.md, CHANGELOG.md
  - New: none
  - Removed: none
