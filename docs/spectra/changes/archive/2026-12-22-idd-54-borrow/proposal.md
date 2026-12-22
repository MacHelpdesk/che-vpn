## Why

Some steps work only inside the network of an organisation. An AI client can connect and disconnect, but nothing records who opened a connection: a client that disconnects after its step can take the network away from the person, or from another client that uses the same connection (issue #54, taking over what is still wanted of MacHelpdesk/mac-vpn#1 and #2).

## What Changes

- New MCP tool `vpn_borrow` and terminal command `che-vpn borrow <id>`: records one borrow of a connection. When the connection is not up it opens the sign-in window for the person. It answers at once.
- New MCP tool `vpn_return` and terminal command `che-vpn return <borrow id>`: ends one borrow. The connection is disconnected only when this was the last borrow and this very session was opened to be borrowed.
- `vpn_connect` and `vpn_reconnect` on a session in use make it the session of the person: a later return does not disconnect it.
- `vpn_wait` takes an optional `borrow_id`, so that a later session of someone else is not taken for the borrowed one.
- A status shows how many borrows the session has, and whether the last return disconnects it.
- The plugin gets the skill `vpn-borrow`, which lists what an AI client does by itself, what it asks first and what it does not do.

## Non-Goals

- Seeing the tunnels of other VPN clients: #55.
- A time limit for a borrow. A borrow that is never returned leaves the connection up.
- A text that says what a borrow is for.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `stored-state`: a session can hold its borrows; what is not readable counts as no borrow.
- `mcp-tools`: eighteen tools instead of sixteen; borrowing and returning; the terminal commands; the guidance.
- `claude-code-plugin`: the skill `vpn-borrow`.

## Impact

- Affected specs: stored-state, mcp-tools, claude-code-plugin
- Affected code:
  - Modified: Sources/VPNCore/Session.swift, Sources/VPNCore/API.swift, Sources/VPNCore/Command.swift, Tests/VPNCoreTests/ManageTests.swift, scripts/test_mcp.py, README.md, docs/security.md, CHANGELOG.md
  - New: Tests/VPNCoreTests/BorrowTests.swift, plugin/skills/vpn-borrow/SKILL.md
  - Removed: (none)
