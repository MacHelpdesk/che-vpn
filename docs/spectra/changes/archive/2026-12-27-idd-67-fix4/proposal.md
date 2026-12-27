## Problem

The fourth verification of the connection scope (issue #67) found that the reply about a refused start was read in a second step and could be about something else, that two specifications disagreed about the routes after a loss, that the tunnel program could be replaced after its version was looked at, that a message named the wrong reason, and that some tests stopped before the result of their Example.

## Root Cause

What was decided and what was reported, and what was checked and what was used, were separate steps.

## Proposed Solution

- The refusal returns the status from the write that records it.
- The settings for the tunnel program carry the number of their form, and a program of another form refuses them.
- connection-recovery and connection-scope say the same about prefixes that become free or are taken.
- The message, the documents and the tests follow.

## Non-Goals

- A change of what a program of an older version does.

## Success Criteria

- The tests of the Examples pass.
- `make test` passes.

## Impact

- Affected specs: connection-scope, connection-recovery, stored-state
- Affected code:
  - Modified: Sources/VPNCore/Session.swift, Sources/VPNCore/API.swift, Sources/NativePulse/Configuration.swift, Sources/NativePulse/NetworkLease.swift, Sources/CheVPNLogin/Tunnel.swift, Sources/CheVPNTunnel/main.swift, Tests/VPNCoreTests/ScopeTests.swift, Tests/NativePulseTests/ScopeTests.swift, Tests/LoginTests/ScopeTests.swift, README.md, docs/security.md, CHANGELOG.md, plugin/skills/vpn-borrow/SKILL.md
  - New: (none)
  - Removed: (none)
