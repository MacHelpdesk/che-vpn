## Problem

The verification of issue #30 found that the new requirement was not true of a session that is starting, and that no test covered that asking never keeps the sign-in program from its lock.

## Root Cause

The sentence left out the 30 seconds in which a session has no program yet; the test looked at the lock after the readers had ended.

## Proposed Solution

- Limit the sentence.
- Take the lock again and again while others ask.

## Non-Goals

- Another behaviour.

## Success Criteria

- The test fails with a shared lock in place of the question.
- `make test` passes.

## Impact

- Affected specs: stored-state
- Affected code:
  - Modified: Tests/VPNCoreTests/StoreTests.swift
  - New: (none)
  - Removed: (none)
