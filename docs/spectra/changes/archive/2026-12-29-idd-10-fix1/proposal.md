## Problem

The verification of issue #10 found that a notice that comes while the sign-in window is open is read only after the sign-in and then reported as an end after it, which the README said otherwise.

## Root Cause

Nothing reads the session while the person signs in.

## Proposed Solution

- Say so in the README and the specification.

## Non-Goals

- Reading the session while the window is open.

## Success Criteria

- `make test` passes.

## Impact

- Affected specs: session-termination
- Affected code:
  - Modified: README.md, Sources/NativePulse/Session.swift, Tests/NativePulseTests/NetworkControlTests.swift
  - New: (none)
  - Removed: (none)
