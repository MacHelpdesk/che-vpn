## ADDED Requirements

### Requirement: The server speaks the versions with and without a handshake

The server SHALL answer a client of MCP 2026-07-28, which sends its version with every request and no `initialize`, and a client of MCP 2025-11-25, which opens with `initialize`. Both SHALL get the same tools. While nothing is asked, the server SHALL NOT look for input at intervals.

#### Scenario: A client speaks one of the versions

- **WHEN** a client of one of the versions asks for the tools and calls `vpn_list`
- **THEN** both are answered, and the server is quiet afterwards

##### Example: how a client of each version asks

| Version | Opens with | Tools |
| ------- | ---------- | ----- |
| 2025-11-25 | `initialize` | 19 |
| 2026-07-28 | `server/discover`, or nothing | 19 |
