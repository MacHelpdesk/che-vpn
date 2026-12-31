## Problem

When no tunnel program was accepted after the authorization, nothing said whether it had not started, had ended by itself or had left too early.

## Root Cause

The tunnel program wrote nothing, its output is thrown away, and all three end with `timeout`.

## Proposed Solution

- Both programs write each step to the log of the system, in fixed sentences.
- Say in the README how to read it.

## Non-Goals

- Another failure code: what the person does is the same.

## Success Criteria

- The new tests pass.
- `make test` passes.

## Impact

- Affected specs: tunnel-start
- Affected code:
  - Modified: Sources/NativePulse/TunnelProgram.swift, Sources/CheVPNTunnel/main.swift, Sources/CheVPNLogin/Tunnel.swift, Tests/NativePulseTests/StartRecordTests.swift, Tests/LoginTests/TunnelStartTests.swift, README.md, docs/security.md, CHANGELOG.md
  - New: (none)
  - Removed: (none)
