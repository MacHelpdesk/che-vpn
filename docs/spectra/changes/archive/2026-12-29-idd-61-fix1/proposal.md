## Problem

The verification of issue #61 found that the command in the README fails in zsh, that its table had no row for some orders of events, and that the writing itself had no test.

## Root Cause

`log` is also a command of zsh; the table was written for three orders only.

## Proposed Solution

- Give the whole path of the command.
- Order the rows, so that the first one that fits is the answer.
- Read the records back in a test.
- Say what the system adds.

## Non-Goals

- Hiding what the system adds to each entry.

## Success Criteria

- The new test passes.
- `make test` passes.

## Impact

- Affected specs: tunnel-start
- Affected code:
  - Modified: README.md, docs/security.md, Tests/NativePulseTests/StartRecordTests.swift
  - New: (none)
  - Removed: (none)
