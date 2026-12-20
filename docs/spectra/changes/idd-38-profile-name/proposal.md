## Why

A stored connection has no name. `vpn_list` and `vpn_status` return an identifier, a position and a state, and by design never the address, so with two or more connections neither the person nor an AI client can tell which one belongs to which organisation. On 2026-12-20 the maintainer asked for one of two connections by the name of its organisation and the AI could only ask which position it was (issue #38).

## What Changes

- A connection can carry an optional name, stored in the state file. A connection without a name keeps working and its replies stay as they are.
- A name follows one set of rules, used by every way of setting it: 1 to 40 characters after trimming, no control or format characters, none of `://`, `/`, `\`, `@`, not a text that reads as a host name, and not the name of another connection.
- New MCP tool `vpn_rename` (`profile_id`, `name`) sets the name; an empty `name` clears it. It is allowed in every state of the connection. The server lists sixteen tools instead of fifteen.
- New terminal command `che-vpn rename <id> [name]` does what the tool does.
- Every reply that lists connections carries `name` for a connection that has one, and no `name` key for one that has none.
- The add dialog gets a second, optional field for the name. A refused name is asked again with the rules of a name. An address that is already configured is reported as existing and its name is not changed.
- README.md, docs/security.md, CHANGELOG.md and the server's guidance say that a name reaches the AI and must not hold an address, an account name or a password.

## Non-Goals (optional)

Recorded in design.md.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `stored-state`: the state file can hold a name for a connection; the rules of a name; reading a file with or without names.
- `mcp-tools`: sixteen tools instead of fifteen; the tool `vpn_rename` and the terminal command `rename`; `name` in the replies that list connections; the optional name field of the add dialog.

## Impact

- Affected specs: stored-state, mcp-tools
- Affected code:
  - Modified: Sources/VPNCore/Store.swift, Sources/VPNCore/Session.swift, Sources/VPNCore/API.swift, Sources/VPNCore/Command.swift, Sources/VPNCore/Manage.swift, Sources/CheVPNLogin/AddEntry.swift, Tests/VPNCoreTests/StoreTests.swift, Tests/VPNCoreTests/APITests.swift, Tests/VPNCoreTests/ManageTests.swift, Tests/LoginTests/AddDialogTests.swift, README.md, docs/security.md, CHANGELOG.md
  - New: Tests/VPNCoreTests/NameTests.swift
  - Removed: (none)
- The published plugin (version 0.4.0) starts the installed program; a client sees the new tool after the installed program is updated and the client is restarted.
