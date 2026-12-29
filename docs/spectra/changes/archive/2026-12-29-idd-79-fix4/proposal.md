## Problem

The verification of issue #79 found two gaps that were there before: a button with an image, or one that sends with GET, could send the login to another site or into the address, and a control named `parentElement` made fields count as visible that are not.

## Root Cause

The buttons were taken from the elements of the form, which leave out those with an image, and only their address was looked at. The way up from a form was read by a name that a field can have.

## Proposed Solution

- Look at every button of the form: where it sends, how, and into which window.
- Read the way up from the interface of nodes.

## Non-Goals

- Pages whose program sends the fields.

## Success Criteria

- The new pages of the tests fail without the change.
- `make test` passes.

## Impact

- Affected specs: keychain-fill
- Affected code:
  - Modified: Sources/CheVPNLogin/SecureFill.swift, Tests/LoginTests/SecureFillTests.swift
  - New: (none)
  - Removed: (none)
