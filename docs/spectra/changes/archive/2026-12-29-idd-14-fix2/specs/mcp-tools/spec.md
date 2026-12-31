## MODIFIED Requirements

### Requirement: Returning disconnects only what was opened to be borrowed

`vpn_return` SHALL end the borrow `borrow_id`, except while the state of the session is one this version does not know: then it SHALL be answered with `unavailable` and change nothing. It SHALL disconnect only when no other borrow of the session is left, the session is in use, and the session is marked as opened to be borrowed. In every other case it SHALL leave the connection as it is. `vpn_connect` and `vpn_reconnect` for a connection whose session is in use SHALL take that mark away and keep the borrows. A `borrow_id` that no session holds SHALL be answered with `borrow_gone`, which is not an error, and no file SHALL be written.

#### Scenario: A borrow is returned

- **WHEN** `vpn_return` is called after the steps of a row
- **THEN** the reply and the state of the connection are those of the Example

##### Example: returning a borrow

| Steps before the return | Reply code | Connection after |
| ----------------------- | ---------- | ---------------- |
| borrow opened it, connected | `returned_disconnecting` | disconnecting |
| borrow opened it, the person has not signed in | `returned_disconnecting` | disconnecting |
| two borrows, the first one is returned | `returned` | connected |
| two borrows, both are returned | `returned_disconnecting` | disconnecting |
| the person connected, then borrow | `returned` | connected |
| borrow opened it, then `vpn_connect` | `returned` | connected |
| borrow opened it, then `vpn_reconnect` | `returned` | connected |
| borrow opened it, it ended, the person connected again | `borrow_gone` | connected |
| borrow opened it, an older version wrote the state file | `borrow_gone` | connected |
| borrow opened it, an older version wrote the state file, then a second borrow is returned | `returned` | connected |
| borrow opened it, the session ended | `returned` | disconnected |
| borrow opened it, already returned once and the person connected again | `borrow_gone` | connected |
