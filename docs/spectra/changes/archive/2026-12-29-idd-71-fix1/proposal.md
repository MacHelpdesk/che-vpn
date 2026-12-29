## Problem

The verification of issue #71 found that no test covered a next session that takes the sign-in, which is what the issue asks for, or that nothing is opened again once the gateway has answered.

## Root Cause

Every row of the Example ended before that.

## Proposed Solution

- Two more rows.

## Non-Goals

- Another behaviour.

## Success Criteria

- `make test` passes.

## Impact

- Affected specs: tunnel-start
- Affected code:
  - Modified: Tests/LoginTests/ScopeTests.swift
  - New: (none)
  - Removed: (none)
