## Problem

The verification of #7 left inexact sentences in the specification, the README and the changelog, and gaps in the tests (issue #21). The dialog would show an ended-by code that is not stored, because the two filtered on their own.

## Root Cause

What goes together was decided in the place that stores it only.

## Proposed Solution

- One type decides what a failure keeps of the gateway's end of the session; what is stored and what the dialog shows both use it.
- The specification says when the sentence names no reason, what `vpn_reconnect` can answer, and the exception for a failed clean-up where the codes are mapped. The Example of the replies stands under a Scenario about replies.
- README and changelog name the condition exactly.

## Non-Goals

- The texts of a failed clean-up.

## Success Criteria

- The dialog and the store agree on a combination that does not go together.
- `make test` passes.

## Impact

- Affected specs: session-termination
- Affected code:
  - Modified: Sources/VPNCore/Session.swift, Sources/CheVPNLogin/Tunnel.swift, Tests/LoginTests/LoginTests.swift, Tests/VPNCoreTests/SessionTests.swift, README.md, CHANGELOG.md
  - New: (none)
  - Removed: (none)
