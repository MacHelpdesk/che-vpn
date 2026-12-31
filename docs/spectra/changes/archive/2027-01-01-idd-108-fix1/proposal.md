## Problem

A review of the installation in `/Applications` found that an older `che-vpn-tunnel` of the publisher inside a new application passed every check, that the exception for `/Applications` held for any group, that this folder was looked at only after an installation, and that any account could hold back updates by starting a program of the application. Another review found that an update from 0.8.0 did not wait for a connection, that a colour in the Finder stopped every update, that a failed way back removed the old application, and that a signal during the copy left its directory.

## Root Cause

The seal of an application asks a program in it only for its name and its maker. The other three are conditions that were wider than their reason.

## Proposed Solution

- Each program answers `--version`; the launcher and the check of a layout ask all three.
- `/Applications` may be written by the administrators only, and is looked at before anything is downloaded.
- Only programs of this account and of the system count as use.
- A copy keeps no access rule.
- A connection of a version before 0.9.0 holds the update back as well, and the installation says when an AI client has to be started again.
- What the Finder adds does not count, an old application that cannot be put back is kept, and signals wait from the copy on.

## Non-Goals

- A check of who signed an application that its user built.

## Success Criteria

- A release with one older program in it is not installed.
- An account without administrator rights can neither exchange the application nor hold back an update.

## Impact

- Affected specs: claude-code-plugin, packaging
- Affected code:
  - Modified: Package.swift, Sources/CheVPNLogin/Entry.swift, Sources/CheVPNTunnel/main.swift, Sources/Installing/Installer.swift, Sources/Packaging/BundleCheck.swift, Sources/Packaging/Layout.swift, Sources/Packaging/Release.swift, Sources/VPNCore/Command.swift, plugin/scripts/serve.sh, scripts/check-version.sh, Tests/NativePulseTests/ChannelTests.swift, Tests/PackagingTests/InstallerTests.swift, Tests/PackagingTests/PackagingTests.swift, Tests/VPNCoreTests/PluginTests.swift, Tests/VPNCoreTests/ProgramsTests.swift, docs/security.md
  - New: Sources/Version/Version.swift
  - Removed: (none)
