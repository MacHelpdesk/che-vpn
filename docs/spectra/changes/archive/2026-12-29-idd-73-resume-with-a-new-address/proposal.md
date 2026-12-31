## Why

After an outage of about 90 seconds a gateway took the session back without a new sign-in, and gave the Mac another address. Che VPN asked for settings that are the same in every field, gave the recovery up, and said that the virtual network interface could not be confirmed (issue #73).

## What Changes

- A session is resumed also when the gateway gives another address. Everything else it gives still has to be the same: the routes, the DNS, the search domains, the mask, the MTU and the address of the gateway itself.
- The request to put the network settings back carries the settings. The privileged program compares them itself with those the person authorized, and takes another address only. It puts the address on the interface before the routes and the DNS.
- When anything else differs, the connection ends with the new failure `settingsChanged`, which says that the gateway gave other network settings and asks the person to connect again.
- The request has a new code. A tunnel program of an earlier build does not know it, withdraws the network and ends, and so never puts an old address back for a new one.

## Non-Goals

- Resuming when the gateway itself has another address (#64).
- Waiting for a network before an attempt is counted (#75).
- Keeping connections of other programs alive. They are bound to the address that is gone.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `connection-recovery`: which settings of the gateway a recovery takes, and what the privileged program does with them.

## Impact

- Affected specs: connection-recovery
- Affected code:
  - Modified: Sources/NativePulse/Authentication.swift, Sources/NativePulse/Configuration.swift, Sources/NativePulse/NetworkLease.swift, Sources/NativePulse/Wire.swift, Sources/CheVPNLogin/Tunnel.swift, Sources/VPNCore/Session.swift, Sources/VPNCore/API.swift, Tests/NativePulseTests/RecoveryTests.swift, Tests/NativePulseTests/NetworkControlTests.swift, Tests/LoginTests/RecoveryTests.swift, Tests/LoginTests/ScopeTests.swift, README.md, docs/security.md, docs/compatibility.md, CHANGELOG.md
  - New: (none)
  - Removed: (none)
