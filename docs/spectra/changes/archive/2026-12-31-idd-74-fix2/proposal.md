## Problem

The second verification of issue #74 found that the disconnect during an attempt to resume the session was tested beside the steps that make it, and that the specification contradicted itself about the last attempt.

## Root Cause

The test called the session itself.

## Proposed Solution

- Test it through the steps of a connection.
- Say that the end of the time for an attempt is never told.

## Non-Goals

- Telling the gateway after the last attempt: its connection is given up with the attempt.

## Success Criteria

- The test fails when the hook is taken out.
- `make test` passes.

## Impact

- Affected specs: session-termination
- Affected code:
  - Modified: Sources/NativePulse/Wire.swift, Tests/LoginTests/ScopeTests.swift
  - New: (none)
  - Removed: (none)
