## Why

The fourth verification round of issue #38 (six reviewers, no finding of high severity) found one text the specification says is refused and that passes: U+FFFC, which macOS draws as a blank, so that two connections can show the same name. It also found that the loop of the add dialog has no test, three tests that do not check every connection, a small or vertical dot between characters in parentheses, a length check after normalization, and U+200B read as white space.

## What Changes

- U+FFFC is refused; a dot or a colon in any compatibility form is read as one; a text of more than 1024 bytes is refused before it is normalized; white space is what Unicode defines.
- The loop of the add dialog is given the function that shows one dialog, and a test answers it without a window.
- Three tests find each connection by its identifier and compare the settings before and after a refusal; the text of the rules names the slashes, the private-use code points and the compatibility forms it refuses.

## Non-Goals (optional)

- The version number, the destructive hint of `vpn_rename` and a rule about names of tools inside a name are not part of this change (issue #42 and the release).

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `stored-state`: U+FFFC, compatibility forms of dots and colons, the limit of 1024 bytes, white space.
- `mcp-tools`: the loop of the add dialog is tested with an injected answer.

## Impact

- Affected specs: stored-state, mcp-tools
- Affected code:
  - Modified: Sources/VPNCore/Store.swift, Sources/CheVPNLogin/AddEntry.swift, Tests/VPNCoreTests/NameTests.swift, Tests/LoginTests/AddDialogTests.swift, docs/security.md
  - New: (none)
  - Removed: (none)
