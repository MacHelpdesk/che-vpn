## Problem

After a successful sign-in, the gateway can end the session before the tunnel is set up for the first time, for example when the same account signs in elsewhere. It does so with a Juniper frame of type 0x93 that carries `errorType=<number>`. Che VPN reports `gatewayDenied` and tells the user to check which connection methods the portal supports, which is not the cause.

## Root Cause

`PulseSession.receivePlan` in Sources/NativePulse/Configuration.swift reads the error type of a 0x93 frame only when `resuming` is true. On a first tunnel setup it raises the sign-in refusal error and does not read the payload. Change idd-3-fix1 left this case open on purpose (issue #4). The failure dialog also chooses its title from the failure code alone, so the three ended-session codes always say that the connection has ended, which is wrong for a session that never connected.

## Proposed Solution

The maintainer decided on 2026-12-15 (Decision comment on issue #4): reuse the three failure codes, keep the gateway's number, and keep the title that says the connection could not be completed.

- `receivePlan` raises the session-ended error with the parsed error type for every 0x93 frame. The `resuming` parameter is removed.
- `TunnelEvent.failed` records whether the session had been established. `Tunnel.runSession` marks only errors raised by the data transfer as established.
- The failure dialog title says the connection has ended only for an ended-session code of an established session.

## Non-Goals (optional)

- A 0x93 frame received during the version exchange or the EAP steps of a resumption (issue #10).
- What is reported when restoring the network settings fails as well (issue #7).
- A new failure code for this case: the maintainer chose to reuse the three codes.

## Success Criteria

- A 0x93 frame during a first tunnel setup raises the session-ended error with the parsed error type, or with none when the payload has no number (Tests/NativePulseTests/RecoveryTests.swift).
- The dialog title is "Che VPN 連線已結束" only for an ended-session code of an established session (Tests/LoginTests/LoginTests.swift).
- `make test` passes.

## Impact

- Affected specs: session-termination
- Affected code:
  - Modified: Sources/NativePulse/Configuration.swift, Sources/NativePulse/Authentication.swift, Sources/CheVPNLogin/Tunnel.swift, Sources/CheVPNLogin/Entry.swift, Tests/NativePulseTests/RecoveryTests.swift, Tests/LoginTests/LoginTests.swift, README.md
  - New: none
  - Removed: none
