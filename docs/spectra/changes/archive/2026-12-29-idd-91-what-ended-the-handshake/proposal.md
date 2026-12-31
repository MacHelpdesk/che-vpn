## Problem

With a host name, the system does not end a connection whose certificate it does not accept: it waits, and Che VPN reported a time-out when its own limit was reached. With an address, a handshake that the other side closed was reported as a certificate that is not valid, and a recovery ended there (issue #91).

## Root Cause

The state of the connection was not looked at, and every error of the TLS layer was taken for the certificate.

## Proposed Solution

- Look at the state: a connection that waits because of its certificate is ended at once.
- Name the errors that say the other side closed the connection.
- A recovery goes on after a certificate that is not accepted, and reports it when the last attempt met it.

## Non-Goals

- Other reasons for which the system waits: they can pass, and the time limits stay.

## Success Criteria

- The new tests fail without the change.
- `make test` passes.

## Impact

- Affected specs: connection-recovery
- Affected code:
  - Modified: Sources/NativePulse/TLSChannel.swift, Sources/CheVPNLogin/Tunnel.swift, Tests/LoginTests/RecoveryTests.swift, README.md, CHANGELOG.md, docs/compatibility.md
  - New: Tests/NativePulseTests/ClosedHandshakeTests.swift
  - Removed: (none)
