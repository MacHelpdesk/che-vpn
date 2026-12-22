## Problem

On a very busy Mac, a connection fails after the person signed in and allowed the network change. The failure is `helperUnavailable`, and its message tells the person to check the installation, which is intact (issue #59).

## Root Cause

The sign-in program starts the tunnel program through `osascript` and accepts it only after `osascript` has ended. The tunnel program connects as soon as it runs, and leaves when it gets no configuration for 15 seconds. When `osascript` ends later than that, the sign-in program accepts a tunnel program that has left. Measured once: `osascript` ended 15.3 seconds after the authorization, and the failure came less than a second later.

## Proposed Solution

The sign-in program accepts the tunnel program while the authorization is still running. When no tunnel program that passes the identity check arrives after an allowed authorization, the failure is `timeout`, whose next action is to try again.

## Non-Goals

- A longer wait in the tunnel program: how late `osascript` ends has no limit, and the program that runs as root stays as it is.
- A new failure code: a version that is still running and does not know it would report it as unrecognized.
- Ending the wait for the person's answer to the authorization dialog.

## Success Criteria

- The tests of the Example `how the wait for the tunnel program ends` pass, and the first row fails with the order of steps before this change.
- `make test` passes.

## Impact

- Affected specs: tunnel-start (new)
- Affected code:
  - New: Tests/LoginTests/TunnelStartTests.swift
  - Modified: Sources/CheVPNLogin/Tunnel.swift, README.md, CHANGELOG.md
  - Removed: (none)
