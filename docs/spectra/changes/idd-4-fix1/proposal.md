## Problem

Change idd-4-first-setup-end-of-session made a 0x93 frame of a first tunnel setup raise the session-ended error. The stored status of such a session now carries `gateway_error_type`, and its next action is `retry` or `review_failure`. Two requirements of the spec still speak of an established session only, so no requirement states this behaviour (verify round 1 of issue #4, finding 1). The Purpose and one scenario have the same narrow wording.

## Root Cause

The first change modified the two requirements whose Examples changed and left the requirements whose text alone had to widen.

## Proposed Solution

- Widen "Ended sessions map to their own failure codes and next actions" and "The gateway error type is kept with the failure" to a session that fails with the session-ended error whether or not it had been established.
- Reword the scenario of the network plan request so that it names a first tunnel setup as well as a resumption.
- Make the `established` argument of `Tunnel.failed` required, so that a caller cannot leave it out by accident.
- Add the missing check of `Tunnel.conclude` when restoring the network settings fails, and update three doc comments.

## Non-Goals (optional)

- A test that runs `runSession` through a first tunnel setup: it needs the privileged helper.
- The wording of the failure messages for a session that never connected.

## Success Criteria

- The spec states that the error type is stored and reported for a first tunnel setup as well.
- `Tunnel.failed` cannot be called without saying whether the session had been established.
- `make test` passes.

## Impact

- Affected specs: session-termination
- Affected code:
  - Modified: Sources/CheVPNLogin/Tunnel.swift, Sources/CheVPNLogin/Entry.swift, Sources/VPNCore/Session.swift, Sources/NativePulse/Wire.swift, Tests/LoginTests/LoginTests.swift, Tests/VPNCoreTests/APITests.swift
  - New: none
  - Removed: none
