## ADDED Requirements

### Requirement: A connection can carry a name that follows one set of rules

A stored connection SHALL have an optional name. A name SHALL be accepted only when all rules of this requirement hold, whichever way it is set (the tool `vpn_rename`, the terminal command `rename`, the add dialog), and the accepted name SHALL be stored trimmed of leading and trailing white space and in Unicode normalization form C.

The rules, applied to the trimmed text:

- It has 1 to 40 characters, counted as a person counts them (extended grapheme clusters), and at most 80 Unicode code points, so that a character cannot be made long with combining marks.
- It has no code point of the Unicode general categories Cc, Cf, Cs, Co, Cn, Zl or Zp, no code point with the property Default_Ignorable_Code_Point, no variation selector and not U+2800. This excludes control characters, line breaks, direction controls, zero-width characters and other code points nobody sees, and therefore also emoji that are joined with U+200D or carry U+FE0F.
- Its only spaces are U+0020 and U+3000.
- It does not contain `://`, `/`, `\` or `@`.
- It has no `.` that stands between two characters out of the ASCII letters, the digits and `-`. This refuses a host name, an IPv4 address and a text such as `v1.2`, also in the middle of other text.
- No other connection of the same state file has the same name. Two names are the same when they are equal after normalization form KC and folding of case and of wide and narrow forms. Setting the name a connection already has SHALL be accepted.

A text that passes these rules can still be an account name or a password: the rules cannot tell, and the text of the rules SHALL say that a name must not hold an address, an account name or a password.

One text SHALL state these rules for the person, and it SHALL be the text shown wherever a name is refused.

A name SHALL NOT identify a connection in any command or tool: connections are addressed by their identifier only. A name SHALL NOT be derived from the address.

#### Scenario: A text is offered as a name

- **WHEN** a text is offered as the name of a connection
- **THEN** it is accepted or refused as in the Example, and an accepted name is stored in the form of the Example

##### Example: texts offered as a name

| Offered text | Other names in the file | Result | Stored name |
| ------------ | ----------------------- | ------ | ----------- |
| `臺大` | none | accepted | `臺大` |
| two spaces, `NTU VPN`, a line break | none | accepted | `NTU VPN` |
| `Lab (3F) - backup` | none | accepted | `Lab (3F) - backup` |
| forty times `名` | none | accepted | forty times `名` |
| forty-one times `名` | none | refused | nothing stored |
| `e` followed by U+0301 | none | accepted | U+00E9 |
| `vpn.example.org` | none | refused | nothing stored |
| `v1.2` | none | refused | nothing stored |
| `NTU v1.2` | none | refused | nothing stored |
| `NTU vpn.example.org` | none | refused | nothing stored |
| `(10.0.0.1:443)` | none | refused | nothing stored |
| `Dr. Lin` | none | accepted | `Dr. Lin` |
| `臺大　總區` (a wide space) | none | accepted | `臺大　總區` |
| `臺大`, U+00A0, `總區` | none | refused | nothing stored |
| `a` followed by one hundred times U+0301 | none | refused | nothing stored |
| `lab`, U+FE0F | none | refused | nothing stored |
| `lab`, U+3164 | none | refused | nothing stored |
| `lab`, U+2800 | none | refused | nothing stored |
| `ＮＴＵ` (wide letters) | `ntu` on another connection | refused | nothing stored |
| `https://vpn.example.org` | none | refused | nothing stored |
| `lab/3F` | none | refused | nothing stored |
| `lab\3F` | none | refused | nothing stored |
| `user@lab` | none | refused | nothing stored |
| `lab`, a line break, `3F` | none | refused | nothing stored |
| `lab`, U+202E, `3F` | none | refused | nothing stored |
| `lab`, U+200B, `3F` | none | refused | nothing stored |
| `lab`, U+0007 | none | refused | nothing stored |
| `ntu` | `NTU` on another connection | refused | nothing stored |
| `NTU` | `NTU` on the same connection | accepted | `NTU` |

#### Scenario: The name of a connection is cleared

- **WHEN** an empty text, or a text of white space only, is offered where a name is set
- **THEN** the connection has no name afterwards, and no rule of a name is applied

##### Example: clearing a name

| Name before | Offered text | Name after |
| ----------- | ------------ | ---------- |
| `臺大` | empty | none |
| `臺大` | three spaces | none |
| none | empty | none |

### Requirement: The state file is read with or without names

The name SHALL be stored under the key `name` of its connection in the state file, and the key SHALL be absent for a connection without a name. A state file written before names existed, in which no connection has the key, SHALL be read with every connection listed and none having a name. Writing the state file for any other reason (a protocol choice, a sign-in preference, a new session, a removal of another connection) SHALL keep the names that are stored.

A name in the state file that is not in the form in which names are stored (the file was edited by hand, or written by another program: a text the rules of a name refuse, a text with white space at either end, or a text that is not in normalization form C) SHALL NOT appear in any reply: its connection SHALL be listed without a name, the file SHALL still be read, and the stored text SHALL be left as it is until a name is set or cleared for that connection.

A program of a version before this change ignores the key when it reads the file and leaves it out when it writes the file, so names are lost when such a program writes. This is a known limitation: README.md SHALL say that the AI client is restarted after an update so that no older server keeps running.

No executable check: that a program of an older version drops the key when it writes needs a build of that version; the behaviour follows from that version having no such key and is stated here as a limitation, not promised.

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
| `臺大` | yes | `臺大` |
