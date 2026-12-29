## Problem

The last step of a release failed when it ran right after the notarization: the ticket of `che-vpn`, which cannot be attached, is looked up at Apple and can be missing there for some minutes. The message looked as if the notarization had failed.

## Root Cause

The first lookup decided.

## Proposed Solution

- The last step looks again, every 30 seconds for at most 15 minutes, and says why.

## Non-Goals

- Waiting in `release-verify` and in the launcher: what they check was published long before.

## Success Criteria

- The new test passes.
- `make test` passes.

## Impact

- Affected specs: packaging
- Affected code:
  - New: (none)
  - Modified: Sources/Packaging/Release.swift, Tests/PackagingTests/PackagingTests.swift, README.md
  - Removed: (none)
