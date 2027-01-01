## Why

Someone who works in the network of an institution reaches every web site from an address of that institution, also for reading that needs no right of the institution. Che VPN can only lead into an institution. This change adds the other direction: a connection that leads out, over WireGuard, to a VPN provider the person has an account with (issue 113, approach B).

## What Changes

- A second kind of connection, `outward`: made from a WireGuard file of a provider, without a sign-in page.
- The private key is made on this Mac and stays in the login keychain. Only the public key is shown.
- A new program `che-vpn-wireguard`, which runs as the person and carries the traffic with the library of wireguard-go.
- While the server does not answer, routes and DNS stay, so that nothing leaves through the other network. This is the opposite of what a connection into an institution does, and stays limited to outward connections.
- IPv6 is led into the tunnel and not carried, so that it does not go past it.
- A new tool `vpn_exit` says which way web traffic leaves this Mac now. The person marks the networks of an institution in the terminal.
- **BREAKING** for the build: building needs Go 1.23 or later besides Swift. What is installed needs neither.

## Non-Goals

- Two connections at the same time. One connection at a time stays the rule.
- A kill switch. When the sign-in program is ended by force, the network is given back as it was; the documents say so.
- Hiding who reads: cookies and the provider still see it. Getting around a block of a web site.
- WireGuard files with a second peer, a pre-shared key, hooks, or only some of the addresses.
- An add dialog for WireGuard files. The terminal command is enough for the person who adds one.

## Assumptions

- ASSUMPTION: wireguard-go is used as a library, because its own main program needs administrator rights for its socket.
- ASSUMPTION: traffic is held while the server does not answer, until it answers again or the person ends the connection.
- ASSUMPTION: which network belongs to an institution is said by the person; no service on the internet is asked for the own address.
- ASSUMPTION: one pair of keys for this Mac is enough, because a provider registers a public key once for all its servers.

## Capabilities

### New Capabilities

- `outward-connection`: adding, keeping, starting and holding a connection that leads out over WireGuard, and saying which way web traffic leaves

### Modified Capabilities

- `connection-recovery`: the withdrawal of routes does not apply to outward connections
- `connection-scope`: the settings of the tunnel program have the form 6
- `mcp-tools`: twenty tools
- `packaging`: four programs, and the licences of the Go modules
- `claude-code-plugin`: the launcher checks the fourth program

## Impact

- Affected specs: outward-connection, connection-recovery, connection-scope, mcp-tools, packaging, claude-code-plugin
- Affected code:
  - New: wireguard/main.go, wireguard/engine.go, wireguard/engine_test.go, wireguard/go.mod, wireguard/go.sum, Sources/VPNCore/Outward.swift, Sources/VPNCore/Exit.swift, Sources/CheVPNLogin/OutwardKey.swift, Sources/CheVPNLogin/OutwardTunnel.swift, Tests/VPNCoreTests/OutwardTests.swift, Tests/VPNCoreTests/ExitTests.swift, Tests/LoginTests/OutwardTests.swift, Tests/NativePulseTests/OutwardTests.swift
  - Modified: Sources/VPNCore/Store.swift, Sources/VPNCore/Session.swift, Sources/VPNCore/API.swift, Sources/VPNCore/Command.swift, Sources/VPNCore/Manage.swift, Sources/VPNCore/Scope.swift, Sources/VPNCore/Others.swift, Sources/CheVPNLogin/Entry.swift, Sources/CheVPNLogin/Tunnel.swift, Sources/NativePulse/Configuration.swift, Sources/NativePulse/NetworkLease.swift, Sources/NativePulse/TunnelRequest.swift, Sources/LocalChannel/channel.c, Sources/Packaging/Layout.swift, Sources/Packaging/BundleCheck.swift, Sources/Packaging/Notices.swift, Sources/Packaging/Release.swift, Sources/Installing/Installer.swift, Makefile, .github/workflows/ci.yml, plugin/scripts/serve.sh, plugin/skills/vpn-borrow/SKILL.md, README.md, docs/security.md, docs/compatibility.md, CHANGELOG.md
  - Removed: (none)
