## Problem

The first verification of issue #73 found that the program does what was asked for, and that the specification does not say all of it. The dialog calls a connection that ends with `settingsChanged` ended, while the specification keeps that title for three other codes. The next action of the new failure is stated nowhere. Settings that differ and are also not accepted, such as an MTU above 9000, still end with the old text about the virtual network interface. One row of an Example was checked by comparing two plans, not by a recovery.

## Root Cause

The settings of a recovery are checked for their limits before they are compared. The other items are left-overs of the change before.

## Proposed Solution

- At a recovery, settings that are not accepted end the connection with `settingsChanged`. At the first set-up they keep `configurationFailed`.
- The specification states the title, the next action, that no further attempt follows, and what the privileged program does when no settings follow a request.
- The tests let a recovery decide every row, and follow `settingsChanged` through the recovery loop.
- In docs/security.md the reason for giving the network back stands next to it again.

## Non-Goals

- Another failure for settings that are not accepted at the first set-up.

## Success Criteria

- The tests of the Examples pass.
- `make test` passes.

## Impact

- Affected specs: connection-recovery, session-termination
- Affected code:
  - Modified: Sources/NativePulse/Authentication.swift, Sources/NativePulse/NetworkLease.swift, Tests/NativePulseTests/RecoveryTests.swift, Tests/NativePulseTests/NetworkControlTests.swift, Tests/LoginTests/RecoveryTests.swift, docs/security.md
  - New: (none)
  - Removed: (none)
