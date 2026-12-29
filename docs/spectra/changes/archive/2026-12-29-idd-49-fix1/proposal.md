## Problem

The verification of issue #49 found that the directory of the first step of a release had no test, and that the description of a known limit promised more than the launcher does.

## Root Cause

The first step stops for programs of one kind of Mac before it reaches that part, and the tests had no others.

## Proposed Solution

- Test it with programs for both kinds of Mac.
- Say what can be left.

## Non-Goals

- Another behaviour of the launcher.

## Success Criteria

- The test fails when the first step works under the fixed name.
- `make test` passes.

## Impact

- Affected specs: packaging
- Affected code:
  - Modified: Sources/Packaging/Release.swift, Tests/PackagingTests/PackagingTests.swift, docs/security.md
  - New: (none)
  - Removed: (none)
