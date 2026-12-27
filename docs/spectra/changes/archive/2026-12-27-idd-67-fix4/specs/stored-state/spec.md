## MODIFIED Requirements

### Requirement: The state file is read with or without names

The name SHALL be stored under the key `name` of its connection in the state file, and the key SHALL be absent for a connection without a name. A state file written before names existed, in which no connection has the key, SHALL be read with every connection listed and none having a name. Writing the state file for any other reason (a protocol choice, a sign-in preference, a new session, a removal of another connection) SHALL keep the names that are stored.

A name in the state file that is not in the form in which names are stored (the file was edited by hand, or written by another program: a text the rules of a name refuse, a text with white space at either end, or a text that is not in normalization form C) SHALL NOT appear in any reply: its connection SHALL be listed without a name, the file SHALL still be read, and the stored text SHALL be left as it is until a name is set or cleared for that connection, unless the file would then be larger than what is read (see the capability connection-scope). The form is compared code point by code point: a text that is only canonically equivalent to its stored form is not in the stored form. A name that is not shown SHALL NOT keep another connection from getting that name.

A `name` in the state file that is not a text (a number, a list, an object) SHALL be read as no name: the file SHALL still be read and every connection listed. Such a value SHALL NOT be kept when the file is written again: after the next write the connection has no `name` key.

Known limitation: two connections to which another program gave the same name are both shown with it; the rule against a name twice is applied only when a name is set.

A program of a version before this change ignores the key when it reads the file and leaves it out when it writes the file, so names are lost when such a program writes. This is a known limitation: README.md SHALL say that the AI client is restarted after an update so that no older server keeps running.

The login program of an older version that is still connected writes the state file when its connection ends, and drops the names as well; README.md SHALL therefore also say that connections are ended before an update.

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

