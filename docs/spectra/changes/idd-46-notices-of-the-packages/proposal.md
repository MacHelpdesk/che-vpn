## Problem

The programs contain the code of other packages, and neither a release nor an installation had their licences and notices, which those licences ask for.

## Root Cause

Only the licence of Che VPN itself was put into the application.

## Proposed Solution

- Write the licences and notices of all pinned packages into the application, anew for every layout.
- Stop when a text cannot be had.
- Keep the licence of libyaml here: Yams contains that library without its licence.

## Non-Goals

- Finding out which package a program really links.
- Finding code of others in a package that does not say so.

## Success Criteria

- The new tests pass.
- `make test` passes.

## Impact

- Affected specs: packaging
- Affected code:
  - Modified: Sources/Packaging/Layout.swift, Tests/PackagingTests/PackagingTests.swift, README.md, CHANGELOG.md
  - New: Sources/Packaging/Notices.swift, Resources/notices/yams/libyaml.txt
  - Removed: (none)
