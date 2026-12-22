## 1. The record

- [x] 1.1 A session holds its borrows and reads anything else as none; test with the marker `spec-example: stored-state / borrows in the state file`. Requirement: A session holds its borrows.

## 2. The tools

- [x] 2.1 The server lists eighteen tools; the tests with the markers `spec-example: mcp-tools / tools and their arguments` and `spec-example: mcp-tools / refused arguments` get the new rows. Requirement: The MCP server lists eighteen tools with a closed set of arguments.
- [x] 2.2 `vpn_borrow`; test with the marker `spec-example: mcp-tools / borrowing in each state`. Requirement: Borrowing a connection records who still needs it.
- [x] 2.3 `vpn_return` and the person taking over; test with the marker `spec-example: mcp-tools / returning a borrow`. Requirement: Returning disconnects only what was opened to be borrowed.
- [x] 2.7 A borrow belongs to its caller and to one session; tests with the markers `spec-example: mcp-tools / a cancelled borrow` and `spec-example: mcp-tools / waiting with a borrow`. Requirement: A borrow belongs to its caller and to one session.
- [x] 2.4 The two keys of a status; test with the marker `spec-example: mcp-tools / borrows in a status`. Requirement: A status shows the borrows of a session in use.
- [x] 2.5 The terminal commands; test with the marker `spec-example: mcp-tools / terminal use of borrow and return`. Requirement: The terminal commands borrow and return do what the tools do.
- [x] 2.6 The guidance; test with the marker `spec-example: mcp-tools / guidance about borrowing`. Requirement: The server tells a client how to borrow.

## 3. The plugin and the texts

- [x] 3.1 The skill; test with the marker `spec-example: claude-code-plugin / parts of the skill`. Requirement: The plugin holds the skill vpn-borrow.
- [x] 3.2 README.md, docs/security.md and CHANGELOG.md describe borrowing, and what was not tested with a real gateway; verification: content review.

## 4. Checks

- [x] 4.1 `make test` passes; verification: its exit status is 0.
