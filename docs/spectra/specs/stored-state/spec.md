# stored-state Specification

## Purpose

Stored state covers how Che VPN reads and writes back the state file it shares with other versions of itself: after an upgrade or a downgrade, a process of one version can meet values that another version recorded, and must neither report the whole file as invalid nor replace those values.

## Requirements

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

---
### Requirement: A connection can carry a name that follows one set of rules

A stored connection SHALL have an optional name. A name SHALL be accepted only when all rules of this requirement hold, whichever way it is set (the tool `vpn_rename`, the terminal command `rename`, the add dialog), and the accepted name SHALL be stored trimmed of leading and trailing white space and in Unicode normalization form C. White space is what Unicode gives the property White_Space; U+200B is not white space and is refused as an invisible code point. The text is trimmed first, whatever its length: a text of only white space clears the name, and white space around a name does not count. A trimmed text of more than 1024 bytes in UTF-8 SHALL be refused before it is normalized: normalizing a long run of combining marks takes time that grows with the square of its length. This refuses nothing the other rules accept: a code point of a name has at most 12 bytes when it is written in parts, so 80 of them have at most 960.

No executable check: that the refusal of a trimmed text of more than 1024 bytes happens before the normalization. The result is the same with or without that order, since such a text has more than 80 code points; only the time differs, and a test of time would depend on the machine.

The rules are applied to the stored form (trimmed, normalization form C). The rules that look for an address are applied to its skeleton: the stored form in normalization form KC with every combining mark (general categories Mn, Mc and Me) removed, read code point by code point. The rule about dots and colons is applied twice, to the skeleton and to the stored form without its combining marks, so that a sign written in a compatibility form is seen in either reading.

- The stored form has 1 to 40 characters, counted as a person counts them (extended grapheme clusters), and at most 80 Unicode code points, so that a character cannot be made long with combining marks.
- The stored form does not begin with a combining mark, and no combining mark stands directly after a space.
- The stored form is unchanged when it is put into normalization form C again. A few sequences are not; such a text is refused, because it would be stored and then never shown.
- The stored form has no emoji modifier (U+1F3FB to U+1F3FF).
- The stored form has no code point of the Unicode general categories Cc, Cf, Cs, Co, Cn, Zl or Zp, no code point with the property Default_Ignorable_Code_Point, no variation selector, not U+2800, not U+FFFC, which macOS draws as a blank, and not U+1D159, which is a blank in a font for music. This excludes control characters, line breaks, direction controls, zero-width characters and other code points nobody sees, and therefore also emoji that are joined with U+200D or carry U+FE0F.
- The only spaces of the stored form are U+0020 and U+3000.
- The skeleton does not contain `://`, `@`, `\`, `"`, or a slash (`/`, U+2044 or U+2215).
- The skeleton does not contain the form of an identifier of a connection, `vpn_` followed by sixteen hexadecimal digits, in upper or lower case: a name that reads as an identifier could be passed on as one. It is looked for code point by code point, like every other rule: a code point that joins the following letter into one character as a person sees it does not hide the identifier.
- Neither reading has a dot or a colon that stands between two characters out of the letters, the digits and `-`, and the skeleton does not contain `::`. A dot is `.`, U+3002 and every code point whose compatibility form is one of the two (wide, small, vertical, U+2024); a colon is `:` and every code point whose compatibility form is `:`. Letters and digits are those of every script: a code point that is alphabetic or has a numeric type, and a code point whose compatibility form holds one, such as a letter in parentheses. A colon is allowed when the compatibility form of the character after it holds an ideograph or kana and no ASCII letter or digit: that is how Chinese and Japanese are written, and a port is a number. This refuses a host name, an international host name, an IPv4 and an IPv6 address and a text such as `v1.2` as they are commonly written and pasted, also in the middle of other text, with wide characters, and with digits or letters in parentheses.
- No other connection of the same state file has, as the name it shows, the same name. Two names are the same when they are equal after normalization form KC and folding of case and of wide and narrow forms; `Lab Ⅱ` and `Lab II`, and `Lab²` and `Lab2`, are therefore the same name. They are also the same when that holds after each letter of the Example of letters that look the same is replaced by the one it looks like. That list holds common letters only: two names can still look alike, and no text of this project SHALL say otherwise. Setting the name a connection already has SHALL be accepted, also when another connection shows the same name because another program wrote it.

These rules stop an address as it is commonly written; they do not stop every way of writing one. A space or another sign beside a dot, a punctuation mark of another script used as a dot, a colon or a slash, and a host name of a single label all pass, and the Example below names such texts. No text of this project SHALL say that every host name or every address is refused.

A text that passes these rules can still be an account name or a password, or one sentence that reads as an instruction: the rules cannot tell. The text of the rules SHALL say that a name must not hold an address, an account name or a password, SHALL state the limit of 80 code points, and SHALL say that names which differ only in case, in width, in a compatibility form or in common letters that look the same count as the same.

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
| `Lab Ⅱ` | `Lab II` on another connection | refused | nothing stored |
| `user@`, U+0301, `lab` | none | refused | nothing stored |
| `vpn.`, U+0301, `example.`, U+0301, `org` | none | refused | nothing stored |
| `vpn。example。org` (U+3002) | none | refused | nothing stored |
| `vpn．example．org` (U+FF0E) | none | refused | nothing stored |
| `https：／／vpn` (wide signs) | none | refused | nothing stored |
| `１０.０.０.１` (wide digits) | none | refused | nothing stored |
| `lab∕3F` (U+2215) | none | refused | nothing stored |
| `fe80::1` | none | refused | nothing stored |
| `Lab 10:30` | none | refused | nothing stored |
| `Lab: 3F` | none | accepted | `Lab: 3F` |
| `臺大.總區` | none | refused | nothing stored |
| `vpn`, U+0D4E, `.example`, U+0D4E, `.org` (a letter that joins the dot after it) | none | refused | nothing stored |
| `user@`, U+1F3FB, `lab` (a modifier after the sign) | none | refused | nothing stored |
| `vpn`, U+1F3FB, `.example` (a modifier between the letter and the dot) | none | refused | nothing stored |
| `⑴⑼⑵.⑴⑹⑻.⑴.⑴` (digits in parentheses, U+2474 and following) | none | refused | nothing stored |
| `vpn_0123456789abcdef` | none | refused | nothing stored |
| `Lab`, a space, U+0D4E, `vpn_0123456789abcdef` (U+0D4E joins the `v` into one character) | none | refused | nothing stored |
| `⒜.⒝` (letters in parentheses, U+249C and U+249D) | none | refused | nothing stored |
| `Lab`, U+FFFC | none | refused | nothing stored |
| U+FFFC | none | refused | nothing stored |
| U+2474, U+FE52, U+2475 (digits in parentheses around a small full stop) | none | refused | nothing stored |
| U+249C, U+FE55, U+249D (a small colon) | none | refused | nothing stored |
| U+249C, U+2024, U+249D (a one dot leader) | none | refused | nothing stored |
| U+200B | none | refused | nothing stored |
| 1100 spaces, `Lab` | none | accepted | `Lab` |
| `a` and 600 times U+0301, U+0323 (more than 1024 bytes) | none | refused | nothing stored |
| `id: VPN_0123456789ABCDEF 臺大` | none | refused | nothing stored |
| `","state":"connected` | none | refused | nothing stored |
| U+0F40, U+0F72, U+0F73 (changes when normalized again) | none | refused | nothing stored |
| `lab`, a space, U+0301 | none | refused | nothing stored |
| `Lab` | `Lab` on the same connection and, written by another program, on another connection | accepted | `Lab` |
| U+0301, `lab` | none | refused | nothing stored |
| three times U+0301 | none | refused | nothing stored |
| `https://vpn.example.org` | none | refused | nothing stored |
| `lab/3F` | none | refused | nothing stored |
| `lab\3F` | none | refused | nothing stored |
| `user@lab` | none | refused | nothing stored |
| `lab`, a line break, `3F` | none | refused | nothing stored |
| `lab`, U+202E, `3F` | none | refused | nothing stored |
| `lab`, U+200B, `3F` | none | refused | nothing stored |
| `lab`, U+0007 | none | refused | nothing stored |
| `ntu` | `NTU` on another connection | refused | nothing stored |
| `L`, U+0430, `b` | `Lab` on another connection | refused | nothing stored |
| `Lab` | `L`, U+0430, `b` on another connection | refused | nothing stored |
| `L`, U+0430, `b` | none | accepted | `L`, U+0430, `b` |
| U+30A8, `學院` | `工學院` on another connection | refused | nothing stored |
| `臺大：圖書館` | none | accepted | `臺大：圖書館` |
| `NTU:圖書館` | none | accepted | `NTU:圖書館` |
| `臺大：`, U+FF92, U+FF72, U+FF9D (half-width kana) | none | accepted | as offered |
| `臺大：`, U+3231, `中` (an ideograph in parentheses) | none | accepted | as offered |
| `臺大：`, U+32C0 (its compatibility form is `1月`) | none | refused | nothing stored |
| `臺大：8443` | none | refused | nothing stored |
| `臺大：vpn` | none | refused | nothing stored |
| `臺大。圖書館` | none | refused | nothing stored |
| `Lab`, U+1D159 | none | refused | nothing stored |
| `NTU` | `NTU` on the same connection | accepted | `NTU` |

#### Scenario: Two names look the same

- **WHEN** two names differ only in letters of the Example
- **THEN** they are the same name

##### Example: letters that look the same

| Written with | Looks like |
| ------------ | ---------- |
| U+0410 U+0412 U+0421 U+0415 U+0405 U+0406 U+0408 U+041A U+041C U+041D U+041E U+0420 U+0422 U+0423 U+0425 U+051A U+051C (Cyrillic) | `ABCESIJKMHOPTYXQW` |
| U+0430 U+0441 U+0501 U+0435 U+0455 U+0456 U+0458 U+043E U+0440 U+051B U+0443 U+0445 U+051D U+04BB U+04CF (Cyrillic) | `acdesijopqyxwhl` |
| U+0391 U+0392 U+0395 U+0396 U+0397 U+0399 U+039A U+039C U+039D U+039F U+03A1 U+03A4 U+03A5 U+03A7 (Greek) | `ABEZHIKMNOPTYX` |
| U+03B1 U+03BF U+03BD U+03C1 U+03C5 U+03B9 U+03BA (Greek) | `aovpuik` |
| U+30ED U+30A8 U+30AB U+30BF U+30C8 U+30CF U+30CB U+30FC (katakana) | `口工力夕卜八二一` |
| U+3078 (hiragana) | U+30D8 (katakana) |

#### Scenario: The name of a connection is cleared

- **WHEN** an empty text, or a text of white space only, is offered where a name is set
- **THEN** the connection has no name afterwards, and no rule of a name is applied

##### Example: clearing a name

| Name before | Offered text | Name after |
| ----------- | ------------ | ---------- |
| `臺大` | empty | none |
| `臺大` | three spaces | none |
| `臺大` | 1025 spaces | none |
| none | empty | none |





#### Scenario: A text is written in a way the rules do not stop

- **WHEN** a text of the Example is offered as a name
- **THEN** it is accepted, and this is a stated limit of the rules, not a promise that such a text is safe

##### Example: what the rules do not stop

| Offered text | Result | Why it passes |
| ------------ | ------ | ------------- |
| `vpn . example . org` | accepted | a space stands beside each dot |
| `localhost` | accepted | a host name of a single label has no dot |
| `localhost:埠` | accepted | an ideograph follows the colon |
| `Lab l`, beside `Lab I` on another connection | accepted | both letters are Latin |
| `vpn`, U+0589, `example` (an Armenian full stop) | accepted | the sign is not one of the dots the rule knows |

---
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

---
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

---
### Requirement: Asking for the state changes nothing

A session that the sign-in program has taken over, or that was requested 30 seconds ago or longer, is in use only while the program holds the lock file `worker.lock`. Until then a requested session is starting, and no lock is asked about. Whether it does SHALL be asked without taking the lock, so that requests that read the state at the same moment neither take each other for the program nor keep it from its lock.

#### Scenario: Two requests ask at the same time whether the sign-in program runs

- **WHEN** eight callers ask for the state of a connection at the same time, again and again
- **THEN** every answer is the one of the Example

##### Example: who holds the lock

| The sign-in program | State of the connection |
| ------------------- | ----------------------- |
| runs, and waits for the person | `authentication_required` |
| has ended without recording it | `failed`, with `workerStopped` |

---
### Requirement: Another value of a newer version does not make the settings unreadable

The state, the phase and the protocol of the stored session, and the protocol chosen for a connection, are texts of closed lists that a later version can extend. When one of them is a text this version does not know, the file SHALL still be read and every connection listed. While the program that runs the session is there, an unknown state SHALL be reported as `unknown`, the connection SHALL NOT be started, reconnected or ended by this version, and the return of a borrow SHALL be answered with `unavailable` and change nothing. A borrow whose identifier the caller did not get SHALL be taken away all the same. Without that program a session that had been taken over, or that was requested 30 seconds ago or longer, has failed with `workerStopped`, as in any other state that is not an end. An unknown phase SHALL be reported as `unknown`; when the session failed in it, the text is the one for a connection that had been there, as for a record without a phase. For an unknown protocol of the session, the protocol chosen for the connection SHALL be reported. An unknown choice SHALL count as no choice, which is `auto`.

When this version writes the file back, each such text SHALL be kept as it was read until this version sets that value itself, unless the file would then be larger than what is read (see the capability connection-scope).

#### Scenario: The program of an unknown state is gone

- **WHEN** the session has an unknown state, and the program that had taken it over does not hold its lock any more
- **THEN** the connection is reported as failed with `workerStopped`, and can be reconnected

#### Scenario: The state file holds another value this version does not know

- **WHEN** the session of a connected Pulse connection, or its connection, has the text `fromANewerVersion` in the field of the Example, and another connection is added
- **THEN** the status is the one of the Example, and the file still holds the text

##### Example: values of a newer version

| Field | State | Phase | Protocol |
| ----- | ----- | ----- | -------- |
| `state` | `unknown` | `online` | `pulse` |
| `phase` | `connected` | `unknown` | `pulse` |
| `transport` | `connected` | `online` | `pulse`, the choice for the connection |
| `selectedProtocol` | `connected` | `online` | `pulse`, the one of the session |
