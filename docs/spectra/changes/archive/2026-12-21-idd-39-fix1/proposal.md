## Why

The first verification round of issue #39 found that the specification did not say where the terminal command prints a refusal when the identifier and the seconds are both wrong, that one scenario said "the wait does not begin" for rows in which it succeeds, and that the tests did not check that a wait ends at once, that a refusal reads no settings, and what `--help` really prints.

## What Changes

- The specification says that the terminal command prints every refusal of an argument as the reply on standard output, and that only a wrong number of arguments is answered on standard error. This is what the program does.
- The scenario is split into arguments that do not fit, a target that is reached already, and the terminal.
- Tests for each of them; two comments say only what holds.

## Non-Goals (optional)

- Where the tests find the program that was built is issue #42.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `mcp-tools`: the scenarios and the output of a wait whose arguments do not fit.

## Impact

- Affected specs: mcp-tools
- Affected code:
  - Modified: Sources/VPNCore/API.swift, Tests/VPNCoreTests/WaitTests.swift, CHANGELOG.md
  - New: (none)
  - Removed: (none)
