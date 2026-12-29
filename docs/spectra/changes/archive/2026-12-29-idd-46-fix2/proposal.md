## Problem

The second look at issue #46 found that a notice in a directory for licences counted as the licence, that files further down in such a directory were left out, and that the specification did not name every spelling.

## Root Cause

Only the directory right above a file was looked at.

## Proposed Solution

- Look at every directory above a file.
- A notice or a readme is no licence, wherever it is.

## Non-Goals

- Another list of names.

## Success Criteria

- The new rows of the tests pass, and fail without the change.
- `make test` passes.

## Impact

- Affected specs: packaging
- Affected code:
  - Modified: Sources/Packaging/Notices.swift, Tests/PackagingTests/PackagingTests.swift
  - New: (none)
  - Removed: (none)
