## Problem

`che-vpn install` looked only at the permissions of the folder, not at its access rules and its owner. The launcher of the plugin looks at all three, `make install` did not.

## Root Cause

The check in the installation was written as a smaller copy of the one in the launcher.

## Proposed Solution

- The installation asks the same three questions as the launcher.

## Non-Goals

- A check of the way to the folder, and of whether its disk keeps owners. The launcher makes both before each start.

## Success Criteria

- `make install` refuses a folder for the same owner, permissions and access rules as the launcher.

## Impact

- Affected specs: packaging
- Affected code:
  - Modified: Sources/Installing/Installer.swift, Tests/PackagingTests/InstallerTests.swift
  - New: (none)
  - Removed: (none)
