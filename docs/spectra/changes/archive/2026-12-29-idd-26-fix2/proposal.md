## Problem

The requirement on early requests said that every client waits for `initialize`, and that the only error is `-32600`. MCP 2026-07-28 has no `initialize`, and a request with another mistake gets the error of that mistake (second verification of issue #26).

## Root Cause

The sentence was written from the older protocol versions alone.

## Proposed Solution

- The requirement is about clients that open with `initialize`, and allows any error that says why.

## Non-Goals

- Another behaviour of the server: every request was answered.

## Success Criteria

- `make test` passes.

## Impact

- Affected specs: mcp-tools
- Affected code:
  - Modified: Tests/VPNCoreTests/ServeTests.swift, CHANGELOG.md
  - New: (none)
  - Removed: (none)
