## Problem

The last look at issue #20 found that the replies of the phase `recovering` were not tested, that the new message of `transportError` still said that something had broken, and that two sentences named one exception where there are two.

## Root Cause

The test took the phase away from the row that was meant to have it; the sentences were not read against each other.

## Proposed Solution

- A row of its own for a record without a phase.
- A message that holds in every case.
- Name the exceptions.

## Non-Goals

- Another behaviour.

## Success Criteria

- `make test` passes.

## Impact

- Affected specs: session-termination
- Affected code:
  - Modified: Sources/VPNCore/API.swift, Tests/VPNCoreTests/SessionTests.swift
  - New: (none)
  - Removed: (none)
