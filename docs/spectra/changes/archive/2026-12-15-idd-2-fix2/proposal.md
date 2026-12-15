## Why

The second verification round of issue #2 found that `vpn_forget` and `vpn_remove` read the sign-in preference before they took the lock. When another program switched remembering on and signed in between, the website data stayed behind. It also found that the lock refuses every connection, not only the one named, and that this was not stated.

## What Changes

- Both tools take the lock first and decide from the preference read while they hold it.
- The spec, README and changelog state that no connection can start or be checked during such a change.
- A change that was written is reported as done even when the status can no longer be read.
- The texts of two `vpn_add` replies and the guidance of the server are stated and tested, and the dialog names the likely reasons for refusing an address.

## Non-Goals (optional)

- A lock per connection: only one connection can be in use at a time anyway, and a version check already refuses every start.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `mcp-tools`: the requirements on adding a connection and on the sign-in preference tools, and a new one on the guidance of the server

## Impact

- Affected specs: mcp-tools
- Affected code:
  - Modified: Sources/VPNCore/Manage.swift, Sources/VPNCore/Session.swift, Sources/VPNCore/Store.swift, Sources/VPNCore/Command.swift, Sources/CheVPNLogin/AddEntry.swift, Tests/VPNCoreTests/ManageTests.swift, README.md, CHANGELOG.md
  - New: none
  - Removed: none
