## Problem

The verification of issue #91 found that an error of the server during the handshake, a version that does not fit and an answer without TLS were reported at once as a certificate that is not accepted, and that a recovery behind the sign-in page of a wireless network ended after about 22 seconds in place of 97.

## Root Cause

Every error of the handshake but four counted as the certificate, and an attempt that failed at once left no time to the person.

## Proposed Solution

- Name the errors that are about the certificate.
- Let an attempt that meets such a certificate take as long as one without an answer.

## Non-Goals

- Longer waiting times between the attempts.

## Success Criteria

- The new cases fail without the change.
- `make test` passes.

## Impact

- Affected specs: connection-recovery
- Affected code:
  - Modified: Sources/NativePulse/TLSChannel.swift, Sources/CheVPNLogin/Tunnel.swift, Tests/NativePulseTests/ClosedHandshakeTests.swift, Tests/LoginTests/RecoveryTests.swift, README.md, CHANGELOG.md, docs/compatibility.md
  - New: (none)
  - Removed: (none)
