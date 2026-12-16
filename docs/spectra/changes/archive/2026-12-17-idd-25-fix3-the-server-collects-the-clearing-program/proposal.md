## Summary

What the second verify round of issue #25 found: the server starts and collects the program that clears itself, so that no signal can reach another program and the answer comes inside one deadline; and the tests measure what the code does where round 1 only read values.

## Problem

- The end by force used the number of a process that `Process` collects by itself at a moment the server does not know. Looking at the program first only made the gap smaller.
- 38, 1 and 1 seconds were three waits that each began when the one before had ended, and the last one was answered also when the program had not ended.
- No test measured how long the clearing takes: the call could go back to asking after the whole limit and every test passed.
- The specification said the mark on the standard input cannot be seen from outside. Another program of the same user can read it.
- The test of a server that ends during a clearing did not run the same command again, as its Example says.
- A test that failed to start its program went on with the process number 0 and would have ended its own process group.
- After a sleep the add dialog stayed open for the rest of its timer.

## Root Cause

Round 1 was answered with the smallest change for each point. Two points share one cause, the ownership of the child process, and the tests checked values of properties, not the calls that use them.

## Proposed Solution

- A small type starts the program with `posix_spawn` and collects it with `waitpid`. The number of the program stays its own until it is collected, so a signal sent before reaches it or nobody.
- The two moments, asking and forcing, are counted from the start of the program on a clock that does not follow the time of the computer. After the end by force the server waits until the program is collected, and answers then.
- The tests measure the time of the call, read the mark of the real login program from outside, run the same command again, and stop when a program cannot be started.
- The add dialog looks at its time every second.
- The texts say which connection goes on during a clearing, and nothing about tools no release had.

## Non-Goals

- A removal written as two writes is still found by chance (41 of 60 rounds when it was tried): nothing in the correct code lies between two writes that do not exist.
- Where the tests find the built programs (issue #31).

## Success Criteria

- Every test named in the tasks fails when the call it checks is changed at the place the reviewers named.
- `make test` passes.

## Impact

- Affected specs: mcp-tools
- Affected code: Sources/VPNCore/Manage.swift, Sources/VPNCore/Store.swift, Sources/CheVPNLogin/AddEntry.swift, Tests/VPNCoreTests/ClearingTests.swift, Tests/LoginTests/AddDialogTests.swift, README.md, CHANGELOG.md, docs/security.md
