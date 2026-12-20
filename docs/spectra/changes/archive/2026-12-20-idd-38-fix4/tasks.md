## 1. The rules of a name

- [x] 1.0 Propose: this change's artifacts exist and validate.
- [x] 1.1 U+FFFC, a small or vertical dot or colon between characters in parentheses, U+200B alone and a text of more than 1024 bytes are refused; the test with the marker `spec-example: stored-state / texts offered as a name` runs the new rows, six of which fail before the fix. Requirement: A connection can carry a name that follows one set of rules.

## 2. The add dialog and the tests

- [x] 2.1 The loop of the add dialog takes the function that shows one dialog; test with the marker `spec-example: mcp-tools / what the program shows after each answer` answers it without a window. Requirement: The add dialog takes an optional name.
- [x] 2.2 The tests of a name that is not shown, of the rename tool and of the terminal command find each connection by its identifier, compare the state file before and after a refusal, and compare the settings the program really uses before and after the first command; verification: the tests pass.

## 3. Checks

- [x] 3.1 [after: 2.1] `make test` passes on the branch; verification: its exit status is 0.
