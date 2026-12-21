## 1. The seconds of a wait

- [x] 1.0 Propose: this change's artifacts exist and validate.
- [x] 1.1 A wait whose seconds do not fit is refused with the message that names the range, and other arguments keep the general message; test with the marker `spec-example: mcp-tools / seconds of a wait` runs every row and fails before the change. Requirement: A wait says which seconds it takes.
- [x] 1.2 [after: 1.1] The terminal command gives the same reply, also for seconds that are not a whole number; test with the marker `spec-example: mcp-tools / seconds of a wait in the terminal` runs the program and fails before the change. Same requirement.
- [x] 1.3 [after: 1.1] The line of `wait` in the usage text states the range and the default of the schema; test with the marker `spec-example: mcp-tools / the line of wait in the usage text` compares it with the schema and fails before the change. Same requirement.

## 2. Text and checks

- [x] 2.1 [after: 1.2] CHANGELOG.md names the new message, the usage line and the change of the output stream; verification: content review against the proposal.
- [x] 2.2 [after: 2.1] `make test` passes on the branch; verification: its exit status is 0.
