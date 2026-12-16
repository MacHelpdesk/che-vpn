## Problem

Issue #25 lists nine items that the first version of the six MCP tools left. While website data is cleared, the server alone holds the lock that keeps connections from starting; when the server is ended, the clearing goes on and a connection can start beside it. The clearing has no limit: when its program hangs, every connection stays busy. The two minutes of the add dialog follow the clock of the computer. Four tests do not check what they are there for, and some texts are in the wrong place or unclear.

Found on the way (issue #28): on macOS 27.3 the login program crashed every time it was asked to clear website data, so `vpn_forget` failed, and `vpn_remove` for a connection that remembers its sign-in. All tests used a stand-in for it.

## Root Cause

The lock file is opened by the server and closed in the program it starts. The server waits for that program without a limit. The end of the dialog is a date. The reasons in the dialog and the rules of the validation are written twice, and so are the exit statuses.

## Proposed Solution

- The program that clears gets the lock file as its standard input. The lock belongs to the open file, so both hold it until both have ended.
- The program is ended after 40 seconds, and the action fails with the settings unchanged.
- The end of the dialog is measured on a clock that does not follow the time of the computer.
- The login program sets up WebKit before it asks for the stored identifiers (#28), and a test runs it.
- One list of exit statuses and one text of rules, with tests that compare them with what they describe.

## Non-Goals

- Completing a change whose server was ended: nobody is left to write it. The settings show it, and the same request completes it.

## Success Criteria

- A connection is refused while a killed server's clearing still runs, and can start afterwards.
- A clearing program that hangs, also one that ignores the request to end, is gone after its limit, and other connections start.
- Every test named in the tasks fails when the behaviour it checks is taken away.

## Impact

- Affected specs: mcp-tools
- Affected code:
  - Modified: Sources/VPNCore/Manage.swift, Sources/VPNCore/API.swift, Sources/VPNCore/Command.swift, Sources/VPNCore/Session.swift, Sources/VPNCore/Store.swift, Sources/CheVPNLogin/AddEntry.swift, Sources/CheVPNLogin/Entry.swift, Tests/VPNCoreTests/ManageTests.swift, Tests/LoginTests/AddDialogTests.swift, README.md, docs/security.md, CHANGELOG.md
  - New: Tests/VPNCoreTests/ClearingTests.swift
  - Removed: none
