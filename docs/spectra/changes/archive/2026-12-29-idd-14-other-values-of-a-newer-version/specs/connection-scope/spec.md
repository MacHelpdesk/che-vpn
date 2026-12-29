## MODIFIED Requirements

### Requirement: The state file is never written larger than it is read

A state file of more than 262144 bytes is not read. No write SHALL be refused for the size of the file, because a connection is ended through a write as well. A write whose file would be larger than what is read SHALL leave out what this version cannot read, and nothing else: a scope that cannot be read becomes `null`, which is still `unreadable` and never global; the repeated entries of a scope, and a name that is not shown, are left out, and the entries that stay are not rewritten; a failure code this version does not know becomes `unrecognized`; a state or a phase it does not know becomes `unknown`, and a protocol it does not know is left out; a stored reason for the end of a session that is not one of those shown is left out. Everything else has a largest length, and 64 connections of the largest settings SHALL fit.

#### Scenario: A write would make the file too large

- **WHEN** a state file is full to the last 100 bytes with the stored scope of the Example, and a scope of 32 addresses and a name are set for another connection
- **THEN** both are stored, the file is not larger than what is read, and the first scope is reported as the Example says

##### Example: what a full file holds

| Stored scope | After the write |
| ------------ | --------------- |
| a text of slashes | `unreadable` |
| a list of numbers `1e15` | `unreadable` |
| a list that repeats `192.0.2.10/32` and ends with `192.0.2.10` | `192.0.2.10/32`, once in the file |

#### Scenario: A connection is ended while the file is full

- **WHEN** the state file has 262144 bytes before a session starts and again before its end is requested, and the steps of the Example follow
- **THEN** each step is written

##### Example: a session in a full file

| Step | State afterwards |
| ---- | ---------------- |
| the connection is requested, and the tunnel is up | `connected` |
| a disconnect is requested | `disconnecting` |
| the tunnel has ended | `disconnected` |
