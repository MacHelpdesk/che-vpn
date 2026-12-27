## 1. Behaviour

- [x] 1.1 The look at the version ends in time whatever the program does; test with the marker `spectra-scenario: connection-scope / The sign-in program looks for the tunnel program / answers of a tunnel program`. Requirement: The sign-in program uses only a tunnel program that takes its settings.
- [x] 1.2 The reply about a refused negotiation is the one of its write; test `aRefusedStartIsReportedAsItWasWritten`. Requirement: A connection whose scope cannot be used does not start.
- [x] 1.3 A write that fits keeps the form of the file, and entries that stay are not rewritten; tests `aWriteThatFitsKeepsTheFormOfTheFile` and the marker `spectra-scenario: connection-scope / A write would make the file too large / what a full file holds`. Requirement: The state file is never written larger than it is read.

## 2. Tests of whole Examples

- [x] 2.1 The markers `spectra-scenario: connection-scope / The sign-in program starts / start by scope`, `spectra-scenario: connection-scope / Other interfaces hold the prefixes of the scope / prefixes held by other interfaces`, `spectra-scenario: connection-scope / The tunnel program is given settings / forms of the settings` and `spectra-scenario: connection-scope / A connection is ended while the file is full / a session in a full file` cover every row. Requirements: A connection whose scope cannot be used does not start; A scope only narrows what the gateway gives.

## 3. Statements and checks

- [x] 3.1 The limit of the JSON reader and the result of the terminal command are stated; verification: `theTerminalCommandScopeShowsAndChangesTheScope` and content review. Requirements: A stored scope that cannot be read is never taken for global; The terminal command scope shows and changes the scope.
- [x] 3.2 [after: 3.1] README.md, CHANGELOG.md and the usage text follow, and `make test` passes; verification: its exit status is 0.
