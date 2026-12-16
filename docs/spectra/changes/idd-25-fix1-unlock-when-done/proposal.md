## Summary

A lock that keeps two actions apart is free at the moment its holder is done (issue #29, found while the changes of #25 were tested).

## Problem

A request could be answered `busy` although nobody used a connection: when the server was starting a program at the moment another request had just given back its lock.

## Root Cause

A lock belongs to the open file. The server gave it back by closing the file, which frees it only when no other copy of the open file is left. While a program is started, it has a copy of every open file for an instant. Measured with a small C program: 5,608 of 46,180 attempts found the lock taken when it was given back by closing, and none of 46,715 when it was unlocked first.

## Proposed Solution

- A lock is unlocked before its file is closed.
- A lock that was handed to the program that clears website data is only closed, as long as that program may still run. It is taken back when the program is known to have ended, or never started.

## Success Criteria

- The test for the Example fails without the unlocking, and fails when a lock that was handed over is unlocked as well.
- The tests of the clearing need no second attempt any more.

## Impact

- Affected specs: mcp-tools
- Affected code: Sources/VPNCore/Store.swift, Sources/VPNCore/Manage.swift, Tests/VPNCoreTests/ClearingTests.swift
