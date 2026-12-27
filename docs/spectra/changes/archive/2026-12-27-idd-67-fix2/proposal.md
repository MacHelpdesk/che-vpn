## Problem

The second verification of the connection scope (issue #67) found that a scope that cannot be read could be hidden by another question or failure, that the same addresses written differently still counted as a change, that the limits meant for narrowed settings applied to every connection, and that a full state file could keep a connection from being ended.

## Root Cause

The scope was looked at after the tunnel program and the sign-in preference. Scopes were compared entry by entry. The limits were one number each, for settings that differ in where they come from.

## Proposed Solution

- The scope is the first thing the sign-in program looks at.
- Two scopes are the same when they cover the same addresses, and then nothing is written.
- Only narrowed settings may have more than 255 ranges, and the tunnel program refuses narrowed settings that name no address or carry a DNS server. It answers with a new version, so that programs of different builds do not work together.
- Settings may fill the state file only up to 245760 bytes. The state of a session is written whatever the size is.
- The guidance explains what a scope means and asks for no additional report.

## Non-Goals

- A state file another program filled up to the limit of reading.

## Success Criteria

- The tests of the Examples pass, and those for the defects fail on the commit before.
- `make test` passes.

## Impact

- Affected specs: connection-scope
- Affected code:
  - Modified: Sources/VPNCore/Scope.swift, Sources/VPNCore/Store.swift, Sources/VPNCore/Command.swift, Sources/NativePulse/Configuration.swift, Sources/NativePulse/NetworkLease.swift, Sources/CheVPNLogin/Tunnel.swift, Sources/CheVPNLogin/Entry.swift, Sources/CheVPNTunnel/main.swift, Sources/Packaging/BundleCheck.swift, scripts/test_native.py, Tests/VPNCoreTests/ScopeTests.swift, Tests/NativePulseTests/ScopeTests.swift, Tests/LoginTests/ScopeTests.swift, README.md, docs/security.md, CHANGELOG.md, plugin/skills/vpn-borrow/SKILL.md
  - New: (none)
  - Removed: (none)
