## MODIFIED Requirements

### Requirement: An unknown failure code in the stored state is read as a generic failure

When the state file holds a session whose failure code is not one this version of Che VPN knows, the file SHALL still be read: every stored connection SHALL be listed, and that session's failure SHALL be reported as the generic code `unrecognized`. The file SHALL NOT be reported as having an invalid format for this reason alone. The next action for a failed session with the code `unrecognized` SHALL be `review_failure`, and its message SHALL say that another version of Che VPN recorded the cause, without claiming which version is the newer one. A failure code this version knows SHALL be read unchanged. The status of a session whose failure is `unrecognized` SHALL have no `gateway_error_type` field, also when the state file holds an error type for it.

When this version writes the state file back for any reason that keeps the stored session (a new connection request replaces the session and its failure), the failure code it does not know SHALL be kept in the file exactly as it was read, together with its error type, and the text `unrecognized` SHALL NOT be written in its place. The code `unrecognized` is reported and not stored: recording it as the failure of a session SHALL leave the stored code as it is. The one exception to both sentences is a file that would be larger than what is read: there `unrecognized` takes the place of the code (see the capability connection-scope).

#### Scenario: The state file holds a failure code this version does not know

- **WHEN** the status is requested and the stored session failed with an unknown failure code
- **THEN** every connection is listed, and the failed one reports `unrecognized` with the next action `review_failure`

##### Example: reading a stored failure code

| Stored `failure` | Stored error type | Reported `failure` | `next_action` | `gateway_error_type` in status |
| ---------------- | ----------------- | ------------------ | ------------- | ------------------------------ |
| `codeFromANewerVersion` | none | `unrecognized` | `review_failure` | field absent |
| `codeFromANewerVersion` | 8 | `unrecognized` | `review_failure` | field absent |
| `sessionTimedOut` | 8 | `sessionTimedOut` | `retry` | 8 |
| `gatewayDenied` | none | `gatewayDenied` | `check_policy` | field absent |

##### Example: status as it is sent

- **GIVEN** a state file whose failed session has the failure code `codeFromANewerVersion` and the error type 8
- **WHEN** the status of that connection is encoded for a caller
- **THEN** the encoded object has `failure` equal to `unrecognized` and `next_action` equal to `review_failure`, and has no key `gateway_error_type`

#### Scenario: A failure that was read is given back

- **WHEN** the reported failure of the stored session is recorded for that session again
- **THEN** the code in the state file is the one it held

##### Example: the generic code is not stored

- **GIVEN** a state file whose session has the failure code `codeFromANewerVersion`
- **WHEN** the failure that is read from it, `unrecognized`, is recorded again
- **THEN** the file still holds `codeFromANewerVersion`

#### Scenario: Other connections stay readable

- **WHEN** the state file has two connections and the session of the first failed with an unknown failure code
- **THEN** both connections are listed and the second is reported as disconnected

##### Example: two connections and one unknown code

- **GIVEN** a state file with the connections one.example.org and two.example.org, and a failed session for the first with the failure code `codeFromANewerVersion`
- **WHEN** the status is requested
- **THEN** two connections are listed, the first with the failure `unrecognized` and the second with the state `disconnected` and no failure

#### Scenario: The state file is written back by a version that does not know the code

- **WHEN** this version updates the state file while the stored session has an unknown failure code
- **THEN** the file still holds that failure code and its error type, and the status still reports `unrecognized`

##### Example: write-back keeps the stored code

- **GIVEN** a state file whose failed session has the failure code `codeFromANewerVersion` and the error type 8
- **WHEN** another connection, three.example.org, is added
- **THEN** the file contains `"failure":"codeFromANewerVersion"` and `"gatewayErrorType":8`, does not contain the text `unrecognized`, lists two connections, and the status of the first connection reports `unrecognized`
