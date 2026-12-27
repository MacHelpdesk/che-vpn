## 1. Before a connection starts

- [x] 1.1 The sign-in program looks at the scope first; test with the marker `spectra-scenario: connection-scope / The sign-in program starts / start by scope`. Requirement: A connection whose scope cannot be used does not start.

## 2. What is applied

- [x] 2.1 Only narrowed settings may have more than 255 ranges, the tunnel program refuses narrowed settings without an address or with DNS, and it answers with version 5; tests in Tests/NativePulseTests/ScopeTests.swift and scripts/test_native.py. Requirement: A scope only narrows what the gateway gives.
- [x] 2.2 The tests use the receiver of the tunnel program, and 1024 and 1025 routes are tested; tests with the markers `spectra-scenario: connection-scope / The settings of the gateway are narrowed / routes of a limited scope` and `spectra-scenario: connection-scope / The result is larger than what can be applied / size of a narrowed result`. Requirement: A scope only narrows what the gateway gives.

## 3. What is stored

- [x] 3.1 A scope that covers the same addresses changes nothing and writes nothing; test with the marker `spectra-scenario: connection-scope / The same addresses are set again / scopes that cover the same addresses`. Requirement: The scope is changed only while the connection is not in use.
- [x] 3.2 Settings leave room for the state of a session, and a connection is ended also with a full file; tests with the markers `spectra-scenario: connection-scope / A write would make the file too large / size of the state file` and `spectra-scenario: connection-scope / A connection is ended while the file is full / a session in a full file`. Requirement: The state file is never written larger than it is read.

## 4. Documents and checks

- [x] 4.1 [after: 3.2] README.md, docs/security.md, CHANGELOG.md, the guidance and the skill vpn-borrow follow; verification: content review.
- [x] 4.2 [after: 4.1] `make test` passes; verification: its exit status is 0.
