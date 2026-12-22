## ADDED Requirements

### Requirement: The plugin holds the skill vpn-borrow

The plugin SHALL hold one skill, `vpn-borrow`, that says how an AI client borrows and returns a connection with the tools of the server. It SHALL list, as closed lists, what the client does by itself, what it asks first and what it does not do. It SHALL allow no tools beforehand, so that the permission settings of the person decide.

#### Scenario: The skill is read

- **WHEN** the file of the skill is read
- **THEN** it has the parts of the Example

##### Example: parts of the skill

| Part |
| ---- |
| the name `vpn-borrow` in the front matter, and no `allowed-tools` |
| the headings `直接做`, `先問` and `不做` |
| the sentence that the lists are closed |
| only names of tools the server lists |
