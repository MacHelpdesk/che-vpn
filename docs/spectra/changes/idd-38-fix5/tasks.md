## 1. The order of trimming and the limit

- [x] 1.0 Propose: this change's artifacts exist and validate.
- [x] 1.1 A text of 1025 spaces clears the name and a name behind 1100 spaces is accepted; the tests with the markers `spec-example: stored-state / clearing a name` and `spec-example: stored-state / texts offered as a name` run the two new rows and fail before the fix. Requirement: A connection can carry a name that follows one set of rules.
- [x] 1.2 The test with the marker `spec-example: mcp-tools / address and name submitted in the dialog` runs the row of a configured address with a refused name; the list test requires exactly two statuses; verification: the tests pass. Requirement: The add dialog takes an optional name.
- [x] 1.3 [after: 1.1] `make test` passes on the branch; verification: its exit status is 0.
