## Why

The second verification round of issue #38 found no blocking defect and twelve smaller ones: rare ways around the rules of a name, a name that reads as the identifier of a connection, a stored form that changes when it is normalized again, the wiring of the two fields of the add dialog without a test, three tests that did not check all of their Example, and texts that promise more than the rules do.

## What Changes

- A name with an emoji modifier, with a quotation mark, with the form of an identifier of a connection, with a combining mark after a space, or one that changes when normalized again is refused; the rule about dots and colons also reads the stored form, so digits in parentheses are seen.
- Setting the name a connection already has is accepted, also beside a duplicate another program wrote.
- The specification says what the rules do not stop, and no text says that every host name is refused.
- The two fields of the add dialog are built by one function that a test calls.
- Three tests check every column of their Example; README.md no longer says that replies hold nothing the person typed.

## Non-Goals (optional)

- No rule for every punctuation mark of every script that can stand for a dot or a slash: the specification states the limit instead.
- The label of the name field, the destructive hint of `vpn_rename` and the rule about a wide colon are in issue #42.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `stored-state`: more rules of a name, the limit of the rules, the reason one check is not automated.
- `mcp-tools`: the fields of the add dialog are built by one tested function; the order of the name check and the limit of connections.

## Impact

- Affected specs: stored-state, mcp-tools
- Affected code:
  - Modified: Sources/VPNCore/Store.swift, Sources/CheVPNLogin/AddEntry.swift, Tests/VPNCoreTests/NameTests.swift, Tests/LoginTests/AddDialogTests.swift, README.md, docs/security.md, CHANGELOG.md
  - New: (none)
  - Removed: (none)
