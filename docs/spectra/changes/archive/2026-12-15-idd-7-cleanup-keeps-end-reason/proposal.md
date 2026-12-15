## Problem

When the gateway ends an established session and the network settings of this computer are then not restored, Che VPN reports only `networkCleanup`. The reason the gateway gave for ending the session, already classified as `sessionTimedOut`, `sessionReplaced` or `sessionEnded` with its error type, reaches neither the status nor the failure dialog (issue #7).

## Root Cause

`Tunnel.conclude(transferError:restored:)` returns the `networkCleanup` failure as soon as the settings were not restored and never looks at the transfer error. Further down there is no place for the reason: a tunnel event carries one failure code, and the stored state and the status keep the gateway's error type for the three ended-session codes only.

## Proposed Solution

The maintainer decided on 2026-12-15 that the failure code stays `networkCleanup`, because the user has to act on the network settings, and that the reason the gateway ended the session is shown next to it.

- The tunnel event carries an optional ended-by code. `Tunnel.conclude` fills it, with the error type, when the settings were not restored and the transfer error is the session-ended error.
- The stored session keeps the ended-by code as text. `Worker.change` accepts it only with the failure `networkCleanup`, and keeps the error type in that case too.
- The status of a connection gets the optional field `ended_by`; `gateway_error_type` also appears in this case. `next_action` is unchanged.
- The failure dialog shows the message of the ended-by code under the message of `networkCleanup`, and the diagnostic line names both codes.

## Non-Goals (optional)

- A process started before the upgrade does not know the new stored field: it reads the state file, and drops the field when it writes the file back. This is the same class of limit as issue #14 and is not addressed here.
- The dialog title for `networkCleanup` stays 「Che VPN 無法完成連線」.
- An ended-by code is not recorded for failures other than `networkCleanup`.
- No test drives `runSession` itself; it needs the privileged helper. The functions it calls are tested.

## Success Criteria

- `Tunnel.conclude` with a session-ended transfer error and settings that were not restored returns a `networkCleanup` failure that carries the ended-by code and the error type (Tests/LoginTests/LoginTests.swift).
- `vpn_status` for such a session has `failure` `networkCleanup`, `ended_by` and, when a number was read, `gateway_error_type` (Tests/VPNCoreTests/APITests.swift, Tests/VPNCoreTests/SessionTests.swift).
- `make test` passes.

## Impact

- Affected specs: session-termination
- Affected code:
  - Modified: Sources/CheVPNLogin/Tunnel.swift, Sources/CheVPNLogin/Entry.swift, Sources/VPNCore/Session.swift, Sources/VPNCore/API.swift, Tests/LoginTests/LoginTests.swift, Tests/VPNCoreTests/SessionTests.swift, Tests/VPNCoreTests/APITests.swift, scripts/test_mcp.py, README.md, CHANGELOG.md
  - New: none
  - Removed: none
