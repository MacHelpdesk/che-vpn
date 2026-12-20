## Why

The third verification round of issue #38 was run by one reviewer of another model family (the five others lost their connection). It found that the form of an identifier of a connection is not seen behind a code point that joins the following letter into one character, that letters in parentheses around a dot pass although the specification says they are refused, that two tests do not check all of their Example, and that two reasons for not automating a check do not hold as written.

## What Changes

- The identifier of a connection is looked for code point by code point.
- A code point whose compatibility form holds a letter or a digit counts as one for the rule about dots and colons.
- The dialog is put together by one function that a test calls; the reason for what remains unchecked names only the loop and the open window.
- Two tests check every fixture and every column; the reason about the older version states the cost that was weighed.

## Non-Goals (optional)

- No job that builds the older version: the specification now states that choice.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `stored-state`: how the identifier and letters in parentheses are read; the reason of one check that is not automated.
- `mcp-tools`: the dialog is put together by one tested function.

## Impact

- Affected specs: stored-state, mcp-tools
- Affected code:
  - Modified: Sources/VPNCore/Store.swift, Sources/CheVPNLogin/AddEntry.swift, Tests/VPNCoreTests/NameTests.swift, Tests/LoginTests/AddDialogTests.swift
  - New: (none)
  - Removed: (none)
