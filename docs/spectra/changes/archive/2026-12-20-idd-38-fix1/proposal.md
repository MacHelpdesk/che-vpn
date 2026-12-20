## Why

The first verification round of issue #38 found seven blocking defects in the name of a connection: the rules of a name could be passed with wide characters or a combining mark, a `name` that is not a text made the whole state file unreadable, a stored name that is not in the stored form was still shown, the add dialog kept a refused address on screen, the reply of a rename repeated the name in its message, and a test script and a test did not hold what they checked.

## What Changes

- The rules that look for an address are applied to the name in normalization form KC without combining marks; dots and colons between letters or digits of any script are refused; a name does not begin with a combining mark.
- A `name` that is not a text is read as no name; a stored name is compared with its stored form code point by code point; a name that is not shown does not block that name.
- The reply of `vpn_rename` comes from the same write and does not repeat the name in its message; the guidance says that a name is data.
- **BREAKING** (unreleased): `che-vpn rename <id>` without a name is refused; an empty name argument clears.
- The add dialog empties the address field after a refused address and keeps what was typed after a refused name; its two texts about the name get a test.
- README.md says to end connections before an update and to restart every AI client.

## Non-Goals (optional)

- Names that only look alike (characters of different scripts) are not told apart; that is a follow-up issue.
- No version number changes and no release.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `stored-state`: the rules of a name and how a state file with a name that is not in the stored form, or not a text, is read.
- `mcp-tools`: the reply of `vpn_rename`, the terminal command `rename`, the add dialog and the guidance about names.

## Impact

- Affected specs: stored-state, mcp-tools
- Affected code:
  - Modified: Sources/VPNCore/Store.swift, Sources/VPNCore/API.swift, Sources/VPNCore/Command.swift, Sources/CheVPNLogin/AddEntry.swift, Tests/VPNCoreTests/NameTests.swift, Tests/LoginTests/AddDialogTests.swift, scripts/test_mcp.py, README.md, docs/security.md, CHANGELOG.md
  - New: (none)
  - Removed: (none)
