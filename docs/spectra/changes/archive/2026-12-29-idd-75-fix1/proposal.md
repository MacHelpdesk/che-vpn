## Problem

The verification of issue #75 found that a network that goes away during the waiting time of an attempt still costs that attempt, and that tests which lose the transport had come to depend on the network of the machine they run on.

## Root Cause

The network was looked at once, before the waiting time, and the look could not be replaced.

## Proposed Solution

- Look again after the waiting time.
- The look is a parameter with the real one as its default.

## Non-Goals

- A network that goes away during the attempt itself.

## Success Criteria

- The new test passes, and fails without the second look.
- `make test` passes.

## Impact

- Affected specs: connection-recovery
- Affected code:
  - Modified: Sources/CheVPNLogin/Tunnel.swift, Tests/LoginTests/ScopeTests.swift, Tests/LoginTests/RecoveryTests.swift
  - New: (none)
  - Removed: (none)
