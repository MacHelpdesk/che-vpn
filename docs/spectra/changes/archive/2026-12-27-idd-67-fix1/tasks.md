## 1. What is applied

- [x] 1.1 The narrowed settings are followed from the gateway to the tunnel program; tests with the markers `spectra-scenario: connection-scope / The settings of the gateway are narrowed / routes of a limited scope` and `spectra-scenario: connection-scope / A lost transport comes back / a scope through a loss`. Requirement: A scope only narrows what the gateway gives.
- [x] 1.2 Every result up to 1024 routes is applied, and a larger one fails before the authorization; test with the marker `spectra-scenario: connection-scope / The result is larger than what can be applied / size of a narrowed result`. Requirement: A scope only narrows what the gateway gives.
- [x] 1.3 A limited connection without a route is not connected; test with the marker `spectra-scenario: connection-scope / Other interfaces hold the prefixes of the scope / prefixes held by other interfaces`. Requirement: A scope only narrows what the gateway gives.

## 2. What is stored

- [x] 2.1 A write that could not be read back is refused; test with the marker `spectra-scenario: connection-scope / A write would make the file too large / size of the state file`. Requirement: The state file is never written larger than it is read.
- [x] 2.2 The state is looked at before the text, equal scopes change nothing, repeated entries are shown once, and the command prints what it set; tests in Tests/VPNCoreTests/ScopeTests.swift. Requirement: The scope is changed only while the connection is not in use.

## 3. Documents and checks

- [x] 3.1 [after: 1.3, 2.2] README.md, docs/security.md, CHANGELOG.md, the guidance and the skill vpn-borrow say what the DNS does, where the addresses can be left, and no longer ask for a decision; verification: content review.
- [x] 3.2 [after: 3.1] `make test` passes; verification: its exit status is 0.
