## Problem

The second look at the changes of issue #45 found that 使用者登入 counted as a button for something else, and that a button that only mentions 登入 was pressed instead of the one that sends the form.

## Root Cause

The word 使用者 was meant for a change of user, and a button that says 登入 always went first.

## Proposed Solution

- Leave 使用者 alone out of the words of another purpose, and add help, show and hide.
- Fill in only when a button that says 登入 sends nothing and another one sends the form.

## Non-Goals

- Reading what a program behind a button does.

## Success Criteria

- The new tests fail without the change.
- `make test` passes.

## Impact

- Affected specs: auto-login
- Affected code:
  - Modified: Sources/CheVPNLogin/SecureFill.swift, Tests/LoginTests/SignInTests.swift
  - New: (none)
  - Removed: (none)
