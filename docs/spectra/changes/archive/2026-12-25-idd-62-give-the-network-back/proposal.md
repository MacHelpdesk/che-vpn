## Why

While Che VPN tries to resume a session whose transport was lost, the routes and the DNS of the tunnel stay in place for up to 97 seconds although nothing answers behind them. With a tunnel that carries everything the Mac has no network at all, and the look-up of the gateway's name, which every attempt needs, goes to the DNS that is gone (issue #62).

## What Changes

- The routes and the DNS are withdrawn before the first attempt and come back once the session is resumed. The tunnel interface and its address stay, and macOS does not ask for the authorization again.
- A transport that stops without a word gets a drop time of 15 seconds, instead of when the system gives up by itself. The system looks at it only when it sends again, so it can take about twice as long.
- Three attempts for each loss, not for the whole session: a drop time makes losses more frequent. A loss within two minutes after a recovery goes on counting.
- A route is only taken for ours when the table of the system has it on our interface. `route` reports success also when the kernel refused, and the kernel deletes by prefix, so a recovery on another network could delete the route of that network. A prefix that another interface holds is left out, as it was in effect before.
- A transport that ended with a time-out is resumed like any other lost transport. It used to end the connection.
- The sign-in program and the tunnel program speak a new version with each other (`che-vpn/4`). They are installed together.

## Non-Goals

- Keeping traffic from leaving outside the tunnel while there is none. The same already happened once the three attempts had failed.
- Resuming when the gateway has another address on the new network.
- Noticing that the Mac changed its network before a transport fails.

## Capabilities

### New Capabilities

- `connection-recovery`: what happens to the network settings of the Mac while the transport of a session is lost.

### Modified Capabilities

(none)

## Impact

- Affected specs: connection-recovery
- Affected code:
  - New: Tests/NativePulseTests/NetworkControlTests.swift, Tests/LoginTests/RecoveryTests.swift
  - Modified: Sources/NativePulse/NetworkLease.swift, Sources/NativePulse/TLSChannel.swift, Sources/LocalChannel/channel.c, Sources/LocalChannel/include/LocalChannel.h, Sources/CheVPNLogin/Tunnel.swift, Sources/CheVPNTunnel/main.swift, Sources/Packaging/BundleCheck.swift, scripts/test_native.py, README.md, docs/security.md, docs/compatibility.md, CHANGELOG.md
  - Removed: (none)
