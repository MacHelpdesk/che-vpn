## Problem

The verification of issue #46 found that a package without its own licence was accepted when it had a notice or the licence of code in it, that a licence behind a link was left out, and that the specification was not exact about the names.

## Root Cause

Any file that was found counted as the licence.

## Proposed Solution

- Ask for a licence at the top of the package.
- Refuse a link in place of a text.
- Read a directory `LICENSES`.
- Say the names exactly.

## Non-Goals

- Checking which packages the programs were built from.

## Success Criteria

- The new rows of the tests pass, and fail without the change.
- `make test` passes.

## Impact

- Affected specs: packaging
- Affected code:
  - Modified: Sources/Packaging/Notices.swift, Tests/PackagingTests/PackagingTests.swift, README.md
  - New: (none)
  - Removed: (none)
