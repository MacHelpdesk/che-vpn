## Problem

The second verification of issues #20 and #15 found that the stored state said a connection had been there when the person had stopped it before, that a stop during the set-up of the interface hid settings that may be left, that messages contradicted the title of the dialog, that an Example was tested in a way that cannot happen, and that two specs disagreed about storing `unrecognized`.

## Root Cause

The phase `stopping` hides whether the connection had been there, and the look at what the person asked and the record were two steps.

## Proposed Solution

- One step looks at what the person asked and records the failure, with whether the connection had been there.
- A stop during the set-up does not hide `configurationFailed`.
- Messages of failures that come before and after do not say whether the connection was there.
- The Example names what can happen, and the limit is written down.

## Non-Goals

- Reading the gateway while the person is asked for the authorization.

## Success Criteria

- The tests of the new rows pass, and fail without the fixes.
- `make test` passes.

## Impact

- Affected specs: session-termination, stored-state
- Affected code:
  - Modified: Sources/VPNCore/Session.swift, Sources/VPNCore/API.swift, Sources/CheVPNLogin/Tunnel.swift, Tests/LoginTests/ScopeTests.swift, Tests/VPNCoreTests/SessionTests.swift, README.md, CHANGELOG.md
  - New: (none)
  - Removed: (none)
