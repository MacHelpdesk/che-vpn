## Problem

The review of the launcher and the packaging left narrow cases: a tool that a killed step of a release left running could reach the directory of the next one, `make install` took a path apart by characters and the launcher by bytes, and two tests did not show what they said.

## Root Cause

The directories of the steps had fixed names, and to Swift a slash with an accent after it is not a slash.

## Proposed Solution

- Give each step a directory of its own.
- Take paths apart by bytes.
- Name the limits that stay.

## Non-Goals

- A mover that is stopped for more than a second before it has its name.
- An empty directory left by a signal right after it was made.

## Success Criteria

- The new tests pass, and fail without the changes.
- `make test` passes.

## Impact

- Affected specs: packaging
- Affected code:
  - Modified: Sources/Packaging/Links.swift, Sources/Packaging/Release.swift, Tests/PackagingTests/PackagingTests.swift, Tests/VPNCoreTests/PluginTests.swift, docs/security.md
  - New: (none)
  - Removed: (none)
