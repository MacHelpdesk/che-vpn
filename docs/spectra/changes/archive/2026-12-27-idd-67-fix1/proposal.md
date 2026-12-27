## Problem

The first verification of the connection scope (issue #67) found that a valid scope can fail or look connected without carrying anything, that a write can leave a state file nobody can read, that a scope in use is refused with the wrong reason, and that the tests stop short of what the tunnel program receives.

## Root Cause

The narrowed settings were checked against the number of ranges a gateway can send. The size of the state file was checked when reading and not when writing. The rules of a scope were checked before the state of the connection, and scopes were compared as they are written and not by what they mean. An interface without a single route counted as set up.

## Proposed Solution

- The narrowed settings have a limit of their own, large enough for every result of a gateway and a scope. A result that needs more than 1024 routes fails before the authorization.
- A write that could not be read back is refused.
- A limited connection needs at least one route.
- The state is looked at first, equal scopes change nothing, and the command prints what it wrote.
- The tests follow a connection from the settings of the gateway to the tunnel program, a loss, and the end.

## Non-Goals

- Keeping the DNS server of the computer out of a scope that names it.

## Success Criteria

- The tests of the Examples pass, and those for the defects fail on the commit before.
- `make test` passes.

## Impact

- Affected specs: connection-scope
- Affected code:
  - Modified: Sources/VPNCore/Scope.swift, Sources/VPNCore/Store.swift, Sources/VPNCore/API.swift, Sources/VPNCore/Command.swift, Sources/NativePulse/Configuration.swift, Sources/NativePulse/NetworkLease.swift, Sources/CheVPNLogin/Tunnel.swift, Tests/VPNCoreTests/ScopeTests.swift, Tests/NativePulseTests/ScopeTests.swift, Tests/LoginTests/ScopeTests.swift, README.md, docs/security.md, CHANGELOG.md, plugin/skills/vpn-borrow/SKILL.md
  - New: (none)
  - Removed: (none)
