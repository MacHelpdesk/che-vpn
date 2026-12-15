## Why

The che-vpn MCP server offers nine tools, and six actions exist only in the terminal: adding a connection, removing one, forgetting or remembering the website sign-in, reading that preference, and reading or choosing the tunnel protocol. An AI client can therefore not finish common requests ("add my VPN", "switch this one to Pulse", "forget the sign-in") without sending the person to a terminal. The maintainer decided on 2026-12-14 (issue #2) that an AI client may perform these six actions too, with one boundary kept: the address of a VPN entry, account names, passwords and verification codes never pass through the AI.

## What Changes

- Six new MCP tools: `vpn_add`, `vpn_remove`, `vpn_forget`, `vpn_remember`, `vpn_preference`, `vpn_protocol`.
- `vpn_add` takes no arguments. It opens a native dialog on this computer, in which the person pastes the HTTPS address; the dialog validates and stores it. The reply carries the new connection's identifier and position, never the address. One dialog at a time; it closes by itself after 120 seconds.
- The other five tools take the connection identifier; `vpn_protocol` also takes an optional `mode` (`auto` or `pulse`) and reads the current protocol when `mode` is absent.
- The logic of the six actions moves from the terminal command into the API, so the terminal and the MCP server share it. The terminal commands keep their output. The terminal `add` keeps reading the address from standard input.
- The login program gets an `--add` mode that shows the dialog.
- `docs/security.md`, `README.md` and the instructions text of the MCP server state the new boundary.

## Non-Goals (optional)

- The Claude Code plugin files, the wrapper script, the Developer ID signed and notarized release, the version number: these are the second and third part of issue #2 and get their own changes.
- A tool that accepts an address as an argument. Rejected: the address would pass through the AI, and text the AI has read from elsewhere could then plant a false entry without the person typing anything.
- Deleting keychain items when a connection is removed: unchanged, the person does that in Keychain Access.
- New rules for a connection that is in use: the tools report `busy` exactly where the terminal commands do today.

## Capabilities

### New Capabilities

- `mcp-tools`: the list of MCP tools, their arguments and annotations, and the replies of the six tools added here

### Modified Capabilities

(none)

## Impact

- Affected specs: mcp-tools (new)
- Affected code:
  - Modified: Sources/VPNCore/API.swift, Sources/VPNCore/Command.swift, Sources/VPNCore/Store.swift, Sources/CheVPNLogin/Entry.swift, scripts/test_mcp.py, scripts/test_flow.py, README.md, docs/security.md, CHANGELOG.md
  - New: Sources/VPNCore/Manage.swift, Sources/CheVPNLogin/AddEntry.swift, Sources/CheVPNLogin/MainMenu.swift, Tests/VPNCoreTests/ManageTests.swift
  - Removed: none
