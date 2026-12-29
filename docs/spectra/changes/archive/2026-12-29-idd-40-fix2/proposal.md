## Problem

The second look at issue #40 found that an installation could remove the copy of another one that was still running, when the layout had been built more than an hour before.

## Root Cause

A copy has the date of what was copied.

## Proposed Solution

- Copy into a new directory, and look at the date of that one.

## Non-Goals

- Another age.

## Success Criteria

- The new part of the test passes, and fails without the change.
- `make test` passes.

## Impact

- Affected specs: packaging
- Affected code:
  - Modified: Sources/Packaging/Links.swift, Tests/PackagingTests/PackagingTests.swift
  - New: (none)
  - Removed: (none)
