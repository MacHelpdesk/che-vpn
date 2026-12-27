## 1. Before a connection starts

- [x] 1.1 The reply about a refused start is the one of its write; test `aRefusedStartIsReportedAsItWasWritten` in Tests/VPNCoreTests/ScopeTests.swift. Requirement: A connection whose scope cannot be used does not start.
- [x] 1.2 The start of the sign-in program is tested up to the first question; test with the marker `spectra-scenario: connection-scope / The sign-in program starts / start by scope`. Requirement: A connection whose scope cannot be used does not start.
- [x] 1.3 The settings carry the number of their form, and the look at the version ends in time; tests with the markers `spectra-scenario: connection-scope / The tunnel program is given settings / forms of the settings` and `spectra-scenario: connection-scope / The sign-in program looks for the tunnel program / answers of a tunnel program`. Requirement: The sign-in program uses only a tunnel program that takes its settings.

## 2. Routes and the state file

- [x] 2.1 The end of a connection whose prefixes were taken during a loss is tested; test with the marker `spectra-scenario: connection-scope / Other interfaces hold the prefixes of the scope / prefixes held by other interfaces`. Requirements: A scope only narrows what the gateway gives; The network settings do not point to a tunnel that is gone.
- [x] 2.2 A full file is written and a connection is ended through a tunnel with one; tests with the markers `spectra-scenario: connection-scope / A write would make the file too large / what a full file holds` and `spectra-scenario: connection-scope / A connection is ended while the file is full / a session in a full file`. Requirement: The state file is never written larger than it is read.
- [x] 2.3 The statement about a program of an older version is a limitation and not a check that was waived; verification: content review. Requirement: The state file is read with or without names.

## 3. Documents and checks

- [x] 3.1 [after: 2.3] The message, README.md, docs/security.md, CHANGELOG.md and the skill vpn-borrow follow; verification: content review.
- [x] 3.2 [after: 3.1] `make test` passes; verification: its exit status is 0.
