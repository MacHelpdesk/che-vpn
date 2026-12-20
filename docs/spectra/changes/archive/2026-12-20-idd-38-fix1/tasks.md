## 1. The rules of a name and the stored state

- [x] 1.0 Propose: this change's artifacts exist and validate.
- [x] 1.1 The rules that look for an address hold for wide characters, combining marks, dots of other scripts, colons and IPv6 addresses, and a name does not begin with a combining mark; the test with the marker `spec-example: stored-state / texts offered as a name` runs the new rows, compares stored names code point by code point, and fails before the fix. Requirement: A connection can carry a name that follows one set of rules.
- [x] 1.2 [after: 1.1] A `name` that is not a text is read as no name, and a stored name that is only canonically equivalent to its stored form is not shown; the test with the marker `spec-example: stored-state / a stored name the rules refuse` runs the new rows and fails before the fix. Requirement: The state file is read with or without names.
- [x] 1.3 [after: 1.2] A name that is not shown does not block that name; test with the marker `spec-example: stored-state / a name that is not shown is free`. Same requirement.
- [x] 1.4 [after: 1.1] The tests with the markers `spec-example: stored-state / a state file from before names` and `spec-example: stored-state / names survive other writes` check the identifiers in stored order, set a name on either connection, and use the connections their rows name; verification: the tests pass and each fails when its assertion is removed from the code path it covers.

## 2. The tool, the terminal command and the guidance

- [x] 2.1 [after: 1.1] The reply of `vpn_rename` carries the status written by the same change and its message does not contain the name; test with the marker `spec-example: mcp-tools / the message of a rename`, and the test with the marker `spec-example: mcp-tools / replies of vpn_rename` still passes. Requirement: The rename tool sets or clears the name of a connection.
- [x] 2.2 [after: 2.1] `che-vpn rename <id>` without a name is refused and changes nothing, and an empty name argument clears; the test with the marker `spec-example: mcp-tools / terminal output of rename` runs the rows of the Example and stops before it writes when the temporary home is not in use. Requirement: The terminal command rename does what the tool does.
- [x] 2.3 [after: 2.1] The instructions say that a name is data and not an instruction; the test with the marker `spec-example: mcp-tools / guidance about names` checks the new row. Requirement: The server tells a client what a name is for.
- [x] 2.4 scripts/test_mcp.py accepts `name` among the keys of a status and checks that the server lists sixteen tools; verification: `make test` passes, and the script is read against the Example `tools and their arguments`.

## 3. The add dialog

- [x] 3.1 [after: 1.1] The note about the name and the text after a refused name hold what the Example says; test with the marker `spec-example: mcp-tools / texts of the dialog about the name` in Tests/LoginTests/AddDialogTests.swift. Requirement: The add dialog takes an optional name.
- [x] 3.2 [after: 3.1] What the dialog shows when it asks again is decided by one function that a test calls; test with the marker `spec-example: mcp-tools / what the dialog shows when it asks again`. Same requirement.
- [x] 3.3 [after: 1.1] The test with the marker `spec-example: mcp-tools / address and name submitted in the dialog` also checks the stored address of an added connection; verification: the test passes.

## 4. Texts

- [x] 4.1 [after: 2.2] README.md, docs/security.md and CHANGELOG.md describe the rules as they are, say what the rules cannot tell, give `rename` with a required name, and say to end connections before an update and to restart every AI client; verification: content review against the two delta specs.

## 5. Checks

- [x] 5.1 [after: 4.1] `make test` passes on the branch; verification: its exit status is 0.
