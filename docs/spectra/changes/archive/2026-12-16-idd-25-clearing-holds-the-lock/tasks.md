## 1. Clearing

- [x] 1.1 The program that clears keeps the lock when the server is killed; ClearingTests.swift runs the real che-vpn with a stand-in beside it; marker `spec-example: mcp-tools / the server ends while website data is being cleared`. Verified by the test failing when the lock is not handed over. Requirement: The sign-in preference tools do what the terminal commands do.
- [x] 1.2 A clearing that hangs, ignores the request to end, fails, is ended by a signal or cannot start leaves the settings and no running program; marker `spec-example: mcp-tools / the clearing program does not end`. Verified by the test failing without the limit and without the forced end. Requirement: The sign-in preference tools do what the terminal commands do.
- [x] 1.3 The installed limit is 40 seconds; marker `spec-example: mcp-tools / fixed limit of the clearing`. Verified by `swift test`. Requirement: The sign-in preference tools do what the terminal commands do.
- [x] 1.4 A removal is completed while another program keeps switching remembering on; marker `spec-example: mcp-tools / remembering is switched on again and again during a removal`. Verified by the test failing with two writes. Requirement: The sign-in preference tools do what the terminal commands do.
- [x] 1.5 Checking another connection is refused during a clearing; marker `spec-example: mcp-tools / a connection starts while website data is being cleared`. Verified by `swift test`. Requirement: The sign-in preference tools do what the terminal commands do.
- [x] 1.6 The version check of `vpn_connect` concerns only its own connection; marker `spec-example: mcp-tools / a management tool while a connection checks the version`. Verified by `swift test`. Requirement: The sign-in preference tools do what the terminal commands do.
- [x] 1.7 The real login program clears the data of one connection and leaves that of another (issue #28: it crashed every time, because asking for the identifiers does not set up WebKit); marker `spec-example: mcp-tools / the website data is gone`. Verified by the test failing without the line that sets up WebKit. Requirement: The sign-in preference tools do what the terminal commands do.
- [x] 1.8 The real login program ends itself when it is stuck and nobody waits for it; marker `spec-example: mcp-tools / a clearing nobody waits for`. Verified by the test failing without the alarm. Requirement: The sign-in preference tools do what the terminal commands do.

## 2. Adding

- [x] 2.1 The end of the dialog is an instant of a clock that does not follow the time of the computer, 120 seconds after it opened; marker `spec-example: mcp-tools / fixed limits of adding`. Verified by the test not compiling with a date. Requirement: Adding a connection takes the address from the person on this computer.
- [x] 2.2 The real login program reports an open dialog and unusable settings before it opens a window; marker `spec-example: mcp-tools / the login program before its dialog opens`. Verified by the test failing with another exit status. Requirement: Adding a connection takes the address from the person on this computer.
- [x] 2.3 One list of exit statuses serves the login program and the server; marker `spec-example: mcp-tools / outcome of a submitted address`. Verified by the test failing with another status for the limit. Requirement: Adding a connection takes the address from the person on this computer.
- [x] 2.4 The reasons in the dialog stand beside the validation and name every rule; marker `spec-example: mcp-tools / reasons an address is not accepted`. Verified by the test failing without a reason and with a changed rule. Requirement: Adding a connection takes the address from the person on this computer.

## 3. Texts

- [x] 3.1 CHANGELOG.md lists the two changes of existing behaviour under the changes; README.md names `vpn_check` and describes an interrupted clearing; docs/security.md names who holds the lock. Verified by reading them against Sources/VPNCore/Manage.swift. Requirement: The sign-in preference tools do what the terminal commands do.
