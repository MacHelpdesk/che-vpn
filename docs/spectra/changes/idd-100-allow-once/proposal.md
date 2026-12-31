## Problem

Every connection asks for the password of an administrator.

## Root Cause

The sign-in program starts the tunnel program with `osascript` and `with administrator privileges`. That permission is used up at once.

## Proposed Solution

- The tunnel program is a background service, registered with `SMAppService`. The person allows it once.
- Both sides check the signature of the other one over XPC.
- A connection that an AI tool asked for waits for a button before anything is contacted, because the password no longer stands in between.
- `che-vpn service` shows the state and removes the registration.
- The application asks for macOS 15, which it needs.

## Non-Goals

- Permission in advance for AI tools.
- Another protocol between the tunnel program and the sign-in program.

## Success Criteria

- The second connection asks for no password.
- No program without the signature of the sign-in program is served, nothing is started by its path with administrator rights, and no other process can take the place of the sign-in program.

## Impact

- Affected specs: auto-login, connection-recovery, connection-scope, packaging, session-termination, tunnel-start
- Affected code:
  - Modified: Sources/CheVPNLogin/Tunnel.swift, Sources/CheVPNLogin/Entry.swift, Sources/CheVPNLogin/SignIn.swift, Sources/CheVPNLogin/LoginWindow.swift, Sources/CheVPNTunnel/main.swift, Sources/NativePulse/TunnelProgram.swift, Sources/Packaging/Layout.swift, Sources/Packaging/BundleCheck.swift, Sources/CheVPNPackage/main.swift, Sources/VPNCore/API.swift, Sources/VPNCore/Command.swift, Makefile, README.md, docs/security.md, CHANGELOG.md
  - New: Sources/CheVPNLogin/TunnelService.swift, Sources/NativePulse/TunnelRequest.swift
  - Removed: (none)
