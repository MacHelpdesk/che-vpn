## Context

`Endpoint` in Sources/VPNCore/Store.swift holds a key, a sign-in preference, a protocol choice and an address. `Status` in Sources/VPNCore/Session.swift is what replies carry for a connection: identifier, position, state, phase, protocol, next action. The address is kept from replies on purpose (docs/security.md), so nothing in a reply tells two connections apart except their position. Issue #38 asks for a name the person can see. The maintainer decided on 2026-12-20 that both the person and the AI can set it, that it is optional, and that existing connections are not migrated.

A name is the first free text an AI client writes into the state file and the first free text of the state file that is sent back to the client, so its rules are part of the design, not a detail of one caller.

## Goals / Non-Goals

**Goals:**

- A connection can be told apart in `vpn_list` and `vpn_status` by a name the person chose.
- One validation decides what a name is, for the tool, the terminal command and the add dialog.
- Replies for connections without a name do not change.

**Non-Goals:**

- No command or tool accepts a name in place of `profile_id`. A client lists the connections, reads the names and uses the identifier; accepting names would add the cases "no match" and "two matches" to every tool.
- No name is derived from the address: the host name would reach the AI through the name.
- The terminal command `add` does not take a name; it keeps reading only the address from standard input. A name is added afterwards with `rename`.
- No migration and no default names for existing connections.
- The plugin's version and the release are not part of this change.

## Decisions

### The name is an optional stored property of Endpoint under the key `name`

`Endpoint` gets `var name: String?`. `Codable` synthesis reads a missing key as nil and leaves a nil out when writing, so a file from before names reads unchanged and a connection without a name writes no key. Alternative considered: a separate map from identifier to name in the registry. Rejected: a removal would have to clean it, and the name belongs to the connection.

### One type decides what a name is

A `ProfileName` (or a static function next to `Endpoint.rules`) takes the offered text and the other names of the file and returns the stored form or a refusal; a text `ProfileName.rules` states the rules for the person. The tool, the terminal command and the add dialog all call it. Emptiness after trimming is not a refusal: it means "no name" and is decided before the rules. Uniqueness needs the other connections, so the check runs inside the store's update, under the lock that every write of the state file takes.

Character rules use Unicode properties instead of a list of code points: the general categories Cc, Cf, Cs, Co, Cn, Zl and Zp, the property Default_Ignorable_Code_Point, variation selectors and U+2800 are refused, and the only spaces are U+0020 and U+3000. Direction controls, zero-width characters and other code points nobody sees are covered without naming each. The cost is that an emoji joined with U+200D or carrying U+FE0F is refused; a name is a label for a list, and the rule text says so. The length is bounded twice, 40 characters and 80 code points, because a character can carry any number of combining marks.

The host-name rule is: no `.` between two characters out of the ASCII letters, the digits and `-`, anywhere in the text. It refuses `vpn.example.org`, `NTU vpn.example.org`, an IPv4 address and also `v1.2` and `NTU v1.2`; `Dr. Lin` passes. An earlier form of this decision refused only a text that was a host name as a whole; the review of the first commit showed that a host name inside other text then reached the AI, so the rule looks at every dot. Alternative considered: reuse the full host validation of `Endpoint.init` on every token. Rejected: the simpler rule is easier to state to the person, and a refused harmless name costs one retry.

Two names are the same after normalization form KC and folding of case and of wide and narrow forms, so `ＮＴＵ` and `ntu` cannot both be names.

### Renaming is allowed in every state

`setProtocol` and `remember` refuse a connection that is in use because they change how the next session is built. A name changes nothing about a session, so `rename` does not look at the state and does not touch `value.session`.

### `vpn_rename` requires `name`; an empty name clears

One tool with one meaning per call. Alternative considered: an optional `name` where leaving it out clears. Rejected: a client that forgets the argument would silently clear a name. The terminal command differs on purpose: `rename ID` without a name clears, because an empty shell argument is awkward to type; `rename ID ""` clears as well.

### Replies carry `name` only when there is one

`Status` gets `var name: String? = nil` with the coding key `name`; `snapshot` fills it from the endpoint. Synthesized encoding leaves a nil out, so the reply of a connection without a name is byte for byte what it was.

### New reply codes

`renamed` and `name_cleared` for success, `invalidName` for a refused name (a new case of `VPNError` with a message that is the rule text), `notFound` as today. The add dialog gets a new `AddResult` case for a refused name and no new exit status: a refused name asks again, as a refused address does.

## Implementation Contract

- Behavior: after `vpn_rename` or `che-vpn rename ID 臺大`, `vpn_list` and `vpn_status` show `"name": "臺大"` for that connection. The add dialog has two fields; the second is optional.
- Interface: tool `vpn_rename` with `profile_id` (pattern as the other tools) and `name` (string), both required, `additionalProperties` false; hints not read-only, not destructive, idempotent, not open world. Terminal `che-vpn rename <id> [name]`, two or three arguments after the program name, prints the reply JSON, exit status 0 or 1. State file key `name` on an endpoint. Status key `name`.
- Failure modes: `invalidName` (error, rule text in the message, nothing changed), `notFound`, `invalidArguments` for a wrong argument set. In the dialog a refused name stores neither the name nor the address and asks again.
- Acceptance: every Example of the two delta specs has a test that carries its `spec-example:` marker; `make test` passes; the existing Example tests of `tools and their arguments` and `refused arguments` are updated for sixteen tools.
- In scope: Store, Status, API, Command (help line and argument count), Manage (`AddEntry.submit` takes a name), the add dialog's second field, README.md, docs/security.md, CHANGELOG.md, the server instructions.
- Out of scope: the plugin manifest version, a release, the launcher, the session code, `che-vpn add` on standard input.

## Risks / Trade-offs

- [A program of an older version that is still running writes the state file without names] → stated as a limitation in the spec; README.md says to restart the AI client after an update.
- [A name is free text returned to the AI] → the rules refuse line breaks, control and format characters and anything shaped like an address; the length is capped at 40.
- [A client sets a name the person did not ask for] → the tool description and the server instructions say a name is set only on the person's word; the hint marks it as not destructive and idempotent, and a name can be cleared.
- [Clients that compare replies strictly] → connections without a name produce the same reply as before.
