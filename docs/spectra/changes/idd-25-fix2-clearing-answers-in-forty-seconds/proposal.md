## Summary

What the first verify round of issue #25 found: the clearing is answered within the 40 seconds that are documented, the end by force looks at the program first, the program that clears keeps its lock and its alarm, and the specification says only what the tools show.

## Problem

- The specification says the clearing takes at most 40 seconds. The server asked the program to end after 40 seconds, ended it by force two seconds later and waited up to two more seconds, so a reply could take about 44 seconds.
- The end by force used the number of the process without looking whether the program still ran. The number of a program that has ended can belong to another program.
- The alarm of the program that clears does nothing when the program was started with that signal held back.
- The lock is the standard input of the program that clears. A program it starts would get the lock too.
- An address submitted in the add dialog after its 120 seconds was stored when the timer of the dialog was late.
- The specification said `vpn_list` shows that a clearing was not written, and that the version check of `vpn_connect` makes no other connection busy. Neither holds as written.
- Three tests did not drive what their Example states.

## Root Cause

The limit of the server was added to the time of the two steps that end the program, instead of containing them. The other points are missing checks and sentences that say more than the code does.

## Proposed Solution

- The server asks the program to end 38 seconds after its start, ends it by force after 39 seconds when it still runs, and answers within 40.
- Before the end by force it looks whether the program still runs.
- The program that clears lets the alarm signal through at its start, and marks its standard input so that nothing it starts gets it.
- The add dialog looks at its time again when the person submits.
- A lock that was handed over is not unlocked by `release` either.
- The sentences of the specification, README and CHANGELOG are corrected.
- The tests run the check of `vpn_connect` itself, put a write of the other program into every round of a removal, start the program with the alarm signal held back, and compare whole rules.

## Non-Goals

- The moment between looking at the program and the signal stays: Foundation gives no way to send a signal to a process only while it has not been collected.
- Where the tests find the built programs is not changed here.

## Success Criteria

- Every test named in the tasks fails when the behaviour it checks is taken away.
- `make test` passes.

## Impact

- Affected specs: mcp-tools
- Affected code: Sources/VPNCore/Manage.swift, Sources/VPNCore/Store.swift, Sources/CheVPNLogin/AddEntry.swift, Tests/VPNCoreTests/ClearingTests.swift, README.md, CHANGELOG.md
