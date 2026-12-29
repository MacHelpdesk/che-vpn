## Problem

The tests of `vpn_wait` leave three gaps, and two sentences are not exact (issue #47). Whether a wait ends at once was judged by how long it took. That a refused wait reads no settings was tested only without settings. That a wait without seconds lasts 15 was tested only for the reading of the argument.

## Root Cause

The loop of the wait used the clock of the system directly.

## Proposed Solution

- The loop takes its clock and its sleep from outside; the tests give their own.
- The specification says how long a wait lasts, and that the line of the usage text is found without the spaces at its start.
- The changelog says when the message that names the seconds is given.

## Non-Goals

- The behaviour of `vpn_wait`: nothing about it changes.

## Success Criteria

- The tests fail when a wait sleeps although the target is reached, when a refused wait reads the settings, and when another default is used.
- `make test` passes.

## Impact

- Affected specs: mcp-tools
- Affected code:
  - Modified: Sources/VPNCore/API.swift, Tests/VPNCoreTests/WaitTests.swift, CHANGELOG.md
  - New: (none)
  - Removed: (none)
