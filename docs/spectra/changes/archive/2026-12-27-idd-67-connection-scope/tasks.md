## 1. The scope of a connection

- [x] 1.1 A scope is parsed, stored and refused by one set of rules; test with the marker `spectra-scenario: connection-scope / Texts are offered as a scope / texts offered as a scope`. Requirement: A scope is global or a list of addresses.
- [x] 1.2 [after: 1.1] A stored value that cannot be read is reported and kept; test with the marker `spectra-scenario: connection-scope / The state file is read / stored scopes`. Requirement: A stored scope that cannot be read is never taken for global.
- [x] 1.3 [after: 1.2] The scope is set only when the connection is not in use; test with the marker `spectra-scenario: connection-scope / A scope is set in each state / setting a scope in each state`. Requirement: The scope is changed only while the connection is not in use.

## 2. What is applied

- [x] 2.1 The settings of the gateway are narrowed to the scope, without DNS, and an empty result fails; test with the marker `spectra-scenario: connection-scope / The settings of the gateway are narrowed / routes of a limited scope`. Requirement: A scope only narrows what the gateway gives.
- [x] 2.2 [after: 2.1] The network of a limited scope is withdrawn and applied again as it was, and resuming compares what the gateway gave; test with the marker `spectra-scenario: connection-scope / A lost transport comes back / a scope through a loss`. Requirement: A scope only narrows what the gateway gives.
- [x] 2.3 [after: 1.2, 2.1] The sign-in program does not start with a scope it cannot read; test with the marker `spectra-scenario: connection-scope / The sign-in program starts / start by scope`. Requirement: A connection whose scope cannot be used does not start.

## 3. What the person and a client see

- [x] 3.1 [after: 1.2] The status and the guidance tell a client about the scope without an address; test with the marker `spectra-scenario: connection-scope / A client lists the connections and reads the guidance / scope in the replies`. Requirement: Replies say that a scope is limited and never which addresses.
- [x] 3.2 [after: 1.3] The terminal command shows and changes the scope; test with the marker `spectra-scenario: connection-scope / The command is run on a temporary profile / terminal output of scope`. Requirement: The terminal command scope shows and changes the scope.

## 4. Documents and checks

- [x] 4.1 [after: 3.2] README.md, docs/security.md, docs/compatibility.md, CHANGELOG.md and the skill vpn-borrow describe the scope, its limits, what an older version does to it, and that it was not tested with a real gateway; verification: content review.
- [x] 4.2 [after: 4.1] `make test` passes; verification: its exit status is 0.
