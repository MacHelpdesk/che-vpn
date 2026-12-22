## Why

Measured with a real client: when the last attempt of Che VPN had failed and another client was connected to the same entry, a borrow answered `retry_required`. The person was asked to retry a connection that was not needed (issue #55).

## What Changes

- A borrow of a connection whose last attempt failed measures the other clients as well, and answers `other_client_connected` when one leads to the entry. Otherwise it answers `retry_required` as before.

## Non-Goals

- Retrying a failed connection for a borrow.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `mcp-tools`: what a borrow answers after a failed attempt.

## Impact

- Affected specs: mcp-tools
- Affected code:
  - New: (none)
  - Modified: Sources/VPNCore/API.swift, Tests/VPNCoreTests/OthersTests.swift, README.md
  - Removed: (none)
