## MODIFIED Requirements

### Requirement: An unknown failure code in the stored state is read as a generic failure

When the state file holds a session whose failure code is not one this version of Che VPN knows, the file SHALL still be read: every stored connection SHALL be listed, and that session's failure SHALL be reported as the generic code `unrecognized`. The file SHALL NOT be reported as having an invalid format for this reason alone. The next action for a failed session with the code `unrecognized` SHALL be `review_failure`, and its message SHALL say that another version of Che VPN recorded the cause, without claiming which version is the newer one. A failure code this version knows SHALL be read unchanged. The status of a session whose failure is `unrecognized` SHALL have no `gateway_error_type` field, also when the state file holds an error type for it.

When this version writes the state file back for any reason that keeps the stored session (a new connection request replaces the session and its failure), the failure code it does not know SHALL be kept in the file exactly as it was read, together with its error type, and the text `unrecognized` SHALL NOT be written in its place, unless the file would then be larger than what is read (see the capability connection-scope).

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

### Requirement: The state file is read with or without names

The name SHALL be stored under the key `name` of its connection in the state file, and the key SHALL be absent for a connection without a name. A state file written before names existed, in which no connection has the key, SHALL be read with every connection listed and none having a name. Writing the state file for any other reason (a protocol choice, a sign-in preference, a new session, a removal of another connection) SHALL keep the names that are stored.

A name in the state file that is not in the form in which names are stored (the file was edited by hand, or written by another program: a text the rules of a name refuse, a text with white space at either end, or a text that is not in normalization form C) SHALL NOT appear in any reply: its connection SHALL be listed without a name, the file SHALL still be read, and the stored text SHALL be left as it is until a name is set or cleared for that connection, unless the file would then be larger than what is read (see the capability connection-scope). The form is compared code point by code point: a text that is only canonically equivalent to its stored form is not in the stored form. A name that is not shown SHALL NOT keep another connection from getting that name.

A `name` in the state file that is not a text (a number, a list, an object) SHALL be read as no name: the file SHALL still be read and every connection listed. Such a value SHALL NOT be kept when the file is written again: after the next write the connection has no `name` key.

Known limitation: two connections to which another program gave the same name are both shown with it; the rule against a name twice is applied only when a name is set.

A program of a version before this change ignores the key when it reads the file and leaves it out when it writes the file, so names are lost when such a program writes. This is a known limitation: README.md SHALL say that the AI client is restarted after an update so that no older server keeps running.

The login program of an older version that is still connected writes the state file when its connection ends, and drops the names as well; README.md SHALL therefore also say that connections are ended before an update.

No executable check: that a program of an older version drops the key when it writes. A check is possible: build the tag of that version with its dependencies in a job of its own and run it on a state file with names. It is not part of the tests of this repository, because those build one version and do not use the network, and the cost of such a job was judged higher than its use for one statement about a version that is no longer released. The behaviour follows from that version having no such key and is stated here as a limitation, not promised.

#### Scenario: A state file without names is read

- **WHEN** the state file has connections and no `name` key
- **THEN** every connection is listed and its status has no `name`

##### Example: a state file from before names

- **GIVEN** a state file with two connections, written without any `name` key
- **WHEN** the connections are listed
- **THEN** both are listed in their stored order, neither status has a `name` key, and a name can then be set on either

#### Scenario: The state file is written for another reason

- **WHEN** a connection has a name and the state file is written for a reason of the Example
- **THEN** the name is still stored afterwards

##### Example: names survive other writes

| Stored before | Write | Names afterwards |
| ------------- | ----- | ---------------- |
| A named `臺大`, B without a name | the protocol of A is set to `pulse` | A `臺大`, B none |
| A named `臺大`, B without a name | remembering the sign-in of B is switched on | A `臺大`, B none |
| A named `臺大`, B named `Lab` | B is removed | A `臺大` |
| A named `臺大` | a connection request for A is recorded | A `臺大` |

#### Scenario: The state file holds a name the rules refuse

- **WHEN** the state file holds, for one connection, a name of the Example
- **THEN** every connection is listed, and the status of that connection has no `name`

##### Example: a stored name the rules refuse

| Stored `name` | Listed | `name` in the status |
| ------------- | ------ | -------------------- |
| `lab`, a line break, `3F` | yes | key absent |
| `https://vpn.example.org` | yes | key absent |
| forty-one times `名` | yes | key absent |
| a space, `臺大` | yes | key absent |
| `e` followed by U+0301 (not in normalization form C) | yes | key absent |
| the number 7 | yes | key absent |
| a list with the text `臺大` | yes | key absent |
| `臺大` | yes | `臺大` |


#### Scenario: A name that is not shown does not block that name

- **WHEN** the state file holds a name that is not shown, and that name in its stored form is set on another connection
- **THEN** it is accepted

##### Example: a name that is not shown is free

- **GIVEN** connection A whose stored name is `e` followed by U+0301, which is not shown because it is not in normalization form C, and connection B without a name
- **WHEN** the name of B is set to U+00E9, the same name in its stored form
- **THEN** it is accepted, B is listed with `name` = U+00E9, and the stored text of A is what it was

