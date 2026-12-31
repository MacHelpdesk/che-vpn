## Problem

It was not known what a failed send reports after the gateway closed TLS in the regular way. When it were a certificate error or a timeout, the end of the session would not be waited for (issue #18). The case that the reader meets the closed connection while it is waited for had no test of its own.

## Root Cause

Nobody had measured it.

## Proposed Solution

- Measure it with a TLS server on this computer, and write down the result where the limitation was.
- A row for a connection that closes during the wait.

## Non-Goals

- Waiting also after a timeout or a certificate error: the measurement gives no case for it.

## Success Criteria

- `make test` passes.

## Impact

- Affected specs: session-termination
- Affected code:
  - Modified: Tests/NativePulseTests/DataPlaneTests.swift, Tests/NativePulseTests/NetworkControlTests.swift, docs/compatibility.md, README.md
  - New: (none)
  - Removed: (none)
