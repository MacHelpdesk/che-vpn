## Problem

The specification of issue #45 did not say what lifts the pause when two sites are allowed.

## Root Cause

It spoke of one site.

## Proposed Solution

- Say that it has to be switched off on every site, and test it.

## Non-Goals

- Lifting the pause when one site is taken back.

## Success Criteria

- `make test` passes.

## Impact

- Affected specs: auto-login
- Affected code:
  - Modified: Tests/VPNCoreTests/AutoLoginTests.swift, README.md, docs/security.md
  - New: (none)
  - Removed: (none)
