## Problem

A test of issue #91 failed on a busy Mac: with an address, the system also waits when the handshake failed before there was something to send. The specification and the measurements said that it always ends at once.

## Root Cause

It was measured only with data that was already waiting to be sent. The verification also found that no test held the time of an attempt that meets a certificate.

## Proposed Solution

- Say when the system waits.
- Keep the time of an attempt in one function, and test it.
- Let the test accept both, and look at the measured error codes directly.

## Non-Goals

- How the program handles the two ways: it was right for both.

## Success Criteria

- The test passes also when the handshake fails first.
- `make test` passes.

## Impact

- Affected specs: connection-recovery
- Affected code:
  - Modified: Tests/NativePulseTests/ClosedHandshakeTests.swift, Sources/CheVPNLogin/Tunnel.swift, Tests/LoginTests/RecoveryTests.swift, docs/compatibility.md
  - New: (none)
  - Removed: (none)
