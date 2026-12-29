## Problem

The verification of issue #64 found that a limited connection whose scope holds the address of the gateway was still not resumed at another address, and ended with `configurationFailed`.

## Root Cause

The narrowed ranges had the address of the gateway cut out already, so they were other ranges when that address was another one, and the privileged program refused them.

## Proposed Solution

- Keep the address of the gateway apart from the ranges of a limited connection.
- Say which incomplete answers are meant, and correct three comments.

## Non-Goals

- The form of the settings: the program before reads these ranges and takes the address out as well.

## Success Criteria

- The new rows of the test fail without the change.
- `make test` passes.

## Impact

- Affected specs: connection-recovery
- Affected code:
  - Modified: Sources/NativePulse/Configuration.swift, Tests/NativePulseTests/NetworkControlTests.swift
  - New: (none)
  - Removed: (none)
