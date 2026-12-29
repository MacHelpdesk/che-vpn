## Problem

The three attempts to resume a session are also made while the computer has no network. After about one and a half minutes without a network they are used up, and the person has to sign in again although the gateway would take the session back (issue #75).

## Root Cause

The attempts follow a timetable alone.

## Proposed Solution

- Before each attempt, wait until the system reports a network. The wait uses up no attempt.
- It ends after 10 minutes, which only count while the computer is awake, and when the person disconnects.

## Non-Goals

- More attempts, or other waiting times, when there is a network.
- Whether the gateway can be reached: that is what an attempt finds out.

## Success Criteria

- The new tests pass, and fail without the wait.
- `make test` passes.

## Impact

- Affected specs: connection-recovery
- Affected code:
  - Modified: Sources/CheVPNLogin/Tunnel.swift, Tests/LoginTests/RecoveryTests.swift, README.md, docs/security.md, CHANGELOG.md
  - New: Sources/CheVPNLogin/NetworkPresence.swift
  - Removed: (none)
