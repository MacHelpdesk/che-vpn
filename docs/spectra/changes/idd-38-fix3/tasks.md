## 1. The rules of a name

- [x] 1.0 Propose: this change's artifacts exist and validate.
- [x] 1.1 An identifier behind a code point that joins the following letter, and letters in parentheses around a dot, are refused; the test with the marker `spec-example: stored-state / texts offered as a name` runs the two new rows and fails before the fix. Requirement: A connection can carry a name that follows one set of rules.
- [x] 1.2 The tests with the markers `spec-example: stored-state / a stored name the rules refuse` and `spec-example: mcp-tools / address and name submitted in the dialog` find each status by the identifier of its fixture and compare address and name of every connection before and after a refusal; verification: the tests pass. The reason about the older version in the requirement The state file is read with or without names is the one of the delta spec (content review).

## 2. The add dialog

- [x] 2.1 The dialog is put together by one function that the program uses; test with the marker `spec-example: mcp-tools / the dialog as it is put together` calls it without showing a window. Requirement: The add dialog takes an optional name.

## 3. Checks

- [x] 3.1 [after: 2.1] `make test` passes on the branch; verification: its exit status is 0.
