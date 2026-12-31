## Problem

The last look at issue #45 found three texts that promised or asked too much.

## Root Cause

They were written for one case of several.

## Proposed Solution

- Say that the person can also sign in by hand, and that the window asks the keychain again.
- Say what happens when the keychain holds the item twice.

## Non-Goals

- Finding out which of two items is meant.

## Success Criteria

- `make test` passes.

## Impact

- Affected specs: keychain-fill
- Affected code:
  - Modified: Sources/CheVPNLogin/LoginWindow.swift, Sources/VPNCore/API.swift
  - New: (none)
  - Removed: (none)
