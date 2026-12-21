## 1. The name in the stored state

- [x] 1.0 Propose: this change's artifacts exist and validate.
- [x] 1.1 A text offered as a name is accepted or refused by one validation (design: one type decides what a name is; the tool, the terminal command and the add dialog call it), and an accepted name is stored trimmed and in normalization form C; test with the marker `spec-example: stored-state / texts offered as a name` runs every row of the Example and fails before the validation exists. Requirement: A connection can carry a name that follows one set of rules.
- [x] 1.2 [after: 1.1] An empty or white-space-only text clears the name of a connection; test with the marker `spec-example: stored-state / clearing a name`. Same requirement.
- [x] 1.3 [after: 1.1] A state file without any `name` key lists every connection without a name, and a name can then be set; test with the marker `spec-example: stored-state / a state file from before names` reads a literal file. Requirement: The state file is read with or without names.
- [x] 1.5 [after: 1.3] A stored name that the character rules refuse is not shown in any reply and the file is still read; test with the marker `spec-example: stored-state / a stored name the rules refuse` writes literal files. Requirement: The state file is read with or without names.
- [x] 1.4 [after: 1.2] A stored name is kept when the state file is written for another reason; test with the marker `spec-example: stored-state / names survive other writes` runs every row. Same requirement.

## 2. The tool, the replies and the terminal command

- [x] 2.1 [after: 1.2] The server lists sixteen tools and `vpn_rename` refuses a wrong argument set; the existing tests with the markers `spec-example: mcp-tools / tools and their arguments` and `spec-example: mcp-tools / refused arguments` in Tests/VPNCoreTests/ManageTests.swift are extended with the new rows (the count there is 15 today). Requirement: The MCP server lists sixteen tools with a closed set of arguments (it replaces the removed requirement The MCP server lists fifteen tools with a closed set of arguments).
- [x] 2.2 [after: 2.1] `vpn_rename` sets or clears the name and answers with the codes of the Example; test with the marker `spec-example: mcp-tools / replies of vpn_rename` runs every row. Requirement: The rename tool sets or clears the name of a connection.
- [x] 2.3 [after: 2.1] `vpn_rename` carries its hints; test with the marker `spec-example: mcp-tools / hints of vpn_rename`. Same requirement.
- [x] 2.4 [after: 2.2] Renaming a connected connection leaves its state and stored session as they were; test with the marker `spec-example: mcp-tools / a rename leaves the session alone`. Same requirement.
- [x] 2.5 [after: 2.2] A listed status has `name` only when the connection has one, and no other key changes; test with the marker `spec-example: mcp-tools / name in the listed statuses` compares the keys of both statuses. Requirement: Replies that list connections carry the name.
- [x] 2.6 [after: 2.2] `che-vpn rename <id> [name]` prints the reply and ends with the exit status of the Example, and the help text has a line for `rename`; test with the marker `spec-example: mcp-tools / terminal output of rename` runs the commands in order. Requirement: The terminal command rename does what the tool does.
- [x] 2.7 [after: 2.2] The server instructions name `vpn_rename`, the person's word and what a name must not hold; test with the marker `spec-example: mcp-tools / guidance about names`. Requirement: The server tells a client what a name is for.

## 3. The add dialog

- [x] 3.1 [after: 1.2] The decision of the add dialog takes an address and a name: a refused name stores nothing, an existing address keeps its name; test with the marker `spec-example: mcp-tools / address and name submitted in the dialog` runs every row through `AddEntry.submit`. Requirement: The add dialog takes an optional name.
- [x] 3.2 [after: 3.1] The window of the add dialog has a second, optional field for the name, asks again with the rules of a name when a name is refused, and says that the name is shown to the AI; verification: content review of Sources/CheVPNLogin/AddEntry.swift (the requirement states why no test opens the window), and the existing tests of Tests/LoginTests/AddDialogTests.swift still pass.

## 4. Texts

- [x] 4.1 [after: 2.6] README.md lists `vpn_rename` and `che-vpn rename`, says that `list` and `status` show the name, and says to restart the AI client after an update so that no older server drops the names; docs/security.md says that a name reaches the AI and what it must not hold; CHANGELOG.md has the entry under the unreleased heading; verification: content review against the two delta specs.

## 5. Checks

- [x] 5.1 [after: 4.1] `make test` passes on the branch; verification: its exit status is 0.
