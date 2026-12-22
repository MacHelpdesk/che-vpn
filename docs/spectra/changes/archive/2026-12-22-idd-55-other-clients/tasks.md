## 1. The measurement

- [x] 1.1 The surroundings are read from the network services and the route of an address; test with the marker `spec-example: mcp-tools / measuring other clients`. Requirement: The tunnels of other clients can be seen.
- [x] 1.2 The server lists nineteen tools; the tests with the markers `spec-example: mcp-tools / tools and their arguments` and `spec-example: mcp-tools / refused arguments` get the new rows. Requirement: The MCP server lists nineteen tools with a closed set of arguments.

## 2. The borrow and the terminal

- [x] 2.1 A borrow measures before it starts a connection; test with the marker `spec-example: mcp-tools / borrowing beside another client`. Requirement: A borrow does not start a connection beside another client.
- [x] 2.2 The command; test with the marker `spec-example: mcp-tools / terminal use of others`. Requirement: The terminal command others does what the tool does.
- [x] 2.3 The skill, README.md, docs/security.md and CHANGELOG.md say what is seen, what is not, and what was measured with a real client; verification: content review.

## 3. Checks

- [x] 3.1 `make test` passes; verification: its exit status is 0.
