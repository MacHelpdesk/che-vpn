## Problem

The first verification of issues #26 and #47 found two sentences of the specification that are not exact or not tested. A request that the client cancels stays without an answer, as the protocol says. That a wait looks again every 350 milliseconds was written and not tested.

## Root Cause

The sentences were written for the usual case.

## Proposed Solution

- Except a request that the client cancels.
- The test looks at each sleep of a wait.

## Non-Goals

- Any change of the program.

## Success Criteria

- The test fails when a wait looks again after one second.
- `make test` passes.

## Impact

- Affected specs: mcp-tools
- Affected code:
  - Modified: Tests/VPNCoreTests/WaitTests.swift
  - New: (none)
  - Removed: (none)
