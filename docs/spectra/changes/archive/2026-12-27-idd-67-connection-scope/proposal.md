## Why

A connection carries whatever the gateway names. A gateway that names no ranges carries all IPv4 traffic, so ordinary browsing goes through the organisation as well, although the person often needs one computer. The person asked for a scope that is global by default and can be narrowed (issue #67).

## What Changes

- A stored connection can carry a scope. Without one it is global: exactly today's behaviour.
- A limited scope is a list of IPv4 addresses and prefixes that the person gives in the terminal: `che-vpn scope <id> [global | address...]`.
- Before the tunnel program is asked for anything, the ranges of the gateway are intersected with the scope. The scope only narrows. The DNS of the gateway is not applied with a limited scope.
- When nothing of the scope is in the ranges of the gateway, or the stored scope cannot be read, no tunnel is built and the failure is the new code `scopeUnavailable`.
- Resuming still compares the settings of the gateway with those it gave before, not with the narrowed ones.
- The status of a connection with a scope has the field `scope` with the value `limited` or `unreadable`. The addresses never reach an AI client, and no tool takes one.

## Non-Goals

- Host names in a scope, or a choice by program.
- Split DNS for the addresses of a scope.
- Widening what the gateway gives.
- A tool that changes the scope.

## Capabilities

### New Capabilities

- `connection-scope`: which addresses go through a connection, how the person chooses them, and what is applied.

### Modified Capabilities

(none)

## Impact

- Affected specs: connection-scope (new)
- Affected code:
  - New: Sources/VPNCore/Scope.swift, Tests/VPNCoreTests/ScopeTests.swift, Tests/NativePulseTests/ScopeTests.swift, Tests/LoginTests/ScopeTests.swift
  - Modified: Sources/VPNCore/Store.swift, Sources/VPNCore/Session.swift, Sources/VPNCore/API.swift, Sources/VPNCore/Command.swift, Sources/NativePulse/Configuration.swift, Sources/NativePulse/Wire.swift, Sources/CheVPNLogin/Tunnel.swift, README.md, docs/security.md, docs/compatibility.md, CHANGELOG.md, plugin/skills/vpn-borrow/SKILL.md
  - Removed: (none)
