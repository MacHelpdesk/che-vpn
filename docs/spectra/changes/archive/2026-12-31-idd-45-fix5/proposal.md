## Problem

In the real test the window waited for 允許這次連線, and after 90 seconds it said that it waited for the site.

## Root Cause

The reminder did not know about the button.

## Proposed Solution

- Name the button in the reminder, and show it in the accent colour.

## Non-Goals

- Pressing it with a key.

## Success Criteria

- The new test fails without the change.

## Impact

- Affected specs: auto-login
- Affected code:
  - Modified: Sources/CheVPNLogin/LoginWindow.swift, Sources/CheVPNLogin/Entry.swift, Tests/LoginTests/SignInTests.swift
  - New: (none)
  - Removed: (none)
