## Problem

The review of the packaging left some inconsistencies: an installation switched the version before it found out that the link of the command could not be made, a copy had the name of a version before it was complete, the check of the layout followed a link and then read the permissions of the link, an empty name in an archive was dropped, and a disk that a program on this computer offers with NFS counted as one that keeps owners.

## Root Cause

The steps and the readings were written at different times.

## Proposed Solution

- Look at both links first.
- Copy and check under a name of its own.
- Accept only a regular file as a program.
- Read an empty line as a name.
- Refuse NFS from this computer.

## Non-Goals

- A lock between `make install` and the launcher.
- NFS from another computer: its server is believed.

## Success Criteria

- The new tests pass, and fail without the changes.
- `make test` passes.

## Impact

- Affected specs: claude-code-plugin, packaging
- Affected code:
  - Modified: Sources/Packaging/Links.swift, Sources/Packaging/BundleCheck.swift, Sources/Packaging/Release.swift, plugin/scripts/serve.sh, Tests/PackagingTests/PackagingTests.swift, Tests/VPNCoreTests/PluginTests.swift, README.md, CHANGELOG.md
  - New: (none)
  - Removed: (none)
