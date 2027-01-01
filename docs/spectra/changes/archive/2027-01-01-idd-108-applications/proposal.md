## Problem

Che VPN has no standard place. The plugin installs it into a hidden directory with a name of random digits, where Finder and Spotlight do not show it, every version stays behind, and macOS lists each of them.

## Root Cause

The layout was made for a command with an application beside it, not for an application.

## Proposed Solution

- `Che VPN.app` is in `/Applications`. When it is in `~/Applications` already, it is updated there.
- The command is a program inside the application. `~/.local/bin/che-vpn` leads to it.
- `che-vpn install` puts the application into its place in one step. The plugin and `make install` both use it.
- While a connection or a sign-in window is there, an update waits.
- The layout of the versions before 0.9.0 is removed once nothing runs from it.

## Non-Goals

- An update of the application by itself, without the plugin.
- An installer package.
- A choice of the place in a setting.

## Success Criteria

- After an installation there is one Che VPN, in the Applications folder.
- An update never ends a connection.
- Nothing that another account can change is started; administrators and `/Applications` are the only exception.

## Impact

- Affected specs: claude-code-plugin, packaging
- Affected code:
  - Modified: Package.swift, Makefile, Sources/CheVPNPackage/main.swift, Sources/Packaging/BundleCheck.swift, Sources/Packaging/Layout.swift, Sources/Packaging/Notices.swift, Sources/Packaging/Release.swift, Sources/VPNCore/Command.swift, Sources/VPNCore/PulseCheck.swift, plugin/scripts/serve.sh, Tests/PackagingTests/PackagingTests.swift, Tests/VPNCoreTests/PluginTests.swift, README.md, docs/security.md, CHANGELOG.md
  - New: Sources/Installing/Installer.swift, Sources/Installing/Links.swift, Sources/Installing/Tool.swift, Tests/PackagingTests/InstallerTests.swift, Tests/VPNCoreTests/ProgramsTests.swift
  - Removed: (none)
