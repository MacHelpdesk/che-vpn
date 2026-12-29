## ADDED Requirements

### Requirement: Another value of a newer version does not make the settings unreadable

The state, the phase and the protocol of the stored session, and the protocol chosen for a connection, are texts of closed lists that a later version can extend. When one of them is a text this version does not know, the file SHALL still be read and every connection listed. An unknown state SHALL be reported as `unknown`, and a connection in it SHALL NOT be started, reconnected or ended by this version. An unknown phase SHALL be reported as `unknown`. For an unknown protocol of the session, the protocol chosen for the connection SHALL be reported. An unknown choice SHALL count as no choice, which is `auto`.

When this version writes the file back, each such text SHALL be kept as it was read until this version sets that value itself, unless the file would then be larger than what is read (see the capability connection-scope).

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
