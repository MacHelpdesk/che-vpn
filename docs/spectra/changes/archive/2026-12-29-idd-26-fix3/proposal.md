## Problem

The requirement on early requests promised `-32600` for every request that needs the handshake. A request with another mistake as well gets the error of that mistake (third verification of issue #26).

## Root Cause

The library looks at the protocol version and the progress token first.

## Proposed Solution

- The sentence names `-32600` only for a request with no other mistake.

## Non-Goals

- Another behaviour of the server.

## Success Criteria

- `make test` passes.

## Impact

- Affected specs: mcp-tools
- Affected code:
  - Modified: CHANGELOG.md
  - New: (none)
  - Removed: (none)
