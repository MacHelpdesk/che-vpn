## Problem

The third verification of issue #20 found two more messages that say whether the connection had been there (`transportError`, `unsupportedGateway`), and that `configurationFailed` is also reported after a stop when the gateway gave settings that cannot be used.

## Root Cause

The list of messages was not complete, and one code stands for two causes.

## Proposed Solution

- Neutral messages for the two codes, with rows in the Example.
- Say that the code does not tell the two causes apart, and that it is therefore always reported.

## Non-Goals

- Another code for settings that cannot be used.

## Success Criteria

- The test of the messages covers six codes.
- `make test` passes.

## Impact

- Affected specs: session-termination
- Affected code:
  - Modified: Sources/VPNCore/API.swift, Tests/VPNCoreTests/SessionTests.swift, README.md, CHANGELOG.md
  - New: (none)
  - Removed: (none)
