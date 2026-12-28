## Problem

A client that sent `tools/list` without waiting for the reply to `initialize` often got no answer and no error (issues #26 and #53).

## Root Cause

The MCP library up to 0.12 looked at the messages at the same time and dropped a request that it saw before the handshake was done. Since the change to the library 1.0 (#65) such a request is refused with an error, and `AnsweringTransport` answers every request the server took. Nothing said so and nothing tested it.

## Proposed Solution

- State that each request is answered, also one that comes too early.
- Test four ways to send early against the program itself.

## Non-Goals

- Putting early requests off until the handshake is done: the protocol asks the client to wait.

## Success Criteria

- The test of the Example passes on this version and fails against the 0.6.0 that was published.
- `make test` passes.

## Impact

- Affected specs: mcp-tools
- Affected code:
  - Modified: CHANGELOG.md
  - New: Tests/VPNCoreTests/ServeTests.swift, Tests/VPNCoreTests/Programs.swift
  - Removed: (none)
