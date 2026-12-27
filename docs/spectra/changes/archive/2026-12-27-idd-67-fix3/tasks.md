## 1. Before a connection starts

- [x] 1.1 The scope is looked at when a connection is started, for each protocol; test with the marker `spectra-scenario: connection-scope / A connection of each protocol is asked for / an unreadable scope by protocol`. Requirement: A connection whose scope cannot be used does not start.
- [x] 1.2 The start of the sign-in program is tested through its own entry; test with the marker `spectra-scenario: connection-scope / The sign-in program starts / start by scope`. Requirement: A connection whose scope cannot be used does not start.
- [x] 1.3 Only a tunnel program that takes the same settings is used; test with the marker `spectra-scenario: connection-scope / The sign-in program looks for the tunnel program / answers of a tunnel program`. Requirement: The sign-in program uses only a tunnel program that takes its settings.

## 2. The state file

- [x] 2.1 A write that does not fit leaves out what cannot be read, and no write is refused for its size; tests with the markers `spectra-scenario: connection-scope / A write would make the file too large / what a full file holds` and `spectra-scenario: connection-scope / A connection is ended while the file is full / a session in a full file`. Requirements: The state file is never written larger than it is read; A stored scope that cannot be read is never taken for global; An unknown failure code in the stored state is read as a generic failure; The state file is read with or without names.
- [x] 2.2 [after: 2.1] The largest settings of 64 connections fit, and random unreadable values never make the file unreadable; tests in Tests/VPNCoreTests/ScopeTests.swift. Requirement: The state file is never written larger than it is read.

## 3. What is applied

- [x] 3.1 A prefix that is free after a loss is applied, and the tests compare the reported failures; tests with the markers `spectra-scenario: connection-scope / Other interfaces hold the prefixes of the scope / prefixes held by other interfaces` and `spectra-scenario: connection-scope / The settings of the gateway are narrowed / routes of a limited scope`. Requirement: A scope only narrows what the gateway gives.

## 4. Documents and checks

- [x] 4.1 [after: 3.1] README.md, docs/security.md, CHANGELOG.md and the guidance follow; verification: content review.
- [x] 4.2 [after: 4.1] `make test` passes; verification: its exit status is 0.
