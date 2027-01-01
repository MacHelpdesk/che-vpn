## RENAMED Requirements

- FROM: ### Requirement: The MCP server lists nineteen tools with a closed set of arguments
  TO: ### Requirement: The MCP server lists twenty tools with a closed set of arguments

## MODIFIED Requirements

### Requirement: The MCP server lists twenty tools with a closed set of arguments

The MCP server SHALL list exactly the twenty tools of the Example. Every tool SHALL refuse arguments that are not in its row (`additionalProperties` is false), and a call with any other argument, with a `profile_id` that does not have the form `vpn_` followed by sixteen hexadecimal digits, or with a `borrow_id` that does not have the form `bor_` followed by sixteen hexadecimal digits, SHALL be answered with the error code `invalidArguments`. No tool SHALL have an argument for an address, an account name, a password, a verification code or a program path.

#### Scenario: A client lists the tools

- **WHEN** a client asks for the list of tools
- **THEN** the list has the names, arguments and required arguments of the Example

##### Example: tools and their arguments

| Tool | Arguments | Required |
| ---- | --------- | -------- |
| `vpn_list` | none | none |
| `vpn_add` | none | none |
| `vpn_status` | `profile_id` | `profile_id` |
| `vpn_check` | `profile_id` | `profile_id` |
| `vpn_connect` | `profile_id` | `profile_id` |
| `vpn_reconnect` | `profile_id` | `profile_id` |
| `vpn_disconnect` | `profile_id` | `profile_id` |
| `vpn_wait` | `profile_id`, `target`, `timeout_seconds`, `borrow_id` | `profile_id` |
| `vpn_keychain_status` | `profile_id` | `profile_id` |
| `vpn_keychain_setup` | `profile_id` | `profile_id` |
| `vpn_remove` | `profile_id` | `profile_id` |
| `vpn_forget` | `profile_id` | `profile_id` |
| `vpn_remember` | `profile_id` | `profile_id` |
| `vpn_preference` | `profile_id` | `profile_id` |
| `vpn_protocol` | `profile_id`, `mode` | `profile_id` |
| `vpn_rename` | `profile_id`, `name` | `profile_id`, `name` |
| `vpn_borrow` | `profile_id` | `profile_id` |
| `vpn_return` | `borrow_id` | `borrow_id` |
| `vpn_others` | none | none |
| `vpn_exit` | none | none |

#### Scenario: A call carries an argument the tool does not have

- **WHEN** a tool is called with an argument outside its row
- **THEN** the reply is an error with the code `invalidArguments` and nothing is changed

##### Example: refused arguments

| Call | Reply code |
| ---- | ---------- |
| `vpn_add` with `url` = `https://vpn.example.org` | `invalidArguments` |
| `vpn_remove` with `profile_id` and `force` = true | `invalidArguments` |
| `vpn_protocol` with `profile_id` and `mode` = `esp` | `invalidArguments` |
| `vpn_preference` with `profile_id` = `1` | `invalidArguments` |
| `vpn_rename` with `profile_id` and no `name` | `invalidArguments` |
| `vpn_rename` with `profile_id` and `name` = 7 | `invalidArguments` |
| `vpn_rename` with `profile_id`, `name` and `url` = `https://vpn.example.org` | `invalidArguments` |
| `vpn_borrow` with `profile_id` and `purpose` = `papers` | `invalidArguments` |
| `vpn_return` with `profile_id` | `invalidArguments` |
| `vpn_return` with `borrow_id` = `1` | `invalidArguments` |
| `vpn_wait` with `profile_id` and `borrow_id` = `1` | `invalidArguments` |
| `vpn_others` with `profile_id` | `invalidArguments` |
| `vpn_exit` with `profile_id` | `invalidArguments` |
