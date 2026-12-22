## 1. What a wait answers

- [x] 1.0 Propose: this change's artifacts exist and validate.
- [x] 1.1 Arguments that do not fit are refused before any settings are read; test with the marker `spec-example: mcp-tools / arguments a wait refuses` uses settings that cannot be read. Requirement: A wait says which seconds it takes.
- [x] 1.2 A wait whose target is reached ends at once; test with the marker `spec-example: mcp-tools / seconds a wait takes` compares the time with the seconds that were asked for. Same requirement.
- [x] 1.3 The terminal command prints refusals on standard output and accepts seconds that fit; test with the marker `spec-example: mcp-tools / a wait in the terminal` runs the program and checks both outputs. Same requirement.
- [x] 1.4 The usage text is read from the output of `--help`; test with the marker `spec-example: mcp-tools / the line of wait in the usage text`. Same requirement.
- [x] 1.5 [after: 1.4] `make test` passes on the branch; verification: its exit status is 0.
