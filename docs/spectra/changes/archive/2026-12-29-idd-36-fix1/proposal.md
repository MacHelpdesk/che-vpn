## Problem

The verification of issue #36 found that no test went through the last step itself, that the time a lookup takes did not count, and that the reason of codesign was shown only at the end.

## Root Cause

The wait was tested on its own, and it counted its pauses.

## Proposed Solution

- Test the whole step, with a clock of the test.
- Count the time that passes.
- Show the reason at once.

## Non-Goals

- Another limit.

## Success Criteria

- The tests fail when the step does not wait.
- `make test` passes.

## Impact

- Affected specs: packaging
- Affected code:
  - Modified: Sources/Packaging/Release.swift, Tests/PackagingTests/PackagingTests.swift, CHANGELOG.md
  - New: (none)
  - Removed: (none)
