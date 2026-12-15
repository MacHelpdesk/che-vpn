## Problem

The third verify round of issue #5 found that a session-ended error the reader recorded before the deadline could still lose to the timer child, because relay awaited the group once and took whichever child finished first; and that the test of the decision function did not protect how relay used it. Two earlier rounds had found other gaps in the same comparison of moments.

## Root Cause

Deciding by comparing recorded moments leaves a gap wherever a moment is taken at one place and the result is used at another. Each fix moved the gap.

## Proposed Solution

Stop comparing moments. The reader records an end-of-session frame in the session before it raises the error. When the wait is over, relay reports the recorded end of session if there is one, and the transport error of the sender otherwise. The timer only bounds the wait. `PulseSession.afterSendFailure`, the reader's wrapper type and the Example `decision after a send failure` are removed.

## Non-Goals (optional)

- A session-ended frame read after the waiting time has passed but before relay returns is used. It is a real end of session, so reporting it is correct.
- Send failures the stream reports as a timeout or a certificate error (issue #18).
- A test against a real gateway.

## Success Criteria

- The rows of the Example `send failure followed by an end-of-session frame` and `errors reported without waiting` pass with a waiting time of 1000 ms, three runs in a row (Tests/NativePulseTests/DataPlaneTests.swift).
- Removing the line that records the frame, or the line that reports it, makes those rows fail.
- `make test` passes.

## Impact

- Affected specs: session-termination
- Affected code:
  - Modified: Sources/NativePulse/DataPlane.swift, Sources/NativePulse/Session.swift, Tests/NativePulseTests/DataPlaneTests.swift, README.md, CHANGELOG.md
  - New: none
  - Removed: none
