## MODIFIED Requirements

### Requirement: A connection can carry a name that follows one set of rules

A stored connection SHALL have an optional name. A name SHALL be accepted only when all rules of this requirement hold, whichever way it is set (the tool `vpn_rename`, the terminal command `rename`, the add dialog), and the accepted name SHALL be stored trimmed of leading and trailing white space and in Unicode normalization form C. White space is what Unicode gives the property White_Space; U+200B is not white space and is refused as an invisible code point. The text is trimmed first, whatever its length: a text of only white space clears the name, and white space around a name does not count. A trimmed text of more than 1024 bytes in UTF-8 SHALL be refused before it is normalized: normalizing a long run of combining marks takes time that grows with the square of its length. This refuses nothing the other rules accept, because a name of 80 code points has at most 320 bytes.

No executable check: that the refusal of a trimmed text of more than 1024 bytes happens before the normalization. The result is the same with or without that order, since such a text has more than 80 code points; only the time differs, and a test of time would depend on the machine.

The rules are applied to the stored form (trimmed, normalization form C). The rules that look for an address are applied to its skeleton: the stored form in normalization form KC with every combining mark (general categories Mn, Mc and Me) removed, read code point by code point. The rule about dots and colons is applied twice, to the skeleton and to the stored form without its combining marks, so that a sign written in a compatibility form is seen in either reading.

- The stored form has 1 to 40 characters, counted as a person counts them (extended grapheme clusters), and at most 80 Unicode code points, so that a character cannot be made long with combining marks.
- The stored form does not begin with a combining mark, and no combining mark stands directly after a space.
- The stored form is unchanged when it is put into normalization form C again. A few sequences are not; such a text is refused, because it would be stored and then never shown.
- The stored form has no emoji modifier (U+1F3FB to U+1F3FF).
- The stored form has no code point of the Unicode general categories Cc, Cf, Cs, Co, Cn, Zl or Zp, no code point with the property Default_Ignorable_Code_Point, no variation selector, not U+2800 and not U+FFFC, which macOS draws as a blank. This excludes control characters, line breaks, direction controls, zero-width characters and other code points nobody sees, and therefore also emoji that are joined with U+200D or carry U+FE0F.
- The only spaces of the stored form are U+0020 and U+3000.
- The skeleton does not contain `://`, `@`, `\`, `"`, or a slash (`/`, U+2044 or U+2215).
- The skeleton does not contain the form of an identifier of a connection, `vpn_` followed by sixteen hexadecimal digits, in upper or lower case: a name that reads as an identifier could be passed on as one. It is looked for code point by code point, like every other rule: a code point that joins the following letter into one character as a person sees it does not hide the identifier.
- Neither reading has a dot or a colon that stands between two characters out of the letters, the digits and `-`, and the skeleton does not contain `::`. A dot is `.`, U+3002 and every code point whose compatibility form is one of the two (wide, small, vertical, U+2024); a colon is `:` and every code point whose compatibility form is `:`. Letters and digits are those of every script: a code point that is alphabetic or has a numeric type, and a code point whose compatibility form holds one, such as a letter in parentheses. This refuses a host name, an international host name, an IPv4 and an IPv6 address and a text such as `v1.2` as they are commonly written and pasted, also in the middle of other text, with wide characters, and with digits or letters in parentheses.
- No other connection of the same state file has, as the name it shows, the same name. Two names are the same when they are equal after normalization form KC and folding of case and of wide and narrow forms; `Lab Ⅱ` and `Lab II`, and `Lab²` and `Lab2`, are therefore the same name. Setting the name a connection already has SHALL be accepted, also when another connection shows the same name because another program wrote it.

These rules stop an address as it is commonly written; they do not stop every way of writing one. A space or another sign beside a dot, a punctuation mark of another script used as a dot, a colon or a slash, and a host name of a single label all pass, and the Example below names such texts. No text of this project SHALL say that every host name or every address is refused.

A text that passes these rules can still be an account name or a password, or one sentence that reads as an instruction: the rules cannot tell. The text of the rules SHALL say that a name must not hold an address, an account name or a password, SHALL state the limit of 80 code points, and SHALL say that names which differ only in case, in width or in a compatibility form count as the same.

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
| `NTU` | `NTU` on the same connection | accepted | `NTU` |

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
| `vpn`, U+0589, `example` (an Armenian full stop) | accepted | the sign is not one of the dots the rule knows |
