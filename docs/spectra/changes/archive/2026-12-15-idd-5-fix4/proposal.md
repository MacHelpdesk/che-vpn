## Problem

The last verify round of issue #5 found that the timing tests did not make sure relay was waiting when they let a frame arrive: with a delayed sender task the frame could take the path where the reader finishes first, and the rows would pass without the wait being exercised. It also found that no test used the default waiting time, that the row of a late frame was only 300 ms past the waiting time, that three rows used an error the real stream never raises when sending, and that README said a reset connection is reported without waiting.

## Root Cause

The tests ordered events by the moment the test stream recorded for the failed send, which comes before relay has seen the error.

## Proposed Solution

- `relay` takes an optional closure and calls it when it starts to wait. The tests let frames arrive, and cancel, only after it was called.
- One row calls relay without a waiting time and checks that the shipped 500 ms apply.
- The late frame arrives 2000 ms after the wait started; the rows of the unsupported frame, the late frame and the cancellation use the transport failure.
- README separates the reset case from the cases that do not wait. The requirement names two more known limitations.

## Non-Goals (optional)

- A controllable clock: the remaining timing rows compare against bounds that leave at least 300 ms of room on each side.
- Send failures the stream reports as a timeout or a certificate error (issue #18).

## Success Criteria

- The rows of `send failure followed by an end-of-session frame` pass three times in a row, and fail when relay does not call the closure (Tests/NativePulseTests/DataPlaneTests.swift).
- `make test` passes.

## Impact

- Affected specs: session-termination
- Affected code:
  - Modified: Sources/NativePulse/DataPlane.swift, Tests/NativePulseTests/DataPlaneTests.swift, README.md
  - New: none
  - Removed: none
