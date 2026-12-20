## Why

The fifth verification round of issue #38 found one conflict in the product: the limit of 1024 bytes added in the round before was applied before the text is trimmed, so a text of 1025 spaces was refused although a text of only white space clears the name.

## What Changes

- The text is trimmed first; the limit of 1024 bytes applies to the trimmed text, before it is normalized.
- Tests: a long run of spaces clears the name, a name behind 1100 spaces is accepted, a list has exactly two statuses, an address that is configured ignores a name the rules refuse, and a test requires its three showings before it reads them.

## Non-Goals (optional)

- The other remarks of that round about tests are recorded on issue #42.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `stored-state`: the order of trimming and the limit of 1024 bytes.
- `mcp-tools`: one more row of the Example of the add dialog.

## Impact

- Affected specs: stored-state, mcp-tools
- Affected code:
  - Modified: Sources/VPNCore/Store.swift, Tests/VPNCoreTests/NameTests.swift, Tests/LoginTests/AddDialogTests.swift
  - New: (none)
  - Removed: (none)
