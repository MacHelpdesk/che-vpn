## Problem

The review of issue #62 after its merge found that withdrawing and applying the settings again had 30 seconds while the set-up has 60. With many hundreds of routes on a busy Mac a connection could be set up and then ended with `configurationFailed` at the first loss. The changelog also still said that a changed address of the gateway cannot be recovered, which issue #64 changed.

## Root Cause

The two limits were written in two places.

## Proposed Solution

- Use one limit for the set-up and for every later request.
- Correct the changelog.

## Non-Goals

- Fewer programs of the system for each route.

## Success Criteria

- The new test fails without the change.
- `make test` passes.

## Impact

- Affected specs: connection-recovery
- Affected code:
  - Modified: Sources/NativePulse/NetworkLease.swift, Sources/CheVPNLogin/Tunnel.swift, Tests/NativePulseTests/NetworkControlTests.swift, CHANGELOG.md
  - New: (none)
  - Removed: (none)
