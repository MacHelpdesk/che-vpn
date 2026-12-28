## Problem

The second verification of issue #73 found that the fix of the first one covers only a part. Settings of another format, or with a length that is wrong, still end a recovery with a failure that says the gateway offers no tunnel or that nothing was connected. An answer without any settings is now called a change of the settings. The specification also compares an IPv6 address of the gateway, which the program does not know.

## Root Cause

The failure was translated around everything that is received, and only one of the three errors of reading the settings.

## Proposed Solution

- The translation is where the settings are read, for each error of reading them.
- The specification says what counts as different, what an answer without settings ends with, and that the address of the gateway is compared when it is an IPv4 address.

## Non-Goals

- Other failures at the first set-up.

## Success Criteria

- The tests of the Example pass, with a row for each case.
- `make test` passes.

## Impact

- Affected specs: connection-recovery
- Affected code:
  - Modified: Sources/NativePulse/Authentication.swift, Sources/NativePulse/Configuration.swift, Tests/NativePulseTests/RecoveryTests.swift, docs/security.md
  - New: (none)
  - Removed: (none)
