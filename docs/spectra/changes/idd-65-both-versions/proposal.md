## Problem

The server was moved to swift-sdk 1.0 for MCP 2026-07-28 and to stop waking up while nothing is asked. The review after the merge measured that both hold, and found that no test does (issue #65).

## Root Cause

The tests speak only MCP 2025-11-25, and none looks at a server that is not asked anything.

## Proposed Solution

- Test a client of MCP 2026-07-28, and the wake-ups of the server between requests.

## Non-Goals

- Other versions in between: the library negotiates them.

## Success Criteria

- The new test passes.
- `make test` passes.

## Impact

- Affected specs: mcp-tools
- Affected code:
  - Modified: Tests/VPNCoreTests/ServeTests.swift
  - New: (none)
  - Removed: (none)
