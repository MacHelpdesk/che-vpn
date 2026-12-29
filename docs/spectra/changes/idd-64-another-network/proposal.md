## Problem

A connection could not be resumed after a change of the network when the gateway had another address there, or was reached over IPv6 in place of IPv4: its address counted as a part of the settings. The issue #77 found two more gaps: no test failed when the address of the gateway was not noted, and the specification did not say what an answer that is not complete ends with.

## Root Cause

The address of the gateway is needed for one route only, but was compared like the ranges and the DNS.

## Proposed Solution

- Let the address of the gateway differ, and compute the routes again.
- The privileged program does the same.
- Test the address through the stream.
- State the failure of an answer that is not complete.

## Non-Goals

- Another gateway: the certificate has to be the one of the same host name.

## Success Criteria

- The new tests pass, and fail without the changes.
- `make test` passes.

## Impact

- Affected specs: connection-recovery
- Affected code:
  - Modified: Sources/NativePulse/Session.swift, Sources/NativePulse/TLSChannel.swift, Sources/NativePulse/Configuration.swift, Sources/NativePulse/Authentication.swift, Sources/NativePulse/NetworkLease.swift, Tests/NativePulseTests/, README.md, docs/security.md, CHANGELOG.md
  - New: (none)
  - Removed: (none)
