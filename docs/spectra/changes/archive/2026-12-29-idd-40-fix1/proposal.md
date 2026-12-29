## Problem

The verification of issue #40 found that the version was still switched when the link of the command could not be written, that an interrupted installation left a copy for good, and that no requirement named an empty name in an archive.

## Root Cause

Whether a place is free does not say whether it can be written; the copy was removed only by the installation itself.

## Proposed Solution

- Make the link of the command first.
- Remove old copies at the next installation.
- Name the empty name.

## Non-Goals

- Taking back a copy that is complete.

## Success Criteria

- The new tests pass, and fail without the changes.
- `make test` passes.

## Impact

- Affected specs: packaging
- Affected code:
  - Modified: Sources/Packaging/Links.swift, Tests/PackagingTests/PackagingTests.swift, Tests/VPNCoreTests/PluginTests.swift, README.md, CHANGELOG.md
  - New: (none)
  - Removed: (none)
