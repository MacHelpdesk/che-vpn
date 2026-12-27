## Problem

The third verification of the connection scope (issue #67) found that a connection of the protocol `pulse` asked the gateway before the scope was looked at, and that the state file could still be written larger than it is read. The size had been a finding in each of the three verifications.

## Root Cause

The scope was looked at by the sign-in program only. The limits of the size refused a write, but the end of a connection is a write too and cannot be refused, so every limit needed an exception, and every exception was a way around the limit.

## Proposed Solution

- The scope is looked at when a connection is started, before the gateway is asked and before the sign-in program is opened.
- No write is refused for its size. A file that would be larger than what is read keeps only what this version can read. Each such value has a largest length, and 64 connections of the largest fit.
- The version of the tunnel program, the prefixes another interface released during a loss, and the address of the tunnel are specified.

## Non-Goals

- Keeping what another program wrote when there is no room for it.

## Success Criteria

- The tests of the Examples pass, and those for the two defects fail on the commit before.
- A test with random unreadable values and fixed seeds finds no file that is written larger than it is read.
- `make test` passes.

## Impact

- Affected specs: connection-scope, stored-state
- Affected code:
  - Modified: Sources/VPNCore/Scope.swift, Sources/VPNCore/Store.swift, Sources/VPNCore/Session.swift, Sources/VPNCore/API.swift, Sources/VPNCore/Command.swift, Sources/CheVPNLogin/Tunnel.swift, Sources/CheVPNLogin/Entry.swift, Tests/VPNCoreTests/ScopeTests.swift, Tests/VPNCoreTests/PreflightTests.swift, Tests/NativePulseTests/ScopeTests.swift, Tests/LoginTests/ScopeTests.swift, README.md, docs/security.md, CHANGELOG.md
  - New: (none)
  - Removed: (none)
