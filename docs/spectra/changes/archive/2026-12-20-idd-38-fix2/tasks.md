## 1. The rules of a name

- [x] 1.0 Propose: this change's artifacts exist and validate.
- [x] 1.1 A name with an emoji modifier, a quotation mark, the form of an identifier, a combining mark after a space, digits in parentheses around dots, or a form that changes when normalized again is refused, and the name a connection already has is accepted beside a duplicate; the test with the marker `spec-example: stored-state / texts offered as a name` runs the new rows and fails before the fix. Requirement: A connection can carry a name that follows one set of rules.
- [x] 1.2 [after: 1.1] The texts the rules do not stop are accepted; test with the marker `spec-example: stored-state / what the rules do not stop`. Same requirement.
- [x] 1.3 [after: 1.1] The reason of the one check that is not automated is the one of the delta spec; verification: content review of the requirement The state file is read with or without names, and the tests with its markers still pass.

## 2. The add dialog and the tests

- [x] 2.1 The two fields of the add dialog are built by one function that the dialog uses; test with the marker `spec-example: mcp-tools / fields of the add dialog` calls it without a window and fails when the two values are swapped. Requirement: The add dialog takes an optional name.
- [x] 2.2 [after: 1.1] The test with the marker `spec-example: mcp-tools / address and name submitted in the dialog` runs the two rows with sixty-four connections. Same requirement.
- [x] 2.3 The tests with the markers `spec-example: mcp-tools / terminal output of rename`, `spec-example: stored-state / names survive other writes` and `spec-example: mcp-tools / the message of a rename` check the exit status and identifier of the second list, that the protocol and the preference were written, and that a text reply exists; verification: the tests pass. The guidance scenario of the requirement The server tells a client what a name is for names the statements of its Example.

## 3. Texts

- [x] 3.1 [after: 1.2] README.md, docs/security.md, CHANGELOG.md and the text of the rules say what the rules stop and what they do not, name the two colons, the identifier and the quotation mark, and README.md says that replies hold no address, account name or password of the settings while a name is free text; verification: content review against the delta specs.

## 4. Checks

- [x] 4.1 [after: 3.1] `make test` passes on the branch; verification: its exit status is 0.
