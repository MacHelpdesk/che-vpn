## Why

Other VPN clients on the same Mac are invisible to Che VPN. A borrow opens a second connection to an organisation another client is already connected to, or one beside a tunnel that carries everything (issue #55, taking over what is still wanted of MacHelpdesk/mac-vpn#1).

## What Changes

- New read-only MCP tool `vpn_others` and terminal command `che-vpn others`: whether a tunnel of another client is there, whether it carries everything, and to which configured connections it leads.
- A borrow that would start a connection measures this first, and does not start one when another client carries everything or when it cannot be measured.
- A borrow starts a connection only after that measurement: a connection that ends between a status and the borrow is measured as well.

## Non-Goals

- Opening, closing or switching another client.
- A change of `vpn_connect`: the person asked for that connection.
- Telling where a tunnel leads when its client adds no host route for its server.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `mcp-tools`: nineteen tools instead of eighteen; the tool `vpn_others`; what a borrow does beside another client.

## Impact

- Affected specs: mcp-tools
- Affected code:
  - New: Sources/VPNCore/Others.swift, Tests/VPNCoreTests/OthersTests.swift
  - Modified: Sources/VPNCore/API.swift, Sources/VPNCore/Command.swift, Sources/VPNCore/Session.swift, Tests/VPNCoreTests/ManageTests.swift, Tests/VPNCoreTests/BorrowTests.swift, scripts/test_mcp.py, plugin/skills/vpn-borrow/SKILL.md, README.md, docs/security.md, CHANGELOG.md
  - Removed: (none)
