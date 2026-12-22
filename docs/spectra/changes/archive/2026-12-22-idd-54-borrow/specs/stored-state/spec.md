## ADDED Requirements

### Requirement: A session holds its borrows

A stored session SHALL be able to hold the borrows of that session: the identifiers of the borrows that were not returned, and whether the session was opened to be borrowed. Borrows belong to one session: a new session SHALL start without the borrows of an earlier one. A state file whose session has no borrows, or borrows that are not in the stored form, SHALL be read as a session without borrows that was not opened to be borrowed, and SHALL NOT make the file unreadable. A program that does not know borrows drops all of this when it writes the file; what is left SHALL be read the same way.

#### Scenario: A session is read

- **WHEN** a state file with a connected session is read
- **THEN** its borrows are those of the Example

##### Example: borrows in the state file

| `loan` of the session | Borrows | Opened to be borrowed |
| --------------------- | ------- | --------------------- |
| absent | 0 | no |
| `{"opened":true,"ids":["bor_0123456789abcdef"]}` | 1 | yes |
| `{"opened":true,"ids":["https://vpn.example.org"]}` | 0 | no |
| `{"opened":true,"ids":7}` | 0 | no |
| `{"opened":"yes","ids":["bor_0123456789abcdef"]}` | 0 | no |
| `{"opened":true,"ids":[]}` | 0 | no |
| `{"opened":true,"ids":["bor_0123456789abcdef","bor_0123456789abcdef"]}` | 0 | no |
| `"text"` | 0 | no |
