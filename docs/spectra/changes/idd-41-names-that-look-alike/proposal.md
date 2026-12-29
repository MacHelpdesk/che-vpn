## Problem

Two connections could have names that look the same, written with letters of different scripts, and an AI client could swap two names without a trace in the reply (#41). The fields of the add dialog had no label once something was typed, three tools that replace a setting said that they only add, and a colon before Chinese text was refused (#42).

## Root Cause

Names were compared without regard to other scripts, and the reply of a rename held only the new name.

## Proposed Solution

- Compare the common letters that look the same.
- Carry the name before in the reply.
- Follow the definition of the hint.
- Label the fields.
- Allow a colon before an ideograph or kana.
- Tighten the tests the verification of #38 named.

## Non-Goals

- A complete list of letters that look alike.
- A confirmation by the person for each rename: the client asks, where it is set to.

## Success Criteria

- The new tests pass, and failed before.
- `make test` passes.

## Impact

- Affected specs: mcp-tools, stored-state
- Affected code:
  - Modified: Sources/VPNCore/Store.swift, Sources/VPNCore/API.swift, Sources/CheVPNLogin/AddEntry.swift, Tests/, README.md, docs/security.md, CHANGELOG.md
  - New: (none)
  - Removed: (none)
