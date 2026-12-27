## Problem

The fifth verification of the connection scope (issue #67) found no defect in ordinary use. It found that the look at the version of the tunnel program had no end when that program ignores a request to end, that the reply about a refused negotiation was read in a second step, that a write that fits changed the form of the file, three behaviours the specification did not state, and tests that did not cover every row of their Example.

## Root Cause

The time limit asked the program to end instead of ending the wait. The other items are left-overs of the changes before.

## Proposed Solution

- One end for the answer and for the end of the program.
- The refused negotiation returns the status from the write that records it.
- A write that fits keeps the form of the file, and entries that stay are not rewritten.
- The specification states the limit of the JSON reader and what the terminal shows for a scope that cannot be read.
- The tests cover every row of their Examples through the receiver of the tunnel program and the start of the sign-in program.

## Non-Goals

- Reading a file that the JSON reader of the system refuses.

## Success Criteria

- The tests of the Examples pass.
- `make test` passes.

## Impact

- Affected specs: connection-scope
- Affected code:
  - Modified: Sources/VPNCore/Session.swift, Sources/VPNCore/API.swift, Sources/VPNCore/Store.swift, Sources/VPNCore/Scope.swift, Sources/VPNCore/Command.swift, Sources/CheVPNLogin/Tunnel.swift, Sources/CheVPNLogin/Entry.swift, Tests/VPNCoreTests/ScopeTests.swift, Tests/VPNCoreTests/PreflightTests.swift, Tests/VPNCoreTests/StoreTests.swift, Tests/NativePulseTests/ScopeTests.swift, Tests/LoginTests/ScopeTests.swift, README.md, CHANGELOG.md
  - New: (none)
  - Removed: (none)
