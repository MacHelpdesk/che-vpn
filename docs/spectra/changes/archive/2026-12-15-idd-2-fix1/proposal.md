## Why

The first verification round of issue #2 found one blocking defect and several gaps in the six management tools. `vpn_forget` and `vpn_remove` checked that a connection was idle, cleared its website data and only then wrote the settings; a connection started in between left the data cleared and the settings unchanged, with a `busy` reply that promises no change.

## What Changes

- A connection whose website data is being cleared cannot start until the change is complete.
- The add program uses the settings directory of the process that started it, and an unknown outcome is no longer described as "settings unchanged".
- The outcome of the add program does not wait for a child of it that holds the output open.
- The one-dialog lock, both time limits, the paste shortcut and the message of an empty list are stated and tested.

## Non-Goals (optional)

- A pause before a new add dialog can open after a cancel: `docs/security.md` says what to do instead.
- A local confirmation for `vpn_remember`: the maintainer accepted that boundary for issue #2.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `mcp-tools`: the requirements on adding a connection and on the sign-in preference tools, and a new one on the empty list

## Impact

- Affected specs: mcp-tools
- Affected code:
  - Modified: Sources/VPNCore/Manage.swift, Sources/VPNCore/Session.swift, Tests/VPNCoreTests/ManageTests.swift, scripts/test_flow.py, docs/security.md, CHANGELOG.md
  - New: Tests/LoginTests/AddDialogTests.swift
  - Removed: none
